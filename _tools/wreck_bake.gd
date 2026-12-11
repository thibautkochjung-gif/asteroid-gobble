extends Node

# Dev tool: bakes a WreckTemplate for every hull in the economy (GameState.ECONOMY.hulls), then quits.
# Run this scene (F6 on it) after changing a hull's art or layout, so its wrecks follow.
#
# Each hull is built from its default loadout, frozen, and drawn alone in a SubViewport, the way the
# mechanic's preview shows it (ShipPreview). The picture is read back one pixel per 2 px texel.
# Parts are found from the hull's own nodes:
# - rooms: each RoomSlot's rectangle;
# - cockpit: the texels painted in the hull's glass colours, and a few texels around them;
# - thrusters: a disc around each thruster node;
# - mounts: a disc around each hardpoint and soft point mount.
# Where parts overlap, the later one in that list wins: a thruster on a room's wall is a thruster.

const VIEW_SIZE := Vector2i(1600, 1600) # Bigger than the biggest hull
const TEXEL: int = 2
const ALPHA_THRESHOLD: float = 0.5
const GLASS_TOLERANCE: float = 0.05
const COCKPIT_GROW: int = 3 # Texels added around the glass
const THRUSTER_RADIUS: float = 9.0 # px
const MOUNT_RADIUS: float = 7.0 # px

var _report: PackedStringArray = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(WreckTemplate.FOLDER)

	for hull in GameState.ECONOMY.hulls:
		await _bake(hull)

	print("\n".join(_report))
	get_tree().quit()


func _bake(hull: HullDefinition) -> void:
	var viewport := SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	var ship := hull.get_scene().instantiate() as RigidBody2D
	ShipLoadout.from_hull_scene(hull.id, hull.get_scene()).apply(ship)
	ship.freeze = true
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	ship.position = Vector2(VIEW_SIZE / 2)
	var camera := ship.get_node_or_null(^"Camera2D") as Camera2D

	if camera != null:
		camera.enabled = false

	var balance := ship.get_node_or_null(^"BalanceView") as CanvasItem

	if balance != null:
		balance.visible = false

	viewport.add_child(ship)

	for _i in 4:
		await RenderingServer.frame_post_draw

	var picture := viewport.get_texture().get_image()
	var template := _make_template(hull, ship, picture)
	var path := WreckTemplate.get_path_for(hull.id)
	var error := ResourceSaver.save(template, path)
	_report.append("%s: %dx%d texels, %d parts -> %s (%s)" % [hull.id, template.art.get_width(), template.art.get_height(), template.get_part_count(), path, error_string(error)])
	viewport.queue_free()
	await get_tree().process_frame


func _make_template(hull: HullDefinition, ship: RigidBody2D, picture: Image) -> WreckTemplate:
	var center := VIEW_SIZE / 2
	var low := Vector2i(VIEW_SIZE)
	var high := Vector2i(-1, -1)

	for y in picture.get_height():
		for x in picture.get_width():
			if picture.get_pixel(x, y).a >= ALPHA_THRESHOLD:
				low = low.min(Vector2i(x, y))
				high = high.max(Vector2i(x, y))

	var first_texel := Vector2i(floori((low.x - center.x) / float(TEXEL)), floori((low.y - center.y) / float(TEXEL)))
	var last_texel := Vector2i(floori((high.x - center.x) / float(TEXEL)), floori((high.y - center.y) / float(TEXEL)))
	var size := last_texel - first_texel + Vector2i.ONE

	var template := WreckTemplate.new()
	template.hull_id = hull.id
	template.origin = first_texel
	template.art = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	template.part_map = Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)

	for y in size.y:
		for x in size.x:
			var texel := first_texel + Vector2i(x, y)
			var color := picture.get_pixelv(center + texel * TEXEL)
			color.a = 1.0 if color.a >= ALPHA_THRESHOLD else 0.0
			template.art.set_pixel(x, y, color)

	var art := _find_hull_art(ship)

	if art != null:
		template.size_class = ["S", "M", "L"].find(art.berth_class)

	_mark_rooms(template, ship)
	_mark_discs(template, ship, _get_mount_points(ship), WreckTemplate.PartKind.MOUNT, MOUNT_RADIUS)
	_mark_discs(template, ship, _get_thruster_points(ship), WreckTemplate.PartKind.THRUSTER, THRUSTER_RADIUS)
	_mark_cockpit(template, art)
	return template


func _find_hull_art(ship: Node) -> HullArt:
	for child in ship.get_children():
		if child is HullArt:
			return child

	return null


func _add_part(template: WreckTemplate, kind: int, part_name: String) -> int:
	template.part_kinds.append(kind)
	template.part_names.append(part_name)
	return template.part_kinds.size() - 1


func _set_texel_part(template: WreckTemplate, pixel: Vector2i, part: int) -> void:
	if pixel.x < 0 or pixel.y < 0 or pixel.x >= template.art.get_width() or pixel.y >= template.art.get_height():
		return

	if template.art.get_pixelv(pixel).a < ALPHA_THRESHOLD:
		return

	template.part_map.set_pixelv(pixel, Color((part + 1) / 255.0, 0.0, 0.0))


func _to_ship(ship: Node2D, node: Node2D) -> Vector2:
	return node.global_position - ship.global_position


func _mark_rooms(template: WreckTemplate, ship: Node2D) -> void:
	var rooms := ship.get_node_or_null(^"Rooms")

	if rooms == null:
		return

	var count := 0

	for slot in rooms.get_children():
		if not slot is RoomSlot:
			continue

		count += 1
		var part := _add_part(template, WreckTemplate.PartKind.ROOM, "Room %d" % count)
		var rect := Rect2(_to_ship(ship, slot) - slot.size * 0.5, slot.size)
		var first := Vector2i(floori(rect.position.x / TEXEL), floori(rect.position.y / TEXEL))
		var last := Vector2i(ceili(rect.end.x / TEXEL), ceili(rect.end.y / TEXEL))

		for y in range(first.y, last.y):
			for x in range(first.x, last.x):
				_set_texel_part(template, Vector2i(x, y) - template.origin, part)


# { name: ship-space point }
func _get_mount_points(ship: Node2D) -> Dictionary:
	var points := {}

	for group_name: String in ["Hardpoints", "SoftPoints"]:
		var group := ship.get_node_or_null(NodePath(group_name))

		if group == null:
			continue

		for child in group.get_children():
			if child is Node2D and (group_name == "Hardpoints" or child is SoftPointMount):
				points["Mount " + child.name] = _to_ship(ship, child)

	return points


func _get_thruster_points(ship: Node2D) -> Dictionary:
	var points := {}
	var group := ship.get_node_or_null(^"Thrusters")

	if group == null:
		return points

	for child in group.get_children():
		if child is Node2D:
			points["Thruster " + child.name] = _to_ship(ship, child)

	return points


func _mark_discs(template: WreckTemplate, _ship: Node2D, points: Dictionary, kind: int, radius: float) -> void:
	for part_name: String in points:
		var point: Vector2 = points[part_name]
		var part := _add_part(template, kind, part_name)
		var reach := ceili(radius / TEXEL)
		var center_texel := Vector2i(floori(point.x / TEXEL), floori(point.y / TEXEL))

		for y in range(-reach, reach + 1):
			for x in range(-reach, reach + 1):
				var texel := center_texel + Vector2i(x, y)
				var texel_center := (Vector2(texel) + Vector2(0.5, 0.5)) * TEXEL

				if texel_center.distance_to(point) <= radius:
					_set_texel_part(template, texel - template.origin, part)


func _mark_cockpit(template: WreckTemplate, art: HullArt) -> void:
	if art == null:
		return

	var glass: Array[Vector2i] = []

	for y in template.art.get_height():
		for x in template.art.get_width():
			var color := template.art.get_pixel(x, y)

			if color.a < ALPHA_THRESHOLD:
				continue

			if _is_close(color, art.glass_color) or _is_close(color, art.glass_dark_color):
				glass.append(Vector2i(x, y))

	if glass.is_empty():
		return

	var part := _add_part(template, WreckTemplate.PartKind.COCKPIT, "Cockpit")

	for pixel in glass:
		for y in range(-COCKPIT_GROW, COCKPIT_GROW + 1):
			for x in range(-COCKPIT_GROW, COCKPIT_GROW + 1):
				_set_texel_part(template, pixel + Vector2i(x, y), part)


func _is_close(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < GLASS_TOLERANCE and absf(a.g - b.g) < GLASS_TOLERANCE and absf(a.b - b.b) < GLASS_TOLERANCE

extends Node

# Dev tool: renders the Lyre as it is next to two bigger versions, then quits. Changes nothing in
# the game: the hull scene is instanced and reshaped in memory only.
# - Today: lyre.tscn as it is.
# - A · Scaled: the whole ship 1.3x (rooms, horns, pod), the mouth kept at its size.
# - B · Long pod: the horns stay, the pod behind the mouth grows (1.4x longer, 1.3x wider).
# Both open the horn tips wider than the mouth, so chunks fit through on their way in.
# Writes captures/lyre_size.png. Run this scene on its own.

const OUT: String = "res://_tools/halcyon/captures/lyre_size.png"
const LYRE := preload("res://Ship/Hulls/lyre.tscn")
const ZOOM: float = 0.95
const SPACING: float = 400.0 # px between two ships, in world space
const LABEL_COLOR := Color("e3cf9f")
const DIM_COLOR := Color(0.89, 0.81, 0.62, 0.6)
const DOOR_X: float = -33.0 # The Lyre's door line: B only stretches what's behind it

@export var quits: bool = true

var _labels: Array[Dictionary] = [] # { "at": Vector2 (world), "title": String, "lines": PackedStringArray }


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_window().size = Vector2i(1700, 760)
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))

	var stage := Node2D.new()
	add_child(stage)
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * ZOOM
	camera.position = Vector2(SPACING, 40.0)
	stage.add_child(camera)
	camera.make_current()

	_add_ship(stage, Vector2(0.0, 0.0), "Today", _same, false)
	_add_ship(stage, Vector2(SPACING, 0.0), "A · Scaled 1.3x", _scaled, true)
	_add_ship(stage, Vector2(SPACING * 2.0, 0.0), "B · Long pod", _long_pod, true)

	var layer := CanvasLayer.new()
	add_child(layer)
	var overlay := Control.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(_draw_labels.bind(overlay, camera))
	layer.add_child(overlay)

	for _i in 20:
		await get_tree().process_frame

	overlay.queue_redraw()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT.get_base_dir()))
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT))
	if quits:
		get_tree().quit()


func _add_ship(stage: Node2D, at: Vector2, title: String, reshape: Callable, opens_tips: bool) -> void:
	var ship := LYRE.instantiate() as RigidBody2D
	ship.freeze = true
	ship.remove_child(ship.get_node("Camera2D"))
	ship.position = at

	var hull := ship.get_node("Hull")
	hull.body_points = _map(hull.body_points, reshape)
	hull.port_horn_points = _map(hull.port_horn_points, reshape)
	hull.starboard_horn_points = _map(hull.starboard_horn_points, reshape)

	if opens_tips:
		_open_tips(hull)

	# How much the pod and the horns grow
	var scale_xy: Vector2 = (reshape.call(Vector2(DOOR_X - 20.0, 10.0)) - reshape.call(Vector2(DOOR_X - 30.0, 0.0))) / 10.0
	var horn_scale: float = (reshape.call(Vector2(10.0, 10.0)) - reshape.call(Vector2.ZERO)).y / 10.0
	hull.port_horn_width *= horn_scale
	hull.starboard_horn_width *= horn_scale
	var hangar := ship.get_node("Hangar")
	hangar.door_line_x = reshape.call(Vector2(hangar.door_line_x, 0.0)).x

	# Thruster flames: hidden until they fire, in the game
	for thruster in ship.get_node("Thrusters").get_children():
		for fx in thruster.get_children():
			if fx is CanvasItem:
				fx.visible = false
	hull.bead_center = reshape.call(hull.bead_center)
	hull.engine_mount_x = reshape.call(Vector2(hull.engine_mount_x, 0.0)).x
	var seams := PackedFloat32Array()

	for seam in hull.seams_x:
		seams.append(reshape.call(Vector2(seam, 0.0)).x)

	hull.seams_x = seams
	var bells := PackedVector2Array()

	for widths in hull.engine_half_widths:
		bells.append(widths * scale_xy.y)

	hull.engine_half_widths = bells

	for group in ["Thrusters", "Hardpoints", "SoftPoints", "CutterRig"]:
		for child in ship.get_node(group).get_children():
			if child is Node2D:
				child.position = reshape.call(child.position)

	var area := 0.0
	var room_lines := PackedStringArray()

	for slot in ship.get_node("Rooms").get_children():
		if not slot is Marker2D:
			continue

		var size: Vector2 = slot.size
		var corner: Vector2 = reshape.call(slot.position - size * 0.5)
		var far_corner: Vector2 = reshape.call(slot.position + size * 0.5)
		slot.position = (corner + far_corner) * 0.5
		slot.size = (far_corner - corner).round()
		area += slot.size.x * slot.size.y
		room_lines.append("%s  %dx%d" % [slot.name, slot.size.x, slot.size.y])

	var intake := ship.get_node("Hangar/Intake") as Node2D
	intake.position = reshape.call(intake.position)
	stage.add_child(ship)

	var bounds := Rect2(reshape.call(Vector2(-166.0, -62.0)), Vector2.ZERO).expand(reshape.call(Vector2(151.0, 50.0)))
	room_lines.append("Rooms total  %d px²" % area)
	room_lines.append("Length  %d px" % roundi(bounds.size.x))
	_labels.append({ "at": at + Vector2(bounds.get_center().x, bounds.end.y + 26.0), "title": title, "lines": room_lines })


# Moves the inner point of each horn's curl outward, so the gap between the tips is wider than the mouth.
func _open_tips(hull: Node) -> void:
	var port: PackedVector2Array = hull.port_horn_points
	port[port.size() - 1] += Vector2(-4.0, -9.0)
	hull.port_horn_points = port
	var starboard: PackedVector2Array = hull.starboard_horn_points
	starboard[starboard.size() - 1] += Vector2(-4.0, 9.0)
	hull.starboard_horn_points = starboard


func _map(points: PackedVector2Array, reshape: Callable) -> PackedVector2Array:
	var out := PackedVector2Array()

	for point in points:
		out.append(reshape.call(point))

	return out


func _same(point: Vector2) -> Vector2:
	return point


func _scaled(point: Vector2) -> Vector2:
	return point * 1.3


# Behind the door line: 1.4x longer and 1.3x wider. In front of it: as it is.
func _long_pod(point: Vector2) -> Vector2:
	if point.x >= DOOR_X:
		return point

	return Vector2(DOOR_X + (point.x - DOOR_X) * 1.4, point.y * 1.3)


func _draw_labels(overlay: Control, camera: Camera2D) -> void:
	var font := overlay.get_theme_default_font()
	var screen_center := overlay.size * 0.5

	for label in _labels:
		var at: Vector2 = (label.at - camera.position) * camera.zoom + screen_center
		overlay.draw_string(font, at - Vector2(150.0, 0.0), label.title, HORIZONTAL_ALIGNMENT_CENTER, 300.0, 22, LABEL_COLOR)
		at.y += 26.0

		for line in label.lines:
			overlay.draw_string(font, at - Vector2(150.0, 0.0), line, HORIZONTAL_ALIGNMENT_CENTER, 300.0, 15, DIM_COLOR)
			at.y += 19.0

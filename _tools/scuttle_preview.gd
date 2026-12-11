extends Node2D

# Dev tool: two contact sheets for the 9k Garrow hull between the Bucket and the Commuter
# (8 Dec 2026), then quits. Run this scene on its own. Changes nothing in the game: every ship
# here is the Bucket scene with its hull art hidden and a new hull drawn over it in the same pixel
# language, real rooms, real thrusters moved around, real soft point modules on new mounts.
# Round 1 (scuttle_rack.png, scuttle_tanker.png) looked too much like the Bucket. Round 2
# (scuttle_rack_v2.png, scuttle_tanker_v2.png) drew new hulls; the tank car and the twin boom
# were kept. Round 3, these sheets: variations on those two, with a mouth a bit larger than the
# Bucket's (40x34 instead of 36x30).
# - scuttle_car_v3.png: three tank cars.
# - scuttle_boom_v3.png: three twin booms.
# Round 4: T1b (the cream car) kept, made shabbier at three levels of wear: scuttle_cream_v4.png.

const BUCKET: PackedScene = preload("res://Ship/Hulls/bucket.tscn")
const PLATES: Script = preload("res://_tools/scuttle_plates.gd")
const MOUNT: Script = preload("res://Ship/SoftPoints/soft_point_mount.gd")
const CELL: Vector2 = Vector2(330, 220)
const EMPTY: int = -1

const OCHRE := Color(0.6, 0.47, 0.2) # Garrow yellow, faded
const GREY := Color(0.31, 0.3, 0.31)
const RUST := Color(0.46, 0.24, 0.15)
const DARK := Color(0.21, 0.2, 0.22)
const OLIVE := Color(0.33, 0.35, 0.24)
const BARE := Color(0.48, 0.47, 0.45)
const PRIMER := Color(0.67, 0.36, 0.18)
const TANKER_RED := Color(0.5, 0.2, 0.17)
const TANKER_CREAM := Color(0.64, 0.6, 0.5)
const STEEL := Color(0.38, 0.39, 0.4)
const DIAMOND_WHITE := Color(0.82, 0.8, 0.74)
const MOUTH_LENGTH: float = 40.0
const MOUTH_HALF: float = 17.0 # Bucket: 15 (a 36x30 hold); Commuter: 19


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.05, 0.07))

	var camera := Camera2D.new()
	add_child(camera)
	camera.make_current()

	await _sheet(camera, [
		["T1b as it was", _car_cream],
		["B1 - Worn: grime, flaking paint, rust runs under every ring, a walkway section missing", _car_worn],
		["B2 - Patched: B1, plus a rear end cap from a red car welded on, bolted patches, straps, a bare dome cover", _car_patched_cream],
		["B3 - Beat up: B2, plus scorched end cap, mismatched jaws, a missing side nozzle, a spare drum strapped on top", _car_beat_up],
	], "res://_tools/scuttle_cream_v4.png")

	get_tree().quit()


func _sheet(camera: Camera2D, entries: Array, path: String) -> void:
	var holder := Node2D.new()
	add_child(holder)

	for i in entries.size():
		var ship := BUCKET.instantiate() as RigidBody2D
		ship.freeze = true
		ship.get_node("Camera2D").free()
		var build: Callable = entries[i][1]
		var offset := 0.0

		if build.is_valid():
			offset = build.call(ship)

		var cell := Vector2(i % 2, i / 2) * CELL
		ship.position = cell + Vector2(CELL.x * 0.5 - 20.0 + offset, CELL.y * 0.42)
		holder.add_child(ship)
		_label(holder, entries[i][0], cell)

	camera.position = CELL
	var view := get_viewport_rect().size
	camera.zoom = Vector2.ONE * minf(view.x / (CELL.x * 2.0), view.y / (CELL.y * 2.0))

	for _i in 10:
		await get_tree().process_frame

	for ship in holder.get_children():
		var rooms := ship.get_node_or_null("Rooms") as ShipRooms

		if rooms != null:
			var areas := []
			var total := 0.0

			for slot in rooms.slots:
				areas.append("%dx%d" % [slot.size.x, slot.size.y])
				total += slot.size.x * slot.size.y

			print("PREVIEW %s rooms=%s total=%d" % [path.get_file(), areas, total])

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	holder.free()


func _label(parent: Node, text: String, cell: Vector2) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 9)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.size = Vector2(CELL.x - 20.0, 30.0)
	label.position = cell + Vector2(10, CELL.y - 32.0)
	label.modulate = Color(0.85, 0.85, 0.8)
	parent.add_child(label)


# --- Shared reshaping


func _slot(ship: Node, slot_name: String) -> RoomSlot:
	return ship.get_node("Rooms/" + slot_name) as RoomSlot


func _move(ship: Node, thruster_name: String, at: Vector2) -> void:
	(ship.get_node("Thrusters/" + thruster_name) as Node2D).position = at


# Hides the Bucket's own hull art and draws `items` in its place, under the rooms.
func _new_hull(ship: Node, items: Array) -> void:
	var hull := ship.get_node("Hull") as ShipHull
	hull.visible = false

	var art := Node2D.new()
	art.set_script(PLATES)
	art.name = "PreviewHull"
	art.set("thrusters", ship.get_node("Thrusters"))
	art.set("grime_seed", 11)
	(art.get("items") as Array).assign(items + [{ "kind": "nozzles" }])
	ship.add_child(art)
	ship.move_child(art, hull.get_index() + 1)


# Three rooms: two ore bins and a fuel tank.
func _three_rooms(ship: Node, sizes: Array[Vector2], centers: Array[Vector2]) -> void:
	var slot := RoomSlot.new()
	slot.name = "Slot3"
	slot.opening = _slot(ship, "Slot2").opening
	ship.get_node("Rooms").add_child(slot)

	for i in 3:
		var room := _slot(ship, "Slot%d" % (i + 1))
		room.size = sizes[i]
		room.position = centers[i]

	(ship.get_node("Rooms") as ShipRooms).starting_layout.assign([Room.Type.ORE_BIN, Room.Type.ORE_BIN, Room.Type.FUEL_TANK])


# Mounts in key order: [position, rotation in degrees]. Modules: SoftPoint.Type or EMPTY.
func _mounts(ship: Node, spots: Array, modules: Array) -> void:
	var soft_points := ship.get_node("SoftPoints")

	for child in soft_points.get_children():
		if child is SoftPointMount:
			child.free()

	for i in spots.size():
		var mount := Marker2D.new()
		mount.set_script(MOUNT)
		mount.name = "Mount%d" % (i + 1)
		mount.position = spots[i][0]
		mount.rotation_degrees = spots[i][1]
		mount.set("display_name", "Mount %d" % (i + 1))
		soft_points.add_child(mount)

	(soft_points as ShipSoftPoints).starting_layout.assign(modules)


# The jaws around the mouth (the hold runs from x 72 to 108, y -15 to 15), with hazard lips.
# Each design brings its own jaw colours and how far back they reach.
func _jaws(back_x: float, top_color: Color, bottom_color: Color) -> Array:
	return [
		{ "kind": "poly", "color": top_color, "points": PackedVector2Array([
			Vector2(back_x, -32), Vector2(102, -32), Vector2(110, -24), Vector2(110, -17), Vector2(back_x, -17),
		]), "grime_rect": Rect2(back_x, -30, 100 - back_x, 12) },
		{ "kind": "poly", "color": bottom_color, "points": PackedVector2Array([
			Vector2(back_x, 17), Vector2(110, 17), Vector2(110, 24), Vector2(102, 32), Vector2(back_x, 32),
		]), "grime_rect": Rect2(back_x, 18, 100 - back_x, 12) },
		{ "kind": "hazard", "rect": Rect2(72, -19, 36, 2) },
		{ "kind": "hazard", "rect": Rect2(72, 17, 36, 2) },
	]


func _chamfered(rect: Rect2, cut: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(rect.position.x, rect.position.y + cut), Vector2(rect.position.x + cut, rect.position.y),
		Vector2(rect.end.x - cut, rect.position.y), Vector2(rect.end.x, rect.position.y + cut),
		Vector2(rect.end.x, rect.end.y - cut), Vector2(rect.end.x - cut, rect.end.y),
		Vector2(rect.position.x + cut, rect.end.y), Vector2(rect.position.x, rect.end.y - cut),
	])


# --- Lopsided rack


func _rack_barge(ship: Node) -> float:
	_three_rooms(ship, [Vector2(30, 52), Vector2(30, 52), Vector2(26, 52)], [Vector2(40, -8), Vector2(6, -8), Vector2(-26, -8)])
	_move(ship, "Back Main", Vector2(-84, -12))
	_move(ship, "Left Back", Vector2(-48, -46))
	_move(ship, "Right Back", Vector2(-66, 50))

	var items := [
		{ "kind": "bell", "mount_x": -60.0, "exit": Vector2(-84, -12), "mount_half": 10.0, "exit_half": 14.0 },
		{ "kind": "bell", "mount_x": -60.0, "exit": Vector2(-74, 16), "mount_half": 4.0, "exit_half": 6.0 },
		{ "kind": "plate", "rect": Rect2(-64, -32, 18, 58), "color": DARK },
		# Work deck on the right, open to space, hazard edge along the outside
		{ "kind": "plate", "rect": Rect2(-70, 18, 126, 30), "color": GREY },
		{ "kind": "hazard", "rect": Rect2(-68, 46, 122, 2) },
		{ "kind": "plate", "rect": Rect2(-62, 28, 8, 8), "color": BARE },
		{ "kind": "plate", "rect": Rect2(30, 28, 8, 8), "color": BARE },
		{ "kind": "poly", "color": OCHRE, "points": _chamfered(Rect2(-48, -42, 112, 66), 8.0), "grime_rect": Rect2(-44, -40, 104, 60) },
		{ "kind": "plate", "rect": Rect2(-46, 4, 14, 10), "color": PRIMER },
	]
	items.append_array(_jaws(58.0, OCHRE, BARE))
	items.append({ "kind": "plate", "rect": Rect2(8, -56, 28, 14), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(44, 48), 90.0], [Vector2(16, 48), 90.0], [Vector2(-12, 48), 90.0], [Vector2(-40, 48), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.BEACON_RACK, SoftPoint.Type.AMMO_BOX, EMPTY])
	return 6.0


func _rack_echelon(ship: Node) -> float:
	_three_rooms(ship, [Vector2(30, 50), Vector2(30, 50), Vector2(28, 50)], [Vector2(48, -14), Vector2(16, 0), Vector2(-16, 14)])
	_move(ship, "Back Main", Vector2(-62, 16))
	_move(ship, "Left Back", Vector2(-26, -20))
	_move(ship, "Right Back", Vector2(-36, 50))

	var items := [
		# Bare frame filling the steps on the left: never plated
		{ "kind": "girder", "rect": Rect2(-34, -32, 36, 22) },
		{ "kind": "girder", "rect": Rect2(-2, -46, 30, 16) },
		{ "kind": "bell", "mount_x": -36.0, "exit": Vector2(-62, 16), "mount_half": 10.0, "exit_half": 14.0 },
		{ "kind": "plate", "rect": Rect2(-40, 0, 12, 32), "color": DARK },
		{ "kind": "plate", "rect": Rect2(-36, -17, 40, 68), "color": RUST },
		{ "kind": "plate", "rect": Rect2(-5, -31, 42, 62), "color": OCHRE },
		{ "kind": "plate", "rect": Rect2(27, -45, 42, 62), "color": OCHRE },
		{ "kind": "seam", "from": Vector2(-4, -16), "to": Vector2(-4, 50) },
		{ "kind": "seam", "from": Vector2(28, -30), "to": Vector2(28, 30) },
	]
	items.append_array(_jaws(66.0, OCHRE, RUST))
	items.append({ "kind": "plate", "rect": Rect2(32, -58, 26, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(44, 17), 90.0], [Vector2(16, 31), 90.0], [Vector2(-6, 51), 90.0], [Vector2(-28, 51), 90.0],
	], [SoftPoint.Type.HARPOON, SoftPoint.Type.DROP_TANK, SoftPoint.Type.CHARGE_RACK, SoftPoint.Type.ROCK_BOLTER])
	return -5.0


func _rack_jib(ship: Node) -> float:
	_three_rooms(ship, [Vector2(30, 54), Vector2(30, 54), Vector2(26, 54)], [Vector2(46, 0), Vector2(12, 0), Vector2(-20, 0)])
	_move(ship, "Back Main", Vector2(-64, -18))
	_move(ship, "Left Back", Vector2(-42, -42))
	_move(ship, "Right Back", Vector2(-130, 40))

	var items := [
		# The jib, its stay cable and its root, behind the hull
		{ "kind": "girder", "rect": Rect2(-134, 24, 104, 14) },
		{ "kind": "bell", "mount_x": -42.0, "exit": Vector2(-64, -18), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "bell", "mount_x": -42.0, "exit": Vector2(-62, 4), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "poly", "color": OCHRE, "points": _chamfered(Rect2(-44, -36, 108, 72), 10.0), "grime_rect": Rect2(-40, -34, 100, 68) },
		{ "kind": "plate", "rect": Rect2(-48, 18, 20, 24), "color": DARK },
		{ "kind": "cable", "from": Vector2(-30, 22), "to": Vector2(-128, 26) },
		# Counterweight up front on the other side
		{ "kind": "plate", "rect": Rect2(16, -52, 40, 16), "color": DARK, "bands": true },
		{ "kind": "hazard", "rect": Rect2(18, -54, 36, 2) },
		{ "kind": "plate", "rect": Rect2(-30, 10, 12, 10), "color": PRIMER },
	]
	items.append_array(_jaws(62.0, GREY, OCHRE))
	items.append({ "kind": "plate", "rect": Rect2(-24, -50, 26, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(-50, 38), 90.0], [Vector2(-76, 38), 90.0], [Vector2(-102, 38), 90.0], [Vector2(-126, 38), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.FLARE_RACK, SoftPoint.Type.BEACON_RACK, SoftPoint.Type.PROBE_RACK])
	return 27.0


# --- Tanker heritage


func _tanker_car(ship: Node) -> float:
	_three_rooms(ship, [Vector2(36, 44), Vector2(36, 44), Vector2(36, 44)], [Vector2(44, 0), Vector2(4, 0), Vector2(-36, 0)])
	_move(ship, "Back Main", Vector2(-106, 0))
	_move(ship, "Left Back", Vector2(-72, -34))
	_move(ship, "Right Back", Vector2(-72, 34))

	var items := [
		{ "kind": "bell", "mount_x": -84.0, "exit": Vector2(-100, -16), "mount_half": 4.0, "exit_half": 6.0 },
		{ "kind": "bell", "mount_x": -84.0, "exit": Vector2(-100, 16), "mount_half": 4.0, "exit_half": 6.0 },
		{ "kind": "bell", "mount_x": -84.0, "exit": Vector2(-106, 0), "mount_half": 6.0, "exit_half": 9.0 },
		{ "kind": "capsule", "rect": Rect2(-84, -30, 158, 60), "color": TANKER_RED, "band_every": 20.0 },
		{ "kind": "plate", "rect": Rect2(-70, -29, 6, 58), "color": TANKER_CREAM },
		{ "kind": "plate", "rect": Rect2(-62, -38, 116, 4), "color": BARE },
	]
	items.append_array(_jaws(62.0, OCHRE, OCHRE))
	items.append({ "kind": "plate", "rect": Rect2(54, -46, 22, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(24, -30), -90.0], [Vector2(24, 30), 90.0], [Vector2(-56, -30), -90.0], [Vector2(-56, 30), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.DROP_TANK, EMPTY, SoftPoint.Type.BEACON_RACK])
	return 17.0


func _tanker_boom(ship: Node) -> float:
	_three_rooms(ship, [Vector2(30, 50), Vector2(30, 50), Vector2(30, 50)], [Vector2(34, 0), Vector2(2, 0), Vector2(-30, 0)])
	_move(ship, "Back Main", Vector2(-112, -41))
	_move(ship, "Left Back", Vector2(-80, -56))
	_move(ship, "Right Back", Vector2(-80, 56))

	var items := [
		{ "kind": "girder", "rect": Rect2(40, -34, 10, 68) },
		{ "kind": "girder", "rect": Rect2(-58, -34, 10, 68) },
		{ "kind": "bell", "mount_x": -96.0, "exit": Vector2(-112, -41), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "bell", "mount_x": -96.0, "exit": Vector2(-112, 41), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "capsule", "rect": Rect2(-98, -52, 152, 22), "color": TANKER_CREAM, "band_every": 18.0 },
		{ "kind": "capsule", "rect": Rect2(-98, 30, 152, 22), "color": TANKER_RED, "band_every": 18.0 },
		{ "kind": "poly", "color": OCHRE, "points": _chamfered(Rect2(-50, -32, 104, 64), 6.0), "grime_rect": Rect2(-46, -30, 96, 60) },
	]
	items.append_array(_jaws(52.0, OCHRE, GREY))
	items.append({ "kind": "plate", "rect": Rect2(-30, -64, 26, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(20, -52), -90.0], [Vector2(20, 52), 90.0], [Vector2(-56, -52), -90.0], [Vector2(-56, 52), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.AMMO_BOX, SoftPoint.Type.BEACON_RACK, EMPTY])
	return 21.0


func _tanker_sphere(ship: Node) -> float:
	_three_rooms(ship, [Vector2(26, 64), Vector2(26, 64), Vector2(26, 64)], [Vector2(30, 0), Vector2(4, 0), Vector2(-22, 0)])
	_move(ship, "Back Main", Vector2(-92, 0))
	_move(ship, "Left Back", Vector2(-50, -44))
	_move(ship, "Right Back", Vector2(-50, 44))

	var items := [
		{ "kind": "bell", "mount_x": -66.0, "exit": Vector2(-92, 0), "mount_half": 9.0, "exit_half": 13.0 },
		{ "kind": "plate", "rect": Rect2(-72, -12, 26, 24), "color": DARK },
		{ "kind": "plate", "rect": Rect2(52, -20, 22, 40), "color": DARK },
		{ "kind": "disc", "center": Vector2(4, 0), "radius": 56.0, "color": TANKER_CREAM },
		{ "kind": "plate", "rect": Rect2(-52, -6, 10, 12), "color": TANKER_RED },
		{ "kind": "plate", "rect": Rect2(50, -6, 10, 12), "color": TANKER_RED },
	]
	items.append_array(_jaws(66.0, OCHRE, OCHRE))
	items.append({ "kind": "plate", "rect": Rect2(-10, -72, 28, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(44, -40), -50.0], [Vector2(44, 40), 50.0], [Vector2(-36, -42), -130.0], [Vector2(-36, 42), 130.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.BEACON_RACK, SoftPoint.Type.AMMO_BOX, EMPTY])
	return 10.0


# --- Round 3


# A slightly larger mouth: wider doorway and a longer, wider hold, still ending on the door line.
func _bigger_mouth(ship: Node) -> void:
	var hangar := ship.get_node("Hangar") as Hangar
	hangar.doorway_half_width = MOUTH_HALF
	var intake := ship.get_node("Hangar/Intake") as Area2D
	var collision := intake.get_child(0) as CollisionShape2D
	var shape := (collision.shape as RectangleShape2D).duplicate() as RectangleShape2D
	shape.size = Vector2(MOUTH_LENGTH, MOUTH_HALF * 2.0)
	collision.shape = shape
	intake.position.x = hangar.door_line_x - MOUTH_LENGTH * 0.5


# Jaws for the bigger mouth: top and bottom pieces from back_x to the door line (108).
func _big_jaws(back_x: float, top_color: Color, bottom_color: Color, outer: float) -> Array:
	var hold_x := 108.0 - MOUTH_LENGTH
	return [
		{ "kind": "poly", "color": top_color, "points": PackedVector2Array([
			Vector2(back_x, -outer), Vector2(102, -outer), Vector2(110, -outer + 8), Vector2(110, -MOUTH_HALF - 2), Vector2(back_x, -MOUTH_HALF - 2),
		]), "grime_rect": Rect2(back_x, -outer + 2, 100 - back_x, outer - MOUTH_HALF - 4) },
		{ "kind": "poly", "color": bottom_color, "points": PackedVector2Array([
			Vector2(back_x, MOUTH_HALF + 2), Vector2(110, MOUTH_HALF + 2), Vector2(110, outer - 8), Vector2(102, outer), Vector2(back_x, outer),
		]), "grime_rect": Rect2(back_x, MOUTH_HALF + 4, 100 - back_x, outer - MOUTH_HALF - 4) },
		{ "kind": "hazard", "rect": Rect2(hold_x, -MOUTH_HALF - 2, MOUTH_LENGTH, 2) },
		{ "kind": "hazard", "rect": Rect2(hold_x, MOUTH_HALF, MOUTH_LENGTH, 2) },
	]


# The red and white hazard diamond tanker cars carry on their sides, 12 px across.
func _diamond(center: Vector2) -> Array:
	var outer := PackedVector2Array([center + Vector2(0, -7), center + Vector2(7, 0), center + Vector2(0, 7), center + Vector2(-7, 0)])
	var inner := PackedVector2Array([center + Vector2(0, -4), center + Vector2(4, 0), center + Vector2(0, 4), center + Vector2(-4, 0)])
	return [
		{ "kind": "poly", "color": DIAMOND_WHITE, "points": outer },
		{ "kind": "poly", "color": TANKER_RED.lightened(0.15), "points": inner },
	]


func _car_rooms(ship: Node) -> void:
	_three_rooms(ship, [Vector2(36, 44), Vector2(36, 44), Vector2(36, 44)], [Vector2(40, 0), Vector2(0, 0), Vector2(-40, 0)])
	_bigger_mouth(ship)
	_move(ship, "Back Main", Vector2(-108, 0))
	_move(ship, "Left Back", Vector2(-74, -34))
	_move(ship, "Right Back", Vector2(-74, 34))


func _car_engines() -> Array:
	return [
		{ "kind": "bell", "mount_x": -86.0, "exit": Vector2(-102, -16), "mount_half": 4.0, "exit_half": 6.0 },
		{ "kind": "bell", "mount_x": -86.0, "exit": Vector2(-102, 16), "mount_half": 4.0, "exit_half": 6.0 },
		{ "kind": "bell", "mount_x": -86.0, "exit": Vector2(-108, 0), "mount_half": 6.0, "exit_half": 9.0 },
	]


func _car_mounts(ship: Node) -> void:
	_mounts(ship, [
		[Vector2(20, -31), -90.0], [Vector2(20, 31), 90.0], [Vector2(-60, -31), -90.0], [Vector2(-60, 31), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.DROP_TANK, EMPTY, SoftPoint.Type.BEACON_RACK])


func _car_bare(ship: Node) -> float:
	_car_rooms(ship)
	var items := _car_engines()
	items.append_array([
		{ "kind": "capsule", "rect": Rect2(-88, -31, 158, 62), "color": TANKER_RED, "band_every": 20.0 },
		{ "kind": "plate", "rect": Rect2(-74, -30, 6, 60), "color": TANKER_CREAM },
		{ "kind": "plate", "rect": Rect2(-64, -39, 116, 4), "color": BARE },
	])
	items.append_array(_big_jaws(60.0, STEEL, STEEL, 34.0))
	items.append_array(_diamond(Vector2(-6, 25)))
	items.append({ "kind": "plate", "rect": Rect2(50, -47, 22, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_car_mounts(ship)
	return 17.0


func _car_cream(ship: Node) -> float:
	_car_rooms(ship)
	var items := _car_engines()
	items.append_array([
		{ "kind": "plate", "rect": Rect2(-66, -40, 120, 6), "color": BARE },
		{ "kind": "plate", "rect": Rect2(-66, 34, 120, 6), "color": BARE },
		{ "kind": "capsule", "rect": Rect2(-88, -31, 158, 62), "color": TANKER_CREAM, "band_every": 20.0 },
		{ "kind": "plate", "rect": Rect2(-88, -4, 18, 8), "color": TANKER_RED },
		{ "kind": "disc", "center": Vector2(-62, -18), "radius": 7.0, "color": TANKER_CREAM.darkened(0.15) },
	])
	items.append_array(_big_jaws(60.0, TANKER_CREAM.darkened(0.1), TANKER_CREAM.darkened(0.1), 34.0))
	items.append_array(_diamond(Vector2(-6, 25)))
	items.append({ "kind": "plate", "rect": Rect2(50, -48, 22, 12), "color": TANKER_RED, "window": true })
	_new_hull(ship, items)
	_car_mounts(ship)
	return 17.0


func _car_patched(ship: Node) -> float:
	_car_rooms(ship)
	var items := _car_engines()
	items.append_array([
		{ "kind": "capsule", "rect": Rect2(-88, -31, 158, 62), "color": TANKER_RED, "band_every": 20.0 },
		# The replaced front third: flat plates over the barrel's end
		{ "kind": "plate", "rect": Rect2(18, -32, 54, 64), "color": DARK },
		{ "kind": "seam", "from": Vector2(18, -30), "to": Vector2(18, 30) },
		{ "kind": "plate", "rect": Rect2(-60, -30, 14, 10), "color": PRIMER },
		{ "kind": "plate", "rect": Rect2(-74, -30, 6, 60), "color": TANKER_CREAM },
	])
	items.append_array(_big_jaws(66.0, RUST, DARK, 34.0))
	items.append_array(_diamond(Vector2(-26, 25)))
	items.append({ "kind": "plate", "rect": Rect2(-30, -46, 22, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_car_mounts(ship)
	return 17.0


func _boom_rooms(ship: Node, centers_y: float) -> void:
	_three_rooms(ship, [Vector2(30, 50), Vector2(30, 50), Vector2(30, 50)], [Vector2(32, centers_y), Vector2(0, centers_y), Vector2(-32, centers_y)])
	_bigger_mouth(ship)


func _boom_long(ship: Node) -> float:
	_boom_rooms(ship, 0.0)
	_move(ship, "Back Main", Vector2(-108, -43))
	_move(ship, "Left Back", Vector2(-80, -58))
	_move(ship, "Right Back", Vector2(-80, 58))
	_move(ship, "Left Forward", Vector2(96, -56))
	_move(ship, "Right Forward", Vector2(96, 56))

	var items := [
		{ "kind": "bell", "mount_x": -92.0, "exit": Vector2(-108, -43), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "bell", "mount_x": -92.0, "exit": Vector2(-108, 43), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "capsule", "rect": Rect2(-94, -54, 200, 22), "color": TANKER_RED, "band_every": 32.0 },
		{ "kind": "capsule", "rect": Rect2(-94, 32, 200, 22), "color": TANKER_RED, "band_every": 32.0 },
		{ "kind": "poly", "color": OCHRE, "points": _chamfered(Rect2(-52, -33, 104, 66), 6.0), "grime_rect": Rect2(-48, -31, 96, 62) },
	]
	items.append_array(_big_jaws(50.0, DARK, DARK, 33.0))
	items.append_array(_diamond(Vector2(-60, 43)))
	items.append({ "kind": "plate", "rect": Rect2(-32, -66, 26, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(20, -54), -90.0], [Vector2(20, 54), 90.0], [Vector2(-50, -54), -90.0], [Vector2(-50, 54), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.AMMO_BOX, SoftPoint.Type.BEACON_RACK, EMPTY])
	return 11.0


func _boom_odd(ship: Node) -> float:
	_boom_rooms(ship, 6.0)
	_move(ship, "Back Main", Vector2(-110, -42))
	_move(ship, "Left Back", Vector2(-84, -64))
	_move(ship, "Right Back", Vector2(-84, 54))

	var items := [
		{ "kind": "bell", "mount_x": -96.0, "exit": Vector2(-110, -42), "mount_half": 10.0, "exit_half": 14.0 },
		{ "kind": "bell", "mount_x": -84.0, "exit": Vector2(-96, 46), "mount_half": 4.0, "exit_half": 6.0 },
		{ "kind": "capsule", "rect": Rect2(-98, -62, 156, 34), "color": TANKER_CREAM, "band_every": 24.0 },
		{ "kind": "capsule", "rect": Rect2(-86, 40, 140, 12), "color": TANKER_RED, "band_every": 24.0 },
		{ "kind": "poly", "color": RUST, "points": _chamfered(Rect2(-52, -26, 104, 64), 6.0), "grime_rect": Rect2(-48, -24, 96, 60) },
		{ "kind": "plate", "rect": Rect2(-44, 22, 16, 10), "color": PRIMER },
	]
	items.append_array(_big_jaws(50.0, TANKER_CREAM.darkened(0.15), STEEL, 32.0))
	items.append_array(_diamond(Vector2(-40, -45)))
	items.append({ "kind": "plate", "rect": Rect2(10, -74, 26, 12), "color": OLIVE, "window": true })
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(20, -62), -90.0], [Vector2(-60, -62), -90.0], [Vector2(20, 52), 90.0], [Vector2(-50, 52), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.BEACON_RACK, SoftPoint.Type.AMMO_BOX, EMPTY])
	return 11.0


func _boom_bridge(ship: Node) -> float:
	_boom_rooms(ship, 0.0)
	_move(ship, "Back Main", Vector2(-112, -43))
	_move(ship, "Left Back", Vector2(-84, -58))
	_move(ship, "Right Back", Vector2(-84, 58))

	var items := [
		{ "kind": "bell", "mount_x": -96.0, "exit": Vector2(-112, -43), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "bell", "mount_x": -96.0, "exit": Vector2(-112, 43), "mount_half": 7.0, "exit_half": 10.0 },
		{ "kind": "girder", "rect": Rect2(-58, -34, 10, 68) },
		{ "kind": "capsule", "rect": Rect2(-98, -54, 164, 22), "color": TANKER_CREAM, "band_every": 30.0 },
		{ "kind": "capsule", "rect": Rect2(-98, 32, 164, 22), "color": TANKER_CREAM, "band_every": 30.0 },
		{ "kind": "poly", "color": GREY, "points": _chamfered(Rect2(-52, -30, 100, 60), 6.0), "grime_rect": Rect2(-48, -28, 92, 56) },
		# The bridge across both booms, cockpit in its middle, above the mouth's back
		{ "kind": "plate", "rect": Rect2(48, -58, 16, 116), "color": RUST },
		{ "kind": "seam", "from": Vector2(56, -56), "to": Vector2(56, 56) },
	]
	items.append_array(_big_jaws(62.0, DARK, DARK, 33.0))
	items.append({ "kind": "plate", "rect": Rect2(46, -50, 20, 14), "color": OLIVE, "window": true })
	items.append_array(_diamond(Vector2(-40, -43)))
	_new_hull(ship, items)
	_mounts(ship, [
		[Vector2(10, -54), -90.0], [Vector2(10, 54), 90.0], [Vector2(-60, -54), -90.0], [Vector2(-60, 54), 90.0],
	], [SoftPoint.Type.DROP_TANK, SoftPoint.Type.AMMO_BOX, SoftPoint.Type.BEACON_RACK, EMPTY])
	return 13.0


# --- Round 4: the cream car, shabbier


const RUST_RUN := Color(0.42, 0.22, 0.12)
const DIRT := [Color(0.19, 0.18, 0.18), Color(0.38, 0.24, 0.16), Color(0.3, 0.28, 0.24)]
const FLAKES := [Color(0.67, 0.36, 0.18), Color(0.46, 0.24, 0.15), Color(0.5, 0.46, 0.38)]
const SCORCH := [Color(0.08, 0.07, 0.08), Color(0.14, 0.12, 0.12), Color(0.22, 0.17, 0.14)]


# Wear 1 to 3. Each level keeps everything from the one before.
func _car_shabby(ship: Node, wear: int) -> void:
	_car_rooms(ship)
	var items := []

	if wear >= 3:
		# One side nozzle gone: a stub pipe where it was
		items.append({ "kind": "bell", "mount_x": -86.0, "exit": Vector2(-102, -16), "mount_half": 4.0, "exit_half": 6.0 })
		items.append({ "kind": "plate", "rect": Rect2(-96, 12, 10, 8), "color": BARE })
		items.append({ "kind": "bell", "mount_x": -86.0, "exit": Vector2(-108, 0), "mount_half": 6.0, "exit_half": 9.0 })
	else:
		items.append_array(_car_engines())

	# Walkways: the left one lost a section at wear 1+
	items.append({ "kind": "plate", "rect": Rect2(-66, -40, 54, 6), "color": BARE })
	items.append({ "kind": "plate", "rect": Rect2(6, -40, 48, 6), "color": BARE })
	items.append({ "kind": "plate", "rect": Rect2(-66, 34, 120, 6), "color": BARE })
	if wear >= 2:
		# The rear end cap comes from a red car: the cream barrel is shorter and its round end shows
		# where the two were welded. Straps across the barrel
		items.append({ "kind": "capsule", "rect": Rect2(-88, -31, 158, 62), "color": TANKER_RED, "band_every": 20.0 })
		items.append({ "kind": "capsule", "rect": Rect2(-70, -31, 140, 62), "color": TANKER_CREAM, "band_every": 20.0 })
		items.append({ "kind": "plate", "rect": Rect2(-54, -33, 4, 66), "color": DARK })
		items.append({ "kind": "plate", "rect": Rect2(58, -33, 4, 66), "color": DARK })
	else:
		items.append({ "kind": "capsule", "rect": Rect2(-88, -31, 158, 62), "color": TANKER_CREAM, "band_every": 20.0 })

	items.append({ "kind": "plate", "rect": Rect2(-88, -4, 18, 8), "color": TANKER_RED.darkened(0.2) })

	# Dirt and flaking paint, heavier along the bottom where it rubs the mothership cradle
	items.append({ "kind": "speckle", "rect": Rect2(-80, -28, 144, 56), "colors": DIRT, "count": 60 * wear })
	items.append({ "kind": "speckle", "rect": Rect2(-80, 12, 144, 16), "colors": FLAKES, "count": 40 * wear })

	# Rust runs under the rings
	var x := -68.0

	while x < 60.0:
		items.append({ "kind": "streak", "from": Vector2(x + 1, -26), "length": 10.0 + 4.0 * wear, "color": RUST_RUN })
		items.append({ "kind": "streak", "from": Vector2(x + 1, 6), "length": 8.0 + 6.0 * wear, "color": RUST_RUN })
		x += 20.0

	if wear >= 2:
		items.append({ "kind": "plate", "rect": Rect2(-74, -28, 10, 10), "color": BARE }) # Bare dome cover
		items.append({ "kind": "plate", "rect": Rect2(-50, 16, 12, 10), "color": PRIMER })
		items.append({ "kind": "plate", "rect": Rect2(28, -30, 10, 8), "color": BARE })
	else:
		items.append({ "kind": "disc", "center": Vector2(-62, -18), "radius": 7.0, "color": TANKER_CREAM.darkened(0.15) })

	if wear >= 3:
		items.append({ "kind": "speckle", "rect": Rect2(-90, -26, 24, 52), "colors": SCORCH, "count": 160 })
		items.append({ "kind": "capsule", "rect": Rect2(-40, -46, 30, 12), "color": OLIVE })
		items.append({ "kind": "plate", "rect": Rect2(-34, -48, 3, 16), "color": DARK })
		items.append({ "kind": "plate", "rect": Rect2(-20, -48, 3, 16), "color": DARK })
		items.append_array(_big_jaws(60.0, TANKER_CREAM.darkened(0.1), STEEL, 34.0))
		items.append({ "kind": "seam", "from": Vector2(62, 20), "to": Vector2(62, 32) })
	else:
		items.append_array(_big_jaws(60.0, TANKER_CREAM.darkened(0.1), TANKER_CREAM.darkened(0.1), 34.0))

	items.append({ "kind": "speckle", "rect": Rect2(62, -32, 40, 14), "colors": DIRT, "count": 12 * wear })
	items.append({ "kind": "speckle", "rect": Rect2(62, 20, 40, 14), "colors": FLAKES, "count": 10 * wear })

	# The hazard diamond, half scraped off from wear 2
	items.append_array(_diamond(Vector2(-6, 25)))

	if wear >= 2:
		items.append({ "kind": "speckle", "rect": Rect2(-12, 20, 8, 10), "colors": [TANKER_CREAM, TANKER_CREAM.darkened(0.2)], "count": 14 })

	items.append({ "kind": "plate", "rect": Rect2(50, -48, 22, 12), "color": TANKER_RED.darkened(0.15) if wear < 2 else RUST, "window": true })
	_new_hull(ship, items)
	_car_mounts(ship)


func _car_worn(ship: Node) -> float:
	_car_shabby(ship, 1)
	return 17.0


func _car_patched_cream(ship: Node) -> float:
	_car_shabby(ship, 2)
	return 17.0


func _car_beat_up(ship: Node) -> float:
	_car_shabby(ship, 3)
	return 17.0

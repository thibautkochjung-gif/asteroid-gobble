extends Node2D

# Dev tool: two contact sheets for the early-game gap (7 Dec 2026), then quits. Run this scene on its own.
# Changes nothing in the game: every ship here is the Bucket scene, reshaped in memory.
# - early_hull_bucket.png: the Bucket now, and three ways to give its ore bin about 30% more room.
# - early_hull_concepts.png: four directions for a cheap Garrow hull between the Bucket and the Commuter.

const BUCKET: PackedScene = preload("res://Ship/Hulls/bucket.tscn")
const PLATES: Script = preload("res://_tools/early_hull_plates.gd")
const CELL: Vector2 = Vector2(330, 190)

const GREY := Color(0.31, 0.3, 0.31)
const RUST := Color(0.46, 0.24, 0.15)
const DARK := Color(0.21, 0.2, 0.22)
const OLIVE := Color(0.33, 0.35, 0.24)
const TANK := Color(0.59, 0.38, 0.27)
const BARE := Color(0.48, 0.47, 0.45)


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.05, 0.07))

	var camera := Camera2D.new()
	add_child(camera)
	camera.make_current()

	await _sheet(camera, [
		["Now: ore bin 22x48", Callable()],
		["A - Longer core: ore bin 28x48 (+27%), rear half moved back 6 px", _bucket_longer],
		["B - Welded sponsons: ore bin 22x62 (+29%), bulges past the core, same length", _bucket_sponsons],
		["C - Squeezed tank room: ore bin 28x48 (+27%), fuel room 16x48, nothing else moves", _bucket_squeeze],
	], "res://_tools/early_hull_bucket.png")

	await _sheet(camera, [
		["A - Frame: two rooms plated, one bay of bare girders (plate it at the mechanic)", _concept_frame],
		["B - Tipper: rear bin tips its load out the back as a bundle to tow home", _concept_tipper],
		["C - Sled: a Bucket-sized tug towing a two-bin sled; the jet runs between the runners", _concept_sled],
		["D - Stretch: two Buckets cut and welded, middle bin from the donor", _concept_stretch],
	], "res://_tools/early_hull_concepts.png")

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

			for slot in rooms.slots:
				areas.append("%dx%d" % [slot.size.x, slot.size.y])

			print("PREVIEW %s rooms=%s" % [path.get_file(), areas])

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


func _hull(ship: Node) -> ShipHull:
	return ship.get_node("Hull") as ShipHull


# Everything behind the ore bin moves dx along the ship: the second room (if asked), the generator
# housing, the saddle tanks, the main engine and the rear side thrusters on their struts.
func _shift_rear(ship: Node, dx: float, with_second_room: bool) -> void:
	var hull := _hull(ship)

	if with_second_room:
		_slot(ship, "Slot2").position.x += dx

	hull.tail_rect.position.x += dx
	var tanks: Array[Rect2] = []

	for tank in hull.saddle_tanks:
		tanks.append(Rect2(tank.position + Vector2(dx, 0), tank.size))

	hull.saddle_tanks = tanks
	hull.outrigger_x += dx

	for thruster_name in ["Back Main", "Left Back", "Right Back"]:
		(ship.get_node("Thrusters/" + thruster_name) as Node2D).position.x += dx


func _add_slot(ship: Node, at: Vector2, size: Vector2, type: int) -> RoomSlot:
	var slot := RoomSlot.new()
	slot.name = "Slot%d" % (ship.get_node("Rooms").get_child_count() + 1)
	slot.position = at
	slot.size = size
	ship.get_node("Rooms").add_child(slot)
	var rooms := ship.get_node("Rooms") as ShipRooms
	var layout := rooms.starting_layout.duplicate()
	layout.append(type)
	rooms.starting_layout.assign(layout)
	return slot


func _add_items(ship: Node, items: Array, behind: bool) -> void:
	var node := Node2D.new()
	node.set_script(PLATES)
	(node.get("items") as Array).assign(items)
	node.show_behind_parent = behind
	node.set("grime_seed", 11)
	_hull(ship).add_child(node)


# --- Bucket +30%


func _bucket_longer(ship: Node) -> float:
	var bin := _slot(ship, "Slot1")
	bin.size = Vector2(28, 48)
	bin.position.x = 50.0
	_shift_rear(ship, -6.0, true)
	return 3.0


func _bucket_sponsons(ship: Node) -> float:
	_slot(ship, "Slot1").size = Vector2(22, 62)
	_hull(ship).cabin_rect = Rect2(4, -42, 24, 12)
	_add_items(ship, [
		{ "kind": "seam", "from": Vector2(42, -30), "to": Vector2(64, -30) },
		{ "kind": "seam", "from": Vector2(42, 30), "to": Vector2(64, 30) },
	], false)
	return 0.0


func _bucket_squeeze(ship: Node) -> float:
	var bin := _slot(ship, "Slot1")
	bin.size = Vector2(28, 48)
	bin.position.x = 50.0
	var tank := _slot(ship, "Slot2")
	tank.size = Vector2(16, 48)
	tank.position.x = 24.0
	return 0.0


# --- Intermediate hull concepts


# Two plated rooms and an open bay of girders behind them. The bay is a room slot the player buys
# plating for later; until then the spine just runs through it.
func _concept_frame(ship: Node) -> float:
	var bin := _slot(ship, "Slot1")
	bin.size = Vector2(28, 48)
	bin.position.x = 50.0
	var second := _slot(ship, "Slot2")
	second.size = Vector2(28, 48)
	second.position.x = 20.0
	(ship.get_node("Rooms") as ShipRooms).starting_layout.assign([Room.Type.ORE_BIN, Room.Type.ORE_BIN])
	_shift_rear(ship, -32.0, false)

	var hull := _hull(ship)
	hull.section_colors = [GREY, RUST]
	hull.patch_rect = Rect2(10, 18, 12, 8)
	_add_items(ship, [
		{ "kind": "plate", "rect": Rect2(-28, -6, 32, 12), "color": DARK },
	], true)
	_add_items(ship, [
		{ "kind": "girder", "rect": Rect2(-26, -28, 26, 56) },
	], false)
	return 18.0


# Bin at the back on a hinge, two engines on side pods so nothing sits behind it.
func _concept_tipper(ship: Node) -> float:
	var bin := _slot(ship, "Slot1")
	bin.size = Vector2(28, 48)
	bin.position.x = 50.0
	var bed := _slot(ship, "Slot2")
	bed.size = Vector2(44, 36)
	bed.position.x = -8.0
	bed.opening = RoomSlot.Opening.REAR
	(ship.get_node("Rooms") as ShipRooms).starting_layout.assign([Room.Type.ORE_BIN, Room.Type.ORE_BIN])

	var hull := _hull(ship)
	hull.main_engine = null
	hull.tail_rect = Rect2(12, -18, 24, 36)
	hull.saddle_tanks = [Rect2(-38, -40, 54, 14), Rect2(-38, 26, 54, 14)]
	hull.saddle_tank_colors = [TANK, RUST]
	hull.outrigger_x = 0.0
	hull.outrigger_reach = 18.0
	hull.section_colors = [GREY, OLIVE]
	(ship.get_node("Thrusters/Back Main") as Node2D).position = Vector2(-52, -33)
	(ship.get_node("Thrusters/Left Back") as Node2D).position = Vector2(-8, -44)
	(ship.get_node("Thrusters/Right Back") as Node2D).position = Vector2(-8, 44)

	_add_items(ship, [
		{ "kind": "bell", "mount_x": -38.0, "exit": Vector2(-54, -33), "mount_half": 6.0, "exit_half": 8.0 },
		{ "kind": "bell", "mount_x": -38.0, "exit": Vector2(-54, 33), "mount_half": 6.0, "exit_half": 8.0 },
		# Hinge across the back of the bin, rams along its sides
		{ "kind": "plate", "rect": Rect2(-38, -22, 6, 44), "color": BARE },
		{ "kind": "plate", "rect": Rect2(-24, -28, 30, 6), "color": BARE },
		{ "kind": "plate", "rect": Rect2(-24, 22, 30, 6), "color": BARE },
	], false)
	return 14.0


# The Bucket with the bigger ore bin, towing a sled: two bins on runners, open in the middle.
func _concept_sled(ship: Node) -> float:
	_bucket_longer(ship)
	_add_slot(ship, Vector2(-130, -22), Vector2(34, 18), Room.Type.ORE_BIN)
	_add_slot(ship, Vector2(-130, 22), Vector2(34, 18), Room.Type.ORE_BIN)
	_hull(ship).section_colors = [GREY, GREY, RUST, TANK]

	_add_items(ship, [
		{ "kind": "plate", "rect": Rect2(-156, -42, 52, 6), "color": DARK },
		{ "kind": "plate", "rect": Rect2(-156, 36, 52, 6), "color": DARK },
		{ "kind": "plate", "rect": Rect2(-156, -36, 8, 72), "color": BARE },
	], true)
	_add_items(ship, [
		{ "kind": "cable", "from": Vector2(-28, -36), "to": Vector2(-104, -32) },
		{ "kind": "cable", "from": Vector2(-28, 36), "to": Vector2(-104, 32) },
	], false)
	return 50.0


# A Bucket cut behind its ore bin, with the front of a second Bucket welded in.
func _concept_stretch(ship: Node) -> float:
	var bin := _slot(ship, "Slot1")
	bin.size = Vector2(28, 48)
	bin.position.x = 50.0
	_shift_rear(ship, -32.0, true)
	_slot(ship, "Slot2").position.x = -8.0
	_add_slot(ship, Vector2(20, 0), Vector2(28, 48), Room.Type.ORE_BIN)

	var hull := _hull(ship)
	hull.section_colors = [GREY, OLIVE, GREY]
	_add_items(ship, [
		{ "kind": "seam", "from": Vector2(35, -30), "to": Vector2(35, 30) },
		{ "kind": "seam", "from": Vector2(5, -30), "to": Vector2(5, 30) },
		{ "kind": "plate", "rect": Rect2(-2, 30, 24, 12), "color": OLIVE, "window": true },
	], false)
	return 18.0

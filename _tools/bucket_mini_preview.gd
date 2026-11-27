extends Node2D

# Dev tool: draws the Bucket as built (real_only, saves _tools/bucket_real_preview.png), or the
# one-room mockups next to the old 3-room Bucket (saves _tools/bucket_mini_preview.png), and quits.
# The mockups rebuild the old Bucket from today's scene, so they only look right with the old layout. Run this scene on its own. Changes nothing in the game.
# Every proposal keeps the mouth (prongs, doors, intake, hardpoints, front thrusters) and a 48x48 room.

const BUCKET: PackedScene = preload("res://Ship/Hulls/bucket.tscn")
const PLATES: Script = preload("res://_tools/bucket_mockup_plates.gd")
const CELL: Vector2 = Vector2(320, 170)

@export var real_only: bool = true # The Bucket as built. False: the one-room mockups (A-D) next to the old Bucket

const GREY := Color(0.31, 0.3, 0.31)
const RUST := Color(0.46, 0.24, 0.15)
const DARK := Color(0.21, 0.2, 0.22)
const OLIVE := Color(0.33, 0.35, 0.24)
const TANK := Color(0.59, 0.38, 0.27)

var variants: Array[Dictionary] = [
	{
		"name": "A - Long neck: room pushed back, a feed throat behind the mouth",
		"slot_x": 12.0,
		"tail": Rect2(-36, -14, 20, 28),
		"main_x": -54.0,
		"outrigger_x": -28.0,
		"cabin": Rect2(-12, -42, 26, 12),
		"patch": Rect2(-10, 16, 14, 10),
		"mounts": [Vector2(58, -20), Vector2(24, -30), Vector2(58, 20), Vector2(24, 30)],
		"back": [{ "rect": Rect2(40, -20, 34, 40), "color": DARK }],
		"front": [],
	},
	{
		"name": "B - Saddle tanks: two strapped tanks flank a short core",
		"slot_x": 40.0,
		"tail": Rect2(-34, -14, 44, 28),
		"main_x": -52.0,
		"outrigger_x": -22.0,
		"cabin": Rect2(26, -42, 24, 12),
		"patch": Rect2(),
		"mounts": [Vector2(60, -30), Vector2(0, -32), Vector2(60, 30), Vector2(0, 32)],
		"back": [
			{ "rect": Rect2(-38, -32, 48, 16), "color": TANK, "bands": true },
			{ "rect": Rect2(-38, 16, 48, 16), "color": RUST, "bands": true },
		],
		"front": [],
	},
	{
		"name": "C - Bridge tail: the crew cabin becomes a full-width bridge at the back",
		"slot_x": 40.0,
		"tail": Rect2(-38, -14, 18, 28),
		"main_x": -56.0,
		"outrigger_x": -30.0,
		"cabin": Rect2(),
		"patch": Rect2(16, 14, 14, 10),
		"mounts": [Vector2(60, -30), Vector2(24, -30), Vector2(60, 30), Vector2(24, 30)],
		"back": [],
		"front": [{ "rect": Rect2(-22, -26, 32, 52), "color": OLIVE, "window": true }],
	},
	{
		"name": "D - Scrap block: mismatched plates welded on, lopsided",
		"slot_x": 40.0,
		"tail": Rect2(-48, -14, 18, 28),
		"main_x": -66.0,
		"outrigger_x": -40.0,
		"cabin": Rect2(26, -42, 24, 12),
		"patch": Rect2(),
		"mounts": [Vector2(60, -30), Vector2(-10, -30), Vector2(60, 30), Vector2(-6, 26)],
		"back": [
			{ "rect": Rect2(-34, -30, 46, 32), "color": Color(0.27, 0.27, 0.29) },
			{ "rect": Rect2(-26, 2, 38, 24), "color": RUST },
		],
		"front": [],
	},
]


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.05, 0.07))

	if real_only:
		await _render_real()
		return

	var current := _make_ship()
	_place(current, "Current Bucket (3 rooms)", 0)

	for i in variants.size():
		var ship := _make_ship()
		_shrink(ship, variants[i])
		_place(ship, variants[i]["name"], i + 1)

	var camera := Camera2D.new()
	camera.position = Vector2(CELL.x * 1.5, CELL.y)
	add_child(camera)
	camera.make_current()
	var view := get_viewport_rect().size
	camera.zoom = Vector2.ONE * minf(view.x / (CELL.x * 3.0), view.y / (CELL.y * 2.0))

	for _i in 10:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/bucket_mini_preview.png")
	get_tree().quit()


# The Bucket scene as it is now, alone and big, with its fuel and mass printed.
func _render_real() -> void:
	var ship := _make_ship()
	add_child(ship)

	var camera := Camera2D.new()
	camera.position = Vector2(30, 0)
	camera.zoom = Vector2.ONE * 4.0
	add_child(camera)
	camera.make_current()

	for _i in 10:
		await get_tree().process_frame

	var rooms := ship.get_node("Rooms") as ShipRooms
	var mass := ship.get_node("ShipMass") as ShipMass
	print("BUCKET rooms=%d fuel=%.1f/%.1f mass=%.2f com=%s" % [rooms.get_slot_count(), rooms.get_fuel(), rooms.get_fuel_capacity(), mass.get_total_mass(), mass.get_center_of_mass()])
	print("BUCKET drew=%.1f fuel_after=%.1f" % [rooms.draw_fuel(30.0), rooms.get_fuel()])
	print("BUCKET added=%.1f fuel_after=%.1f" % [rooms.add_fuel(100.0), rooms.get_fuel()])

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/bucket_real_preview.png")
	get_tree().quit()


func _make_ship() -> RigidBody2D:
	var ship := BUCKET.instantiate() as RigidBody2D
	ship.freeze = true
	ship.get_node("Camera2D").free()
	return ship


# Grid of 3 x 2 cells; the ship sits a bit right of centre so its long tail fits.
func _place(ship: Node2D, title: String, index: int) -> void:
	var cell := Vector2(index % 3, index / 3) * CELL
	ship.position = cell + Vector2(CELL.x * 0.5 - 10.0, CELL.y * 0.45)
	add_child(ship)

	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 9)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.size = Vector2(CELL.x - 20.0, 30.0)
	label.position = cell + Vector2(10, CELL.y - 34.0)
	label.modulate = Color(0.85, 0.85, 0.8)
	add_child(label)


func _shrink(ship: Node, v: Dictionary) -> void:
	var rooms := ship.get_node("Rooms")
	rooms.get_node("Slot2").free()
	rooms.get_node("Slot3").free()

	var slot := rooms.get_node("Slot1") as RoomSlot
	slot.position = Vector2(v["slot_x"], 0)
	slot.size = Vector2(48, 48)
	slot.opening = RoomSlot.Opening.RIGHT
	rooms.starting_layout.assign([Room.Type.ORE_BIN])

	var hull := ship.get_node("Hull") as ShipHull
	hull.prong_back_x = 70.0
	hull.tail_rect = v["tail"]
	hull.engine_mount_half_width = 10.0
	hull.engine_exit_half_width = 14.0
	hull.cabin_rect = v["cabin"]
	hull.radiator_slot = -1
	hull.outrigger_x = v["outrigger_x"]
	hull.outrigger_reach = 36.0
	hull.fuel_line_to_x = -100.0 # No fuel line
	hull.patch_rect = v["patch"]
	hull.section_colors = [GREY]

	_add_plates(ship, hull, v["back"], true)
	_add_plates(ship, hull, v["front"], false)

	var thrusters := ship.get_node("Thrusters")
	(thrusters.get_node("Back Main") as Node2D).position = Vector2(v["main_x"], 0)
	(thrusters.get_node("Left Back") as Node2D).position = Vector2(v["outrigger_x"], -42)
	(thrusters.get_node("Right Back") as Node2D).position = Vector2(v["outrigger_x"], 42)

	var mount_names := ["LeftFore", "LeftAft", "RightFore", "RightAft"]
	var mounts := ship.get_node("SoftPoints")

	for i in mount_names.size():
		var mount := mounts.get_node_or_null(mount_names[i]) as Node2D

		if mount != null: # The Bucket has no soft point mounts any more
			mount.position = v["mounts"][i]


func _add_plates(ship: Node, hull: ShipHull, list: Array, behind: bool) -> void:
	if list.is_empty():
		return

	var node := Node2D.new()
	node.set_script(PLATES)
	(node.get("plates") as Array).assign(list)
	node.show_behind_parent = behind
	node.set("grime_seed", 11)
	hull.add_child(node)

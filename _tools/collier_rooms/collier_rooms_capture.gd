extends Node

# Dev tool: renders Collier redesigns with bigger rooms, one at a time at the same scale, then quits.
# Changes nothing in the game: the hull scene is instanced and reshaped in memory only.
# Writes captures/<id>.png and captures/stats.json. Run this scene on its own, then make_board.py.

const FOLDER: String = "res://_tools/collier_rooms/captures/"
const COLLIER := preload("res://Ship/Hulls/collier.tscn")
const MOCKUP := preload("res://_tools/collier_rooms/collier_hull_mockup.gd")
const ROOM_SLOT := preload("res://Ship/Modules/room_slot.gd")
const BIN: int = 4 # Room.Type.ORE_BIN
const FUEL: int = 2 # Room.Type.FUEL_TANK
const CAMERA_AT := Vector2(-60, 0)

@export var quits: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	var camera := Camera2D.new()
	camera.position = CAMERA_AT
	add_child(camera)
	camera.make_current()

	var stats := {}

	for plan in [_make_current(), _make_spine(), _make_broad(), _make_short_deck(), _make_shoulders()]:
		var ship := _build(plan)
		add_child(ship)

		for _i in 12:
			await get_tree().process_frame

		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(FOLDER + plan.id + ".png"))
		stats[plan.id] = _get_stats(plan)
		ship.queue_free()
		await get_tree().process_frame

	var file := FileAccess.open(FOLDER + "stats.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(stats, "\t"))
	file.close()

	if quits:
		get_tree().quit()


# --- Proposals


func _make_current() -> Dictionary:
	return {
		"id": "0_current",
		"rooms": [
			[Vector2(-156, -32), Vector2(72, 52), BIN],
			[Vector2(-156, 32), Vector2(72, 52), BIN],
			[Vector2(-90, 32), Vector2(52, 52), BIN],
			[Vector2(-224, 0), Vector2(28, 56), FUEL],
		],
	}


# A: the body grows 90 px backward. Two by two big rooms, the stern pushed back.
func _make_spine() -> Dictionary:
	var dx := -90.0
	return {
		"id": "a_spine",
		"stern_dx": dx,
		"body": PackedVector2Array([Vector2(-290, -74), Vector2(-50, -74), Vector2(-50, 74), Vector2(-290, 74)]),
		"bridge": Rect2(-130, -108, 58, 38),
		"mast": Vector2(-176, -36),
		"tallies": Vector2(-150, -2),
		"seam": -178.0,
		"rooms": [
			[Vector2(-232, -36), Vector2(96, 60), BIN],
			[Vector2(-232, 36), Vector2(96, 60), BIN],
			[Vector2(-124, -36), Vector2(88, 60), BIN],
			[Vector2(-124, 36), Vector2(88, 60), BIN],
			[Vector2(-224 + dx, 0), Vector2(28, 56), FUEL],
		],
		"thrusters": { "Left Back": Vector2(-330, -86), "Right Back": Vector2(-330, 86) },
		"soft_points": [Vector2(-160, -74), Vector2(-260, -74), Vector2(-160, 74), Vector2(-260, 74)],
	}


# B: same length, the body nearly as wide as the head. Two rows of tall rooms.
func _make_broad() -> Dictionary:
	return {
		"id": "b_broad",
		"stern": PackedVector2Array([Vector2(-292, -100), Vector2(-284, -112), Vector2(-196, -112), Vector2(-196, 112), Vector2(-284, 112), Vector2(-292, 100)]),
		"body": PackedVector2Array([Vector2(-200, -108), Vector2(-50, -108), Vector2(-50, 108), Vector2(-200, 108)]),
		"bridge": Rect2(-140, -130, 58, 24),
		"mast": Vector2(-57, -121),
		"tallies": Vector2(-190, -4),
		"seam": -132.0,
		"rooms": [
			[Vector2(-166, -52), Vector2(60, 88), BIN],
			[Vector2(-166, 52), Vector2(60, 88), BIN],
			[Vector2(-102, -52), Vector2(52, 88), BIN],
			[Vector2(-102, 52), Vector2(52, 88), BIN],
			[Vector2(-224, 0), Vector2(28, 56), FUEL],
		],
		"engines": [-84.0, -28.0, 28.0, 84.0],
		"engine_mount": [Vector2(-318, -100), Vector2(-292, -96), Vector2(-292, -10), Vector2(-318, -6)],
		"thrusters": { "Left Back": Vector2(-240, -112), "Right Back": Vector2(-240, 112) },
		"soft_points": [Vector2(-150, -108), Vector2(-184, -108), Vector2(-150, 108), Vector2(-184, 108)],
	}


# C: same length, same body width. The well deck gives up 78 px to a third column of rooms.
func _make_short_deck() -> Dictionary:
	var dx := 78.0
	return {
		"id": "c_short_deck",
		"head": PackedVector2Array([
			Vector2(-60 + dx, -132), Vector2(250, -132), Vector2(270, -116), Vector2(270, 116), Vector2(250, 132), Vector2(-60 + dx, 132),
			Vector2(-74 + dx, 116), Vector2(-74 + dx, -116),
		]),
		"band": -62.0 + dx,
		"intake": Rect2(-38 + dx, -110, 308 - dx, 220),
		"body": PackedVector2Array([Vector2(-200, -74), Vector2(-50 + dx, -74), Vector2(-50 + dx, 74), Vector2(-200, 74)]),
		"bridge": Rect2(-130, -108, 58, 38),
		"mast": Vector2(-57 + dx, -121),
		"tallies": Vector2(-130, -2),
		"seam": -130.0,
		"rooms": [
			[Vector2(-164, -36), Vector2(64, 60), BIN],
			[Vector2(-164, 36), Vector2(64, 60), BIN],
			[Vector2(-96, -36), Vector2(64, 60), BIN],
			[Vector2(-96, 36), Vector2(64, 60), BIN],
			[Vector2(-30, -36), Vector2(56, 60), BIN],
			[Vector2(-30, 36), Vector2(56, 60), BIN],
			[Vector2(-224, 0), Vector2(28, 56), FUEL],
		],
	}


# D: same length. Sponsons fill the corners behind the head, a room in each; the bridge moves aft.
func _make_shoulders() -> Dictionary:
	return {
		"id": "d_shoulders",
		"body": PackedVector2Array([
			Vector2(-200, -74), Vector2(-160, -74), Vector2(-152, -122), Vector2(-50, -122),
			Vector2(-50, 122), Vector2(-152, 122), Vector2(-160, 74), Vector2(-200, 74),
		]),
		"bridge": Rect2(-198, -104, 34, 28),
		"mast": Vector2(-57, -121),
		"tallies": Vector2(-186, 52),
		"seam": -124.0,
		"rooms": [
			[Vector2(-156, -32), Vector2(72, 52), BIN],
			[Vector2(-156, 32), Vector2(72, 52), BIN],
			[Vector2(-90, -32), Vector2(52, 52), BIN],
			[Vector2(-90, 32), Vector2(52, 52), BIN],
			[Vector2(-108, -96), Vector2(76, 40), BIN],
			[Vector2(-108, 96), Vector2(76, 40), BIN],
			[Vector2(-224, 0), Vector2(28, 56), FUEL],
		],
		"soft_points": [Vector2(-170, -74), Vector2(-192, -74), Vector2(-170, 74), Vector2(-192, 74)],
	}


# --- Building


func _build(plan: Dictionary) -> RigidBody2D:
	var ship := COLLIER.instantiate() as RigidBody2D
	ship.freeze = true
	ship.remove_child(ship.get_node("Camera2D"))

	var old_hull := ship.get_node("Hull")
	var saved := {}

	for property in old_hull.get_property_list():
		if property.usage & PROPERTY_USAGE_STORAGE and property.name != "script":
			saved[property.name] = old_hull.get(property.name)

	old_hull.set_script(MOCKUP)
	var hull := ship.get_node("Hull")

	for key in saved:
		hull.set(key, saved[key])

	var dx: float = plan.get("stern_dx", 0.0)

	if plan.has("stern"):
		hull.stern_points = plan.stern
	elif dx != 0.0:
		hull.stern_points = _shifted(hull.stern_points, dx)

	hull.body_points = plan.get("body", hull.body_points)
	hull.head_points = plan.get("head", hull.head_points)
	hull.head_band_x = plan.get("band", hull.head_band_x)
	hull.bridge_rect = plan.get("bridge", hull.bridge_rect)
	hull.iff_mast_at = plan.get("mast", hull.iff_mast_at)
	hull.tallies_at = plan.get("tallies", Vector2(-120, 60))
	hull.body_seam_x = plan.get("seam", hull.body_seam_x)
	hull.engine_mount_x += dx
	hull.iff_panel_rect.position.x += dx

	if plan.has("intake"):
		var rect: Rect2 = plan.intake
		var intake := ship.get_node("Hangar/Intake") as Node2D
		intake.position = rect.get_center()
		var shape := RectangleShape2D.new()
		shape.size = rect.size
		(intake.get_child(0) as CollisionShape2D).shape = shape

	for thruster in ship.get_node("Thrusters").get_children():
		if hull.main_engines.has(thruster):
			thruster.position.x += dx

		thruster.position = plan.get("thrusters", {}).get(String(thruster.name), thruster.position)

		for fx in thruster.get_children():
			if fx is CanvasItem:
				fx.visible = false

	if plan.has("engines"):
		for i in hull.main_engines.size():
			hull.main_engines[i].position.y = plan.engines[i]

	if plan.has("soft_points"):
		var mounts := ship.get_node("SoftPoints").get_children()

		for i in mounts.size():
			mounts[i].position = plan.soft_points[i]

	var rooms := ship.get_node("Rooms")

	for slot in rooms.get_children():
		rooms.remove_child(slot)
		slot.free()

	var layout: Array[int] = []

	for room: Array in plan.rooms:
		var slot: Marker2D = ROOM_SLOT.new()
		slot.position = room[0]
		slot.size = room[1]
		rooms.add_child(slot)
		layout.append(room[2])

	rooms.starting_layout = layout
	return ship


func _shifted(points: PackedVector2Array, dx: float) -> PackedVector2Array:
	var out := PackedVector2Array()

	for point in points:
		out.append(point + Vector2(dx, 0))

	return out


func _get_stats(plan: Dictionary) -> Dictionary:
	var bins := 0
	var biggest := 0
	var sizes := PackedStringArray()

	for room: Array in plan.rooms:
		var size: Vector2 = room[1]
		sizes.append("%dx%d" % [size.x, size.y])

		if room[2] == BIN:
			bins += roundi(size.x * size.y)
			biggest = maxi(biggest, roundi(size.x * size.y))

	var deck: Rect2 = plan.get("intake", Rect2(-38, -110, 308, 220))
	return {
		"rooms": plan.rooms.size(),
		"bin_area": bins,
		"biggest": biggest,
		"sizes": " ".join(sizes),
		"deck": roundi(deck.size.x * deck.size.y),
		"length_change": roundi(-plan.get("stern_dx", 0.0)),
	}

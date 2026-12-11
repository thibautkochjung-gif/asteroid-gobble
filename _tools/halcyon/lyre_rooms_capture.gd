extends Node

# Dev tool: renders Lyre redesigns with more and bigger rooms, next to "A" (the whole ship 1.3x,
# mouth included), then quits. Changes nothing in the game: the hull scene is instanced and
# reshaped in memory only. Writes captures/lyre_rooms.png. Run this scene on its own.
# Each proposal is a dictionary: hull outline, horns, room slots, thrusters, drone docks.

const OUT: String = "res://_tools/halcyon/captures/lyre_rooms.png"
const LYRE := preload("res://Ship/Hulls/lyre.tscn")
const ROOM_SLOT := preload("res://Ship/Modules/room_slot.gd")
const ZOOM: float = 0.85
const LABEL_COLOR := Color("e3cf9f")
const DIM_COLOR := Color(0.89, 0.81, 0.62, 0.6)
const K: float = 1.3 # The scale everything starts from (proposal A)
const BIN: int = 4 # Room.Type.ORE_BIN
const FUEL: int = 2 # Room.Type.FUEL_TANK
const MULES: int = 14 # Room.Type.MULE_BAY
const LEFT: int = 1 # RoomSlot.Opening.LEFT

@export var quits: bool = true

var _labels: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))

	var stage := Node2D.new()
	add_child(stage)
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * ZOOM
	camera.position = Vector2(380.0, 250.0)
	stage.add_child(camera)
	camera.make_current()

	_add_ship(stage, Vector2(0.0, 0.0), "A · Scaled 1.3x (reference)", _make_a())
	_add_ship(stage, Vector2(760.0, 0.0), "C · Long pod", _make_long_pod())
	_add_ship(stage, Vector2(0.0, 430.0), "D · Shoulders", _make_shoulders())
	_add_ship(stage, Vector2(760.0, 430.0), "E · Soundbox", _make_soundbox())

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
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT))

	if quits:
		get_tree().quit()


# --- Proposals


func _scaled(points: Array) -> PackedVector2Array:
	var out := PackedVector2Array()

	for point: Vector2 in points:
		out.append(point * K)

	return out


func _make_a() -> Dictionary:
	var hull: Node = LYRE.instantiate().get_node("Hull")
	# Horn tips opened wider than the mouth
	var port := _scaled(hull.port_horn_points)
	port[port.size() - 1] += Vector2(-4.0, -9.0)
	var starboard := _scaled(hull.starboard_horn_points)
	starboard[starboard.size() - 1] += Vector2(-4.0, 9.0)
	var out := {
		"body": _scaled(hull.body_points),
		"port": port,
		"starboard": starboard,
		"seams": [-132.0 * K, -90.0 * K],
		"engine_x": -146.0 * K,
		"bead": Vector2(-30, -37) * K,
		"rooms": [[Vector2(-118, -12) * K, Vector2(46, 26), BIN, 0], [Vector2(-118, 12) * K, Vector2(46, 26), BIN, 0], [Vector2(-80, 0) * K, Vector2(40, 58), MULES, LEFT]],
		"thrusters": {},
		"docks": [Vector2(36, -42) * K, Vector2(36, 32) * K, Vector2(84, -45) * K, Vector2(84, 30) * K],
		"hardpoints": [Vector2(128, -44) * K, Vector2(96, 33) * K],
		"scale_all": true,
	}
	hull.get_parent().free()
	return out


# C: the pod grows backward, two rows of rooms behind a big mule bay. Same width as A.
func _make_long_pod() -> Dictionary:
	var a := _make_a()
	a.body = _mirror([Vector2(-270, -16), Vector2(-258, -34), Vector2(-220, -42), Vector2(-140, -43), Vector2(-80, -41), Vector2(-56, -35), Vector2(-43, -27)])
	a.seams = [-232.0, -178.0, -124.0]
	a.engine_x = -264.0
	a.rooms = [
		[Vector2(-102, 0), Vector2(44, 66), MULES, LEFT],
		[Vector2(-152, -17), Vector2(52, 32), BIN, 0],
		[Vector2(-152, 17), Vector2(52, 32), BIN, 0],
		[Vector2(-206, -17), Vector2(52, 32), BIN, 0],
		[Vector2(-206, 17), Vector2(52, 32), FUEL, 0],
	]
	a.thrusters = { "Main Big": Vector2(-282, -5), "Main Small": Vector2(-274, 16), "Left Tail": Vector2(-236, -42), "Right Tail": Vector2(-236, 41), "Left Strafe": Vector2(-150, -43), "Right Strafe": Vector2(-150, 43) }
	a.scale_all = false
	return a


# D: shoulders on each side of the mouth, a room in each; the horns grow out of them.
func _make_shoulders() -> Dictionary:
	var a := _make_a()
	a.body = _mirror([Vector2(-212, -16), Vector2(-200, -34), Vector2(-160, -42), Vector2(-132, -46), Vector2(-124, -74), Vector2(-104, -88), Vector2(-62, -88), Vector2(-44, -78), Vector2(-40, -56), Vector2(-43, -27)])
	a.port = PackedVector2Array([Vector2(-80, -70), Vector2(-30, -84), Vector2(40, -92), Vector2(104, -90), Vector2(154, -78), Vector2(184, -58), Vector2(190, -38), Vector2(176, -26)])
	a.starboard = PackedVector2Array([Vector2(-80, 70), Vector2(-30, 82), Vector2(40, 88), Vector2(98, 82), Vector2(134, 66), Vector2(142, 48), Vector2(128, 36)])
	a.seams = [-178.0, -128.0]
	a.engine_x = -206.0
	a.bead = Vector2(-150, -40)
	a.rooms = [
		[Vector2(-84, -64), Vector2(60, 30), MULES, LEFT],
		[Vector2(-84, 64), Vector2(60, 30), BIN, 0],
		[Vector2(-103, 0), Vector2(46, 66), BIN, 0],
		[Vector2(-154, -17), Vector2(50, 32), BIN, 0],
		[Vector2(-154, 17), Vector2(50, 32), FUEL, 0],
	]
	a.thrusters = { "Main Big": Vector2(-222, -5), "Main Small": Vector2(-215, 16), "Left Tail": Vector2(-186, -40), "Right Tail": Vector2(-186, 39), "Left Strafe": Vector2(-100, -90), "Right Strafe": Vector2(-100, 90), "Left Nose": Vector2(128, -96), "Right Nose": Vector2(98, 92), "Left Fore": Vector2(192, -34), "Right Fore": Vector2(146, 44) }
	a.docks = [Vector2(40, -86), Vector2(40, 82), Vector2(104, -84), Vector2(104, 76)]
	a.hardpoints = [Vector2(170, -64), Vector2(130, 62)]
	a.scale_all = false
	return a


# E: a wide, round soundbox. Two rows of three rooms, the front pair beside the hold.
func _make_soundbox() -> Dictionary:
	var a := _make_a()
	a.body = _mirror([Vector2(-206, -16), Vector2(-198, -44), Vector2(-176, -64), Vector2(-136, -74), Vector2(-86, -74), Vector2(-54, -70), Vector2(-42, -58), Vector2(-42, -27)])
	a.port = PackedVector2Array([Vector2(-66, -62), Vector2(-20, -80), Vector2(40, -90), Vector2(104, -88), Vector2(154, -76), Vector2(184, -56), Vector2(190, -38), Vector2(176, -26)])
	a.starboard = PackedVector2Array([Vector2(-66, 62), Vector2(-20, 76), Vector2(40, 84), Vector2(98, 78), Vector2(134, 62), Vector2(142, 46), Vector2(128, 34)])
	a.seams = [-188.0, -142.0, -92.0]
	a.engine_x = -200.0
	a.bead = Vector2(-30, -66)
	a.rooms = [
		[Vector2(-66, -46), Vector2(42, 34), BIN, 0],
		[Vector2(-66, 46), Vector2(42, 34), BIN, 0],
		[Vector2(-114, -33), Vector2(50, 60), MULES, LEFT],
		[Vector2(-114, 33), Vector2(50, 60), BIN, 0],
		[Vector2(-164, -28), Vector2(46, 48), BIN, 0],
		[Vector2(-164, 28), Vector2(46, 48), FUEL, 0],
	]
	a.thrusters = { "Main Big": Vector2(-216, -6), "Main Small": Vector2(-210, 14), "Left Tail": Vector2(-180, -64), "Right Tail": Vector2(-180, 64), "Left Strafe": Vector2(-110, -76), "Right Strafe": Vector2(-110, 76), "Left Nose": Vector2(128, -94), "Right Nose": Vector2(98, 88), "Left Fore": Vector2(192, -34), "Right Fore": Vector2(146, 42) }
	a.docks = [Vector2(40, -84), Vector2(40, 78), Vector2(104, -82), Vector2(104, 72)]
	a.hardpoints = [Vector2(170, -62), Vector2(130, 58)]
	a.scale_all = false
	return a


func _mirror(half: Array) -> PackedVector2Array:
	var out := PackedVector2Array(half)

	for i in range(half.size() - 1, -1, -1):
		var point: Vector2 = half[i]
		out.append(Vector2(point.x, -point.y))

	out.append(half[0])
	return out


# --- Building


func _add_ship(stage: Node2D, at: Vector2, title: String, plan: Dictionary) -> void:
	var ship := LYRE.instantiate() as RigidBody2D
	ship.freeze = true
	ship.remove_child(ship.get_node("Camera2D"))
	ship.position = at

	var hull := ship.get_node("Hull")
	hull.body_points = plan.body
	hull.port_horn_points = plan.port
	hull.starboard_horn_points = plan.starboard
	hull.port_horn_width *= K
	hull.starboard_horn_width *= K
	hull.seams_x = PackedFloat32Array(plan.seams)
	hull.engine_mount_x = plan.engine_x
	hull.bead_center = plan.bead
	hull.bead_radius *= K
	var bells := PackedVector2Array()

	for widths in hull.engine_half_widths:
		bells.append(widths * K)

	hull.engine_half_widths = bells

	# The mouth, 1.3x
	var hangar := ship.get_node("Hangar")
	hangar.door_line_x *= K
	hangar.doorway_half_width = 25.0
	var intake := ship.get_node("Hangar/Intake") as Node2D
	intake.position *= K
	var intake_shape := intake.get_child(0) as CollisionShape2D
	intake_shape.shape = RectangleShape2D.new()
	intake_shape.shape.size = Vector2(36, 50)

	for thruster in ship.get_node("Thrusters").get_children():
		thruster.position = plan.thrusters.get(String(thruster.name), thruster.position * K)

		for fx in thruster.get_children():
			if fx is CanvasItem:
				fx.visible = false

	var docks := ship.get_node("CutterRig").get_children().filter(func(node: Node) -> bool: return node is Marker2D)

	for i in docks.size():
		docks[i].position = plan.docks[i]

	var points := ship.get_node("Hardpoints").get_children()

	for i in points.size():
		points[i].position = plan.hardpoints[i]

	for mount in ship.get_node("SoftPoints").get_children():
		mount.position *= K

	# New room slots
	var rooms := ship.get_node("Rooms")

	for slot in rooms.get_children():
		rooms.remove_child(slot)
		slot.free()

	var layout: Array[int] = []
	var area := 0
	var sizes := PackedStringArray()

	for room: Array in plan.rooms:
		var slot: Marker2D = ROOM_SLOT.new()
		slot.position = room[0]
		slot.size = room[1]
		slot.opening = room[3]
		rooms.add_child(slot)
		layout.append(room[2])
		area += roundi(room[1].x * room[1].y)
		sizes.append("%dx%d" % [room[1].x, room[1].y])

	rooms.starting_layout = layout
	stage.add_child(ship)

	var bounds := Rect2(plan.body[0], Vector2.ZERO)

	for point: Vector2 in plan.body + plan.port + plan.starboard:
		bounds = bounds.expand(point)

	var lines := PackedStringArray()
	lines.append("%d rooms · %d px² · %d px long" % [plan.rooms.size(), area, roundi(bounds.size.x + 16.0)])
	lines.append("  ".join(sizes))
	_labels.append({ "at": at + Vector2(bounds.get_center().x, bounds.end.y + 34.0), "title": title, "lines": lines })


func _draw_labels(overlay: Control, _camera: Camera2D) -> void:
	var font := overlay.get_theme_default_font()
	var transform := get_viewport().get_canvas_transform()

	for label in _labels:
		var at: Vector2 = transform * label.at
		overlay.draw_string(font, at - Vector2(250.0, 0.0), label.title, HORIZONTAL_ALIGNMENT_CENTER, 500.0, 20, LABEL_COLOR)
		at.y += 22.0

		for line in label.lines:
			overlay.draw_string(font, at - Vector2(250.0, 0.0), line, HORIZONTAL_ALIGNMENT_CENTER, 500.0, 14, DIM_COLOR)
			at.y += 18.0

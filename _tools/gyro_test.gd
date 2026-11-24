extends Node2D

# Test run for the gyro room (bug: forward still spins, then no thrust at all).
# For each case: builds one of the saved ships with a gyro room in one slot, in an empty space,
# plays a fixed input script and prints what the ship does. Changes nothing in the save.
# Run this scene on its own ("Run Specific Scene").

const STEPS: Array[Dictionary] = [
	{ "until": 0.3, "action": &"" },
	{ "until": 2.3, "action": &"forward_thrust" },
	{ "until": 3.3, "action": &"" },
	{ "until": 3.4, "action": &"kill_momentum" },
	{ "until": 5.4, "action": &"" },
	{ "until": 6.0, "action": &"forward_thrust" },
	{ "until": 6.3, "action": &"" },
]
const LOG_EVERY: float = 0.5
const CASES: Array[Vector3i] = [ # x = index in GameState.ships, y = slot that gets the gyro (-1 = none), z = 1: drop tanks drained to 8 fuel
	Vector3i(2, -1, 1), Vector3i(2, 2, 1), Vector3i(2, 3, 1), Vector3i(2, 0, 1),
]

var _ship: RigidBody2D
var _time: float = 0.0
var _next_log: float = 0.0
var _held: StringName = &""
var _case: int = -1


func _ready() -> void:
	_next_case()


func _next_case() -> void:
	if _ship != null:
		_ship.queue_free()

	_case += 1

	if _case >= CASES.size():
		print("GYRO TEST done")
		get_tree().quit()
		return

	var test := CASES[_case]
	var ship_loadout := GameState.ships[test.x].copy()

	if test.y >= 0:
		ship_loadout.rooms[test.y] = Room.Type.GYRO

	var hull := _get_hull(ship_loadout.hull_id)
	_ship = load(hull.scene_path).instantiate()
	ship_loadout.apply(_ship)
	_ship.position = Vector2(_case * 5000.0, 0.0)
	add_child(_ship)
	_time = 0.0
	_next_log = 0.0
	if test.z == 1:
		_drain_drop_tanks.call_deferred()

	_report_layout.call_deferred(hull.display_name)


func _drain_drop_tanks() -> void:
	var soft := _ship.get_node("SoftPoints") as ShipSoftPoints
	soft.draw_fuel(soft.get_fuel() - 8.0)


func _get_hull(id: StringName) -> HullDefinition:
	return GameState.ECONOMY.get_hull(id)


func _report_layout(hull_name: String) -> void:
	var rooms := _ship.get_node("Rooms") as ShipRooms
	var soft := _ship.get_node("SoftPoints") as ShipSoftPoints
	var names: Array[String] = []

	for room in rooms.rooms:
		names.append("empty" if room == null else Room.TYPE_NAMES[room.room_type])

	print("GYRO TEST ===== case %d: %s rooms=%s tank=%.1f/%.1f drop=%.1f gyro_torque=%.0f trim=%s" % [
		_case, hull_name, names, rooms.get_fuel(), rooms.get_fuel_capacity(),
		soft.get_fuel(), rooms.get_gyro_torque(), (_ship.get_node("Computer") as ShipComputer).can_trim(),
	])


func _physics_process(delta: float) -> void:
	if _ship == null or not _ship.is_inside_tree():
		return

	_time += delta
	var wanted := &""
	var is_over := true

	for step in STEPS:
		if _time < step.until:
			wanted = step.action
			is_over = false
			break

	if wanted != _held:
		if _held != &"":
			Input.action_release(_held)

		if wanted != &"":
			Input.action_press(wanted)

		_held = wanted
		print("GYRO TEST t=%.2f input -> %s" % [_time, wanted])

	if _time >= _next_log:
		_next_log += LOG_EVERY
		_log()

	if is_over:
		_next_case()


func _log() -> void:
	var rooms := _ship.get_node("Rooms") as ShipRooms
	var soft := _ship.get_node("SoftPoints") as ShipSoftPoints
	var strengths: Array[String] = []

	for thruster in (_ship.get_node("ShipMovement") as ShipMovement).thrusters:
		if thruster.current_strength > 0.0:
			strengths.append("%s %.2f" % [thruster.name, thruster.current_strength])

	var effort := 0.0

	for room in rooms.rooms:
		if room is GyroRoom:
			effort = (room as GyroRoom).effort

	print("GYRO TEST t=%.2f spin=%.3f speed=%.1f tank=%.2f drop=%.2f gyro_effort=%.2f burning=%s" % [
		_time, _ship.angular_velocity, _ship.linear_velocity.length(), rooms.get_fuel(),
		soft.get_fuel(), effort, strengths,
	])

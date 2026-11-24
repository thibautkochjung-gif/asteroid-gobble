extends Node2D

# Dev tool: the Kestrel Harrier's loop on a test rock, no input needed. Logs to harrier_test.log,
# saves harrier_test_*.png, then quits. Run this scene on its own.
# 1. Grille: a mixed chunk (iron + rock) pushed into the mouth must bounce back out; a one-cell
#    iron chunk must go into the ore bin.
# 2. Pulses: the discombobulator shakes the outer layer of a rock ahead, while the magnetic
#    picker gathers the metal cells into a clump locked to the ship.
# 3. Lock: the ship flies off with the clump, stops, lets go. The clump must stay together.

const HULL: PackedScene = preload("res://Ship/Hulls/harrier.tscn")
const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const PULSES: int = 5
const PULSE_INTERVAL: float = 1.7 # s
const RUN_TIME: float = 16.0 # s after the first pulse

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _hangar: Hangar
var _rooms: ShipRooms
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_hangar = _ship.get_node("Hangar")
	_rooms = _ship.get_node("Rooms")

	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 3.0
	_camera.position = Vector2(80, 0)
	add_child(_camera)
	_camera.make_current()

	for _i in 5:
		await get_tree().physics_frame

	_hangar.is_open = true
	_hangar.open_amount = 1.0
	_hangar._update_leaves()

	var weapon := (_ship.get_node("Hardpoints") as ShipHardpoints).get_weapon(0)
	var picker := (_ship.get_node("SoftPoints") as ShipSoftPoints).get_module(2)
	_write("hardpoint 0: %s, soft point 2: %s" % [weapon.get_part_name() if weapon else "none", picker.get_type_name() if picker else "none"])
	_write("ore bin cells at start: %d" % _count_ore_bin())

	# --- 1. Grille
	var mixed := _spawn({ Vector2i(0, 0): CellMaterials.Id.IRON, Vector2i(1, 0): CellMaterials.Id.SOFT_ROCK }, Vector2(80, -2), Vector2(-40, 0))

	for _i in 90:
		await get_tree().physics_frame

	var pure := _spawn({ Vector2i(0, 0): CellMaterials.Id.COBALT }, Vector2(80, -2), Vector2(-40, 0))

	for _i in 90:
		await get_tree().physics_frame

	_write("grille: mixed chunk %s (x = %.0f, vx = %.0f), pure chunk %s" % [
		"still out" if is_instance_valid(mixed) and mixed.is_in_group(Asteroid.GROUP) else "taken in",
		mixed.get_global_center().x if is_instance_valid(mixed) else 0.0,
		mixed.linear_velocity.x if is_instance_valid(mixed) else 0.0,
		"taken in" if not is_instance_valid(pure) or not pure.is_in_group(Asteroid.GROUP) else "still out",
	])
	_write("ore bin cells after grille test: %d" % _count_ore_bin())

	if is_instance_valid(mixed):
		mixed.queue_free()

	# --- 2. Pulse and pick
	var rock := _spawn_test_rock()
	await get_tree().physics_frame
	_write("test rock: %d cells, %d iron" % [rock.cells.size(), _count_id(rock, CellMaterials.Id.IRON)])

	# Charge: held 0.5 s does nothing, held 1.1 s fires on release
	var before := rock.cells.size()
	await _hold_fire(weapon, 0.5)
	_write("charge: released at 0.5 s -> %d cells came off" % [before - rock.cells.size()])
	before = rock.cells.size()
	await _hold_fire(weapon, 1.1)
	_write("charge: released at 1.1 s -> %d cells came off" % [before - rock.cells.size()])

	picker.aim_speed_degrees = 0.0 # No mouse here: the cone stays on the blade's axis
	picker._on_hold_started()
	var elapsed := 0.0
	var pulses := 0
	var next_pulse := 0.0
	var shots := 0

	while elapsed < RUN_TIME:
		await get_tree().physics_frame
		elapsed += get_physics_process_delta_time()

		if pulses < PULSES and elapsed >= next_pulse:
			weapon._fire()
			pulses += 1
			next_pulse += PULSE_INTERVAL
			_write("t=%.1f pulse %d: rock %d cells, loose bits %d, picker holds %d (%d locked)" % [elapsed, pulses, rock.cells.size() if is_instance_valid(rock) else 0, _count_loose(), picker.held.size(), picker.get_locked_count()])

			if pulses == 2:
				await get_tree().process_frame
				_save("harrier_test_pulse")

		if shots == 0 and elapsed > 5.0:
			_save("harrier_test_pick")
			shots = 1

	_save("harrier_test_gathered")
	var clump: Array[Asteroid] = []
	clump.assign(picker._locked.keys())
	_write("gathered: %d locked, spread %.0f px around the gather point" % [clump.size(), _get_spread(clump, picker.get_gather_point())])

	# --- 3. Fly off with the clump, stop, let go
	_ship.linear_velocity = Vector2(0, 60)
	var start := _ship.global_position

	for _i in 90:
		await get_tree().physics_frame

	_ship.linear_velocity = Vector2.ZERO
	_ship.angular_velocity = 0.0

	for _i in 30:
		await get_tree().physics_frame

	_write("flew %.0f px with the clump: %d still locked, spread %.0f px" % [_ship.global_position.distance_to(start), picker.get_locked_count(), _get_spread(clump, picker.get_gather_point())])
	picker._on_hold_ended()

	for _i in 120:
		await get_tree().physics_frame

	var left := clump.filter(func(c: Asteroid) -> bool: return is_instance_valid(c))
	var drift := 0.0

	for chunk: Asteroid in left:
		drift = maxf(drift, (chunk.linear_velocity - _ship.linear_velocity).length())

	_write("2 s after letting go: %d cells, spread %.0f px, fastest drift %.1f px/s" % [left.size(), _get_spread(left, picker.get_gather_point()), drift])
	_camera.position = picker.get_gather_point() + Vector2(-60, 0)
	_save("harrier_test_end")

	var file := FileAccess.open("res://_tools/harrier_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


# A block ahead of the mouth: its front face is iron and soft rock in a checkerboard, two
# layers deep; the rest is tough rock.
func _spawn_test_rock() -> Asteroid:
	var cells: Dictionary = {}

	for x in 20:
		for y in 12:
			var id := CellMaterials.Id.TOUGH_ROCK

			if x < 2 or y < 1 or y > 10:
				id = CellMaterials.Id.IRON if (x + y) % 2 == 0 else CellMaterials.Id.SOFT_ROCK

			cells[Vector2i(x, y)] = id

	return _spawn(cells, Vector2(110, -24), Vector2.ZERO)


func _spawn(cells: Dictionary, at: Vector2, velocity: Vector2) -> Asteroid:
	var rock: Asteroid = ASTEROID.instantiate()
	rock.ore_type = CellMaterials.Id.IRON

	for cell in cells:
		rock.cells[cell] = cells[cell]
		rock.revealed_ore[cell] = true

	rock.position = at
	add_child(rock)
	rock.linear_velocity = velocity
	return rock


# Presses the weapon's fire action through the input system for `seconds`, then lets go.
func _hold_fire(weapon: HardpointWeapon, seconds: float) -> void:
	Input.action_press(weapon.fire_action)
	await get_tree().create_timer(seconds).timeout
	Input.action_release(weapon.fire_action)

	for _i in 5:
		await get_tree().physics_frame


# Farthest chunk centre from the point.
func _get_spread(chunks: Array, point: Vector2) -> float:
	var spread := 0.0

	for chunk in chunks:
		if is_instance_valid(chunk):
			spread = maxf(spread, (chunk as Asteroid).get_global_center().distance_to(point))

	return spread


func _count_ore_bin() -> int:
	var total := 0

	for room in _rooms.find_children("*", "OreBinRoom", true, false):
		total += (room as OreBinRoom).contents.size()

	return total


func _count_loose() -> int:
	var total := 0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		if (node as Asteroid).cells.size() == 1:
			total += 1

	return total


func _count_id(rock: Asteroid, id: int) -> int:
	return rock.cells.values().count(id)


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)

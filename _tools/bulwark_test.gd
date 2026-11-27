extends Node2D

# Dev tool: the CDS Bulwark's ram doors, no input needed. Logs to bulwark_test.log, saves
# bulwark_test_*.png, then quits. Run this scene on its own.
# 1. Open: the loadout, nothing blocked.
# 2. Shut: the four forward hardpoints must be blocked.
# 3. Ram: the ship hits a big rock at 220 px/s. The rock must lose a chunk, the hull must take no
#    damage, the doors one hit of wear.
# 4. Open again: nothing blocked.

const HULL: PackedScene = preload("res://Ship/Hulls/bulwark.tscn")
const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const RAM_SPEED: float = 220.0

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _hardpoints: ShipHardpoints
var _doors: RamDoors
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_hardpoints = _ship.get_node("Hardpoints")
	var rooms: ShipRooms = _ship.get_node("Rooms")

	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 2.0
	_camera.position = Vector2(-20, 0)
	add_child(_camera)
	_camera.make_current()

	for _i in 10:
		await get_tree().physics_frame

	# --- 1. Open
	for i in _hardpoints.get_slot_count():
		var weapon := _hardpoints.get_weapon(i)
		_write("hardpoint %d: %s%s" % [i, weapon.get_part_name() if weapon else "none", " (fixed)" if _hardpoints.fixed_slots.has(i) else ""])

	for i in rooms.slots.size():
		var room := rooms.rooms[i]
		_write("room %d: %s%s" % [i, Room.TYPE_NAMES[room.room_type] if room else "none", " (fixed)" if rooms.slots[i].fixed else ""])

	_doors = _hardpoints.get_weapon(4) as RamDoors
	_write("ammo: %d in storage" % _hardpoints.get_ammo())
	_write("open: blocked slots %s" % [_get_blocked()])
	await _save("bulwark_test_open")

	# --- 2. Shut
	_doors._toggle()

	for _i in 60:
		await get_tree().physics_frame

	_write("shut: blocked slots %s, button '%s'" % [_get_blocked(), _doors.get_button_title()])
	await _save("bulwark_test_shut")

	# --- 3. Ram
	var rock := _spawn_rock(Vector2(200, -40))
	var cells_before := rock.cells.size()
	var damage: ShipDamage = _ship.get_node("ShipDamage")
	var hull_before := damage.get_hull_ratio()

	for _i in 5:
		await get_tree().physics_frame

	_ship.linear_velocity = Vector2(RAM_SPEED, 0)

	for _i in 50:
		await get_tree().physics_frame

	await _save("bulwark_test_ram")

	for _i in 40:
		await get_tree().physics_frame

	_write("ram at %.0f px/s: rock %d -> %d cells, %d rocks in the field, door hits %d, door health %.0f%%, hull %.0f%% -> %.0f%%" % [
		RAM_SPEED, cells_before, rock.cells.size() if is_instance_valid(rock) else 0, get_tree().get_nodes_in_group(Asteroid.GROUP).size(),
		_doors.heavy_hits, 100.0 * _doors.get_part_health().get_ratio(), 100.0 * hull_before, 100.0 * damage.get_hull_ratio(),
	])
	_camera.position = _ship.global_position + Vector2(80, 0)
	await _save("bulwark_test_after_ram")

	# --- 4. Open again
	_doors._toggle()

	for _i in 60:
		await get_tree().physics_frame

	_write("open again: blocked slots %s" % [_get_blocked()])

	var file := FileAccess.open("res://_tools/bulwark_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _get_blocked() -> Array[int]:
	var blocked: Array[int] = []

	for i in _hardpoints.get_slot_count():
		if _hardpoints.is_slot_blocked(i):
			blocked.append(i)

	return blocked


# A big block of tough rock, ahead of the bow.
func _spawn_rock(at: Vector2) -> Asteroid:
	var rock: Asteroid = ASTEROID.instantiate()
	rock.ore_type = CellMaterials.Id.IRON

	for x in 40:
		for y in 40:
			rock.cells[Vector2i(x, y)] = CellMaterials.Id.TOUGH_ROCK if (x * 7 + y * 3) % 5 else CellMaterials.Id.SOFT_ROCK

	rock.position = at
	add_child(rock)
	return rock


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)

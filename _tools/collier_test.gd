extends Node2D

# Dev tool: the CDS Collier, no input needed. Logs to collier_test.log, saves collier_test_*.png,
# then quits. Run this scene on its own.
# 1. Closed: the loadout, the mass, the hold size.
# 2. Open: the bow doors swing out.
# 3. Swallow: a 120 px rock with iron in it drifts into the well deck whole.
# 4. Grind: 30 s later, the grinder should be cutting it up. What's left in the hold would sell at docking.

const HULL: PackedScene = preload("res://Ship/Hulls/collier.tscn")
const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	var hardpoints: ShipHardpoints = _ship.get_node("Hardpoints")
	var rooms: ShipRooms = _ship.get_node("Rooms")
	var hangar: Hangar = _ship.get_node("Hangar")

	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 1.6
	_camera.position = Vector2(-10, 0)
	add_child(_camera)
	_camera.make_current()

	for _i in 10:
		await get_tree().physics_frame

	# --- 1. Closed
	for i in hardpoints.get_slot_count():
		var weapon := hardpoints.get_weapon(i)
		_write("hardpoint %d: %s" % [i, weapon.get_part_name() if weapon else "none"])

	for i in rooms.slots.size():
		var room := rooms.rooms[i]
		_write("room %d: %s, %s" % [i, Room.TYPE_NAMES[room.room_type] if room else "none", rooms.slots[i].size])

	_write("mass %.0f, inertia %.0f, ammo %d, hold %s" % [_ship.mass, PhysicsServer2D.body_get_direct_state(_ship.get_rid()).inverse_inertia, hardpoints.get_ammo(), hangar.get_hold_rect()])
	await _save("collier_test_closed")

	# --- 2. Open
	hangar.is_open = true
	hangar.door_toggled.emit(true)

	for _i in 120:
		await get_tree().physics_frame

	await _save("collier_test_open")

	# --- 3. Swallow
	var rock := _spawn_rock(Vector2(420, -60))
	var cells_before := rock.cells.size()
	rock.linear_velocity = Vector2(-70, 0)

	for _i in 420:
		await get_tree().physics_frame

	_write("swallow: rock of %d cells, %d chunks in the hold" % [cells_before, hangar.get_chunks_inside().size()])
	await _save("collier_test_swallow")

	# --- 4. Grind
	var grinder: Grinder = _ship.get_node("Grinder")

	for second in 30:
		for _i in 60:
			await get_tree().physics_frame

		if second % 5 == 0:
			var sizes := PackedStringArray()

			for chunk in hangar.get_chunks_inside():
				sizes.append("%d%s" % [chunk.cells.size(), " too big" if hangar.is_too_big(chunk) else ""])

			_write("t+%d s: grinder %s, receivers %s, chunks %s" % [second + 1, grinder.get_status_text(), rooms.has_chunk_receivers(), ", ".join(sizes)])

	var left := 0

	for chunk in hangar.get_chunks_inside():
		left += chunk.cells.size()

	_write("after 30 s: %d cells left in the hold, ore bins %s" % [left, _get_bins(rooms)])
	_write("hold would sell for %s, stones %s" % [hangar.get_hold_ore_value(), hangar.get_hold_stones()])
	await _save("collier_test_grind")

	var file := FileAccess.open("res://_tools/collier_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _get_bins(rooms: ShipRooms) -> String:
	var parts := PackedStringArray()

	for room in rooms.rooms:
		var bin := room as OreBinRoom

		if bin != null:
			parts.append("%d/%d" % [bin.get_cell_count(), bin.get_capacity_cells()])

	return ", ".join(parts)


# A round rock of rock and iron, 30 cells across.
func _spawn_rock(at: Vector2) -> Asteroid:
	var rock: Asteroid = ASTEROID.instantiate()
	rock.ore_type = CellMaterials.Id.IRON

	for x in 30:
		for y in 30:
			if Vector2(x - 14.5, y - 14.5).length() > 15.0:
				continue

			var id := CellMaterials.Id.TOUGH_ROCK if (x * 7 + y * 3) % 5 else CellMaterials.Id.SOFT_ROCK

			if (x / 4 + y / 4) % 3 == 0:
				id = CellMaterials.Id.IRON

			rock.cells[Vector2i(x, y)] = id

	rock.position = at
	add_child(rock)
	return rock


func _save(shot_name: String) -> void:
	_camera.position = _ship.position + Vector2(-10, 0)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)

extends Node2D

# Dev tool: the Halcyon Lyre's cutter drones on a test rock, no input needed. Logs to
# captures/lyre_test.log, saves captures/lyre_test_*.png, then quits. Run this scene on its own.
# 1. Close-up of the hull, drones docked.
# 2. Straight cut across a round rock: the rock must end up in two big pieces.
# 3. Lasso round the gold cluster near the edge of the bigger piece: the gold must come out in one
#    piece of its own.

const HULL: PackedScene = preload("res://Ship/Hulls/lyre.tscn")
const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const OUT: String = "res://_tools/captures/"
const ROCK_RADIUS: int = 26 # Cells
const ROCK_AT := Vector2(420, 0)

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _rig: CutterRig
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	get_window().size = Vector2i(1600, 900)
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.freeze = true
	_ship.get_node("Camera2D").enabled = false
	_rig = _ship.get_node("CutterRig")

	_camera = Camera2D.new()
	_camera.zoom = Vector2.ONE * 3.0
	_camera.position = Vector2(-8, -4)
	add_child(_camera)
	_camera.make_current()

	for _i in 30:
		await get_tree().physics_frame

	await _save("lyre_test_close")
	_write("pairs: %d, free: %d, mule bays: %d" % [_rig.pairs.size(), _rig.get_free_pair_count(), (_ship.get_node("Rooms") as ShipRooms).drone_control.get_bays().size() if (_ship.get_node("Rooms") as ShipRooms).drone_control != null else 0])

	# --- 2. Straight cut
	var rock := _spawn_rock()
	await get_tree().physics_frame
	_camera.zoom = Vector2.ONE * 1.6
	_camera.position = Vector2(220, 0)
	var before := _count_rocks()
	_write("rock: %d cells, %d gold. Rocks in the scene: %d" % [rock.cells.size(), _count_id(rock, CellMaterials.Id.GOLD), before])

	var cut := _rig.plan_straight_cut(ROCK_AT + Vector2(-30, -40), ROCK_AT + Vector2(-20, 40))
	_write("straight plan: %d cells" % (cut.cells.size() if cut != null else -1))
	_rig.order(cut, "no cut")
	var shot := false
	var time := 0.0

	while time < 60.0:
		await get_tree().physics_frame
		time += get_physics_process_delta_time()
		var pair: CutterRig.Pair = _rig.pairs[0]

		if not shot and pair.state == CutterRig.State.CUTTING and pair.cut.index > pair.cut.cells.size() / 2:
			shot = true
			await _save("lyre_test_cutting")

		if pair.state == CutterRig.State.DOCKED and time > 1.0:
			break

	var pieces := _get_rocks()
	_write("straight cut done in %.1f s. Pieces: %s" % [time, _describe(pieces)])

	# --- 3. Lasso round the gold of the biggest piece
	var biggest := pieces[0]

	for piece in pieces:
		if piece.cells.size() > biggest.cells.size():
			biggest = piece

	var gold_cell := Vector2i.MAX

	for cell in biggest.cells:
		if biggest.cells[cell] == CellMaterials.Id.GOLD:
			gold_cell = cell
			break

	if gold_cell == Vector2i.MAX:
		_write("no gold left in the biggest piece")
		_finish()
		return

	var lasso := _rig.plan_lasso(biggest.get_cell_global_position(gold_cell))
	_write("lasso plan: %d cells" % (lasso.cells.size() if lasso != null else -1))
	_rig.order(lasso, "no lasso")
	shot = false
	time = 0.0

	while time < 60.0:
		await get_tree().physics_frame
		time += get_physics_process_delta_time()
		var pair: CutterRig.Pair = _rig.pairs[0]

		if not shot and pair.state == CutterRig.State.CUTTING and pair.cut.index > pair.cut.cells.size() * 2 / 3:
			shot = true
			await _save("lyre_test_lasso")

		if pair.state == CutterRig.State.DOCKED and time > 1.0:
			break

	for _i in 60:
		await get_tree().physics_frame

	pieces = _get_rocks()
	_write("lasso done in %.1f s. Pieces: %s" % [time, _describe(pieces)])
	await _save("lyre_test_after")
	_write("wear: %s" % str(_rig.get_wears()))
	_finish()


func _finish() -> void:
	var file := FileAccess.open(OUT + "lyre_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


# A round rock, soft and tough rock in patches, a gold cluster near its right edge (seen).
func _spawn_rock() -> Asteroid:
	var rock: Asteroid = ASTEROID.instantiate()
	rock.ore_type = CellMaterials.Id.GOLD
	var gold_center := Vector2(ROCK_RADIUS * 0.55, -ROCK_RADIUS * 0.2)

	for x in range(-ROCK_RADIUS, ROCK_RADIUS + 1):
		for y in range(-ROCK_RADIUS, ROCK_RADIUS + 1):
			var at := Vector2(x, y)

			if at.length() > ROCK_RADIUS:
				continue

			var id := CellMaterials.Id.TOUGH_ROCK if (x / 5 + y / 4) % 2 == 0 else CellMaterials.Id.SOFT_ROCK

			if at.distance_to(gold_center) < 4.5 and (x + y) % 3 != 0:
				id = CellMaterials.Id.GOLD

			rock.cells[Vector2i(x, y)] = id

			if id == CellMaterials.Id.GOLD:
				rock.revealed_ore[Vector2i(x, y)] = true

	rock.position = ROCK_AT
	add_child(rock)
	rock.freeze = true
	return rock


func _get_rocks() -> Array[Asteroid]:
	var out: Array[Asteroid] = []

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		if node is Asteroid and not (node as Asteroid).is_queued_for_deletion():
			out.append(node)

	return out


func _count_rocks() -> int:
	return _get_rocks().size()


func _describe(pieces: Array[Asteroid]) -> String:
	var parts := PackedStringArray()

	for piece in pieces:
		parts.append("%d cells (%d gold)" % [piece.cells.size(), _count_id(piece, CellMaterials.Id.GOLD)])

	return ", ".join(parts)


func _count_id(rock: Asteroid, id: int) -> int:
	var count := 0

	for cell in rock.cells:
		if rock.cells[cell] == id:
			count += 1

	return count


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + shot_name + ".png")


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)

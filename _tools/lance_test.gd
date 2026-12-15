extends Node2D

# Dev tool: the breaching lance's shatter zone, no input needed. Logs to lance_test.log, saves
# lance_test_*.png, then quits. Run this scene on its own.
# Three rocks (small, medium, big, generated like in the field) each take one lance at their
# centre. Logs the shell pieces and the fragments: sizes and speeds relative to the old rock.
# Fragments must stay under the Harvester's 200 cells and drift slowly.

const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const LANCE: PackedScene = preload("res://Ship/Weapons/Lance/breaching_lance.tscn")
const RADII: Array[int] = [16, 40, 90]

var _log_lines := PackedStringArray()
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.make_current()

	var weapon: BreachingLance = LANCE.instantiate()

	for radius in RADII:
		await _test_rock(weapon, radius)

	weapon.free()
	var file := FileAccess.open("res://_tools/lance_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _test_rock(weapon: BreachingLance, radius: int) -> void:
	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		node.queue_free()

	await get_tree().physics_frame

	var rock: Asteroid = ASTEROID.instantiate()
	rock.radius_in_cells = radius
	add_child(rock)

	for _i in 5:
		await get_tree().physics_frame

	rock.linear_velocity = Vector2.ZERO
	rock.angular_velocity = 0.0
	var cells_before := rock.cells.size()
	var center := rock.get_cell_near(rock.get_global_center())

	var lance := LanceRound.new()
	lance.weapon = weapon
	add_child(lance)
	lance._detonate(rock, center) # The round frees itself once it has pushed the pieces (a big rock's come a few frames later)

	while is_instance_valid(lance):
		await get_tree().physics_frame

	for _i in 3:
		await get_tree().physics_frame

	var fragments: Array[int] = []
	var fragment_speeds: Array[float] = []
	var shell: Array[int] = []
	var shell_speeds: Array[float] = []
	var blast := rock.get_cell_global_position(center) if is_instance_valid(rock) else Vector2.ZERO

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var piece := node as Asteroid

		if piece.is_queued_for_deletion():
			continue

		var near := piece.get_global_center().distance_to(blast) < weapon.shatter_radius * 1.3

		if near and piece.cells.size() <= 260:
			fragments.append(piece.cells.size())
			fragment_speeds.append(snappedf(piece.linear_velocity.length(), 0.1))
		else:
			shell.append(piece.cells.size())
			shell_speeds.append(snappedf(piece.linear_velocity.length(), 0.1))

	fragments.sort()
	shell.sort()
	_write("rock r=%d (%d cells): %d shell pieces %s at %s px/s, %d fragments %s at %s px/s" % [
		radius, cells_before, shell.size(), shell, shell_speeds, fragments.size(), fragments, fragment_speeds,
	])
	_write("  fragments over 200 cells: %d, under 80 cells (Meridian): %d" % [
		fragments.filter(func(size: int) -> bool: return size > 200).size(),
		fragments.filter(func(size: int) -> bool: return size <= 80).size(),
	])

	for _i in 60:
		await get_tree().physics_frame

	_camera.position = blast
	_camera.zoom = Vector2.ONE * clampf(300.0 / (radius * 4.0), 0.5, 3.0)
	await _save("lance_test_r%d" % radius)


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)

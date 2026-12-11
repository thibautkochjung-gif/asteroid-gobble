extends Node2D

# Dev tool: the Bucket, held still, burns its main engine at a rock behind it, then strafes at a
# rock beside it, then vents a fake bladder load. Prints how many cells came off and how fast they
# flew, saves plume_tear_test_*.png, then quits.

const HULL: PackedScene = preload("res://Ship/Hulls/bucket.tscn")
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")

var _ship: RigidBody2D
var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_ship.freeze = true
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.make_current()
	var behind := _spawn_rock(_ship.to_global(Vector2(-150.0, 0.0)), Vector2i(20, 20))
	var side := _spawn_rock(_ship.to_global(Vector2(0.0, 72.0)), Vector2i(14, 14))
	var start_cells := behind.cells.size()
	var side_cells := side.cells.size()

	for _i in 20:
		await get_tree().physics_frame

	Input.action_press(&"forward_thrust")

	for i in 180:
		await get_tree().physics_frame

		if i == 60:
			await _save("plume_tear_test_main")

	Input.action_release(&"forward_thrust")
	print("main engine, 3 s: rock %d -> %d cells, %s" % [start_cells, behind.cells.size() if is_instance_valid(behind) else 0, _describe_flying(behind, side)])

	for action: StringName in [&"left_thrust", &"right_thrust"]:
		Input.action_press(action)

		for i in 90:
			await get_tree().physics_frame

			if i == 45:
				await _save("plume_tear_test_rcs_%s" % action)

		Input.action_release(action)

	print("strafe, 3 s: side rock %d -> %d cells" % [side_cells, side.cells.size() if is_instance_valid(side) else 0])

	GasField.get_for(self).vent_from_ship(_ship, _ship.to_global(Vector2(-10.0, 0.0)), Vector2.UP, CellMaterials.Id.METHANE, 60.0)

	for _i in 90:
		await get_tree().physics_frame

	await _save("plume_tear_test_vent")
	print("vent: %d puffs" % GasField.get_for(self).puffs.size())
	get_tree().quit()


func _spawn_rock(at: Vector2, size: Vector2i) -> Asteroid:
	var rock: Asteroid = ROCK_SCENE.instantiate()
	rock.cells = DemoDirector.make_cells(size, CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK)
	rock.ore_type = CellMaterials.Id.IRON
	add_child(rock)
	rock.global_position += at - rock.get_global_center()
	return rock


func _describe_flying(a: Asteroid, b: Asteroid) -> String:
	var count := 0
	var fastest := 0.0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or rock == a or rock == b:
			continue

		count += 1
		fastest = maxf(fastest, rock.linear_velocity.length())

	return "%d torn clumps, fastest %.0f px/s" % [count, fastest]


func _save(shot_name: String) -> void:
	_camera.position = _ship.position
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % shot_name)

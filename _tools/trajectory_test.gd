extends Node

# Dev tool: gives the player the trajectory computer, puts a rock ahead, launches the ship at it,
# logs what the TrajectoryComputer predicts and the time scale, takes screenshots, then quits.

const MAIN_SCENE: PackedScene = preload("res://main.tscn")
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
const LAUNCH_SPEED: float = 260.0 # px/s
const ROCK_DISTANCE: float = 900.0 # px
const DURATION: float = 6.0 # Real s

var _player: RigidBody2D
var _trajectory: TrajectoryComputer
var _shots: int = 0


func _ready() -> void:
	var main := MAIN_SCENE.instantiate()
	add_child(main)
	_player = main.get_node("Player") as RigidBody2D
	var computer := _player.get_node("Computer") as ShipComputer
	computer.module = ComputerModule.load_type(ComputerModule.Type.TRAJECTORY)
	_trajectory = computer.get_node("Trajectory") as TrajectoryComputer
	computer.message.connect(func(text: String) -> void: print("TERMINAL: ", text))

	for _i in 10:
		await get_tree().physics_frame

	_player.global_position += Vector2(0.0, -4000.0) # Away from the mothership's train
	var forward := Vector2.RIGHT # Sideways on screen, so the cockpit doesn't hide the impact
	var rock := ROCK_SCENE.instantiate() as Asteroid
	rock.generation_seed = 1234
	main.add_child(rock)
	rock.global_position = _player.global_position + forward * ROCK_DISTANCE

	for _i in 5:
		await get_tree().physics_frame

	_player.linear_velocity = forward * LAUNCH_SPEED
	_player.angular_velocity = 0.3
	var start := Time.get_ticks_msec()

	while Time.get_ticks_msec() - start < DURATION * 1000.0:
		await get_tree().create_timer(0.25, true, false, true).timeout
		_log()

	print("TEST DONE")
	get_tree().quit()


func _log() -> void:
	var hit: Dictionary = _trajectory._hit
	var text := "scale %.2f  speed %.0f  " % [Engine.time_scale, _player.linear_velocity.length()]

	if hit.is_empty():
		text += "no contact"
	else:
		text += "hit in %.2f s  hull %.3f  damaging %s" % [hit.time, hit.hull_share, hit.is_damaging]

	print(text)

	if not hit.is_empty() and hit.is_damaging and _shots < 4:
		_shots += 1
		get_viewport().get_texture().get_image().save_png("res://_tools/trajectory_test_%d.png" % _shots)

extends Node

# Test: the jump back to the hub. Calls a pickup, puts the ship over its slot at the train's speed,
# and prints the sequence. RunLink is cut off, so the run doesn't end and nothing is saved.

const MAIN_SCENE: PackedScene = preload("res://main.tscn")

var _main: Node
var _dispatch: MothershipDispatch
var _ship: RigidBody2D
var _start_msec: int = 0


func _ready() -> void:
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	_dispatch = _main.get_node("MothershipDispatch")
	_ship = _main.get_node("Player")
	var run_link := _main.get_node("RunLink") as RunLink
	_dispatch.returned_to_hub.disconnect(run_link._on_docked)
	_dispatch.fee_charged.disconnect(run_link._on_fee_charged)
	_run.call_deferred()


func _run() -> void:
	await _wait(6.0)
	_dispatch.call_pickup()
	await _wait(0.3)
	var train := _dispatch._pickup
	var slot := train.global_transform * train.get_player_slot_transform()
	_place(slot.origin, slot.get_rotation(), train.cruise_velocity)
	_start_msec = Time.get_ticks_msec()
	train.docked.connect(func() -> void:
		print("TEST warp: docked at %.1f s" % _elapsed())
		Engine.time_scale = 0.15 # Slow motion, to look at the jump
	)
	_dispatch.warp_finished.connect(func() -> void: print("TEST warp: finished at %.1f s, train %.0f px from the camera" % [_elapsed(), train.global_position.distance_to(get_viewport().get_camera_2d().global_position)]))


func _elapsed() -> float:
	return (Time.get_ticks_msec() - _start_msec) / 1000.0


func _place(at: Vector2, angle: float, velocity: Vector2) -> void:
	var xform := Transform2D(angle, at)
	_ship.global_transform = xform
	PhysicsServer2D.body_set_state(_ship.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, xform)
	_ship.linear_velocity = velocity
	_ship.angular_velocity = 0.0


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout

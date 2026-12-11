extends Node2D

# Dev tool: the Bucket, held still, runs through every engine and thruster sound (RCS taps and holds,
# each burn loop model, the Vector gimbal, the Brakeman reversers, a dry tank, a drop tank jettison).
# Prints each sound that starts, with its file, then quits.

const HULL: PackedScene = preload("res://Ship/Hulls/bucket.tscn")

var _ship: RigidBody2D
var _movement: ShipMovement
var _playing: Dictionary = {} # AudioStreamPlayer -> stream path it was playing


func _ready() -> void:
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_ship.freeze = true
	_movement = _ship.get_node("ShipMovement")
	await _frames(10)

	print("-- drop tank jettison")
	var soft_points := _movement.drop_tanks
	var has_tank := false

	for module in soft_points.modules:
		if module != null and module.soft_point_type == SoftPoint.Type.DROP_TANK:
			soft_points.jettison(module)
			has_tank = true
			break

	if not has_tank: # The Bucket has none fitted: the sound alone
		soft_points._play_tank_jettison()

	await _frames(30)

	print("-- RCS after a rest (tap on top), then again at once (no tap)")
	await _frames(int(4.5 * 60))
	await _hold(&"left_thrust", 4)
	await _frames(30)
	await _hold(&"left_thrust", 4)
	await _frames(30)
	print("-- RCS taps")
	await _hold(&"left_thrust", 4)
	await _frames(20)
	await _hold(&"right_thrust", 4)
	await _frames(20)
	print("-- RCS held")
	await _hold(&"right_turn", 60)
	await _frames(20)

	for type in [ThrusterModel.Type.STOCK, ThrusterModel.Type.HAMMER, ThrusterModel.Type.ECON, ThrusterModel.Type.BREACHER, ThrusterModel.Type.ARIA, ThrusterModel.Type.ION]:
		_set_main_model(type)
		print("-- main burn, model %s" % ThrusterModel.Type.keys()[type])
		await _hold(&"forward_thrust", 100)
		await _frames(40)

	_set_main_model(ThrusterModel.Type.VECTOR)
	print("-- Vector gimbal")
	Input.action_press(&"forward_thrust")
	await _frames(70)
	await _hold(&"right_turn", 30)
	await _frames(30)
	Input.action_release(&"forward_thrust")
	await _frames(30)

	_set_main_model(ThrusterModel.Type.BRAKEMAN)
	print("-- Brakeman reversers")
	await _hold(&"backward_thrust", 40)
	await _frames(40)

	_set_main_model(ThrusterModel.Type.STOCK)
	print("-- dry tank mid-burn")
	Input.action_press(&"forward_thrust")
	await _frames(80)
	_movement.drop_tanks.draw_fuel(1.0e9)
	_movement.fuel_source.draw_fuel(1.0e9)
	await _frames(80)
	Input.action_release(&"forward_thrust")
	await _frames(40)
	print("-- try again on the empty tank")
	await _hold(&"forward_thrust", 40)
	await _frames(40)

	print("-- done")
	get_tree().quit()


func _set_main_model(type: int) -> void:
	for thruster in _movement.thrusters:
		if thruster.is_main():
			thruster.set_model(ThrusterModel.load_type(type))


func _hold(action: StringName, frames: int) -> void:
	Input.action_press(action)
	await _frames(frames)
	Input.action_release(action)


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame
		_report()


# Prints each player that starts (or switches file) since the last frame.
func _report() -> void:
	for player in _find_players(_ship):
		var path: String = player.stream.resource_path.get_file() if player.playing and player.stream != null else ""

		if path != "" and _playing.get(player, "") != path:
			print("   %s plays %s (%.1f dB)" % [player.get_parent().name, path, player.volume_db])

		_playing[player] = path


func _find_players(node: Node) -> Array[AudioStreamPlayer]:
	var found: Array[AudioStreamPlayer] = []

	for child in node.get_children():
		if child is AudioStreamPlayer:
			found.append(child)

		found.append_array(_find_players(child))

	return found

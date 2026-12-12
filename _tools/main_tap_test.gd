extends Node2D

# Dev tool: the Bucket, held still. Taps the main engine (flame only, no ignite), then holds it
# (ignite, burn, cut-off) and prints when each main engine player starts, stops and its level,
# so the cut-off can be checked to fade out before its cooling ticks. Then quits.

const HULL: PackedScene = preload("res://Ship/Hulls/bucket.tscn")

var _ship: RigidBody2D
var _sound: MainThrusterSound
var _time: float = 0.0
var _was_playing: Dictionary = {}


func _ready() -> void:
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_ship.freeze = true
	await _frames(10)
	_sound = _ship.find_child("MainThrusterSound", true, false)

	for tap_frames in [3, 6]:
		print("-- tap, %d frames" % tap_frames)
		await _hold(&"forward_thrust", tap_frames)
		await _frames(40)

	print("-- hold, 2 s")
	await _hold(&"forward_thrust", 120)
	await _frames(150)
	print("-- done")
	get_tree().quit()


func _hold(action: StringName, frames: int) -> void:
	Input.action_press(action)
	await _frames(frames)
	Input.action_release(action)


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame
		_time += get_process_delta_time()
		_report()


func _report() -> void:
	if _sound == null:
		return

	for player: AudioStreamPlayer in _sound.get_children().filter(func(c: Node) -> bool: return c is AudioStreamPlayer):
		var playing := player.playing
		var name_ := player.stream.resource_path.get_file() if player.stream != null else "?"

		if playing != _was_playing.get(player, false):
			print("   %.2f s  %s %s at %.2f s in file" % [_time, name_, "starts" if playing else "stops", player.get_playback_position() if playing else 0.0])

		if playing and name_.begins_with("main_thruster_cutoff"):
			var pos := player.get_playback_position()

			if pos > 0.5:
				print("      cutoff at %.2f s in file: %.1f dB" % [pos, player.volume_db])

		_was_playing[player] = playing

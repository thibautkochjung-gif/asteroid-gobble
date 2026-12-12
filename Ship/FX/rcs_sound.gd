class_name RcsSound
extends Node

# The RCS set's sound: one steady loop while any nozzle fires. ShipMovement adds one to the player's
# ship and gives it every nozzle that isn't a main engine.
# The loops (made by _tools/sfx/make_rcs_rumble.py) are a low hull rumble with the compressed-air hiss
# of Thibaut's recordings inside it. No valve click at the start or the end: the loop fades in and
# out, and its level follows how many nozzles fire and how hard.
# A burn that starts while the last one is still fading picks the same loop back up, so the flight
# computer's quick corrections blur into one sound instead of a string of separate starts.
# Ion RCS (no hot exhaust) stay silent, like the ion main engine. Not positional.
#
# Levels (measured, BS.1770): the main engine's burn loop plays at about -19 LUFS, the music at -16.
# The loops are at -16 LUFS in the files; LOOP_VOLUME_DB puts a full burn about 18.5 LU under the engine.

const LOOP_STREAMS: Array[AudioStream] = [ # Imported with loop mode Forward
	preload("res://Ship/Sounds/eng_rcs_rumble_loop_01.wav"),
	preload("res://Ship/Sounds/eng_rcs_rumble_loop_02.wav"),
	preload("res://Ship/Sounds/eng_rcs_rumble_loop_03.wav"),
]
const LOOP_VOLUME_DB: float = -21.5 # -14.1 lowered by 7.4 dB: 40 % quieter to the ear (loudness halves every -10 dB)
const ON_THRESHOLD: float = 0.05 # Strength above which a nozzle counts as firing
const MIN_GAIN: float = 0.35 # The loop at the lowest strength, as a share of full
const FULL_NOZZLES: float = 2.0 # Summed strength at which the loop is at full: a turn fires two nozzles
const FADE_IN: float = 0.08 # s from silent to full. Long enough to hide any start, short enough to feel the key
const FADE_OUT: float = 0.18 # s from full to silent
const GAIN_SPEED: float = 4.0 # Gain per second the loop follows the strength while firing
const PITCH_JITTER: float = 0.03
const SILENT_DB: float = -80.0

var thrusters: Array[Thruster] = []

var _gain: float = 0.0
var _last_loop: int = -1
var _loop: AudioStreamPlayer


func _ready() -> void:
	_loop = AudioStreamPlayer.new()
	_loop.bus = &"SFX"
	_loop.volume_db = SILENT_DB
	add_child(_loop)


func _process(delta: float) -> void:
	var total := 0.0

	for thruster in thrusters:
		if not _is_audible(thruster):
			continue

		if thruster.current_strength > ON_THRESHOLD:
			total += thruster.current_strength

	var target := 0.0

	if total > 0.0:
		target = clampf(total / FULL_NOZZLES, MIN_GAIN, 1.0)

		if not _loop.playing:
			_start_loop()

	_gain = move_toward(_gain, target, _gain_speed(target) * delta)

	if _gain <= 0.0:
		if _loop.playing:
			_loop.stop()

		return

	_loop.volume_db = LOOP_VOLUME_DB + linear_to_db(_gain)


func _is_audible(thruster: Thruster) -> bool:
	return is_instance_valid(thruster) and thruster.has_hot_exhaust()


# Rising from near silence uses the fade-in, falling to silence the fade-out; in between the loop
# eases toward the new strength.
func _gain_speed(target: float) -> float:
	if target <= 0.0:
		return 1.0 / FADE_OUT

	if _gain < MIN_GAIN:
		return 1.0 / FADE_IN

	return GAIN_SPEED


# A random loop (not the last one), from a random point, so burns don't all sound the same.
func _start_loop() -> void:
	var index := randi() % LOOP_STREAMS.size()

	if LOOP_STREAMS.size() > 1 and index == _last_loop:
		index = (index + 1) % LOOP_STREAMS.size()

	_last_loop = index
	_loop.stream = LOOP_STREAMS[index]
	_loop.pitch_scale = 1.0 + randf_range(-PITCH_JITTER, PITCH_JITTER)
	_loop.volume_db = SILENT_DB
	_loop.play(randf() * _loop.stream.get_length())
	_gain = 0.0

class_name MainThrusterSound
extends Node2D

# The main engine's sound: ignite when it lights, a burn loop while it fires, cut-off when it stops.
# ShipMovement adds one to the player's ship, on its first main nozzle, and gives it every main
# nozzle (thrusters). It reads their strength each frame (the loudest one counts), so the keys,
# the flight computer and a dry tank all sound the same way. Ion drives (no hot exhaust) are silent.
#
# A tap (under TAP_TIME) is only the flame: the burn loop fades in on the key and out on release,
# no ignite. Held past TAP_TIME, the ignite plays (its whump) and the flame steps back under it.
# The ignite file starts with igniter clicks; IGNITE_SKIP cuts all of them (two takes still click at
# 0.34 s) and lands just before the whump (0.42 s in every take).
# The burn loop takes over at BURN_HANDOFF, where the ignite's roar is at full.
# A short dip below ON_THRESHOLD (CUT_DELAY) doesn't cut the engine: the computer's small
# corrections would otherwise fire ignite and cut-off over and over.
#
# The full cut-off (valve slam, puffs) only plays after a real burn (CUTOFF_MIN_BURN), and not
# again right after another one (CUTOFF_COOLDOWN). Otherwise the engine just fades out.
# The cut-off files end on metallic cooling ticks (from 0.8 s): the cut-off fades out before them
# (CUTOFF_TAIL_START, CUTOFF_TAIL_FADE), so they are never heard.
# Each sound has several takes (SFX Style Guide): a different one plays each time, never the same
# twice in a row, with a small random pitch and volume shift.
# Not positional: it's the player's own engine, under the camera, so it never fades with distance or zoom.
#
# The burn loop follows the engine model (BURN_BY_MODEL): Hammer, Econ, Breacher and Aria have their
# own; the others use the stock loop. Read at each ignition, so a refit at the mechanic is heard.
# A dry tank (Thruster.is_fuel_starved) coughs out on the sputter instead of the cut-off.

const IGNITE_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/main_thruster_ignite_01.wav"),
	preload("res://Ship/Sounds/main_thruster_ignite_02.wav"),
	preload("res://Ship/Sounds/main_thruster_ignite_03.wav"),
	preload("res://Ship/Sounds/main_thruster_ignite_04.wav"),
]
const BURN_STREAMS: Array[AudioStream] = [ # Imported with loop mode Forward
	preload("res://Ship/Sounds/main_thruster_burn_loop_01.wav"),
	preload("res://Ship/Sounds/main_thruster_burn_loop_02.wav"),
	preload("res://Ship/Sounds/main_thruster_burn_loop_03.wav"),
]
const CUTOFF_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/main_thruster_cutoff_01.wav"),
	preload("res://Ship/Sounds/main_thruster_cutoff_02.wav"),
	preload("res://Ship/Sounds/main_thruster_cutoff_03.wav"),
	preload("res://Ship/Sounds/main_thruster_cutoff_04.wav"),
]
const HAMMER_BURN_STREAMS: Array[AudioStream] = [ # All loops below: loop mode Forward
	preload("res://Ship/Sounds/eng_burn_loop_hammer_01.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_hammer_02.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_hammer_03.wav"),
]
const ECON_BURN_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/eng_burn_loop_econ_01.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_econ_02.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_econ_03.wav"),
]
const BREACHER_BURN_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/eng_burn_loop_breacher_01.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_breacher_02.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_breacher_03.wav"),
]
const ARIA_BURN_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/eng_burn_loop_aria_01.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_aria_02.wav"),
	preload("res://Ship/Sounds/eng_burn_loop_aria_03.wav"),
]
const BURN_BY_MODEL := {
	ThrusterModel.Type.HAMMER: HAMMER_BURN_STREAMS,
	ThrusterModel.Type.ECON: ECON_BURN_STREAMS,
	ThrusterModel.Type.BREACHER: BREACHER_BURN_STREAMS,
	ThrusterModel.Type.ARIA: ARIA_BURN_STREAMS,
}
const SPUTTER_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/eng_sputter_01.wav"),
	preload("res://Ship/Sounds/eng_sputter_02.wav"),
	preload("res://Ship/Sounds/eng_sputter_03.wav"),
]
const BUS: StringName = &"SFX"
const VOLUME_DB: float = 0.0 # All three sounds, at full strength. Was -8: lost under the music
const ON_THRESHOLD: float = 0.05 # Strength above which the engine counts as firing
const CUT_DELAY: float = 0.08 # s below the threshold before the engine counts as stopped
const CUTOFF_MIN_BURN: float = 1.0 # s of firing before stopping plays the full cut-off
const CUTOFF_COOLDOWN: float = 3.0 # s after a cut-off before another one can play
const RELEASE_FADE: float = 0.15 # s for the engine to fade out when no cut-off plays
const IGNITE_SKIP: float = 0.40 # s skipped at the start of the ignite file. Was 0.33: left a click in takes 01 and 03
const TAP_TIME: float = 0.12 # s of firing before the ignite plays. A shorter tap is only the flame
const TAP_FADE_IN: float = 0.04 # s for the flame to come in on the key
const IGNITE_DUCK: float = 0.1 # s for the flame to step back when the ignite takes over
const CUTOFF_TAIL_START: float = 0.55 # s into the cut-off file where it starts fading out
const CUTOFF_TAIL_FADE: float = 0.2 # s of that fade: silent before the first cooling tick (0.8 s)
const BURN_HANDOFF: float = 1.05 # s into the ignite file where the burn loop starts fading in
const HANDOFF_FADE: float = 0.3 # s of crossfade from the ignite to the burn loop
const CUT_FADE: float = 0.05 # s for the ignite or the burn to fade out when the cut-off starts
const MIN_LEVEL: float = 0.55 # Loudness at the lowest strength, as a share of full
const PITCH_LOW: float = 0.92 # Burn pitch at the lowest strength (1.0 at full)
const LEVEL_SPEED: float = 4.0 # Strength per second the sound follows (the flame ramps faster)
const SHOT_PITCH_JITTER: float = 0.05 # Ignite and cut-off: random pitch shift, as a share
const SHOT_VOLUME_JITTER_DB: float = 2.0 # Ignite and cut-off: random volume shift
const BURN_PITCH_JITTER: float = 0.03 # The burn loop holds for a while: a smaller shift
const BURN_VOLUME_JITTER_DB: float = 1.0
const SPUTTER_COOLDOWN: float = 1.6 # s: one cough per try on a dry tank, not one per frame
const SILENT_DB: float = -80.0

enum State { OFF, TAPPING, IGNITING, BURNING }

var thrusters: Array[Thruster] = []

var _state: State = State.OFF
var _level: float = 0.0 # Smoothed strength, 0..1
var _below_time: float = 0.0
var _burn_time: float = 0.0 # s since the engine lit
var _since_cutoff: float = CUTOFF_COOLDOWN # s since the last cut-off played
var _ignite: Voice
var _burn: Voice
var _cutoff: Voice
var _sputter: SfxShot
var _was_starved: bool = false
var _since_sputter: float = SPUTTER_COOLDOWN


# One player, its takes and its fade: gain moves toward target at speed (per second), then stops
# the player at 0. Each start picks a take (never the last one again) and a pitch and volume shift.
class Voice:
	var player: AudioStreamPlayer
	var streams: Array[AudioStream] = []
	var gain: float = 0.0
	var target: float = 0.0
	var speed: float = 1.0
	var pitch: float = 1.0
	var trim_db: float = 0.0
	var _last_index: int = -1


	func _init(takes: Array[AudioStream], parent: Node2D) -> void:
		streams = takes
		player = AudioStreamPlayer.new()
		player.bus = BUS
		player.volume_db = SILENT_DB
		parent.add_child(player)


	func start(from_position: float, start_gain: float, pitch_jitter: float, volume_jitter_db: float) -> void:
		player.stream = streams[_pick_index()]
		pitch = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
		trim_db = randf_range(-volume_jitter_db, volume_jitter_db)
		player.pitch_scale = pitch
		gain = start_gain
		target = start_gain
		player.play(from_position)


	# Another set of takes (another engine model). Takes effect at the next start.
	func set_takes(takes: Array[AudioStream]) -> void:
		if takes == streams:
			return

		streams = takes
		_last_index = -1


	func fade_to(new_target: float, seconds: float) -> void:
		target = new_target
		speed = 1.0 / maxf(seconds, 0.001)


	func update(delta: float, loudness: float, pitch_factor: float = 1.0) -> void:
		if not player.playing:
			return

		gain = move_toward(gain, target, speed * delta)

		if gain <= 0.0 and target <= 0.0:
			player.stop()
			return

		player.pitch_scale = pitch * pitch_factor
		player.volume_db = VOLUME_DB + trim_db + linear_to_db(maxf(gain * loudness, 0.0001))


	# A random take, never the one that played last.
	func _pick_index() -> int:
		var index := randi() % streams.size()

		if streams.size() > 1 and index == _last_index:
			index = (index + 1 + randi() % (streams.size() - 1)) % streams.size()

		_last_index = index
		return index


func _ready() -> void:
	_ignite = Voice.new(IGNITE_STREAMS, self)
	_burn = Voice.new(BURN_STREAMS, self)
	_cutoff = Voice.new(CUTOFF_STREAMS, self)
	_sputter = SfxShot.make(SPUTTER_STREAMS, VOLUME_DB)
	add_child(_sputter)


func _process(delta: float) -> void:
	var strength := _get_strength()
	var is_firing := strength > ON_THRESHOLD
	_below_time = 0.0 if is_firing else _below_time + delta
	_since_cutoff += delta
	_update_sputter(delta)

	if is_firing:
		_level = move_toward(_level, strength, LEVEL_SPEED * delta)

	match _state:
		State.OFF:
			if is_firing:
				_light()
		State.TAPPING:
			_burn_time += delta

			if _below_time >= CUT_DELAY:
				_stop()
			elif is_firing and _burn_time >= TAP_TIME:
				_ignite_engine()
		State.IGNITING:
			_burn_time += delta

			if _below_time >= CUT_DELAY:
				_stop()
			elif _ignite.player.get_playback_position() >= BURN_HANDOFF:
				_start_burn()
		State.BURNING:
			_burn_time += delta

			if _below_time >= CUT_DELAY:
				_stop()

	if _cutoff.player.playing and _cutoff.target > 0.0 and _cutoff.player.get_playback_position() >= CUTOFF_TAIL_START:
		_cutoff.fade_to(0.0, CUTOFF_TAIL_FADE)

	var loudness := lerpf(MIN_LEVEL, 1.0, _level)
	_ignite.update(delta, loudness)
	_burn.update(delta, loudness, lerpf(PITCH_LOW, 1.0, _level))
	_cutoff.update(delta, loudness)


# The loudest main nozzle with a hot exhaust.
func _get_strength() -> float:
	var strength := 0.0

	for thruster in thrusters:
		if is_instance_valid(thruster) and thruster.has_hot_exhaust():
			strength = maxf(strength, thruster.current_strength)

	return strength


# The tank runs dry under the player's foot, or they try the engine on an empty one: it coughs.
func _update_sputter(delta: float) -> void:
	_since_sputter += delta
	var is_starved := _is_starved()

	if is_starved and not _was_starved and _since_sputter >= SPUTTER_COOLDOWN:
		_sputter.play_take()
		_since_sputter = 0.0

	_was_starved = is_starved


func _is_starved() -> bool:
	for thruster in thrusters:
		if is_instance_valid(thruster) and thruster.has_hot_exhaust() and thruster.is_fuel_starved():
			return true

	return false


# The stock loop unless the fitted model has its own.
func _get_burn_streams() -> Array[AudioStream]:
	for thruster in thrusters:
		if is_instance_valid(thruster) and thruster.model != null:
			return BURN_BY_MODEL.get(thruster.model.model, BURN_STREAMS)

	return BURN_STREAMS


# The key goes down: only the flame for now. A tap right after another picks the fading flame
# back up instead of restarting it.
func _light() -> void:
	_cutoff.fade_to(0.0, CUT_FADE)
	_ignite.fade_to(0.0, CUT_FADE)

	if _burn.player.playing:
		_burn.fade_to(1.0, TAP_FADE_IN)
	else:
		_play_flame(TAP_FADE_IN)

	_burn_time = 0.0
	_state = State.TAPPING


# Held past a tap: the engine catches. The ignite's whump plays and the flame steps back under it
# until the handoff.
func _ignite_engine() -> void:
	_ignite.start(IGNITE_SKIP, 1.0, SHOT_PITCH_JITTER, SHOT_VOLUME_JITTER_DB)
	_burn.fade_to(0.0, IGNITE_DUCK)
	_state = State.IGNITING


func _start_burn() -> void:
	_play_flame(HANDOFF_FADE)
	_ignite.fade_to(0.0, HANDOFF_FADE)
	_state = State.BURNING


# The loop starts at a random point, so even the same take sounds different from one burn to the next.
func _play_flame(fade_in: float) -> void:
	_burn.set_takes(_get_burn_streams())
	_burn.start(randf() * _burn.streams[0].get_length(), 0.0, BURN_PITCH_JITTER, BURN_VOLUME_JITTER_DB)
	_burn.fade_to(1.0, fade_in)


# A real burn ends on the cut-off; a short one, or one right after a cut-off, just fades out.
# A burn the empty tank killed ends on the sputter instead.
func _stop() -> void:
	var plays_cutoff := _burn_time >= CUTOFF_MIN_BURN and _since_cutoff >= CUTOFF_COOLDOWN and not _is_starved()
	var fade := CUT_FADE if plays_cutoff else RELEASE_FADE
	_ignite.fade_to(0.0, fade)
	_burn.fade_to(0.0, fade)

	if plays_cutoff:
		_cutoff.start(0.0, 1.0, SHOT_PITCH_JITTER, SHOT_VOLUME_JITTER_DB)
		_since_cutoff = 0.0

	_state = State.OFF

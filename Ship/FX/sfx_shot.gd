class_name SfxShot
extends AudioStreamPlayer

# A one-shot sound with several takes (SFX Style Guide): each play picks a take, never the same
# one twice in a row, with a small random pitch and volume shift. Not positional: for the player's
# own ship, heard through the hull. Give it its takes with make() before adding it to the tree.
# Cockpit signals (a beep the player must recognise) can turn the shifts off: pitch_jitter and
# volume_jitter_db to 0.

const PITCH_JITTER: float = 0.05
const VOLUME_JITTER_DB: float = 2.0

var takes: Array[AudioStream] = []
var base_volume_db: float = 0.0
var pitch_jitter: float = PITCH_JITTER
var volume_jitter_db: float = VOLUME_JITTER_DB

var _last_index: int = -1
var _fade: Tween


static func make(new_takes: Array[AudioStream], volume_db_offset: float) -> SfxShot:
	var shot := SfxShot.new()
	shot.takes = new_takes
	shot.base_volume_db = volume_db_offset
	shot.bus = &"SFX"
	return shot


# gain scales the loudness (0..1), for shots that follow how hard something fires.
func play_take(gain: float = 1.0) -> void:
	if takes.is_empty() or gain <= 0.0:
		return

	if _fade != null:
		_fade.kill()
		_fade = null

	stream = takes[_pick_index()]
	pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	volume_db = base_volume_db + randf_range(-volume_jitter_db, volume_jitter_db) + linear_to_db(gain)
	play()


# Fades the take that's playing out over seconds, then stops it (a hand-over to another sound).
func fade_out(seconds: float) -> void:
	if not playing:
		return

	if _fade != null:
		_fade.kill()

	_fade = create_tween()
	_fade.tween_property(self, ^"volume_db", volume_db - 40.0, seconds)
	_fade.tween_callback(stop)


# A random take, never the one that played last.
func _pick_index() -> int:
	var index := randi() % takes.size()

	if takes.size() > 1 and index == _last_index:
		index = (index + 1 + randi() % (takes.size() - 1)) % takes.size()

	_last_index = index
	return index

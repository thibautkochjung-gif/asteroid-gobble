class_name SfxOutside
extends AudioStreamPlayer2D

# A one-shot sound from outside the ship (SFX Style Guide, zone "Outside"): a blast on a rock, a
# lance driving in. It plays where it happened and fades with distance from the camera, silent
# about a screen away (MAX_DISTANCE). Each play picks a take, never the same one twice in a row for
# that sound, with a small random pitch and volume shift, so repeated blasts never sound the same.
# Fire and forget: play_at() makes the player, and it frees itself when the sound ends.

const PITCH_JITTER: float = 0.05
const VOLUME_JITTER_DB: float = 2.0
const MAX_DISTANCE: float = 1600.0 # px from the camera's centre where it goes silent
const ATTENUATION: float = 1.0 # Falloff curve. 1: linear-ish, higher drops faster near the source
const BUS: StringName = &"SFX"

static var _last_index: Dictionary[String, int] = {} # Key: the first take's path. Shared by every play of that sound


# world: a node in the world where it happened (the rock's parent), so the sound sits in the same
# canvas as the event and follows its camera.
static func play_at(world: Node, at: Vector2, takes: Array[AudioStream], volume_db_offset: float) -> void:
	if takes.is_empty() or not is_instance_valid(world) or not world.is_inside_tree():
		return

	var sound := SfxOutside.new()
	sound.stream = takes[_pick_index(takes)]
	sound.bus = BUS
	sound.max_distance = MAX_DISTANCE
	sound.attenuation = ATTENUATION
	sound.pitch_scale = 1.0 + randf_range(-PITCH_JITTER, PITCH_JITTER)
	sound.volume_db = volume_db_offset + randf_range(-VOLUME_JITTER_DB, VOLUME_JITTER_DB)
	sound.finished.connect(sound.queue_free)
	world.add_child(sound)
	sound.global_position = at
	sound.play()


# A random take, never the one this sound played last.
static func _pick_index(takes: Array[AudioStream]) -> int:
	var key := takes[0].resource_path
	var last: int = _last_index.get(key, -1)
	var index := randi() % takes.size()

	if takes.size() > 1 and index == last:
		index = (index + 1 + randi() % (takes.size() - 1)) % takes.size()

	_last_index[key] = index
	return index

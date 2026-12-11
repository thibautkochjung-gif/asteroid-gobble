extends Node

# The soundtrack. Reads what the game is showing (the mood) a few times a second and crossfades
# to the matching music, so a track never cuts in or out:
# - HUB: at the station.
# - UNDOCK: the loading screen of a drop (DropLoader). Its track starts at once, with no sting
#   before it (Dec. 2026: the loading sting was dropped). The loading screen is shorter than it is:
#   once the ship is in space, it plays on to its end, then the space playlist takes over. Only a
#   fight cuts it short. It's never picked again in space.
# - SPACE: out mining. Encounters don't change the music, unless a fight starts.
# - COMBAT: a hostile pilot is around (NpcPilot.is_hostile). Lasts COMBAT_HOLD after the last one
#   is gone, so a short lull doesn't flip the music back and forth.
# Each mood shuffles its playlist and plays it all before shuffling again (UNDOCK keeps its order).
# Leaving a mood in RESUMED_MOODS remembers where its track was: coming back picks it up there
# (space after a fight).
# Loops: files imported with a loop (the .wav ones, loop mode Forward) repeat without a gap.
# In a playlist with other tracks, a loop plays LOOP_PASSES times, then crossfades to the next
# track. Alone in its playlist (the hub), it never stops.
# The track files are normalized to the same loudness (-16 LUFS) when they're added to the
# project, so they all play at full volume here. Loop files also get their loop point smoothed
# then. The player's volume is the Music bus (Settings).
# Keeps running while the game is paused (the loading screen and the pause menu pause it). Fades
# count real time: the game speed setting and the trajectory computer's slow motion don't stretch them.
# Changes land on the beat: a change waits for the current track's next strong beat (its next beat
# for a fight), and the new track starts early enough for its own strong beat to fall on that one.
# Tracks without a steady beat (ambient pieces, missing from TEMPOS) don't wait.
# Autoload: Music.

enum Mood { NONE, HUB, UNDOCK, SPACE, COMBAT }

const TRACKS_PATH: String = "res://Music/Tracks/"
const BUS: StringName = &"Music"
const CHECK_INTERVAL: float = 0.25 # s between two readings of the mood
const COMBAT_HOLD: float = 10.0 # s of combat music after the last hostile pilot is gone
const TRACK_CROSSFADE: float = 4.0 # s. From one track to the next within a mood
const SHORT_TRACK_CROSSFADE: float = 0.1 # Share of a track's length: a short sting doesn't fade half its length away
const MOOD_CROSSFADE: float = 3.0 # s. When the mood changes
const COMBAT_CROSSFADE: float = 1.0 # s. Into a fight: the music must react at once
const UNDOCK_FADE_IN: float = 0.2 # s. The undock track comes in almost at once
const UNDOCK_FADE_OUT: float = 1.0 # s. The hub music clears the way for the undock track
const MIN_RESUME_LEFT: float = 20.0 # s. A remembered track closer to its end than this isn't resumed
const MAX_STEP: float = 0.1 # s. A long frame (scene loading) doesn't skip a fade
const RESUMED_MOODS: Array[Mood] = [Mood.HUB, Mood.SPACE]
const ORDERED_MOODS: Array[Mood] = [Mood.UNDOCK] # Played in the listed order, from the top each time
const STRONG_BEAT_EVERY: int = 2 # Beats from one strong beat (kick) to the next

# Beat-driven track -> [tempo in BPM, time of its first strong beat in s]. Measured from the files
# (onset analysis, Dec. 2026). Where the kick hits beats 1 and 3 alike, the strong beat may be the
# 3: a transition still lands on a kick. A track that sounds off: nudge its time by one beat.
const TEMPOS := {
	"combat_action.ogg": [120.0, 0.414],
	"combat_battle_loop.wav": [120.0, 0.930],
	"combat_danger_zone.ogg": [120.0, 0.750],
	"combat_lock_on.ogg": [120.0, 0.914],
	"combat_search_and_destroy.ogg": [120.0, 0.750],
	"space_into_the_pipi_hole.ogg": [120.0, 0.922],
	"space_into_the_spaceship.ogg": [112.0, 0.996],
	"space_slow_travel.ogg": [96.0, 0.674],
	"space_sadness_of_mi_pipi.ogg": [102.02, 1.158],
	"space_stars_in_your_pants.ogg": [125.0, 0.892],
	"undock_space_janitor_revenge.ogg": [125.0, 0.885],
}

# Loop file -> times it plays before the playlist moves on.
const LOOP_PASSES := {
	"combat_battle_loop.wav": 4,
}

const PLAYLISTS := {
	Mood.HUB: [
		"hub_menu_loop.wav",
	],
	Mood.UNDOCK: [
		"undock_space_janitor_revenge.ogg",
	],
	Mood.SPACE: [
		"space_intro.ogg",
		"space_space_riddle.ogg",
		"space_cygnis.ogg",
		"space_leonis.ogg",
		"space_rigel.ogg",
		"space_apophis.ogg",
		"space_nebula.ogg",
		"space_into_the_spaceship.ogg",
		"space_sadness_of_mi_pipi.ogg",
		"space_into_the_pipi_hole.ogg",
		"space_stars_in_your_pants.ogg",
		"space_slow_travel.ogg",
	],
	Mood.COMBAT: [
		"combat_action.ogg",
		"combat_lock_on.ogg",
		"combat_danger_zone.ogg",
		"combat_search_and_destroy.ogg",
		"combat_battle_loop.wav",
	],
}


# One playing track. Its level goes from 0 to 1 and back; the volume follows an equal-power curve,
# so two tracks crossfading don't dip in the middle.
class Voice:
	var player: AudioStreamPlayer
	var mood: Mood
	var file: String
	var level: float = 0.0
	var target: float = 1.0
	var fade_time: float = 1.0
	var passes: int = 0 # Loops: times it went round
	var last_position: float = 0.0
	var is_decided: bool = false # Loops: what comes after this pass is settled


# A change of track waiting for the beat.
class Transition:
	var mood: Mood
	var file: String
	var from: float
	var fade_in: float
	var fade_out: float
	var is_mood_change: bool # The track left behind may be resumed later
	var is_resumed: bool # Picks up a remembered track
	var left: float # s before it starts


var mood: Mood = Mood.NONE

var _voices: Array[Voice] = []
var _current: Voice # The track the music is on. Null: silence
var _pending: Transition # Waiting for the beat. Null: none
var _bags: Dictionary[Mood, Array] = {} # Mood -> files left to play before the next shuffle
var _last_file: Dictionary[Mood, String] = {} # Mood -> last file played, not to be played twice in a row
var _resume: Dictionary[Mood, Array] = {} # Mood -> [file, position in s]
var _check_left: float = 0.0
var _combat_left: float = 0.0
var _last_usec: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_last_usec = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var step := minf((now - _last_usec) / 1000000.0, MAX_STEP)
	_last_usec = now

	_combat_left = maxf(_combat_left - step, 0.0)
	_check_left -= step

	if _check_left <= 0.0:
		_check_left = CHECK_INTERVAL
		_set_mood(_read_mood())

	if _pending != null:
		_pending.left -= step

		if _pending.left <= 0.0:
			_launch(_pending)

	_update_voices(step)
	_check_track_end()


# What the music should be about right now.
func _read_mood() -> Mood:
	var tree := get_tree()
	var scene := tree.current_scene

	if scene == null:
		return mood # Between two scenes

	if scene.scene_file_path in [GameState.HUB_SCENE, GameState.TITLE_SCENE]: # The main menu plays the station's music
		_combat_left = 0.0
		return Mood.HUB

	if not scene.has_node(^"RunLink"):
		_combat_left = 0.0
		return Mood.NONE

	for child in scene.get_children():
		if child is DropLoader:
			return Mood.UNDOCK

	if _is_fight_on(tree):
		_combat_left = COMBAT_HOLD

	if _combat_left > 0.0:
		return Mood.COMBAT

	return Mood.SPACE


func _is_fight_on(tree: SceneTree) -> bool:
	for node in tree.get_nodes_in_group(NpcPilot.GROUP):
		var pilot := node as NpcPilot

		if pilot != null and pilot.is_hostile and not pilot.is_ejected:
			return true

	return false


func _set_mood(new_mood: Mood) -> void:
	if new_mood == mood:
		return

	mood = new_mood
	_pending = null # A change still waiting for its beat is called off

	if ORDERED_MOODS.has(new_mood):
		_bags.erase(new_mood) # From the top

	# Already on a track of the new mood: keep it
	if _current != null and PLAYLISTS.get(new_mood, []).has(_current.file):
		_current.mood = new_mood
		return

	# Out of the loading screen into space: the undock music isn't cut, it plays on (_check_track_end)
	if new_mood == Mood.SPACE and _current != null and _current.mood == Mood.UNDOCK:
		return

	var fade_in := MOOD_CROSSFADE
	var fade_out := MOOD_CROSSFADE

	if new_mood == Mood.COMBAT:
		fade_in = COMBAT_CROSSFADE
		fade_out = COMBAT_CROSSFADE
	elif new_mood == Mood.UNDOCK:
		fade_in = UNDOCK_FADE_IN
		fade_out = UNDOCK_FADE_OUT

	var beats := 1 if new_mood == Mood.COMBAT else STRONG_BEAT_EVERY

	if _resume.has(new_mood):
		var saved: Array = _resume[new_mood]
		_schedule(new_mood, saved[0], saved[1], fade_in, fade_out, beats, true, true)
	else:
		_schedule(new_mood, _next_file(new_mood), 0.0, fade_in, fade_out, beats, true, false)


# The current track is close to its end: crossfade to the next one.
func _check_track_end() -> void:
	if _current == null or _pending != null:
		return

	var player := _current.player
	var position := player.get_playback_position()
	var length := player.stream.get_length()
	var fade := minf(TRACK_CROSSFADE, length * SHORT_TRACK_CROSSFADE)

	if _is_looping(player.stream):
		if position < _current.last_position:
			_current.passes += 1
			_current.is_decided = false

		_current.last_position = position

		if _current.is_decided or length - position > fade:
			return

		if _current.passes + 1 < LOOP_PASSES.get(_current.file, 1):
			return

		_current.is_decided = true
	elif player.playing and length - position > fade:
		return

	var next_mood := _get_next_track_mood()
	var file := _next_file(next_mood)

	# The same loop comes next (alone in its playlist): it simply goes on
	if file == _current.file and _is_looping(player.stream):
		return

	_schedule(next_mood, file, 0.0, fade, fade, STRONG_BEAT_EVERY, false, false)


# The playlist the next track comes from. In space right after a drop, the undock tracks that are
# left come first.
func _get_next_track_mood() -> Mood:
	var undock_left: Array = _bags.get(Mood.UNDOCK, [])
	var is_undock_on := _current != null and _current.mood == Mood.UNDOCK

	if mood == Mood.SPACE and is_undock_on and not undock_left.is_empty():
		return Mood.UNDOCK

	return mood


func _is_looping(stream: AudioStream) -> bool:
	if stream is AudioStreamWAV:
		return (stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED

	if stream is AudioStreamOggVorbis:
		return (stream as AudioStreamOggVorbis).loop

	return false


func _remember_current() -> void:
	if _current == null or not RESUMED_MOODS.has(_current.mood):
		return

	var player := _current.player
	var position := player.get_playback_position()
	var is_near_end := player.stream.get_length() - position <= MIN_RESUME_LEFT

	if _is_looping(player.stream) or not is_near_end:
		_resume[_current.mood] = [_current.file, position]


# Shuffle bag: every file of the mood once, in a random order, then again.
# Ordered moods: every file once, in the listed order.
func _next_file(for_mood: Mood) -> String:
	var playlist: Array = PLAYLISTS.get(for_mood, [])

	if playlist.is_empty():
		return ""

	var bag: Array = _bags.get(for_mood, [])

	if bag.is_empty():
		bag = playlist.duplicate()

		if ORDERED_MOODS.has(for_mood):
			bag.reverse() # Taken from the back
		else:
			bag.shuffle()

			# The last file of the old order isn't the first of the new one
			if bag.size() > 1 and bag.back() == _last_file.get(for_mood, ""):
				bag.push_front(bag.pop_back())

	var file: String = bag.pop_back()
	_bags[for_mood] = bag
	_last_file[for_mood] = file
	return file


# Sets a change of track on the beat: it starts when the new track's next strong beat can land on
# one of the current track's grid points (every `beats` of its beats, from its first strong beat).
func _schedule(for_mood: Mood, file: String, from: float, fade_in: float, fade_out: float, beats: int, is_mood_change: bool, is_resumed: bool) -> void:
	var transition := Transition.new()
	transition.mood = for_mood
	transition.file = file
	transition.from = from
	transition.fade_in = fade_in
	transition.fade_out = fade_out
	transition.is_mood_change = is_mood_change
	transition.is_resumed = is_resumed
	transition.left = _get_sync_delay(file, from, beats)

	if transition.left <= 0.0:
		_launch(transition)
	else:
		_pending = transition


# s to wait so that the new track's strong beat falls on the current track's grid. 0: no wait
# (silence, or a current track without a steady beat).
func _get_sync_delay(file: String, from: float, beats: int) -> float:
	if _current == null or not TEMPOS.has(_current.file):
		return 0.0

	var tempo: Array = TEMPOS[_current.file]
	var period: float = 60.0 / tempo[0] * beats
	var position := _current.player.get_playback_position() + AudioServer.get_time_since_last_mix()
	var lead := _get_time_to_strong_beat(file, from)
	return fposmod(tempo[1] - position - lead, period)


# s from `from` to the track's next strong beat. 0 for a track without a steady beat.
func _get_time_to_strong_beat(file: String, from: float) -> float:
	if not TEMPOS.has(file):
		return 0.0

	var tempo: Array = TEMPOS[file]
	var period: float = 60.0 / tempo[0] * STRONG_BEAT_EVERY
	return fposmod(tempo[1] - from, period)


func _launch(transition: Transition) -> void:
	_pending = null

	if transition.is_mood_change:
		_remember_current()

	if transition.is_resumed:
		_resume.erase(transition.mood)

	# A frame can overshoot the beat: the new track starts that much further in, to stay on it
	var late := maxf(-transition.left, 0.0)
	_play(transition.mood, transition.file, transition.from + late, transition.fade_in, transition.fade_out)


# Fades every playing track out and the new one in. An empty file: fade to silence.
func _play(for_mood: Mood, file: String, from: float, fade_in: float, fade_out: float) -> void:
	for voice in _voices:
		voice.target = 0.0
		voice.fade_time = fade_out

	_current = null

	if for_mood == Mood.NONE or file == "":
		return

	var stream := load(TRACKS_PATH + file) as AudioStream

	if stream == null:
		push_warning("Music: can't load %s" % file)
		return

	var voice := Voice.new()
	voice.mood = for_mood
	voice.file = file
	voice.fade_time = fade_in
	voice.last_position = from
	voice.player = AudioStreamPlayer.new()
	voice.player.bus = BUS
	voice.player.stream = stream
	voice.player.volume_linear = 0.0
	add_child(voice.player)
	voice.player.play(from)

	_voices.append(voice)
	_current = voice


func _update_voices(step: float) -> void:
	for voice in _voices.duplicate():
		voice.level = move_toward(voice.level, voice.target, step / voice.fade_time)
		voice.player.volume_linear = sin(voice.level * PI / 2.0)

		if voice.target == 0.0 and voice.level == 0.0:
			voice.player.queue_free()
			_voices.erase(voice)

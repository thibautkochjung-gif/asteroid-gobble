class_name FacetFinder
extends SoftPoint

# A gem detector bolted on the hull. Every sweep_interval it looks for gem cells in the rocks and
# chunks within reach. While there are some, it beeps: slowly when the nearest is at the edge of
# its reach, quickly when it's close. Each rock it picks up gets a line in the terminal: roughly
# where it is (compass, north = up the screen) and which gem it holds. The same rock is reported
# again after repeat_time, if it's still in reach.
# It doesn't say where in the rock the gem sits, nor how big it is: that's the scanners' job.
# Only rocks loaded in the tree count. The field loads well past the screen (AsteroidField.load_margin),
# so reach stays under that.
# Tap the key to switch it off and on (the beeping gets old). Damaged: shorter reach. Broken: silent.

const FOOTPRINT: Rect2 = Rect2(0, -8, 12, 16)
const COMPASS: Array[String] = ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"] # From angle 0, clockwise (y points down)
const BEEP_RATE: int = 22050 # Hz
const BEEP_PITCH: float = 1760.0 # Hz
const BEEP_LENGTH: float = 0.08 # s
const BLINK_TIME: float = 0.15 # s the light stays on after a beep

@export var reach: float = 1500.0 # px (1 px = 1 m)
@export var sweep_interval: float = 0.5 # s between two looks around
@export var slow_beep: float = 2.4 # s between beeps, nearest gem at the edge of reach
@export var fast_beep: float = 0.45 # s between beeps, gem right next to the ship
@export var repeat_time: float = 30.0 # s before a rock already reported is reported again
@export var beep_volume_db: float = -10.0

@export_group("Look")
@export var dish_color: Color = Color(0.62, 0.6, 0.55)
@export var lens_color: Color = Color(0.85, 0.3, 0.55) # The gem-pink lens

static var _beep_stream: AudioStreamWAV

var is_on: bool = true

var _sweep_left: float = 0.0
var _beep_left: float = 0.0
var _blink_left: float = 0.0
var _nearest: float = INF # px to the nearest gem rock found by the last sweep. INF: none
var _count: int = 0 # Rocks with gems found by the last sweep
var _reported: Dictionary[Asteroid, float] = {} # Rock -> _time when it was last reported
var _time: float = 0.0
var _player: AudioStreamPlayer


func _init() -> void:
	footprint = FOOTPRINT
	dry_mass = 0.4
	can_jettison = false
	body_color = Color(0.3, 0.31, 0.34)


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.stream = _get_beep_stream()
	_player.bus = &"SFX"
	_player.volume_db = beep_volume_db
	add_child(_player)


func _process(delta: float) -> void:
	super(delta)

	if ship == null:
		return

	_time += delta

	if _blink_left > 0.0:
		_blink_left -= delta

		if _blink_left <= 0.0:
			queue_redraw()

	if not is_on or get_part_health().is_broken():
		return

	_sweep_left -= delta

	if _sweep_left <= 0.0:
		_sweep_left = sweep_interval
		_sweep()

	if _nearest == INF:
		return

	_beep_left -= delta

	if _beep_left <= 0.0:
		var closeness := clampf(_nearest / get_reach(), 0.0, 1.0)
		_beep_left = lerpf(fast_beep, slow_beep, closeness)
		_beep()


func get_reach() -> float:
	return reach * get_performance()


func get_status_text() -> String:
	if not is_on:
		return "Off"

	if _count == 0:
		return "Listening"

	return "%d gem rock%s in range" % [_count, "" if _count == 1 else "s"]


func get_controls_text() -> String:
	return "tap: on / off"


func is_engaged() -> bool:
	return is_on


# Nothing to aim: a tap switches it.
func has_tap_action() -> bool:
	return false


func _on_tap() -> void:
	is_on = not is_on
	_nearest = INF
	_count = 0
	_beep_left = 0.0
	_sweep_left = 0.0
	say("Facet finder on" if is_on else "Facet finder off")
	queue_redraw()


func _on_detached() -> void:
	_nearest = INF
	_count = 0
	_reported.clear()


# Looks for gems in the rocks within reach, reports the new ones.
func _sweep() -> void:
	var from := ship.global_position
	var range_px := get_reach()
	_nearest = INF
	_count = 0
	var seen: Dictionary[Asteroid, float] = {}

	for rock in Asteroid.find_near(get_tree(), from, range_px):
		# Gems already aboard (stowed in the hold, in a specimen room) or carried along don't count
		if not rock.has_gem_cells() or rock.is_queued_for_deletion() or rock.space_parent != null or ship.is_ancestor_of(rock):
			continue

		var offset := rock.get_global_center() - from
		var distance := maxf(0.0, offset.length() - rock.get_bound_radius() * 0.5)

		if distance > range_px:
			continue

		_count += 1
		_nearest = minf(_nearest, distance)

		var last: float = _reported.get(rock, -INF)
		seen[rock] = last

		if _time - last >= repeat_time:
			seen[rock] = _time
			say("%s, %s, ~%d m" % [_get_gem_name(rock), _get_compass(offset), _round_distance(offset.length())])

	_reported = seen # Rocks out of reach are forgotten: back in reach, they're reported again


func _beep() -> void:
	_player.play()
	_blink_left = BLINK_TIME
	queue_redraw()


static func _get_compass(offset: Vector2) -> String:
	var step := posmod(roundi(offset.angle() / (PI / 4.0)), COMPASS.size())
	return COMPASS[step]


# Rough on purpose: to 50 m, or 100 m past a kilometre.
static func _round_distance(distance: float) -> int:
	var step := 100.0 if distance >= 1000.0 else 50.0
	return maxi(roundi(distance / step) * roundi(step), roundi(step))


static func _get_gem_name(rock: Asteroid) -> String:
	var gem := rock.get_main_gem()

	if gem < 0:
		return "Gem"

	return CellMaterials.get_material(gem).display_name


# A short sine chirp with a quick fade in and out, made once.
static func _get_beep_stream() -> AudioStreamWAV:
	if _beep_stream != null:
		return _beep_stream

	var samples := roundi(BEEP_RATE * BEEP_LENGTH)
	var data := PackedByteArray()
	data.resize(samples * 2)

	for i in samples:
		var t := float(i) / BEEP_RATE
		var envelope := minf(1.0, minf(i / 60.0, (samples - i) / 400.0))
		var value := sin(TAU * BEEP_PITCH * t) * envelope * 0.6
		data.encode_s16(i * 2, roundi(value * 32767.0))

	_beep_stream = AudioStreamWAV.new()
	_beep_stream.format = AudioStreamWAV.FORMAT_16_BITS
	_beep_stream.mix_rate = BEEP_RATE
	_beep_stream.stereo = false
	_beep_stream.data = data
	return _beep_stream


# A small box with a dish facing out and a pink lens in its middle. The light flashes on each beep.
func _draw_module() -> void:
	_draw_plate(footprint, body_color)

	var inner := footprint.grow(-TEXEL)
	var dish := Rect2(inner.end.x - TEXEL * 2.0, inner.position.y + TEXEL, TEXEL * 2.0, inner.size.y - TEXEL * 2.0)
	draw_rect(dish, dish_color)
	draw_rect(Rect2(dish.position.x, dish.get_center().y - TEXEL, TEXEL, TEXEL * 2.0), lens_color)
	_draw_light(Vector2(inner.position.x + TEXEL, inner.position.y + TEXEL), is_on and _blink_left > 0.0)

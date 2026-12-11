class_name CoreReader
extends SoftPoint

# The Curator's core reader: a gilt tonearm on a turntable pivot, folded along the hull. It reads a
# wreck's data core where it floats (DataCore). Hold its key while the cockpit of a wreck (or the
# piece holding the core) is within reach: the arm swings out, its stylus on the core, and reads
# it in read_time. Move out of reach before it's done and the reading stops. A core can be read once.
# A rose light blinks while a core is within reach. Built into the Curator (NATIVE_ONLY).
# Damaged: slower reading. Broken: the key does nothing (SoftPoint).

const FOOTPRINT: Rect2 = Rect2(0, -8, 14, 16)
const CHAMPAGNE := Color("e3cf9f")
const CHAMPAGNE_DARK := Color("9c8a63")
const ROSE := Color("e9a07c")
const PLUM := Color("4a3560")

@export var reach: float = 180.0 # px from the pivot to the core
@export var read_time: float = 4.0 # s at full performance
@export var scan_interval: float = 0.25 # s between two looks for a core
@export var rest_direction: Vector2 = Vector2(0.75, 0.66) # Ship space: where the folded arm points (along the head's corner, on the Curator)
@export var arm_length: float = 32.0 # px, folded
@export var swing_speed: float = 6.0 # How fast the arm follows (1/s)

var _target: Asteroid # The body holding the nearest core within reach. Null: none
var _scan_left: float = 0.0
var _reading: bool = false
var _progress: float = 0.0 # 0..1
var _arm_angle: float = NAN # Local space. NAN until the first frame on a ship
var _arm_reach: float = 32.0
var _blink: float = 0.0
var _announced: Dictionary[WreckSalvage, bool] = {} # Wrecks whose core was said to be in reach


func _init() -> void:
	footprint = FOOTPRINT
	dry_mass = 0.5
	can_jettison = false
	body_color = PLUM
	light_on_color = ROSE


func _process(delta: float) -> void:
	super(delta)

	if ship == null:
		return

	_blink += delta
	_scan_left -= delta

	if _scan_left <= 0.0 and not _reading:
		_scan_left = scan_interval
		_find_target()

	_swing(delta)
	queue_redraw()


func get_status_text() -> String:
	if _reading:
		return "Reading %d%%" % roundi(_progress * 100.0)

	return "Core in reach" if _target != null else "No core in reach"


func get_controls_text() -> String:
	return "hold: read the core"


func is_engaged() -> bool:
	return _reading


# Nothing to aim: the key is held near a core.
func has_tap_action() -> bool:
	return false


func has_hold_action() -> bool:
	return _target != null


func _on_tap() -> void:
	say("Hold to read the core" if _target != null else "No data core in reach. Get close to a wreck's cockpit")


func _on_hold_started() -> void:
	if not _is_target_valid():
		return

	_reading = true
	_progress = 0.0
	say("Reading the %s's core" % DataCore.get_wreck_name(_target.salvage))


func _on_holding(delta: float) -> void:
	if not _reading:
		return

	if not _is_target_valid() or _get_core_distance(_target) > get_reach():
		_stop("Lost the core: out of reach")
		return

	_progress += delta * get_performance() / read_time

	if _progress >= 1.0:
		var text := DataCore.read(_target)
		_reading = false
		_progress = 0.0
		_target = null
		say(text)


func _on_hold_ended() -> void:
	if _reading:
		_stop("Reading stopped")


func _on_detached() -> void:
	_reading = false
	_target = null


func get_reach() -> float:
	return reach


func _stop(text: String) -> void:
	_reading = false
	_progress = 0.0
	say(text)


func _is_target_valid() -> bool:
	return is_instance_valid(_target) and not _target.is_queued_for_deletion() and DataCore.holds_core(_target)


func _get_pivot() -> Vector2:
	return global_position + get_outward() * TEXEL * 3.0


func _get_core_distance(rock: Asteroid) -> float:
	return _get_pivot().distance_to(DataCore.get_core_point(rock))


# The nearest core within reach, from the wrecks loaded around the ship. Not one carried aboard.
func _find_target() -> void:
	_target = null
	var best := INF

	for rock in Asteroid.find_near(get_tree(), _get_pivot(), get_reach() + 400.0):
		if rock.salvage == null or rock.is_queued_for_deletion() or rock.space_parent != null or ship.is_ancestor_of(rock):
			continue

		if not DataCore.holds_core(rock):
			continue

		var distance := _get_core_distance(rock)

		if distance <= get_reach() and distance < best:
			best = distance
			_target = rock

	if _target != null and not _announced.has(_target.salvage):
		_announced[_target.salvage] = true
		say("Data core in reach: hold to read")


# The arm follows the core while reading, and folds back along the hull otherwise.
func _swing(delta: float) -> void:
	var pivot := to_local(_get_pivot())
	var rest_global := ship.global_transform.basis_xform(rest_direction.normalized())
	var goal_angle := (to_local(_get_pivot() + rest_global) - pivot).angle()
	var goal_reach := arm_length

	if _reading and _is_target_valid():
		var core := to_local(DataCore.get_core_point(_target))
		goal_angle = (core - pivot).angle()
		goal_reach = maxf(arm_length, minf(core.distance_to(pivot) - 6.0, get_reach()))

	if is_nan(_arm_angle):
		_arm_angle = goal_angle

	var weight := 1.0 - exp(-swing_speed * delta)
	_arm_angle = lerp_angle(_arm_angle, goal_angle, weight)
	_arm_reach = lerpf(_arm_reach, goal_reach, weight)


# A plum plinth with a gilt turntable pivot, a counterweight, the arm, a headshell with a rose stylus.
func _draw_module() -> void:
	_draw_plate(footprint, body_color)
	var pivot := Vector2(TEXEL * 3.0, 0.0)
	var angle := 0.0 if is_nan(_arm_angle) else _arm_angle
	var along := Vector2.from_angle(angle)
	var side := along.orthogonal()
	var tip := pivot + along * _arm_reach

	# Counterweight behind the pivot
	draw_circle(pivot - along * 12.0, 5.0, outline_color)
	draw_circle(pivot - along * 12.0, 4.0, CHAMPAGNE_DARK)
	# The arm: a tapering gilt rod
	draw_colored_polygon(PackedVector2Array([pivot + side * 3.0, tip + side * 2.0, tip - side * 2.0, pivot - side * 3.0]), outline_color)
	draw_colored_polygon(PackedVector2Array([pivot + side * 2.0, tip + side * 1.0, tip - side * 1.0, pivot - side * 2.0]), CHAMPAGNE)
	draw_line(pivot, tip, CHAMPAGNE_DARK, 1.0)
	# Turntable pivot
	draw_circle(pivot, 8.0, outline_color)
	draw_circle(pivot, 7.0, CHAMPAGNE)
	draw_circle(pivot, 4.0, PLUM)
	draw_rect(Rect2(pivot - Vector2.ONE * TEXEL * 0.5, Vector2.ONE * TEXEL), ROSE)
	# Headshell and stylus
	var head := tip + along * 4.0
	draw_colored_polygon(PackedVector2Array([tip - side * 4.0, head - side * 4.0 + along * 4.0, head + side * 3.0 + along * 4.0, tip + side * 4.0]), CHAMPAGNE)
	draw_rect(Rect2(head + along * 6.0 - Vector2.ONE * TEXEL * 0.5, Vector2.ONE * TEXEL), ROSE)

	if _reading:
		var start := -PI * 0.5
		draw_arc(pivot, 11.0, start, start + TAU * _progress, 24, ROSE, 2.0)

		if is_instance_valid(_target):
			var core := to_local(DataCore.get_core_point(_target))
			var stylus := head + along * 6.0
			var pulse := 0.5 + 0.5 * sin(_blink * 12.0)
			draw_dashed_line(stylus, core, Color(ROSE, 0.4 + 0.4 * pulse), 1.0, 4.0)

	var blinking := _target != null and fmod(_blink, 1.0) < 0.5
	_draw_light(Vector2(footprint.end.x - TEXEL * 2.0, footprint.position.y + TEXEL * 2.0), blinking or _reading)

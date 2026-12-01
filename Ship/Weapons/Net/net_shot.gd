class_name NetShot
extends Node2D

# A net in flight, fired by a NetLauncher. It flies on (it keeps the ship's velocity from the
# launch), opening from closed_width to the launcher's full width over open_time.
# Every frame, any free rock touching the band it swept since the last frame gets caught, and so
# does any free rock touching a rock it already carries (a carried rock must never plough through
# the field ahead of the net).
#
# The net has momentum, and that decides what it does with a catch:
# - the net weighs net_mass. A caught rock joins it in a perfectly inelastic catch: the net and its
#   load slow down, the rock speeds up. A pebble barely slows it, a chunk the size of the hold
#   slows it a lot;
# - the net is spent when its speed relative to its catch falls under stall_ratio of the launch
#   speed. A rock that would take it under that line in one go is too heavy to carry: the net
#   snags on it instead. The mesh stretches and soaks up the net's momentum, so the rock isn't
#   pushed at all, and the net closes around it (and whatever it carried) at once;
# - a spent net (lots of small rocks, or one heavy one) closes on its own;
# - the cable brakes the net over the last brake_distance before max range, so the catch stops
#   with the cable instead of snapping it. Pressing fire mid-flight locks the winch: the net
#   closes, and the catch loses its speed away from the ship.
# The winch brake soaks up that momentum: the cable doesn't pull the ship in flight.

signal closed(bundle: NetBundle) # null: came back empty

enum CloseReason { RANGE, PLAYER, SPENT, SNAGGED }

const CATCH_MARGIN: float = 4.0 # px. A rock this close to the net's line (or to a carried rock) counts as touched
const HOLD_GAIN: float = 10.0 # 1/s. How hard a carried rock is pulled back to its place in the net
const MAX_HOLD_CORRECTION: float = 200.0 # px/s. Caps that pull, so a rock knocked far off doesn't fling
const MAX_TRAVEL_RATIO: float = 3.0 # The net closes after flying this many times max_range, whatever happens (a ship chasing its own net)
const MIN_SAG: float = 6.0 # px. The rope's sag at full speed
const MAX_SAG: float = 22.0 # px. Its sag once spent: it hangs over its catch

@export var closed_width: float = 20.0
@export var open_time: float = 0.6
@export var rope_color: Color = Color(0.83, 0.64, 0.16)
@export var weight_color: Color = Color(0.31, 0.3, 0.31)

var launcher: NetLauncher # Set before adding to the tree: the cable's ship end
var velocity: Vector2 = Vector2.ZERO
var full_width: float = 400.0
var max_range: float = 450.0
var launch_speed: float = 300.0 # px/s, relative to the ship. The reference for stall_ratio
var net_mass: float = 4.0
var stall_ratio: float = 0.25
var brake_distance: float = 80.0 # px before max_range

var caught: Array[Asteroid] = []
var close_reason: CloseReason = CloseReason.RANGE

var _load_mass: float = 0.0 # Mass of the caught rocks
var _drift_momentum: Vector2 = Vector2.ZERO # Their momentum before they were caught
var _travelled: float = 0.0
var _age: float = 0.0
var _held_offsets: Dictionary = {} # Asteroid -> Vector2, its centre relative to the net when caught
var _last_left: Vector2
var _last_right: Vector2
var _is_done: bool = false
var _is_braking: bool = false # In the last brake_distance: the slowdown is the winch's, not the catch's


func _ready() -> void:
	z_index = 2
	_update_ends()


func _physics_process(delta: float) -> void:
	if _is_done:
		return

	if not is_instance_valid(launcher):
		queue_free()
		return

	_age += delta
	var step := velocity * delta
	global_position += step
	_travelled += step.length()

	var previous_left := _last_left
	var previous_right := _last_right
	_update_ends()
	_catch_in(PackedVector2Array([previous_left, previous_right, _last_right, _last_left]))

	if _is_done:
		return

	_catch_touching_load()

	if _is_done:
		return

	if _brake_on_cable(delta):
		_close(CloseReason.RANGE)
		return

	if _is_spent():
		_close(CloseReason.SPENT)
		return

	if _travelled >= max_range * MAX_TRAVEL_RATIO:
		_close(CloseReason.RANGE)
		return

	_carry_caught()
	queue_redraw()


func get_width() -> float:
	return lerpf(closed_width, full_width, clampf(_age / open_time, 0.0, 1.0))


# Closes now, on whatever it holds. The launcher calls it when the player presses fire mid-flight.
func close_now() -> void:
	if not _is_done:
		_close(CloseReason.PLAYER)


# 1 at launch speed relative to the catch (or with no catch yet), 0 once it's stopped on it.
func get_speed_ratio() -> float:
	if _load_mass <= 0.0 or launch_speed <= 0.0:
		return 1.0

	var drift := _drift_momentum / _load_mass
	return clampf((velocity - drift).length() / launch_speed, 0.0, 1.0)


func _update_ends() -> void:
	var side := velocity.normalized().orthogonal() * get_width() * 0.5
	_last_left = global_position - side
	_last_right = global_position + side


# --- Catching


func _catch_in(band: PackedVector2Array) -> void:
	var center := global_position
	var reach := get_width() * 0.5 + velocity.length() * 0.05 + CATCH_MARGIN

	for rock in Asteroid.find_near(get_tree(), center, reach):
		if not _is_free(rock):
			continue

		var on_line := Geometry2D.get_closest_point_to_segment(rock.get_global_center(), _last_left, _last_right)
		var surface := rock.get_closest_point(on_line)
		var is_touched := surface.distance_to(Geometry2D.get_closest_point_to_segment(surface, _last_left, _last_right)) <= CATCH_MARGIN

		if is_touched or Geometry2D.is_point_in_polygon(surface, band):
			_take(rock)

			if _is_done:
				return


# Carried rocks ride ahead of the line (the line meets a rock's back). Whatever they bump into is
# in the net too, by the same rules: otherwise a carried rock would shove the field at net speed.
func _catch_touching_load() -> void:
	for item in caught.duplicate(): # Untyped: a caught rock may have been freed (ground, cut away)
		if not is_instance_valid(item):
			continue

		var carried := item as Asteroid

		if not _is_carriable(carried):
			continue

		var carried_center := carried.get_global_center()
		var reach := carried.get_bound_radius() + CATCH_MARGIN

		for rock in Asteroid.find_near(get_tree(), carried_center, reach):
			if not _is_free(rock):
				continue

			# Closest points both ways: good enough for lumpy rocks, and cheap
			var near_rock := rock.get_closest_point(carried_center)
			var near_carried := carried.get_closest_point(near_rock)

			if near_rock.distance_to(near_carried) <= CATCH_MARGIN:
				_take(rock)

				if _is_done:
					return


func _is_free(rock: Asteroid) -> bool:
	return not rock.freeze and not caught.has(rock) and not rock.cells.is_empty()


# A perfectly inelastic catch, unless the rock is too heavy to carry: then the net snags on it.
func _take(rock: Asteroid) -> void:
	caught.append(rock)
	_held_offsets[rock] = rock.get_global_center() - global_position

	var moving_mass := net_mass + _load_mass
	var new_velocity := (velocity * moving_mass + rock.linear_velocity * rock.mass) / (moving_mass + rock.mass)
	var new_drift := (_drift_momentum + rock.linear_velocity * rock.mass) / (_load_mass + rock.mass)
	var would_stall := (new_velocity - new_drift).length() < launch_speed * stall_ratio
	var is_heavy := would_stall and rock.mass > net_mass

	_load_mass += rock.mass
	_drift_momentum += rock.linear_velocity * rock.mass

	if is_heavy:
		# The mesh stretches over it and soaks up the net's momentum: the rock isn't pushed
		velocity = rock.linear_velocity
		_close(CloseReason.SNAGGED)
		return

	velocity = new_velocity


func _is_spent() -> bool:
	return _load_mass > 0.0 and not _is_braking and get_speed_ratio() < stall_ratio


# Keeps every caught rock at its place in the net, moving with it. Bumps can knock a rock off its
# place: it gets pulled back, rather than snapped.
func _carry_caught() -> void:
	for rock in caught:
		if not is_instance_valid(rock) or not _is_carriable(rock):
			continue

		var goal: Vector2 = global_position + _held_offsets[rock]
		var correction := ((goal - rock.get_global_center()) * HOLD_GAIN).limit_length(MAX_HOLD_CORRECTION)
		rock.linear_velocity = velocity + correction


# Check is_instance_valid() before calling: a freed rock can't be passed as an Asteroid.
func _is_carriable(rock: Asteroid) -> bool:
	return not rock.cells.is_empty() and not rock.freeze and rock.is_in_group(Asteroid.GROUP)


# --- Cable


# Over the last brake_distance, the winch brakes the net's speed away from the ship, so it comes
# to rest at max_range (constant deceleration). Returns true once the cable has run out.
func _brake_on_cable(delta: float) -> bool:
	var anchor := launcher.muzzle.global_position
	var out := global_position - anchor
	var length := out.length()

	if length >= max_range:
		_stop_on_cable()
		return true

	var brake_start := max_range - brake_distance
	_is_braking = length >= brake_start and brake_distance > 0.0

	if not _is_braking:
		return false

	var direction := out / length
	var anchor_velocity := launcher.get_ship_velocity_at(anchor)
	var outward := (velocity - anchor_velocity).dot(direction)
	var deceleration := launch_speed * launch_speed / (2.0 * brake_distance)
	var allowed := sqrt(2.0 * deceleration * (max_range - length))

	if outward > allowed:
		velocity -= direction * minf(outward - allowed, deceleration * delta * 2.0)

	return false


# The winch locks: the net keeps its motion, minus any speed away from the ship.
func _stop_on_cable() -> void:
	var anchor := launcher.muzzle.global_position
	var direction := (global_position - anchor).normalized()
	var outward := (velocity - launcher.get_ship_velocity_at(anchor)).dot(direction)

	if outward > 0.0:
		velocity -= direction * outward


# --- Closing


func _close(reason: CloseReason) -> void:
	_is_done = true
	close_reason = reason

	if reason == CloseReason.PLAYER and is_instance_valid(launcher):
		_stop_on_cable()

	var alive: Array[Asteroid] = []

	for rock in caught:
		if is_instance_valid(rock) and _is_carriable(rock):
			rock.linear_velocity = velocity
			alive.append(rock)

	var bundle: NetBundle = null

	if not alive.is_empty():
		bundle = NetBundle.wrap(alive, alive[0].get_parent() as Node2D, _get_global_edge())

	closed.emit(bundle)
	queue_free()


# --- Look


# The net's rope as it flies, local: a sag between the two weights. It sags more as it slows down,
# so a spent net hangs over its catch.
func _get_edge() -> PackedVector2Array:
	var heading := velocity.normalized() if velocity.length() > 1.0 else Vector2.RIGHT.rotated(rotation)
	var side := heading.orthogonal() * get_width() * 0.5
	var sag := -heading * lerpf(MAX_SAG, MIN_SAG, get_speed_ratio())
	var edge := PackedVector2Array()

	for i in 9:
		var t := i / 8.0
		edge.append((-side).lerp(side, t) + sag * sin(t * PI))

	return edge


func _get_global_edge() -> PackedVector2Array:
	var edge := PackedVector2Array()

	for point in _get_edge():
		edge.append(global_position + point)

	return edge


# The net's leading edge: a sagging rope between two weights, and a mesh trailing behind it.
func _draw() -> void:
	var edge := _get_edge()
	var back := -velocity.normalized() * 10.0
	var left := edge[0]
	var right := edge[edge.size() - 1]

	for i in range(0, 9, 2):
		draw_line(edge[i], back * 1.6, Color(rope_color, 0.5), 1.0)

	draw_polyline(edge, rope_color, 1.5)

	for end in [left, right]:
		draw_rect(Rect2(end - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), weight_color)

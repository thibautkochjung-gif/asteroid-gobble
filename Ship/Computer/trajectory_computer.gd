class_name TrajectoryComputer
extends Node2D

# Collision warning, for computers with can_predict_trajectory. ShipComputer creates this node in
# its _ready(); the settings live on the ComputerModule.
#
# The path is the coasting path: where the ship goes if the player lets go now (current speed and
# spin, no thrust). Without damping, the centre of mass goes in a straight line and the hull turns
# around it. Rocks and the mothership coast too, each with its own speed and spin.
#
# Finding the first contact, for each body near the path:
# 1. Bounding circles (the ship's around its centre of mass, the rock's from get_bound_radius())
#    give the time window in which the two can touch at all. Most rocks stop here.
# 2. Inside the window, the ship's shapes are tested at short time steps. Each test happens in the
#    body's current frame: the ship is placed where it will be, seen from where the body will be.
#    So the physics engine tests the body's real shapes, as they are now.
# 3. Between the last clear step and the first overlap, a few halvings find the contact time.
# 4. At that time, get_rest_info() gives the contact point and normal, so the closing speed, then
#    the energy of the hit with ShipDamage's formula. Lever arms are left out, which makes the
#    estimate a little pessimistic.
#
# The path turns red, with a warning, when the first contact would take at least
# module.warn_hull_share of the hull. A gentler contact ends the path quietly (past a contact, the
# path means nothing). Shield shapes (DeflectorProw) never warn; arm tools are left out, as in
# ShipDamage. Bodies already touching the ship are ignored: resting on a rock while drilling.
#
# Slow motion: when a damaging hit is closer than module.slow_motion_trigger game seconds, the whole
# game slows to module.slow_motion_scale (Engine.time_scale). It speeds back up once the path is
# clear or after slow_motion_max_time real seconds, then waits slow_motion_cooldown real seconds.
# Settings sets Engine.time_scale to the player's game speed; this node slows it further and puts it
# back to that speed (Settings.get_base_time_scale()) when the game is paused, when the node leaves
# the tree and when the computer can't predict.


# A body coasting: its transform now, its centre of mass, its speed and spin.
class Motion:
	var now: Transform2D
	var center: Vector2
	var velocity: Vector2
	var spin: float


	func _init(start: Transform2D, mass_center: Vector2, linear: Vector2, angular: float) -> void:
		now = start
		center = mass_center
		velocity = linear
		spin = angular


	# The transform after `time` seconds: turned around the centre of mass, then moved.
	func at(time: float) -> Transform2D:
		var moved := now
		moved.origin -= center
		moved = Transform2D(spin * time, Vector2.ZERO) * moved
		moved.origin += center + velocity * time
		return moved


	# Velocity of the body's material at a world point, `time` seconds from now (spin included).
	func velocity_at(point: Vector2, time: float) -> Vector2:
		var offset := point - center - velocity * time
		return velocity + Vector2(-spin * offset.y, spin * offset.x)


const UPDATE_EVERY: int = 2 # Physics frames between two predictions
const MAX_QUERY_RESULTS: int = 32
const BISECT_STEPS: int = 6
const MAX_STEPS: int = 100 # Shape tests per body, at most
const STEP_DISTANCE: float = 12.0 # px of relative motion between two shape tests
const MIN_STEP: float = 1.0 / 120.0 # s
const MAX_STEP: float = 0.25 # s
const ROCK_MARGIN: float = 300.0 # px. Rocks this far from the path are checked too: they move
const CIRCLE_PADDING: float = 8.0 # px added to the bounding circles
const NO_WINDOW := Vector2(-1.0, -1.0)
const CLEAR_FACTOR: float = 1.25 # Slow motion ends when the hit is this many times farther than the trigger
const SLOW_IN_RATE: float = 4.0 # time_scale change per real second, slowing down
const SLOW_OUT_RATE: float = 2.0 # Same, speeding back up
const WARNING_REPEAT: float = 3.0 # Real s between two "collision course" lines in the terminal

const MIN_DRAW_SPEED: float = 5.0 # px/s. Slower, and with nothing ahead, the path isn't drawn
const LINE_WIDTH: float = 2.0 # Screen px
const DASH_LENGTH: float = 10.0 # Screen px
const FONT_SIZE: int = 14
const SAFE_COLOR := Color(0.55, 0.85, 1.0, 0.35)
const CONTACT_COLOR := Color(0.95, 0.8, 0.35, 0.8)
const DANGER_COLOR := Color(1.0, 0.12, 0.08)
const GHOST_ALPHA: float = 0.3

var ship: RigidBody2D
var computer: ShipComputer
var damage: ShipDamage # Optional: without it, no hit is damaging

var _frame: int = 0
var _has_path: bool = false
var _path_end := Vector2.ZERO # World point where the centre of mass is at the end of the path
var _hit: Dictionary = {} # The first contact (see _measure), or empty
var _shapes: Array[Shape2D] = [] # The ship's shapes checked for contacts
var _shape_transforms: Array[Transform2D] = [] # Each relative to the ship's body
var _shape_shields: Array[bool] = []
var _ship_radius: float = 0.0 # px, from the centre of mass to the farthest shape corner
var _mothership_radii: Dictionary[int, float] = {} # Instance id -> bounding radius around its origin
var _query := PhysicsShapeQueryParameters2D.new()
var _is_slow: bool = false
var _slow_time: float = 0.0 # Real s in the current slow motion
var _cooldown: float = 0.0 # Real s
var _warning_wait: float = 0.0 # Real s
var _was_damaging: bool = false
var _has_slowed: bool = false # Engine.time_scale was changed here and isn't back to 1 yet
var _last_ticks: int = 0


func _ready() -> void:
	assert(ship != null and computer != null, "TrajectoryComputer: ShipComputer must set ship and computer")

	top_level = true
	z_as_relative = false
	z_index = 100
	process_mode = Node.PROCESS_MODE_ALWAYS # Runs while paused, to give the game its normal speed back
	_last_ticks = Time.get_ticks_usec()


func _exit_tree() -> void:
	_restore_time_scale()


func _physics_process(_delta: float) -> void:
	var real_delta := _get_real_delta()

	if get_tree().paused:
		_restore_time_scale()
		return

	if not _can_predict():
		_clear()
		queue_redraw()
		return

	_frame += 1

	if _frame % UPDATE_EVERY == 0:
		_predict()

	_update_warning(real_delta)
	_update_slow_motion(real_delta)
	queue_redraw()


# Real time since the last call: Engine.time_scale doesn't touch it.
func _get_real_delta() -> float:
	var ticks := Time.get_ticks_usec()
	var real_delta := minf((ticks - _last_ticks) / 1000000.0, 0.1)
	_last_ticks = ticks
	return real_delta


func _can_predict() -> bool:
	if computer.module == null or not computer.module.can_predict_trajectory:
		return false

	if ship.freeze or not ship.is_inside_tree():
		return false

	return damage == null or not damage.is_destroyed


func _clear() -> void:
	_has_path = false
	_hit = {}
	_was_damaging = false
	_is_slow = false
	_restore_time_scale()


# Only undoes this node's own change: other code (the _tools/ tests) may set the time scale too.
# Back to the player's game speed (Settings), not always to 1.
func _restore_time_scale() -> void:
	if _has_slowed:
		Engine.time_scale = Settings.get_base_time_scale()
		_has_slowed = false


# --- Prediction


func _predict() -> void:
	var state := PhysicsServer2D.body_get_direct_state(ship.get_rid())

	if state == null:
		_has_path = false
		return

	var horizon := computer.module.trajectory_horizon
	var center := ship.global_position + state.center_of_mass
	var ship_motion := Motion.new(ship.global_transform, center, ship.linear_velocity, ship.angular_velocity)
	_gather_ship_shapes(center)

	_query.collision_mask = ship.collision_mask
	_query.exclude = [ship.get_rid()]

	_hit = {}
	var first_time := horizon

	for candidate in _get_candidates(ship_motion, horizon):
		var hit := _find_contact(candidate, ship_motion, first_time)

		if not hit.is_empty():
			_hit = hit
			first_time = hit.time

	_has_path = true
	_path_end = center + ship_motion.velocity * horizon if _hit.is_empty() else _hit.center


func _gather_ship_shapes(center: Vector2) -> void:
	_shapes.clear()
	_shape_transforms.clear()
	_shape_shields.clear()
	_ship_radius = 0.0

	for owner_id in ship.get_shape_owners():
		if ship.is_shape_owner_disabled(owner_id):
			continue

		var shape_owner := ship.shape_owner_get_owner(owner_id)

		# Arm tools are made to touch rock (see ShipDamage)
		if shape_owner is RobotArm:
			continue

		var is_shield := shape_owner.has_method(&"absorb_impact")
		var local := ship.shape_owner_get_transform(owner_id)

		for i in ship.shape_owner_get_shape_count(owner_id):
			var shape := ship.shape_owner_get_shape(owner_id, i)
			_shapes.append(shape)
			_shape_transforms.append(local)
			_shape_shields.append(is_shield)
			_ship_radius = maxf(_ship_radius, _get_reach(shape, ship.global_transform * local, center))


# Farthest corner of the shape's bounding rectangle from a point.
func _get_reach(shape: Shape2D, shape_transform: Transform2D, point: Vector2) -> float:
	var rect := shape.get_rect()
	var reach := 0.0

	for corner in [rect.position, rect.position + Vector2(rect.size.x, 0.0), rect.end, rect.position + Vector2(0.0, rect.size.y)]:
		reach = maxf(reach, (shape_transform * corner).distance_to(point))

	return reach


# Bodies that may cross the path: rocks near it (Asteroid.find_near) and the motherships.
# Each: { "rid", "motion", "mass" (INF = can't be pushed), "bound_center", "bound_radius" }
func _get_candidates(ship_motion: Motion, horizon: float) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	var middle := ship_motion.center + ship_motion.velocity * horizon * 0.5
	var reach := ship_motion.velocity.length() * horizon * 0.5 + _ship_radius + ROCK_MARGIN

	for rock in Asteroid.find_near(get_tree(), middle, reach):
		# Bolted to the ship or held by a buoy: it rides along
		if rock.freeze:
			continue

		var state := PhysicsServer2D.body_get_direct_state(rock.get_rid())

		if state == null:
			continue

		var motion := Motion.new(rock.global_transform, rock.global_position + state.center_of_mass, rock.linear_velocity, rock.angular_velocity)
		candidates.append({ "rid": rock.get_rid(), "motion": motion, "mass": rock.mass, "bound_center": rock.get_global_center(), "bound_radius": rock.get_bound_radius() })

	for node in get_tree().get_nodes_in_group(Mothership.GROUP):
		var mothership := node as Mothership

		if mothership == null:
			continue

		var motion := Motion.new(mothership.global_transform, mothership.global_position, mothership.cruise_velocity, 0.0)
		candidates.append({ "rid": mothership.get_rid(), "motion": motion, "mass": INF, "bound_center": mothership.global_position, "bound_radius": _get_mothership_radius(mothership) })

	return candidates


# The mothership's shapes never change: measured once.
func _get_mothership_radius(mothership: Mothership) -> float:
	var id := mothership.get_instance_id()

	if _mothership_radii.has(id):
		return _mothership_radii[id]

	var radius := 0.0

	for owner_id in mothership.get_shape_owners():
		var local := mothership.shape_owner_get_transform(owner_id)

		for i in mothership.shape_owner_get_shape_count(owner_id):
			radius = maxf(radius, _get_reach(mothership.shape_owner_get_shape(owner_id, i), local, Vector2.ZERO))

	_mothership_radii[id] = radius
	return radius


# The first contact with this body before `before` (s), or empty.
func _find_contact(candidate: Dictionary, ship_motion: Motion, before: float) -> Dictionary:
	var window := _get_window(candidate, ship_motion, before)

	if window == NO_WINDOW:
		return {}

	# Already touching: resting or scraping, not a hit to come
	if window.x == 0.0 and _overlap(candidate, ship_motion, 0.0) >= 0:
		return {}

	var step := _get_step(candidate, ship_motion)
	step = maxf(step, (window.y - window.x) / MAX_STEPS)
	var clear_time := window.x
	var time := window.x

	while time < window.y:
		time = minf(time + step, window.y)

		if _overlap(candidate, ship_motion, time) >= 0:
			return _measure(candidate, ship_motion, clear_time, time)

		clear_time = time

	return {}


# When the two bounding circles overlap, within 0..horizon: Vector2(start, end) or NO_WINDOW.
func _get_window(candidate: Dictionary, ship_motion: Motion, horizon: float) -> Vector2:
	var motion: Motion = candidate.motion
	var offset: Vector2 = candidate.bound_center - ship_motion.center
	var drift := motion.velocity - ship_motion.velocity
	var reach: float = candidate.bound_radius + _ship_radius + CIRCLE_PADDING
	var a := drift.length_squared()
	var b := 2.0 * offset.dot(drift)
	var c := offset.length_squared() - reach * reach

	if a < 0.0001:
		return Vector2(0.0, horizon) if c <= 0.0 else NO_WINDOW

	var discriminant := b * b - 4.0 * a * c

	if discriminant < 0.0:
		return NO_WINDOW

	var root := sqrt(discriminant)
	var start := maxf((-b - root) / (2.0 * a), 0.0)
	var end := minf((-b + root) / (2.0 * a), horizon)

	if start > end:
		return NO_WINDOW

	return Vector2(start, end)


# Time between two shape tests: about STEP_DISTANCE of relative motion, spin included.
func _get_step(candidate: Dictionary, ship_motion: Motion) -> float:
	var motion: Motion = candidate.motion
	var bound_radius: float = candidate.bound_radius
	var speed := (motion.velocity - ship_motion.velocity).length()
	speed += _ship_radius * absf(ship_motion.spin) + bound_radius * absf(motion.spin)
	return clampf(STEP_DISTANCE / maxf(speed, 1.0), MIN_STEP, MAX_STEP)


# Where the ship will be at `time`, seen from where the body will be, in the body's frame now.
func _get_view(candidate: Dictionary, ship_motion: Motion, time: float) -> Transform2D:
	var motion: Motion = candidate.motion
	return motion.now * motion.at(time).affine_inverse() * ship_motion.at(time)


# Index of a ship shape touching the body at `time` (hull shapes before shields), or -1.
func _overlap(candidate: Dictionary, ship_motion: Motion, time: float) -> int:
	var view := _get_view(candidate, ship_motion, time)
	var space := get_world_2d().direct_space_state
	var found := -1

	for i in _shapes.size():
		_query.shape = _shapes[i]
		_query.transform = view * _shape_transforms[i]

		for result in space.intersect_shape(_query, MAX_QUERY_RESULTS):
			if result.rid == candidate.rid:
				if not _shape_shields[i]:
					return i

				found = i
				break

	return found


# Narrows the contact down between clear_time and hit_time, then measures the hit.
# { "time", "center" (ship's centre of mass), "transform" (ship), "point", "hull_share", "is_damaging" }
func _measure(candidate: Dictionary, ship_motion: Motion, clear_time: float, hit_time: float) -> Dictionary:
	var motion: Motion = candidate.motion
	var low := clear_time
	var high := hit_time
	var shape_index := _overlap(candidate, ship_motion, high)

	for _i in BISECT_STEPS:
		var middle := (low + high) * 0.5
		var index := _overlap(candidate, ship_motion, middle)

		if index >= 0:
			high = middle
			shape_index = index
		else:
			low = middle

	var to_world := motion.at(high) * motion.now.affine_inverse()
	var contact := _get_contact(candidate.rid, shape_index, _get_view(candidate, ship_motion, high))
	var point := ship_motion.center + ship_motion.velocity * high
	var normal := Vector2.ZERO

	if not contact.is_empty():
		point = to_world * contact.point
		normal = to_world.basis_xform(contact.normal).normalized()

	var relative := ship_motion.velocity_at(point, high) - motion.velocity_at(point, high)
	var closing := absf(relative.dot(normal)) if normal != Vector2.ZERO else relative.length()
	var hull_share := _get_hull_share(closing, candidate.mass)
	var is_damaging := not _shape_shields[shape_index] and hull_share >= computer.module.warn_hull_share

	return {
		"time": high,
		"center": ship_motion.center + ship_motion.velocity * high,
		"transform": ship_motion.at(high),
		"point": point,
		"hull_share": hull_share,
		"is_damaging": is_damaging,
	}


# Contact point and normal (the body's surface, pointing at the ship) in the body's frame now.
# The other bodies under the shape are excluded, so the answer is about this body. Empty if none.
func _get_contact(rid: RID, shape_index: int, view: Transform2D) -> Dictionary:
	var space := get_world_2d().direct_space_state
	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = _shapes[shape_index]
	params.transform = view * _shape_transforms[shape_index]
	params.collision_mask = ship.collision_mask
	var exclude: Array[RID] = [ship.get_rid()]

	for result in space.intersect_shape(params, MAX_QUERY_RESULTS):
		if result.rid != rid and not exclude.has(result.rid):
			exclude.append(result.rid)

	params.exclude = exclude
	var info := space.get_rest_info(params)

	if info.is_empty() or info.rid != rid:
		return {}

	return info


# Share of the hull a hit at this closing speed would take: E = 1/2 * mu * v^2, as in ShipDamage.
func _get_hull_share(closing: float, other_mass: float) -> float:
	if damage == null or damage.max_hull <= 0.0:
		return 0.0

	var inverse_mass := 1.0 / ship.mass

	if other_mass < INF:
		inverse_mass += 1.0 / other_mass

	var energy := 0.5 / inverse_mass * closing * closing
	return energy / damage.max_hull


# --- Warning and slow motion


func _get_danger_time() -> float:
	if _hit.is_empty() or not _hit.is_damaging:
		return INF

	return _hit.time


func _update_warning(real_delta: float) -> void:
	_warning_wait = maxf(_warning_wait - real_delta, 0.0)
	var is_damaging := _get_danger_time() < INF

	if is_damaging and not _was_damaging and _warning_wait <= 0.0:
		computer.message.emit("Computer: collision course")
		_warning_wait = WARNING_REPEAT

	_was_damaging = is_damaging


func _update_slow_motion(real_delta: float) -> void:
	var module := computer.module
	var danger_time := _get_danger_time()
	_cooldown = maxf(_cooldown - real_delta, 0.0)

	if _is_slow:
		_slow_time += real_delta
		var is_clear := danger_time > module.slow_motion_trigger * CLEAR_FACTOR

		if is_clear or _slow_time >= module.slow_motion_max_time:
			_is_slow = false
			_cooldown = module.slow_motion_cooldown
	elif danger_time <= module.slow_motion_trigger and _cooldown <= 0.0:
		_is_slow = true
		_slow_time = 0.0
		computer.message.emit("Computer: IMPACT ALERT")

	if not _is_slow and not _has_slowed:
		return

	var base := Settings.get_base_time_scale()
	var target := module.slow_motion_scale * base if _is_slow else base
	var rate := SLOW_IN_RATE if _is_slow else SLOW_OUT_RATE
	Engine.time_scale = move_toward(Engine.time_scale, target, rate * real_delta)
	_has_slowed = not is_equal_approx(Engine.time_scale, base)


# --- Drawing (world space: this node is top level)


func _draw() -> void:
	if not _has_path:
		return

	var state := PhysicsServer2D.body_get_direct_state(ship.get_rid())

	if state == null:
		return

	var zoom := get_viewport().get_canvas_transform().get_scale().x
	var width := LINE_WIDTH / zoom
	var dash := DASH_LENGTH / zoom
	var center := ship.global_position + state.center_of_mass

	if _hit.is_empty():
		if ship.linear_velocity.length() >= MIN_DRAW_SPEED:
			draw_dashed_line(center, _path_end, SAFE_COLOR, width, dash)

		return

	if not _hit.is_damaging:
		draw_dashed_line(center, _path_end, SAFE_COLOR, width, dash)
		draw_circle(_hit.point, 3.0 / zoom, CONTACT_COLOR)
		return

	var pulse := 0.7 + 0.3 * sin(Time.get_ticks_msec() * 0.012)
	var color := Color(DANGER_COLOR, pulse)
	draw_line(center, _path_end, color, width * 1.5)
	_draw_ghost(_hit.transform, Color(DANGER_COLOR, GHOST_ALPHA * pulse))
	_draw_cross(_hit.point, 6.0 / zoom, color, width)
	# Above the ship, not at the impact: the cockpit may cover the impact, never the ship
	_draw_label(center + Vector2(0.0, -_ship_radius - 12.0 / zoom), _get_warning_text(), color, zoom)
	draw_set_transform_matrix(Transform2D.IDENTITY)


# The ship's shapes where the hit happens.
func _draw_ghost(ship_transform: Transform2D, color: Color) -> void:
	for i in _shapes.size():
		draw_set_transform_matrix(ship_transform * _shape_transforms[i])
		_shapes[i].draw(get_canvas_item(), color)

	draw_set_transform_matrix(Transform2D.IDENTITY)


func _draw_cross(point: Vector2, size: float, color: Color, width: float) -> void:
	draw_line(point + Vector2(-size, -size), point + Vector2(size, size), color, width)
	draw_line(point + Vector2(-size, size), point + Vector2(size, -size), color, width)


# Text at a constant size on screen, centred on `point` (baseline).
func _draw_label(point: Vector2, text: String, color: Color, zoom: float) -> void:
	var font := ThemeDB.fallback_font
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	draw_set_transform(point, 0.0, Vector2.ONE / zoom)
	var origin := Vector2(-text_width * 0.5, 0.0)
	draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, 4, Color.BLACK)
	draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, color)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _get_warning_text() -> String:
	var hull_share: float = _hit.hull_share
	var damage_text := "LETHAL" if hull_share >= 1.0 else "~%d%% HULL" % ceili(hull_share * 100.0)
	return "IMPACT %.1f s  %s" % [_hit.time, damage_text]

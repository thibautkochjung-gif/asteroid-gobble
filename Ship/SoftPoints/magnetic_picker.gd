class_name MagneticPicker
extends SoftPoint

# The Kestrel Harrier's built-in picker, at the tip of its starboard blade. Hold the key: a long,
# narrow magnetic cone opens toward the mouse (within aim_arc_degrees of the mount's axis), and
# every loose chunk with metal in it (CellMaterials.VALUABLE_ORES: iron, cobalt, gold, platinum)
# is pulled to the gather point, gather_distance ahead of the tip along the mount's axis.
# Rock, ice and gems don't answer the magnet.
# A chunk that has arrived (at the point, or stopped against the clump already there, and slow
# relative to the ship) is locked: it keeps its place relative to the ship, turns with it and
# follows it, for as long as the key is down. A locked chunk's place keeps easing toward the
# point (compact_speed), never more than compact_lead ahead of where the chunk really is: chunks
# blocked by their neighbours stay put, and the clump packs into a ball instead of a string. Fly somewhere, kill your speed, let go: the clump
# stays there, apart from the debris, ready to be picked up: on release, every locked chunk is left
# with exactly the ship's velocity at its place.
# What the cone caught stays held while the key is down, even out of the cone, until it drifts
# past max_range * release_margin.
# Chunks bigger than max_cells are too heavy to bother with. Newton both ways: every force on a
# chunk is applied to the ship the other way, at the tip, so a clump weighs on the ship.

@export_group("Magnet")
@export var max_range: float = 520.0 # px from the tip
@export var cone_degrees: float = 24.0 # Full width
@export var aim_arc_degrees: float = 80.0 # Whole arc the cone can be turned in, centred on the mount's axis
@export var aim_speed_degrees: float = 220.0
@export var force: float = 12.0 # mass * px/s², on each chunk on its way in. A one-cell chunk weighs 0.1
@export var max_cells: int = 60 # Bigger chunks are left alone
@export var max_total_share: float = 3.0 # With many chunks on their way in, their total stays under this many single pulls
@export var release_margin: float = 1.2 # Held chunks farther than this times max_range are let go

@export_group("Gathering")
@export var gather_distance: float = 40.0 # px ahead of the tip, along the mount's axis
@export var gather_speed: float = 70.0 # px/s toward the gather point, relative to the ship
@export var guide_gain: float = 3.0 # 1/s. How hard it corrects a chunk's speed on its way in
@export var lock_reach: float = 6.0 # px from the gather point, or from a locked chunk, where a slow chunk locks
@export var lock_speed: float = 8.0 # px/s relative to the ship: slower than this, it can lock
@export var lock_gain: float = 10.0 # 1/s. How fast a locked chunk is brought back to its place
@export var lock_stiffness: float = 30.0 # 1/s. How fast a locked chunk's speed is matched to the wanted one
@export var max_lock_force: float = 60.0 # mass * px/s², per locked chunk. Bounded, or a big clump would shake the ship apart
@export var compact_speed: float = 12.0 # px/s a locked chunk's place moves toward the gather point
@export var compact_lead: float = 1.5 # px the place may get ahead of the chunk

@export_group("Look")
@export var magnet_color: Color = Color(0.95, 0.6, 0.25)
@export var coil_color: Color = Color(0.83, 0.64, 0.16)
@export var cone_alpha: float = 0.1

var is_pulling: bool = false
var caught: Array[Asteroid] = [] # In the cone this frame
var held: Array[Asteroid] = [] # Everything it pulls: caught once, kept while the key is down

var _aim: float = 0.0 # rad, from the mount's axis
var _locked: Dictionary[Asteroid, Vector2] = {} # Locked chunk -> its centre, in the ship's space
var _time: float = 0.0
var _locked_centers := PackedVector2Array() # This step: each locked chunk's global centre (_is_ready_to_lock)
var _locked_radii := PackedFloat64Array() # and its bound radius, in the same order


func get_controls_text() -> String:
	return "hold: gather metal"


func get_status_text() -> String:
	if not is_pulling or held.is_empty():
		return ""

	return "%d locked, %d coming" % [_locked.size(), held.size() - _locked.size()]


func is_engaged() -> bool:
	return is_pulling


func get_locked_count() -> int:
	return _locked.size()


# Where the clump forms, in global coordinates.
func get_gather_point() -> Vector2:
	return get_tip() + get_outward() * gather_distance


# Nothing to aim: the key only gathers (hold).
func has_tap_action() -> bool:
	return false


func has_hold_action() -> bool:
	return true


func _on_tap() -> void:
	say("Hold to gather metal")


func _on_hold_started() -> void:
	is_pulling = true


# Letting go: the clump is left moving exactly like the ship, so it stays together; chunks on
# their way in keep the speed they have.
func _on_hold_ended() -> void:
	if ship != null:
		for key in _locked.keys(): # Untyped: a freed chunk can't be read as an Asteroid
			if is_instance_valid(key):
				var chunk: Asteroid = key
				chunk.linear_velocity = get_ship_velocity_at(chunk.get_global_center())
				chunk.angular_velocity = ship.angular_velocity

	is_pulling = false
	caught.clear()
	held.clear()
	_locked.clear()
	queue_redraw()


func _on_detached() -> void:
	_on_hold_ended()


func _physics_process(delta: float) -> void:
	if not is_pulling or ship == null:
		return

	_time += delta
	_turn_toward_mouse(delta)
	caught = _find_in_cone()
	var is_held := {} # Untyped: held can still hold a chunk freed since the last step

	for key in held:
		is_held[key] = true

	for chunk in caught:
		if not is_held.has(chunk):
			is_held[chunk] = true
			held.append(chunk)

	_prune_held()
	queue_redraw()

	var strength := get_performance() # Damaged: weaker pull, looser lock

	if strength <= 0.0 or held.is_empty():
		return

	var coming := held.size() - _locked.size()
	var share := minf(1.0, max_total_share / maxf(1.0, coming))
	_measure_locked()

	for chunk in held:
		if _locked.has(chunk):
			_compact(chunk, delta)
			_hold_in_place(chunk, strength)
		elif _is_ready_to_lock(chunk):
			var center := chunk.get_global_center()
			_locked[chunk] = ship.to_local(center)
			_locked_centers.append(center) # Chunks later in this step can lock against it
			_locked_radii.append(chunk.get_bound_radius())
			_hold_in_place(chunk, strength)
		else:
			_steer(chunk, get_gather_point(), gather_speed, force * strength * share)


# --- Aim


func _turn_toward_mouse(delta: float) -> void:
	var to_mouse := to_local(get_global_mouse_position())
	var half_arc := deg_to_rad(aim_arc_degrees) * 0.5
	var target := clampf(to_mouse.angle(), -half_arc, half_arc)
	_aim = rotate_toward(_aim, target, deg_to_rad(aim_speed_degrees) * delta)


func get_cone_direction() -> Vector2:
	return global_transform.basis_xform(Vector2.from_angle(_aim)).normalized()


# --- Targeting


func _find_in_cone() -> Array[Asteroid]:
	var found: Array[Asteroid] = []
	var from := get_tip()
	var forward := get_cone_direction()
	var half := deg_to_rad(cone_degrees) * 0.5

	for rock in Asteroid.find_near(get_tree(), from + forward * max_range * 0.5, max_range * 0.5):
		if rock.freeze or rock.cells.size() > max_cells or not _has_metal(rock):
			continue

		var offset := rock.get_global_center() - from
		var distance := offset.length()
		var radius := rock.get_bound_radius()

		if distance - radius > max_range:
			continue

		var widening := asin(minf(radius / distance, 1.0)) if distance > 0.0 else PI

		if absf(forward.angle_to(offset)) - widening <= half:
			found.append(rock)

	return found


static func _has_metal(rock: Asteroid) -> bool:
	for id in rock.cells.values():
		if CellMaterials.VALUABLE_ORES.has(id):
			return true

	return false


# Lets go of chunks that are gone or aboard (the hangar takes them out of the asteroid group), or
# that drifted too far.
func _prune_held() -> void:
	var tip := get_tip()
	var still_held: Array[Asteroid] = []

	for key in held: # A freed chunk is still in the array: check it before anything else
		if not is_instance_valid(key):
			continue

		var chunk: Asteroid = key

		if chunk.freeze or not chunk.is_in_group(Asteroid.GROUP):
			continue

		if chunk.get_global_center().distance_to(tip) > max_range * release_margin:
			continue

		still_held.append(chunk)

	held = still_held
	var is_held := {}

	for chunk in held:
		is_held[chunk] = true

	for key in _locked.keys(): # Untyped: a freed chunk can't be read as an Asteroid
		if not is_instance_valid(key) or not is_held.has(key):
			_locked.erase(key)


# Slow relative to the ship, and at the gather point or against a chunk already locked (within
# lock_reach of its edge).
func _is_ready_to_lock(chunk: Asteroid) -> bool:
	var center := chunk.get_global_center()
	var relative := chunk.linear_velocity - get_ship_velocity_at(center)

	if relative.length() > lock_speed:
		return false

	var radius := chunk.get_bound_radius()

	if center.distance_to(get_gather_point()) <= lock_reach + radius:
		return true

	for i in _locked_centers.size():
		if center.distance_to(_locked_centers[i]) - radius - _locked_radii[i] <= lock_reach:
			return true

	return false


# The locked chunks' centres and radii, once per step: every chunk on its way in is checked
# against all of them, and a big clump holds dozens.
func _measure_locked() -> void:
	_locked_centers.clear()
	_locked_radii.clear()

	for other in _locked:
		if is_instance_valid(other):
			_locked_centers.append(other.get_global_center())
			_locked_radii.append(other.get_bound_radius())


# --- Forces


# On its way in: brings the chunk's speed, relative to the ship, toward the speed that takes it to
# goal. Capped by the magnet's force. The ship gets the opposite force, at the tip.
func _steer(chunk: Asteroid, goal: Vector2, speed: float, amount: float) -> void:
	var center := chunk.get_global_center()
	var to_goal := goal - center
	var wanted := to_goal.normalized() * minf(speed, to_goal.length() * 1.5)
	var correction := get_ship_velocity_at(center) + wanted - chunk.linear_velocity
	_apply(chunk, (correction * guide_gain * chunk.mass).limit_length(amount))


# Moves a locked chunk's place a little toward the gather point, unless the chunk is held back.
func _compact(chunk: Asteroid, delta: float) -> void:
	var place := _locked[chunk]
	var actual := ship.to_local(chunk.get_global_center())
	var toward := ship.to_local(get_gather_point()) - place

	if toward.length() <= compact_lead:
		return

	var moved := place + toward.normalized() * compact_speed * delta
	_locked[chunk] = actual + (moved - actual).limit_length(compact_lead)


# Locked: a stiff spring that keeps the chunk at its place in the ship's space, moving and turning
# with the ship, up to max_lock_force. That force goes back on the ship too, so the clump's weight
# is felt. (Matching the speed in a single step overshot: a big clump made the ship spin out.)
func _hold_in_place(chunk: Asteroid, strength: float) -> void:
	var center := chunk.get_global_center()
	var target := ship.to_global(_locked[chunk])
	var wanted := get_ship_velocity_at(target) + (target - center) * lock_gain
	var correction := wanted - chunk.linear_velocity
	var pull := (correction * chunk.mass * lock_stiffness).limit_length(max_lock_force * strength)
	_apply(chunk, pull)
	chunk.angular_velocity = ship.angular_velocity


func _apply(chunk: Asteroid, pull: Vector2) -> void:
	chunk.apply_central_force(pull)
	ship.apply_force(-pull, get_tip() - ship.global_position)


# --- Look


func _draw_module() -> void:
	# A short emitter nub on the blade's picker head, coils lit while pulling
	_draw_plate(footprint, body_color)
	var lit := magnet_color if is_pulling else coil_color.darkened(0.3)

	for i in 2:
		var x := footprint.position.x + TEXEL * (1.0 + i * 1.5)
		draw_rect(Rect2(x, footprint.position.y + TEXEL, TEXEL, footprint.size.y - TEXEL * 2.0), lit)

	if not is_pulling:
		return

	_draw_cone()
	_draw_gather_point()

	for chunk in held:
		if is_instance_valid(chunk) and not _locked.has(chunk):
			_draw_lock(chunk)


func _draw_cone() -> void:
	var tip := Vector2(footprint.end.x, footprint.get_center().y)
	var half := deg_to_rad(cone_degrees) * 0.5
	var steps := 10

	for i in steps:
		var near := max_range * i / steps
		var far := max_range * (i + 1) / steps
		var shade := magnet_color
		shade.a = cone_alpha * (1.0 - float(i) / steps)
		draw_colored_polygon(PackedVector2Array([
			tip + Vector2.from_angle(_aim - half) * near,
			tip + Vector2.from_angle(_aim - half) * far,
			tip + Vector2.from_angle(_aim + half) * far,
			tip + Vector2.from_angle(_aim + half) * near,
		]), shade)

	# Field lines travelling in toward the tip
	var spacing := max_range / 6.0
	var travel := spacing - fmod(_time * 120.0, spacing)

	for i in 6:
		var distance := travel + i * spacing
		var line := magnet_color
		line.a = 0.45 * (1.0 - distance / max_range)
		draw_arc(tip, distance, _aim - half * 0.9, _aim + half * 0.9, 6, line, 1.0)


# A ring where the clump forms, brighter with each locked chunk.
func _draw_gather_point() -> void:
	var point := to_local(get_gather_point())
	var ring := magnet_color
	ring.a = 0.35 + minf(_locked.size() * 0.05, 0.4)
	draw_arc(point, 8.0, 0.0, TAU, 20, ring, 1.0)
	draw_rect(Rect2(point - Vector2(1, 1), Vector2(2, 2)), ring)


func _draw_lock(chunk: Asteroid) -> void:
	var end := to_local(chunk.get_global_center())
	var line := magnet_color
	line.a = 0.5
	draw_dashed_line(Vector2(footprint.end.x, footprint.get_center().y), end, line, 1.0, 4.0)
	draw_rect(Rect2(end - Vector2(3, 3), Vector2(6, 6)), line, false, 1.0)

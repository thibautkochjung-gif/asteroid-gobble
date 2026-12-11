class_name NpcPilot
extends Node2D

# The pilot of a crewed ship met in the field (encounters). The ship itself is a wreck body that's
# still whole and still crewed: an Asteroid built by WreckSalvage from a real hull (lit condition,
# no lights yet). Every tool works on it as on a wreck: the laser and the drill cut it, projectiles
# and the exhaust chew it, the net and the tractor catch it. This node, a child of that body,
# steers it, shoots (NpcGun) and keeps its health.
#
# Health (0..100) falls with the cells the ship loses (CELL_LOSS_WEIGHT) and with hard knocks:
# velocity jumps the pilot's own thrust doesn't explain (rams, rocks). At give_up_health the pilot
# says so once (gave_up); at EJECT_HEALTH, or when eject() is called, the pilot punches out in an
# EscapePod and the hull becomes an ordinary lit wreck in the field, lights blinking, free to salvage.
#
# Flying: the body's local +x is the ship's nose (like the player's hulls). The main engine pushes
# along +x; the other directions get the weaker RCS share. Turning uses torque from the body's
# inertia, so it works for any hull. Rocks ahead are steered around, roughly.
#
# Mining: fit_mining_tools() bolts two real drills (Drill, is_npc_tool) near the nose, one on each
# side. While the pilot holds station by its mining_rock and isn't hostile, they run: they bite
# chunks off the rock exactly like the player's drill.

signal gave_up # Health reached give_up_health
signal ejected
signal hurt # Lost cells or took a knock

enum Mode { HOLD, GOTO, ORBIT, FLEE, DRIFT }

const GROUP: StringName = &"npc_pilots"
const META_KEY: StringName = &"npc_pilot" # On the body, so the radar and the comms find the pilot
const CELL_LOSS_WEIGHT: float = 2.5 # Health lost per share of cells lost, x100: 10 % of the cells = 25 health
const KNOCK_THRESHOLD: float = 25.0 # px/s of unexplained velocity change before it counts as a knock
const KNOCK_DAMAGE: float = 0.0035 # Health per (px/s)² of knock. A 120 px/s jolt: 25 health
const EJECT_HEALTH: float = 25.0
const RCS_SHARE: float = 0.4 # Thrust off the nose's axis, as a share of the main engine
const AVOID_LOOKAHEAD: float = 1.6 # s of travel checked for rocks ahead
const AVOID_MARGIN: float = 60.0 # px kept between the hull and a rock
const DRILL_SCENE_PATH: String = "res://Ship/Weapons/drill.tscn"
const TOOL_SETBACK: float = 8.0 # px behind the nose: where the drills' shoulders sit
const TOOL_SPREAD: float = 0.55 # Share of the hull's half-width each drill sits off the centreline

var callsign: String = "Miner"
var body: Asteroid
var health: float = 100.0
var give_up_health: float = 60.0
var mode: Mode = Mode.HOLD
var target_point: Vector2 = Vector2.ZERO # GOTO, HOLD: where to be (global)
var face_point: Variant = null # Vector2: what the nose points at while holding. Null: keep the heading
var target_body: Node2D # ORBIT: who to circle and point the nose at. FLEE: who to run from
var orbit_radius: float = 380.0
var thrust_accel: float = 75.0 # px/s², main engine
var max_speed: float = 240.0
var max_turn_speed: float = 1.4 # rad/s
var turn_accel: float = 2.5 # rad/s²
var has_fuel: bool = true # False: the engines are dead (a stranded ship drifts)
var is_hostile: bool = false # Shown on the radar and the HAIL marker
var mining_rock: Asteroid # While holding next to it, the drills work it (see "Mining" above)
var tools: Array[Drill] = []
var gun: NpcGun
var despawn_distance: float = 0.0 # > 0: the ship vanishes once this far from the player and off screen
var is_ejected: bool = false

var _start_cells: int = 0
var _knocks: float = 0.0
var _last_velocity: Vector2 = Vector2.ZERO
var _last_accel: Vector2 = Vector2.ZERO # Global, what the engines pushed last step
var _thrust_local: Vector2 = Vector2.ZERO # Engine use, -1..1 per axis, for the flames
var _engine_point: Vector2 = Vector2.ZERO # Local: middle of the hull's tail
var _hull_half: Vector2 = Vector2.ZERO # Local half-extents of the hull
var _has_given_up: bool = false
var _flicker: float = 0.0


# A crewed ship of hull `hull_id` at `at` (global), heading `heading` (rad), under `parent`.
# Chunks cut off it go to `field`. Null if the hull has no wreck template.
static func spawn(parent: Node, field: Node, at: Vector2, heading: float, hull_id: StringName, seed_value: int) -> NpcPilot:
	var made := WreckSalvage.create(hull_id, seed_value, WreckSalvage.Condition.LIT, 1.0)

	if made.is_empty():
		return null

	var salvage: WreckSalvage = made.salvage
	var rock := salvage.make_body(made.cells)
	rock.is_live = false # Plasma cells only pop on a wreck, not on a ship someone is flying
	rock.space_parent = field
	rock.rotation = heading
	parent.add_child(rock)
	rock.global_position = at
	rock.global_position += at - rock.get_global_center() # Centre the hull on `at`
	rock.can_sleep = false
	rock.angular_damp = 0.0
	rock.linear_damp = 0.0

	var pilot := NpcPilot.new()
	pilot.name = "Pilot"
	pilot.body = rock
	rock.set_meta(META_KEY, pilot)
	rock.add_child(pilot)
	return pilot


static func of(node: Node) -> NpcPilot:
	if node == null or not node.has_meta(META_KEY):
		return null

	var pilot: Variant = node.get_meta(META_KEY)
	return pilot as NpcPilot if is_instance_valid(pilot) else null


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 1
	_start_cells = maxi(1, body.cells.size())
	_last_velocity = body.linear_velocity
	target_point = body.get_global_center()
	_measure_hull()


func get_center() -> Vector2:
	return body.get_global_center()


# Where the gun's slugs leave, in global space: just ahead of the nose.
func get_muzzle() -> Vector2:
	return body.to_global(body.get_local_center() + Vector2(_hull_half.x + 6.0, 0.0))


# Half the hull's length or width, whichever is bigger (px).
func get_size_radius() -> float:
	return maxf(_hull_half.x, _hull_half.y)


func get_health_ratio() -> float:
	return health / 100.0


func set_mode(new_mode: Mode, point: Vector2 = Vector2.ZERO, other: Node2D = null) -> void:
	mode = new_mode
	target_point = point
	target_body = other

	if mode != Mode.HOLD:
		mining_rock = null


# Punches out: the pod flies off, the hull is a wreck from now on.
func eject() -> void:
	if is_ejected:
		return

	is_ejected = true
	is_hostile = false
	has_fuel = false

	if gun != null:
		gun.queue_free()
		gun = null

	var field := body.space_parent if is_instance_valid(body.space_parent) else body.get_parent()
	var away := Vector2.from_angle(randf_range(-PI, PI))
	EscapePod.launch(field, get_center(), body.linear_velocity + away * 60.0)

	body.remove_meta(META_KEY)

	if field != body.get_parent():
		body.reparent(field) # The field saves wrecks for beacons: this one is a wreck now

	body.is_live = true
	body.salvage.add_lights(body)
	ejected.emit()
	queue_free()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(body) or body.cells.is_empty():
		queue_free()
		return

	_update_health(delta)

	if is_ejected:
		return

	if health <= EJECT_HEALTH:
		eject()
		return

	if not _has_given_up and health <= give_up_health:
		_has_given_up = true
		gave_up.emit()

	_steer(delta)
	_run_tools()
	_check_despawn()
	_flicker += delta
	queue_redraw()


# --- Health


func _update_health(_delta: float) -> void:
	var velocity := body.linear_velocity
	var expected := _last_velocity + _last_accel * get_physics_process_delta_time()
	var jolt := (velocity - expected).length()
	_last_velocity = velocity
	var before := health

	if jolt > KNOCK_THRESHOLD:
		_knocks += KNOCK_DAMAGE * jolt * jolt

	var lost_share := 1.0 - float(body.cells.size()) / _start_cells
	health = clampf(100.0 - lost_share * CELL_LOSS_WEIGHT * 100.0 - _knocks, 0.0, 100.0)

	if health < before - 0.01:
		hurt.emit()


# --- Flying


func _steer(delta: float) -> void:
	_last_accel = Vector2.ZERO
	_thrust_local = Vector2.ZERO

	var state := PhysicsServer2D.body_get_direct_state(body.get_rid())

	if state == null:
		return

	var wanted: Variant = _get_wanted_velocity()
	var center := get_center()

	if wanted != null:
		wanted = (wanted as Vector2) + _get_avoidance(center)
		wanted = (wanted as Vector2).limit_length(max_speed)

	var face := _get_face_direction(wanted)

	if has_fuel and face != Vector2.ZERO:
		_turn_toward(face.angle(), state, delta)

	if not has_fuel or wanted == null:
		return

	var change := (wanted as Vector2) - body.linear_velocity

	if change.length() < 2.0:
		return

	var local := change.rotated(-body.rotation)
	var accel_local := local * 2.0
	accel_local.x = clampf(accel_local.x, -thrust_accel * RCS_SHARE, thrust_accel)
	accel_local.y = clampf(accel_local.y, -thrust_accel * RCS_SHARE, thrust_accel * RCS_SHARE)
	var accel := accel_local.rotated(body.rotation)
	body.apply_central_force(accel * body.mass)
	_last_accel = accel
	_thrust_local = Vector2(accel_local.x / thrust_accel, accel_local.y / (thrust_accel * RCS_SHARE))


# Velocity the pilot wants this step, null: no wish (drift).
func _get_wanted_velocity() -> Variant:
	var center := get_center()

	match mode:
		Mode.HOLD, Mode.GOTO:
			var to_target := target_point - center
			var distance := to_target.length()

			if distance < 8.0:
				return Vector2.ZERO

			# Arrive: as fast as can still stop in time.
			var speed := minf(max_speed, sqrt(2.0 * thrust_accel * RCS_SHARE * distance) * 0.9)
			return to_target / distance * speed
		Mode.ORBIT:
			if not is_instance_valid(target_body):
				return Vector2.ZERO

			var other := _get_target_center()
			var from_other := center - other
			var distance := maxf(from_other.length(), 1.0)
			var radial := from_other / distance
			var tangent := radial.orthogonal()
			var other_velocity := (target_body as RigidBody2D).linear_velocity if target_body is RigidBody2D else Vector2.ZERO
			var correction := radial * clampf((orbit_radius - distance) * 0.8, -max_speed, max_speed)
			return other_velocity + tangent * 90.0 + correction
		Mode.FLEE:
			var away := Vector2.from_angle(body.rotation)

			if is_instance_valid(target_body):
				away = (center - _get_target_center()).normalized()

			return away * max_speed

	return null


func _get_face_direction(wanted: Variant) -> Vector2:
	var center := get_center()

	match mode:
		Mode.ORBIT:
			if is_instance_valid(target_body):
				return (_get_target_center() - center).normalized()
		Mode.HOLD:
			if face_point != null:
				return ((face_point as Vector2) - center).normalized()

			return Vector2.ZERO

	if wanted == null:
		return Vector2.ZERO

	var change := (wanted as Vector2) - body.linear_velocity

	if change.length() > 25.0:
		return change.normalized() # Point the main engine where the push is needed

	return Vector2.ZERO


func _turn_toward(angle: float, state: PhysicsDirectBodyState2D, _delta: float) -> void:
	var difference := wrapf(angle - body.rotation, -PI, PI)
	var wanted_spin := clampf(difference * 2.0, -max_turn_speed, max_turn_speed)
	var spin_change := clampf((wanted_spin - body.angular_velocity) * 4.0, -turn_accel, turn_accel)

	if state.inverse_inertia > 0.0:
		body.apply_torque(spin_change / state.inverse_inertia)


# Rocks in the way: a push sideways from each one near the path ahead.
func _get_avoidance(center: Vector2) -> Vector2:
	var velocity := body.linear_velocity
	var ahead := center + velocity * AVOID_LOOKAHEAD
	var reach := _hull_half.length() + AVOID_MARGIN
	var push := Vector2.ZERO

	for rock in Asteroid.find_near(get_tree(), (center + ahead) * 0.5, center.distance_to(ahead) * 0.5 + reach):
		if rock == body or rock == mining_rock or rock.cells.size() < 20:
			continue

		var rock_center := rock.get_global_center()
		var closest := Geometry2D.get_closest_point_to_segment(rock_center, center, ahead)
		var gap := closest.distance_to(rock_center) - rock.get_bound_radius() - reach

		if gap >= 0.0:
			continue

		var side := (closest - rock_center)

		if side.length() < 1.0:
			side = velocity.orthogonal()

		push += side.normalized() * minf(-gap, 120.0) * 1.5

	return push


func _get_target_center() -> Vector2:
	if target_body is Asteroid:
		return (target_body as Asteroid).get_global_center()

	return target_body.global_position


# --- Mining


# Two drills near the nose, one each side. Call once, after spawn().
func fit_mining_tools() -> void:
	var scene: PackedScene = load(DRILL_SCENE_PATH)
	var center := body.get_local_center()

	for side in [-1.0, 1.0]:
		var drill: Drill = scene.instantiate()
		drill.name = "Drill%s" % ("Port" if side < 0.0 else "Starboard")
		drill.weapon_type = HardpointWeapon.Type.DRILL
		drill.ship = body
		drill.is_npc_tool = true
		drill.position = center + Vector2(_hull_half.x - TOOL_SETBACK, _hull_half.y * TOOL_SPREAD * side)
		add_child(drill)
		tools.append(drill)


# How far the nose sticks out ahead of the hull's centre (px).
func get_nose_length() -> float:
	return _hull_half.x


func _run_tools() -> void:
	var is_mining := mode == Mode.HOLD and not is_hostile and is_instance_valid(mining_rock) and not mining_rock.cells.is_empty()

	for drill in tools:
		if is_instance_valid(drill):
			drill.is_running = is_mining


func _check_despawn() -> void:
	if despawn_distance <= 0.0 or is_hostile:
		return

	var ship := EncounterDirector.find_player_ship(get_tree())

	if ship == null:
		return

	if get_center().distance_to(ship.global_position) < despawn_distance:
		return

	if Encounter.is_on_screen(get_viewport(), get_center(), -_hull_half.length()):
		return

	body.queue_free()


# --- Look


func _measure_hull() -> void:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)

	for cell in body.cells:
		var point := (Vector2(cell) + Vector2(0.5, 0.5)) * body.cell_size
		low = low.min(point)
		high = high.max(point)

	_hull_half = (high - low) * 0.5
	var tail := Vector2.ZERO
	var count := 0

	for cell in body.cells:
		var point := (Vector2(cell) + Vector2(0.5, 0.5)) * body.cell_size

		if point.x <= low.x + body.cell_size * 2.0:
			tail += point
			count += 1

	_engine_point = tail / maxi(count, 1)


func _draw() -> void:
	var center := body.get_local_center()
	var flick := 0.8 + 0.2 * sin(_flicker * 40.0)

	if _thrust_local.x > 0.05:
		var length := 26.0 * _thrust_local.x * flick
		var width := clampf(_hull_half.y * 0.5, 5.0, 14.0)
		var tail := _engine_point - Vector2(2.0, 0.0)
		draw_colored_polygon(PackedVector2Array([tail + Vector2(0.0, -width), tail + Vector2(-length, 0.0), tail + Vector2(0.0, width)]), Color(1.0, 0.55, 0.15, 0.8))
		draw_colored_polygon(PackedVector2Array([tail + Vector2(0.0, -width * 0.5), tail + Vector2(-length * 0.6, 0.0), tail + Vector2(0.0, width * 0.5)]), Color(1.0, 0.95, 0.6, 0.9))

	_draw_puff(_thrust_local.x < -0.05, center + Vector2(_hull_half.x, 0.0), Vector2.RIGHT, -_thrust_local.x)
	_draw_puff(_thrust_local.y > 0.05, center + Vector2(0.0, -_hull_half.y), Vector2.UP, _thrust_local.y)
	_draw_puff(_thrust_local.y < -0.05, center + Vector2(0.0, _hull_half.y), Vector2.DOWN, -_thrust_local.y)


func _draw_puff(is_on: bool, at: Vector2, out: Vector2, strength: float) -> void:
	if not is_on:
		return

	var length := 10.0 * clampf(strength, 0.0, 1.0)
	draw_line(at, at + out * length, Color(0.9, 0.95, 1.0, 0.6), 3.0)

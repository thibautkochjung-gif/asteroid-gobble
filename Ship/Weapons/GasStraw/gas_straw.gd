class_name GasStraw
extends HardpointWeapon

# A straw on an articulated arm (RobotArm, like the drill's) that drains gas pockets without opening
# them. The fire button turns it on or off.
# While on, it looks for a straight line from the shoulder that touches a rock within the arm's reach
# (and that the arm can follow without going through the hull), then goes on through the rock and
# meets a pocket the player knows of (scanned, probed, or hissing: Asteroid.is_pocket_known) within
# needle_reach of the surface. Of all those lines (scan_directions around the shoulder), the one
# with the least rock to bore through wins. The arm swings to it at the length that line needs,
# kept short of the rock on the way (a long arm would sweep it away), then reaches out along it and
# presses the nozzle on the rock; the needle goes on
# along the same line, so it points right at the pocket. Pressed there, the
# needle bores in (tap_time, or longer for a deep pocket: bore_speed) and seals itself in the hole, then the straw drains the pocket into the
# gas bladders (flow_rate). The pocket stays sealed: the rock keeps a hollow once it's empty.
# Losing contact (the ship drifts, the rock turns away) pulls the needle out: the pocket is still
# sealed, and the next tap starts over. A pocket opened meanwhile (a cut) is lost to the straw.
# Needs a gas bladder room: without one, or with every bladder full, it stops and says so.
# While it looks for a spot (SEEKING), it checks the lines again every retarget_interval: a pocket
# that turns up shallower (a scan, the ship moving) takes over if it's retarget_margin less deep
# than the current one. Once the needle is in, it keeps its pocket.
# Grip: with the needle in (TAPPING, DRAINING), the arm stops pushing and the rock is held to the
# nozzle. Each physics step, impulses at the nozzle take away a share of the slip between rock and
# ship there (grip_damping), and pull the rock back if it drifts more than grip_slack off the nozzle
# (never toward the head: the collision would kick them apart). The impulses are sized with each
# body's mass and inertia at that point, so the grip stays stable however far the nozzle is from
# the ship's centre: a spring force (SoftLink) shook itself loose there. Rock and ship move
# together, though the rock can still turn on the nozzle. If they slip past grip_break_speed (a
# hard knock), the needle comes out.

enum Stage { SEEKING, TAPPING, DRAINING }

@export_group("Straw")
@export var flow_rate: float = 2.0 # Units per second
@export var needle_reach: float = 200.0 # px of rock between where the nozzle touches and the pocket, at most (50 cells)
@export var tap_time: float = 1.2 # s to bore the needle in and seal it, at least
@export var bore_speed: float = 100.0 # px/s. A deep pocket takes longer to reach than tap_time
@export var contact_tolerance: float = 3.0 # px between the nozzle and the rock that still counts as contact
@export var search_margin: float = 24.0 # px beyond the arm's reach + the needle
@export var retarget_interval: float = 0.3
@export var scan_directions: int = 180 # Lines tested around the shoulder (180 = every 2°)
@export var align_degrees: float = 4.0 # The arm taps only this close to the chosen line
@export var swing_clearance: float = 6.0 # px the tip keeps off the rock while it swings
@export var retarget_margin: float = 12.0 # px. A new pocket must be this much less deep to take over (no flip-flopping between two)

@export_group("Grip")
@export var grip_damping: float = 20.0 # 1/s. How fast the slip at the nozzle dies out (20: about a quarter each step at 60 Hz)
@export var grip_pull_rate: float = 10.0 # 1/s. Drifted off the nozzle: pulled back at this many times the gap per second
@export var grip_break_speed: float = 45.0 # px/s of slip at the nozzle that tears the needle out
@export var grip_slack: float = 1.5 # px the rock may move off the nozzle before the rope pulls

@export_group("Look")
@export var nozzle_color: Color = Color(0.62, 0.6, 0.56)
@export var collar_color: Color = Color(0.35, 0.55, 0.62)
@export var needle_color: Color = Color(0.84, 0.82, 0.77)
@export var outline_color: Color = Color(0.06, 0.055, 0.07)

var is_running: bool = false
var stage: Stage = Stage.SEEKING
var target: Asteroid
var pocket: Array[Vector2i] = [] # The pocket being worked on, in the target's cells
var target_cell: Vector2i # The pocket cell the needle's line meets first

var _target_angle: float = 0.0
var _retarget_timer: float = 0.0
var _tap: float = 0.0 # 0..1, how far the needle is in
var _needle_length: float = 0.0 # px, drawn
var _needle_goal: float = 0.0 # px from the nozzle to the pocket
var _drained: float = 0.0 # Units taken from the current pocket, for the message
var _flow_phase: float = 0.0
var _warned: bool = false # "No pocket in reach" said once per switch-on
var _grip: BodyAnchor # Where the nozzle sits on the rock, while the needle is in
var _line_contact: float = 0.0 # px from the shoulder to the rock along the chosen line

@onready var arm: RobotArm = $Arm
@onready var sparks: CPUParticles2D = $Sparks


func _init() -> void:
	toughness = 2.0 # Same arm as the drill


func _ready() -> void:
	arm.setup(ship)


func _process(_delta: float) -> void:
	if Input.is_action_just_pressed(fire_action):
		_switch(not is_running)

	queue_redraw()


func get_button_title() -> String:
	return "%s %s" % [get_part_name().to_upper(), "ON" if is_running else "OFF"]


func get_hit_distance(global_point: Vector2) -> float:
	return arm.get_hit_distance(global_point)


func get_damage_points() -> PackedVector2Array:
	return arm.get_damage_points()


func _switch(on: bool) -> void:
	is_running = on
	_warned = false
	_reset()

	if on and hangar != null and not hangar.rooms.has_gas_bladder():
		message.emit("no gas bladder aboard")


func _reset() -> void:
	stage = Stage.SEEKING
	target = null
	pocket.clear()
	_tap = 0.0
	_drained = 0.0
	_retarget_timer = 0.0
	_grip = null


func _physics_process(delta: float) -> void:
	var performance := get_performance()
	arm.speed_scale = performance

	if not is_running and arm.is_at_rest():
		_needle_length = 0.0
		_set_sparks(false, Vector2.ZERO, Vector2.ZERO)
		return

	arm.refresh_hull()

	if is_running:
		_update_target(delta)

	var is_aligned := false

	if is_running and is_instance_valid(target) and not is_nan(_target_angle):
		var off_line := rad_to_deg(absf(angle_difference(arm.angle, _target_angle)))
		is_aligned = off_line <= align_degrees
		var reach := arm.max_reach

		if stage != Stage.SEEKING:
			reach = arm.tip_distance # Needle in: hold still, don't push
		elif not is_aligned:
			# Swinging: aim for the length the chosen line needs, and stay short of the rock on the way,
			# or the arm sweeps it away
			var ahead := _get_contact(arm.get_direction())
			reach = maxf(minf(_line_contact, ahead) - swing_clearance, arm.get_min_tip_distance())

		arm.move(delta, _target_angle, reach)
	else:
		arm.move_home(delta)

	var contact_distance := _get_contact(arm.get_direction()) if is_instance_valid(target) else INF
	arm.limit_tip(contact_distance)
	var is_touching := is_running and performance > 0.0

	if stage == Stage.SEEKING:
		is_touching = is_touching and is_aligned and contact_distance <= arm.tip_distance + contact_tolerance # Only tap on the chosen line
	else:
		# Needle in: what counts is the grip, not a ray (a knock can turn the rock a little under the nozzle)
		is_touching = is_touching and _grip != null and arm.get_tip_position().distance_to(_grip.get_global_position()) <= grip_slack + contact_tolerance
	_work(delta * performance, is_touching)
	_hold_rock(delta)


# --- Targeting


func _update_target(delta: float) -> void:
	var has_target := is_instance_valid(target) and target.cells.has(target_cell) and CellMaterials.is_gas(target.cells[target_cell])

	if has_target and stage != Stage.SEEKING:
		return # The needle is in: keep this pocket

	_retarget_timer -= delta

	if _retarget_timer > 0.0:
		return

	_retarget_timer = retarget_interval
	var line := _find_best_line()

	if line.is_empty():
		if has_target:
			if not _warned:
				_warned = true
				message.emit("gas pocket out of reach: get closer")

			return # Out of reach for now (the rock drifted or turned): keep aiming where it was

		if target != null:
			_reset()

		if not _warned:
			_warned = true
			message.emit("no known gas pocket in reach")

		return

	var rock: Asteroid = line["rock"]
	var cell: Vector2i = line["cell"]
	_warned = false

	if rock != target or not pocket.has(cell):
		_reset()
		target = rock
		pocket.assign(line["pocket"])

	target_cell = cell
	_target_angle = line["angle"]
	_line_contact = line["contact"]
	_retarget_timer = retarget_interval


# The best line for the needle: { "rock", "pocket", "cell", "angle" (local), "depth" (px of rock to
# bore), "contact" (px from the shoulder to the rock) }, or {} if no known pocket can be reached. The pocket being worked on gets retarget_margin
# off its depth, so another one has to be clearly better to take over.
func _find_best_line() -> Dictionary:
	var search := arm.max_reach + needle_reach
	var near := Asteroid.find_near(get_tree(), global_position, search + search_margin)
	var known: Dictionary[Asteroid, Dictionary] = {} # Rock -> { cell -> its pocket }

	for rock in near:
		if not rock.has_gas_cells():
			continue

		var lookup: Dictionary[Vector2i, Array] = {}

		for known_pocket in rock.get_known_pockets():
			for cell: Vector2i in known_pocket:
				lookup[cell] = known_pocket

		if not lookup.is_empty():
			known[rock] = lookup

	if known.is_empty():
		return {}

	var best := {}
	var best_score := INF
	var min_tip := arm.get_min_tip_distance()

	for i in scan_directions:
		var scan_angle := TAU * i / scan_directions
		var direction := arm.get_global_direction(scan_angle)
		var first := Asteroid.find_hits_on_ray_among(near, global_position, global_position + direction * arm.max_reach, 1)

		if first.is_empty():
			continue

		var rock: Asteroid = first[0]["asteroid"]
		var contact: float = first[0]["distance"]

		if not known.has(rock) or contact < min_tip or not arm.can_reach(scan_angle, contact):
			continue

		var lookup: Dictionary = known[rock]

		for hit in rock.get_cells_on_ray(global_position, global_position + direction * (contact + needle_reach)):
			var cell: Vector2i = hit["cell"]

			if not lookup.has(cell):
				continue

			var depth: float = hit["distance"] - contact
			var score := depth

			if rock == target and pocket.has(cell):
				score -= retarget_margin

			if score < best_score:
				best_score = score
				best = { "rock": rock, "pocket": lookup[cell], "cell": cell, "angle": scan_angle, "depth": depth, "contact": contact }

			break # The needle stops at the first known pocket on its line

	return best


# px from the shoulder to the target rock along a global direction, within the arm's reach. INF if
# the line misses it.
func _get_contact(direction: Vector2) -> float:
	var rocks: Array[Asteroid] = [target]
	var hits := Asteroid.find_hits_on_ray_among(rocks, global_position, global_position + direction * arm.max_reach, 1)
	return hits[0]["distance"] if not hits.is_empty() else INF


# --- Tapping and draining


func _work(delta: float, is_touching: bool) -> void:
	var nozzle := arm.get_tip_position()
	var is_in_reach := false

	if is_touching and is_instance_valid(target) and target.cells.has(target_cell):
		_needle_goal = nozzle.distance_to(target.get_cell_global_position(target_cell))
		is_in_reach = _needle_goal <= needle_reach + target.cell_size # Measured to the cell's centre

	if not is_in_reach:
		if stage != Stage.SEEKING:
			_pull_out()

		_needle_length = move_toward(_needle_length, 0.0, needle_reach * 2.0 * delta)
		_set_sparks(false, Vector2.ZERO, Vector2.ZERO)
		return

	if stage == Stage.SEEKING:
		stage = Stage.TAPPING
		_grip = BodyAnchor.on_body(target, nozzle)

	if stage == Stage.TAPPING:
		_tap = minf(_tap + delta / maxf(tap_time, _needle_goal / bore_speed), 1.0)
		_needle_length = _needle_goal * _tap
		_set_sparks(true, nozzle, arm.get_direction())

		if _tap >= 1.0:
			stage = Stage.DRAINING
			_drained = 0.0

		return

	_set_sparks(false, Vector2.ZERO, Vector2.ZERO)
	_needle_length = _needle_goal
	_drain(delta)


# The needle comes out: the pocket is still sealed, the rock is free.
func _pull_out() -> void:
	stage = Stage.SEEKING
	_tap = 0.0
	_grip = null


# The rock held to the nozzle while the needle is in. Too much slip tears it out.
func _hold_rock(delta: float) -> void:
	if _grip == null:
		return

	if stage == Stage.SEEKING or not _grip.resolve(get_tree()):
		_grip = null
		return

	var nozzle := arm.get_tip_position()
	var anchor := _grip.get_global_position()
	var slip := _grip.get_velocity() - get_ship_velocity_at(nozzle)

	if slip.length() > grip_break_speed:
		_pull_out()
		message.emit("straw torn out: the rock is moving too fast")
		return

	var wanted := Vector2.ZERO # The rock's speed relative to the nozzle we're after
	var gap := anchor - nozzle
	var drift := gap.length() - grip_slack

	if drift > 0.0:
		wanted = -gap.normalized() * drift * grip_pull_rate

	var change := (wanted - slip) * (1.0 - exp(-grip_damping * delta))
	_apply_pair_impulse(_grip.body, anchor, ship, nozzle, change)


# Equal and opposite impulses at two points that change (velocity of b at point_b - velocity of a at
# point_a) by `change`, given both bodies' mass and inertia there. Exact along `change`, close
# enough across it. A frozen body doesn't move: it counts as infinitely heavy.
static func _apply_pair_impulse(body_b: RigidBody2D, point_b: Vector2, body_a: RigidBody2D, point_a: Vector2, change: Vector2) -> void:
	var size := change.length()

	if size < 0.0001:
		return

	var direction := change / size
	var give := _get_give(body_a, point_a, direction) + _get_give(body_b, point_b, direction)

	if give <= 0.0:
		return

	var impulse := direction * size / give

	if not body_b.freeze:
		body_b.apply_impulse(impulse, point_b - body_b.global_position)

	if not body_a.freeze:
		body_a.apply_impulse(-impulse, point_a - body_a.global_position)


# How much a body's speed at a point changes, along direction, for a unit impulse there along it:
# 1/m + (r × d)² / I.
static func _get_give(body: RigidBody2D, point: Vector2, direction: Vector2) -> float:
	if body.freeze:
		return 0.0

	var state := PhysicsServer2D.body_get_direct_state(body.get_rid())

	if state == null:
		return 1.0 / body.mass

	var lever := point - (body.global_position + state.center_of_mass)
	var turn := lever.cross(direction)
	return state.inverse_mass + turn * turn * state.inverse_inertia


func _drain(delta: float) -> void:
	var rooms := hangar.rooms if hangar != null else null

	if rooms == null or not rooms.has_gas_bladder():
		message.emit("no gas bladder aboard")
		_switch(false)
		return

	var room_left := rooms.get_free_gas_units()

	if room_left <= 0.0:
		message.emit("gas bladders full")
		_switch(false)
		return

	var gas := target.get_pocket_gas(pocket)
	var taken := target.drain_pocket(pocket, minf(flow_rate * delta, room_left))
	rooms.store_gas(gas, taken)
	_drained += taken
	_flow_phase += delta

	if not is_instance_valid(target) or not target.cells.has(target_cell):
		message.emit("pocket drained: %d %s" % [roundi(_drained), CellMaterials.get_material(gas).display_name.to_lower()])
		_reset()


func _set_sparks(on: bool, at: Vector2, forward: Vector2) -> void:
	if sparks.emitting != on:
		sparks.emitting = on

	if on:
		sparks.global_position = at
		sparks.global_rotation = forward.angle() + PI


# --- Look


# The nozzle on the arm's head, and the needle from it into the rock. While it drains, gas runs up
# the needle in dashes.
func _draw() -> void:
	var to_here := global_transform.affine_inverse()
	var head := arm.head.global_transform
	draw_set_transform_matrix(to_here * head)
	var length := arm.muzzle.position.x
	draw_rect(Rect2(0.0, -5.0, length, 10.0), outline_color)
	draw_rect(Rect2(1.0, -4.0, length * 0.55, 8.0), nozzle_color)
	draw_rect(Rect2(length * 0.55, -3.0, length * 0.45 - 1.0, 6.0), collar_color)

	if _needle_length > 0.5:
		# From the nozzle straight at the pocket cell (in head space), or straight ahead if it's gone
		var start := Vector2(length, 0.0)
		var along := Vector2.RIGHT

		if is_instance_valid(target) and target.cells.has(target_cell):
			var cell_here := head.affine_inverse() * target.get_cell_global_position(target_cell)
			along = (cell_here - start).normalized() if cell_here.distance_to(start) > 0.5 else Vector2.RIGHT

		draw_line(start, start + along * _needle_length, needle_color, 2.0)

		if stage == Stage.DRAINING and is_instance_valid(target):
			var gas := target.get_pocket_gas(pocket)

			if gas >= 0:
				var color: Color = CellMaterials.get_material(gas).gas_color
				var x := fposmod(-_flow_phase * 40.0, 8.0)

				while x < _needle_length:
					draw_line(start + along * x, start + along * minf(x + 3.0, _needle_length), color, 2.0)
					x += 8.0

	draw_set_transform_matrix(Transform2D.IDENTITY)

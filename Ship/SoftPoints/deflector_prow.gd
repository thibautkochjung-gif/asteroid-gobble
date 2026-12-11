class_name DeflectorProw
extends SoftPoint

# Armoured wedge on an articulated arm (see RobotArm for how the arm moves), bolted on a soft point
# mount, like the bow of an arctic icebreaker held out in front of the ship. A tap on the mount's
# key deploys or stows it: there is nothing to aim, so the key never arms it.
#
# Stowed: the arm is folded like a jackknife against the hull's flank, toward the stern: the upper
# arm lies aft along the hull, the forearm folds back over it, the head and the folded plate lie
# aft too. Nothing sticks out sideways but the bracket and the links' thickness.
# The fold (fold_time) is driven here, not by the arm's own search (RobotArm.set_pose): from
# folded, the arm opens out into a straight line pointing aft, then the arm's search takes it
# round the outside to the bow. Stowing does the same backwards: the arm swings back to straight
# aft along the hull, then folds up.
#
# Deploying: the arm swings round the outside and reaches to a point standoff px ahead of the
# foremost thing on the ship (the hull's collision shapes, the muzzles of the hardpoints and the
# other soft point modules, where they are when the key is pressed), halfway between the ship's two
# sides. Once the arm has stopped, the plate turns to face straight ahead and unfolds (unfold_time).
# Stowing: the plate folds first, then the arm lies back along the hull. If the point is out of
# reach, the arm gets as close as it can and the plate unfolds there.
# The arm's links are lengthened when the module goes on (RobotArm.set_reach), so it gets out in
# front of the bow from any mount, on any hull.
#
# The plate is a triangle shape on the ship's body (a shape owner, like the arm's links), moved
# with the arm's head. Its back edge spans the ship's whole width (hull, hardpoints and soft points,
# measured at deploy) plus cover_margin on each side, never narrower than half_width each side.
# Its tip keeps the wedge's angle (plate_length for half_width). It covers the hangar mouth: stow
# it to load rock.
# Rocks that hit the plate or the bracket glance off. ShipDamage hands those contacts to
# absorb_impact() instead of the hull: no hull damage, no wear on the parts nearby. Contacts on the
# arm's links don't count either, as for every arm tool. Other hits never wear it (is_invulnerable).
# Wear: only heavy hits count, a rock of at least heavy_rock_mass closing at heavy_impact_speed or
# faster (the mothership always counts as heavy). Lighter or slower hits do nothing. After
# hits_to_buckle heavy hits the plate buckles: it folds and the arm stows until it's repaired.
# Each heavy hit takes the same share of its points, so the HUD's percentage counts them down.

@export_group("Reach")
@export var shoulder_offset: float = 8.0 # px out from the mount: the arm lies this far off the hull when stowed
@export var standoff: float = 10.0 # px between the foremost part of the ship and the plate's back edge
@export var settle_tolerance: float = 0.5 # px or degrees of arm movement per frame that still count as stopped
@export var tool_allowance: float = 30.0 # px past the hull's bow the arm is sized to reach: arm tools at rest stick out
@export var reach_spare: float = 1.4 # The arm is sized for its goal times this: from the flank, the elbow goes round the bow corner
@export var settle_timeout: float = 2.5 # s after the key: the plate unfolds where the arm is, even if it's still creeping toward its goal
@export var fold_time: float = 0.6 # s to fold the straight arm up against the hull, or to open it out
@export var aft_tolerance_degrees: float = 4.0 # The arm counts as lying straight aft this close to it

@export_group("Plate")
@export var plate_length: float = 44.0 # px from the arm's tip to the plate's point, for a plate half_width wide each side
@export var half_width: float = 54.0 # px from the plate's middle to each back corner, at least
@export var cover_margin: float = 8.0 # px the plate sticks out past the ship's widest point, each side
@export var unfold_time: float = 0.4 # s to unfold once in place, and to fold before stowing
@export var folded_scale: float = 0.12 # Size of the folded plate, as a share of the unfolded one

@export_group("Wear")
@export var heavy_rock_mass: float = 150.0 # Lighter rocks never wear it. Ship ≈ 26, a rock about 90 px across ≈ 150
@export var heavy_impact_speed: float = 160.0 # px/s of closing speed. Slower hits never wear it
@export var hits_to_buckle: int = 10
@export var hit_shake: float = 0.3 # Camera trauma for a heavy hit

@export_group("Look")
@export var plate_color: Color = Color(0.25, 0.26, 0.28)
@export var rib_color: Color = Color(0.13, 0.13, 0.15)
@export var stripe_color: Color = Color(0.95, 0.74, 0.16)
@export var dent_color: Color = Color(0.08, 0.08, 0.09)
@export var flash_color: Color = Color(1.0, 0.86, 0.6)
@export var flash_time: float = 0.25 # s for the glow of a heavy hit to fade

var is_deployed: bool = false # What the player asked for
var heavy_hits: int = 0

var _unfold: float = 0.0 # 0 = folded, 1 = open
var _goal: Vector2 # Where the arm's tip goes when deployed, in the arm's space
var _is_settled: bool = false # The arm has stopped moving toward _goal
var _deploy_time: float = 0.0 # s since the key deployed it
var _fold: float = 1.0 # 1 = jackknifed against the hull, 0 = straight aft. Only moves while the arm is straight aft
var _side: float = -1.0 # The flank the module is on: -1 = left (negative y), +1 = right. Same rule as RobotArm
var _shape := ConvexPolygonShape2D.new()
var _plate_owner: int = -1 # On the ship's body
var _shape_key: Transform2D # Plate transform and unfold the shape was last placed for
var _shape_unfold: float = -1.0
var _dents: Array[Vector3] = [] # Barycentric, so they stay on the plate while it folds
var _cover_half_width: float # Back corners' distance from the plate's middle. Set from the ship's width
var _cover_length: float # Arm's tip to the plate's point
var _flash: float = 0.0

@onready var arm: RobotArm = $Arm
@onready var plate: Node2D = $Arm/Head/Plate


func _ready() -> void:
	get_part_health().changed.connect(_on_health_changed)
	plate.draw.connect(_draw_prow_plate)
	_set_cover(half_width)


func _process(delta: float) -> void:
	super(delta)

	if _flash > 0.0:
		_flash = maxf(_flash - delta / flash_time, 0.0)
		plate.queue_redraw()


func _physics_process(delta: float) -> void:
	if ship == null:
		return

	if get_part_health().is_broken():
		is_deployed = false

	# Stowed and folded: nothing to do. Skips the arm's pose search, the costly part.
	if not is_deployed and _unfold <= 0.0 and _fold >= 1.0:
		return

	arm.refresh_hull()

	if is_deployed and _fold > 0.0:
		_fold = maxf(_fold - delta / fold_time, 0.0) # Opens out first, along the hull
		_apply_fold()
		_is_settled = false
	elif is_deployed:
		_deploy_time += delta
		_move_arm(delta, _goal.angle(), minf(_goal.length(), arm.max_reach), 0.0)
		_is_settled = _is_settled or _deploy_time >= settle_timeout
	elif _unfold > 0.0:
		_is_settled = false # The plate folds where it is, then the arm comes back
	elif _fold > 0.0 or _is_lying_aft():
		_fold = minf(_fold + delta / fold_time, 1.0)
		_apply_fold()
	else:
		_move_arm(delta, PI, arm.max_reach, PI)

		if _is_settled:
			_fold = 0.001 # As close to straight aft as it gets: fold from here

	var unfold_goal := 1.0 if is_deployed and _is_settled else 0.0
	_unfold = move_toward(_unfold, unfold_goal, delta / unfold_time)
	_turn_plate()
	_apply_shape()


# --- SoftPoint


# Only heavy hits wear it (absorb_impact): the hits ShipDamage spreads to nearby parts don't.
func get_part_health() -> PartHealth:
	var health := super()
	health.is_invulnerable = true
	return health


func has_tap_action() -> bool:
	return false


func has_hold_action() -> bool:
	return false


func is_engaged() -> bool:
	return is_deployed


func get_status_text() -> String:
	if get_part_health().is_broken():
		return "buckled"

	if is_deployed:
		return "out" if _unfold >= 1.0 else "deploying"

	return "stowed" if _unfold <= 0.0 and _fold >= 1.0 else "stowing"


func get_controls_text() -> String:
	return "tap: stow" if is_deployed else "tap: deploy"


func get_hit_distance(global_point: Vector2) -> float:
	return minf(super(global_point), arm.get_hit_distance(global_point))


func get_damage_points() -> PackedVector2Array:
	return arm.get_damage_points()


func _on_attached() -> void:
	arm.position = Vector2(shoulder_offset, 0.0)
	arm.global_rotation = ship.global_rotation # The arm's "straight ahead" is the ship's bow

	var hull := _get_hull_rect()
	var ship_to_arm := arm.get_relative_transform_to_parent(ship).affine_inverse()
	var farthest_goal := ship_to_arm * Vector2(hull.end.x + standoff + tool_allowance, hull.get_center().y)
	var reach := maxf(farthest_goal.length(), _find_goal().length()) # The other tools as they sit now may stick out further
	arm.set_reach(reach * reach_spare)
	arm.setup(ship)
	_side = 1.0 if ship.to_local(arm.global_position).y > 0.0 else -1.0
	_fold = 1.0
	_apply_fold()

	_shape.points = _get_plate_points(1.0)
	_plate_owner = ship.create_shape_owner(self)
	ship.shape_owner_add_shape(_plate_owner, _shape)
	ship.shape_owner_set_disabled(_plate_owner, true)
	_turn_plate()


func _on_detached() -> void:
	is_deployed = false
	_unfold = 0.0
	_fold = 1.0

	if is_instance_valid(ship) and _plate_owner >= 0:
		ship.remove_shape_owner(_plate_owner)

	_plate_owner = -1


func _on_tap() -> void:
	if get_part_health().is_broken():
		say("Buckled, repair at the mechanic")
		return

	is_deployed = not is_deployed

	if is_deployed:
		_goal = _find_goal()
		_is_settled = false
		_deploy_time = 0.0


# A small bracket: the arm and the plate draw themselves.
func _draw_module() -> void:
	_draw_plate(footprint, body_color)
	_draw_light(footprint.get_center() + Vector2(-TEXEL, 0.0), is_deployed)


func _get_load_mass() -> float:
	return 0.0


# Called by ShipDamage when a body starts touching the plate or the bracket.
# impact: { speed, energy, other_mass, point }, see ShipDamage._measure_impact().
func absorb_impact(impact: Dictionary) -> void:
	var health := get_part_health()

	if health.is_broken():
		return

	if impact.other_mass < heavy_rock_mass or impact.speed < heavy_impact_speed:
		return

	heavy_hits += 1
	_add_dent(impact.point)
	_flash = 1.0
	Fx.shake(hit_shake)

	if heavy_hits >= hits_to_buckle:
		health.wear(INF)
		say("Buckled, repair at the mechanic")
		return

	health.wear(health.max_points * (1.0 - PartHealth.BROKEN_RATIO) / hits_to_buckle)
	say("Heavy hit, %d left" % [hits_to_buckle - heavy_hits])


# --- Arm


# The jackknife (see the header), _fold of the way from straight aft (0) to folded (1). The wrist
# comes back toward the shoulder while the elbow stays aft: with two links of the same length, the
# elbow sits at the aim plus the bend, so turning the aim outward by as much as the arm bends keeps
# it where it is. The head stays pointing aft, along the hull.
func _apply_fold() -> void:
	var bend := _fold * PI * 0.5
	var link := arm.get_link_length()
	var wrist := Vector2.from_angle(_side * (PI - bend)) * maxf(2.0 * link * cos(bend), arm.min_wrist_distance + 0.5)
	var tip := wrist + Vector2.from_angle(PI) * arm.get_head_length()
	arm.set_pose(tip.angle(), tip.length(), PI, _side)


# The arm points straight aft along the hull, stretched out: the fold can start.
func _is_lying_aft() -> bool:
	var is_aft := absf(angle_difference(arm.angle, PI)) <= deg_to_rad(aft_tolerance_degrees)
	return is_aft and arm.tip_distance >= arm.max_reach - 2.0 and absf(angle_difference(arm.head_angle, PI)) <= deg_to_rad(aft_tolerance_degrees)


# Moves the arm and notes whether it has stopped: in place, or as close as it can get.
func _move_arm(delta: float, goal_angle: float, goal_tip: float, wanted_head: float) -> void:
	var before := Vector3(arm.angle, arm.tip_distance, arm.head_angle)
	arm.move(delta, goal_angle, goal_tip, wanted_head)
	var after := Vector3(arm.angle, arm.tip_distance, arm.head_angle)
	var tolerance := deg_to_rad(settle_tolerance)
	_is_settled = absf(after.x - before.x) <= tolerance and absf(after.y - before.y) <= settle_tolerance and absf(after.z - before.z) <= tolerance


# Midway between the ship's sides, standoff px ahead of its foremost part. In the arm's space.
# Also sizes the plate to the ship's width as it is now (hardpoints and soft points included).
func _find_goal() -> Vector2:
	var bounds := _get_hull_rect()

	for child in ship.get_children():
		var hardpoints := child as ShipHardpoints

		if hardpoints == null:
			continue

		for weapon in hardpoints.weapons:
			if weapon != null:
				bounds = bounds.expand(ship.to_local(weapon.muzzle.global_position))

	for module in soft_points.modules:
		if module == null or module == self:
			continue

		for corner in [module.footprint.position, module.footprint.end]:
			bounds = bounds.expand(ship.to_local(module.to_global(corner)))

	_set_cover(bounds.size.y * 0.5 + cover_margin)
	var ship_to_arm := arm.get_relative_transform_to_parent(ship).affine_inverse()
	return ship_to_arm * Vector2(bounds.end.x + standoff, bounds.get_center().y)


# The hull's collision shapes (doors included, the arms' links left out), in ship space.
func _get_hull_rect() -> Rect2:
	var bounds := Rect2()
	var is_first := true

	for child in ship.get_children():
		var collision := child as CollisionShape2D

		if collision == null or collision.disabled or collision.shape == null:
			continue

		var rect := collision.transform * collision.shape.get_rect()
		bounds = rect if is_first else bounds.merge(rect)
		is_first = false

	return bounds


# The plate keeps the wedge's angle whatever its width.
func _set_cover(wanted_half_width: float) -> void:
	_cover_half_width = maxf(wanted_half_width, half_width)
	_cover_length = plate_length * _cover_half_width / half_width
	_shape_unfold = -1.0 # Forces _apply_shape() to rebuild the shape


# --- Plate shape


# Folded, the plate lies flat along the arm's head. As it unfolds it turns on its bracket to face
# the ship's heading, even when the wrist can't line the head up (on a big bow the straight pose
# often clips the hull).
func _turn_plate() -> void:
	var to_forward := angle_difference(plate.get_parent().global_rotation, ship.global_rotation)
	plate.rotation = to_forward * smoothstep(0.0, 1.0, _unfold)


# The triangle in the plate's own space (the arm's tip, head direction = forward): tip, left back
# corner, right back corner. size 1 = unfolded.
func _get_plate_points(size: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(_cover_length * size, 0.0),
		Vector2(0.0, -_cover_half_width * size),
		Vector2(0.0, _cover_half_width * size),
	])


# Folded, the plate has no shape: only the arm's links collide. Moved only when it changed.
func _apply_shape() -> void:
	var to_ship := plate.get_relative_transform_to_parent(ship)

	if to_ship == _shape_key and _unfold == _shape_unfold:
		return

	_shape_key = to_ship
	_shape_unfold = _unfold
	ship.shape_owner_set_disabled(_plate_owner, _unfold <= 0.0)

	if _unfold > 0.0:
		_shape.points = _get_plate_points(_get_size())
		ship.shape_owner_set_transform(_plate_owner, to_ship)

	plate.queue_redraw()


# Eased, so the plate opens and closes softly. Never quite 0, so the folded plate still shows.
func _get_size() -> float:
	return lerpf(folded_scale, 1.0, smoothstep(0.0, 1.0, _unfold))


# Folded, the triangle is squashed flat along the head (see _draw_plate): narrow, not a small wedge.
func _get_folded_points() -> PackedVector2Array:
	var points := _get_plate_points(_get_size())
	var squash := lerpf(0.35, 1.0, smoothstep(0.0, 1.0, _unfold))

	for i in points.size():
		points[i].y *= squash

	return points


# Kept as weights of the triangle's corners, nudged inward so it shows on the plate, not its edge.
func _add_dent(global_point: Vector2) -> void:
	var points := _get_plate_points(_get_size())
	var weights := _get_barycentric(plate.to_local(global_point), points[0], points[1], points[2])
	weights = weights.lerp(Vector3.ONE / 3.0, 0.15)
	_dents.append(weights.clamp(Vector3.ZERO, Vector3.ONE))


static func _get_barycentric(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector3:
	var v0 := b - a
	var v1 := c - a
	var v2 := p - a
	var d00 := v0.dot(v0)
	var d01 := v0.dot(v1)
	var d11 := v1.dot(v1)
	var d20 := v2.dot(v0)
	var d21 := v2.dot(v1)
	var denominator := d00 * d11 - d01 * d01

	if is_zero_approx(denominator):
		return Vector3.ONE / 3.0

	var v := (d11 * d20 - d01 * d21) / denominator
	var w := (d00 * d21 - d01 * d20) / denominator
	return Vector3(1.0 - v - w, v, w)


func _on_health_changed() -> void:
	if get_part_health().get_ratio() < 1.0:
		return

	# Repaired
	heavy_hits = 0
	_dents.clear()
	plate.queue_redraw()


# --- Look. Drawn on the Plate node, which rides on the arm's head.


func _draw_prow_plate() -> void:
	var points := _get_folded_points()
	var tip := points[0]
	var left := points[1]
	var right := points[2]
	var back_middle := Vector2.ZERO
	var color := plate_color.lerp(flash_color, _flash * 0.7)

	plate.draw_colored_polygon(points, color)

	# Keel rib and two cross ribs
	plate.draw_line(tip, back_middle, rib_color, 2.0)
	plate.draw_line(tip.lerp(left, 0.55), tip.lerp(right, 0.55), rib_color, 2.0)
	plate.draw_line(left.lerp(back_middle, 0.2), right.lerp(back_middle, 0.2), rib_color, 2.0)

	for dent in _dents:
		var at := tip * dent.x + left * dent.y + right * dent.z
		plate.draw_circle(at, 2.0 * _unfold + 1.0, dent_color)

	# Hazard stripes on the leading edges
	for corner: Vector2 in [left, right]:
		plate.draw_line(tip, corner, stripe_color, 3.0)
		plate.draw_dashed_line(tip, corner, rib_color, 3.0, 4.0)

	var outline := points.duplicate()
	outline.append(tip)
	plate.draw_polyline(outline, rib_color, 1.0)

	# Mounting bracket where the arm's head holds the plate
	plate.draw_rect(Rect2(-6.0, -4.0, 8.0, 8.0), rib_color)

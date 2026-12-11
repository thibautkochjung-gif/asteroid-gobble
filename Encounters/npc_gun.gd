class_name NpcGun
extends Node

# A crewed ship's gun (NpcPilot.gun): a slug thrower on the nose. Fires while is_firing, at
# `target`, leading it, only when the nose points close enough. The shots (NpcShot) hit the
# player's hull (ShipDamage.take_blast) and chip rocks, the shooter's own hull excepted.

const CONE: float = 0.35 # rad either side of the nose it can shoot in

var pilot: NpcPilot
var target: RigidBody2D
var is_firing: bool = false
var shot_speed: float = 520.0 # px/s, relative to the shooter
var interval: float = 1.1 # s between shots
var spread: float = 0.06 # rad of random error
var reach: float = 900.0 # px
var hull_share: float = 0.025 # Of the player's max hull, per hit
var part_damage: float = 12.0 # PartHealth points, per hit, near the hit point

var _cooldown: float = 1.5


func _physics_process(delta: float) -> void:
	_cooldown -= delta

	if not is_firing or _cooldown > 0.0 or not is_instance_valid(target) or not is_instance_valid(pilot):
		return

	var body := pilot.body
	var muzzle := pilot.get_muzzle()
	var to_target := target.global_position - muzzle

	if to_target.length() > reach:
		return

	var aim := _lead(muzzle, body.linear_velocity)
	var nose := Vector2.from_angle(body.rotation)

	if absf(nose.angle_to(aim)) > CONE:
		return

	_cooldown = interval * randf_range(0.85, 1.2)
	var direction := aim.rotated(randf_range(-spread, spread))
	NpcShot.fire(body.space_parent if is_instance_valid(body.space_parent) else body.get_parent(), muzzle, body.linear_velocity + direction * shot_speed, body, self)


# Direction to shoot so the slug meets the target, if it keeps its velocity. Falls back to straight at it.
func _lead(muzzle: Vector2, shooter_velocity: Vector2) -> Vector2:
	var offset := target.global_position - muzzle
	var relative := target.linear_velocity - shooter_velocity
	var a := relative.dot(relative) - shot_speed * shot_speed
	var b := 2.0 * offset.dot(relative)
	var c := offset.dot(offset)
	var discriminant := b * b - 4.0 * a * c

	if absf(a) < 0.001 or discriminant < 0.0:
		return offset.normalized()

	var root := sqrt(discriminant)
	var t1 := (-b - root) / (2.0 * a)
	var t2 := (-b + root) / (2.0 * a)
	var t := minf(t1, t2) if minf(t1, t2) > 0.0 else maxf(t1, t2)

	if t <= 0.0:
		return offset.normalized()

	return (offset + relative * t).normalized()

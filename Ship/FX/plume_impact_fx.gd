class_name PlumeImpactFX
extends Node2D

# Where a thruster's flame hits rock (Thruster.apply_exhaust): a white-hot splash on the surface,
# sparks thrown back out of it, and dust of the rock's colour rolling off to the sides.
# Thruster.apply_exhaust only checks its plume every PLUME_INTERVAL, so the last hit holds for
# HOLD_TIME and rides on its rock in between. Then it fades.
# World space (top_level): the particles stay where they were thrown when the ship moves.

const HOLD_TIME: float = 0.12 # s a hit lasts without a new one
const FADE_SPEED: float = 8.0 # Glow strength per second, up or down
const GLOW_RADIUS: Vector2 = Vector2(3.0, 9.0) # px, at no strength and at full strength
const RCS_SCALE: float = 0.55 # An RCS flame's splash, against a main engine's

var flame_color := Color(1.0, 0.55, 0.15)

var _rock: WeakRef
var _local_point := Vector2.ZERO
var _hold_left: float = 0.0
var _target_strength: float = 0.0
var _glow: float = 0.0
var _size: float = 1.0
var _time: float = 0.0
var _sparks: CPUParticles2D
var _dust: CPUParticles2D
var _dust_ramp: Gradient


func _ready() -> void:
	top_level = true
	z_index = 2
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive

	_sparks = _make_emitter(28, 0.35, Vector2(70.0, 190.0), 70.0)
	_sparks.color_ramp = _make_ramp(Color(1.0, 0.95, 0.8), flame_color)
	_sparks.use_parent_material = true # Additive, like the glow
	_dust = _make_emitter(14, 0.8, Vector2(20.0, 70.0), 100.0)
	_dust_ramp = _make_ramp(Color(0.6, 0.6, 0.6), Color(0.6, 0.6, 0.6))
	_dust.color_ramp = _dust_ramp
	_dust.scale_amount_max = 3.0
	add_child(_dust)
	add_child(_sparks)


# The flame hits `rock` at `point` (global), blowing along `direction`. strength: 0..1, already
# weakened toward the plume's tip.
func show_hit(rock: Asteroid, point: Vector2, direction: Vector2, rock_color: Color, strength: float, is_main: bool) -> void:
	_rock = weakref(rock)
	_local_point = rock.to_local(point)
	_hold_left = HOLD_TIME
	_target_strength = clampf(strength, 0.0, 1.0)
	_size = 1.0 if is_main else RCS_SCALE
	global_position = point
	rotation = (-direction).angle() # The emitters throw toward +x: back out of the rock

	_dust_ramp.set_color(0, rock_color.lightened(0.2))
	_dust_ramp.set_color(1, Color(rock_color, 0.0))
	_sparks.initial_velocity_max = lerpf(90.0, 190.0, _target_strength) * _size # CPUParticles2D has no amount_ratio: a weak or RCS flame throws them less far
	_sparks.scale_amount_max = 2.0 * _size
	_dust.initial_velocity_max = lerpf(35.0, 70.0, _target_strength) * _size
	_sparks.emitting = true
	_dust.emitting = true


func _process(delta: float) -> void:
	_time += delta
	_hold_left -= delta
	var rock := _rock.get_ref() as Asteroid if _rock != null else null
	var is_hit := _hold_left > 0.0 and rock != null and rock.is_inside_tree()

	if is_hit:
		global_position = rock.to_global(_local_point)
	elif _sparks.emitting:
		_sparks.emitting = false
		_dust.emitting = false

	_glow = move_toward(_glow, _target_strength if is_hit else 0.0, FADE_SPEED * delta)
	queue_redraw()


func _draw() -> void:
	if _glow <= 0.01:
		return

	var flicker := 0.85 + 0.15 * sin(_time * 47.0) * sin(_time * 23.0)
	var radius := lerpf(GLOW_RADIUS.x, GLOW_RADIUS.y, _glow) * _size * flicker
	draw_circle(Vector2.ZERO, radius * 1.8, Color(flame_color, 0.18 * _glow))
	draw_circle(Vector2.ZERO, radius, Color(flame_color, 0.45 * _glow))
	draw_circle(Vector2.ZERO, radius * 0.45, Color(1.0, 0.95, 0.85, 0.8 * _glow))


func _make_emitter(amount: int, lifetime: float, speed: Vector2, spread: float) -> CPUParticles2D:
	var emitter := CPUParticles2D.new()
	emitter.amount = amount
	emitter.lifetime = lifetime
	emitter.local_coords = false
	emitter.emitting = false
	emitter.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	emitter.emission_sphere_radius = 3.0
	emitter.direction = Vector2.RIGHT
	emitter.spread = spread
	emitter.gravity = Vector2.ZERO
	emitter.initial_velocity_min = speed.x
	emitter.initial_velocity_max = speed.y
	emitter.damping_min = speed.x * 0.8
	emitter.damping_max = speed.y * 0.8
	emitter.scale_amount_min = 1.0
	emitter.scale_amount_max = 2.0
	return emitter


func _make_ramp(from: Color, to: Color) -> Gradient:
	var ramp := Gradient.new()
	ramp.set_color(0, from)
	ramp.set_color(1, Color(to, 0.0))
	return ramp

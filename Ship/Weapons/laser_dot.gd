class_name LaserDot
extends Node2D

# Where an aiming laser touches a rock. In empty space that's all of the beam anyone can see
# (Laser): the light only shows where something sends it back toward the camera.
# A rock's face is rough, so the spot isn't a clean point:
# - a white-hot core, the beam's colour around it (the sensor saturates in the middle);
# - the spot stretches along the face when the beam comes in at a slant: 1 / cos of the angle of
#   incidence, like a torch on a wall (capped at MAX_STRETCH);
# - a halo split by colour at its rim (red outermost, blue innermost), the way light fans out going
#   through a lens; and short glare spikes, from the same optics;
# - laser speckle: bright texels that come and go on the spot, as the rough face interferes with
#   itself;
# - a slight shimmer of the whole glow.
# Sizes in px at the normal zoom, texels of 2 px like the sprites. Drawn additively (it lights what's
# under it), in world space (top_level), under the gas and dust clouds: a cloud in front dims it.

const TEXEL: float = 2.0 # px, one pixel of the sprites (they're drawn at scale 2)
const SPOT_RADIUS: float = 3.0 # px, across the beam
const HALO_RADIUS: float = 11.0
const MAX_STRETCH: float = 3.0 # Along the face, at the most grazing angle
const DISPERSION: float = 0.12 # Share of the halo's radius between two colours at its rim
const SPIKE_LENGTH: float = 9.0
const SPECKLE_COUNT: int = 4
const SPECKLE_INTERVAL: float = 0.07 # s between two speckle patterns
const NORMAL_SMOOTHING: float = 14.0 # 1/s. The face's normal comes from a few cells: smoothed so the stretch doesn't jitter
const SHIMMER: float = 0.08 # Share of the glow's size it shimmers by

var _color := Color.WHITE
var _strength: float = 1.0 # 0..1
var _beam_direction := Vector2.RIGHT
var _normal := Vector2.LEFT # Out of the face
var _target_normal := Vector2.LEFT
var _speckles := PackedVector2Array() # In the spot's frame (x along the face, y out of it), 0..1 of the spot
var _speckle_timer: float = 0.0
var _shimmer: float = 0.0


func _ready() -> void:
	top_level = true
	z_as_relative = false
	z_index = 2 # Over the rocks, under the clouds (GasField, DustField: 3)
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive
	visible = false


# point: where the beam meets the face (global). beam_direction: the beam's way. normal: out of the
# face. strength: 0..1, how much light reaches it.
func show_at(point: Vector2, beam_direction: Vector2, normal: Vector2, color: Color, strength: float) -> void:
	if not visible:
		_normal = normal # Fresh: no smoothing from an old face
		_speckle_timer = 0.0

	global_position = point
	_beam_direction = beam_direction.normalized()
	_target_normal = normal.normalized()
	_color = Color(color, 1.0)
	_strength = clampf(strength, 0.0, 1.0)
	visible = _strength > 0.01


func hide_dot() -> void:
	visible = false


func _process(delta: float) -> void:
	if not visible:
		return

	_normal = _normal.slerp(_target_normal, 1.0 - exp(-NORMAL_SMOOTHING * delta)).normalized()
	_shimmer = randf_range(-1.0, 1.0)
	_speckle_timer -= delta

	if _speckle_timer <= 0.0:
		_speckle_timer = SPECKLE_INTERVAL
		_speckles.clear()

		for i in SPECKLE_COUNT:
			_speckles.append(Vector2.from_angle(randf() * TAU) * sqrt(randf()))

	queue_redraw()


func _draw() -> void:
	var tangent := _normal.orthogonal()
	var incidence := clampf(absf(_beam_direction.dot(_normal)), 1.0 / MAX_STRETCH, 1.0)
	var stretch := 1.0 / incidence
	var size := 1.0 + _shimmer * SHIMMER
	var a := _strength

	# Halo, split by colour at its rim: three discs, one per channel, a little apart. Where they all
	# overlap they add up to the beam's colour; the outer rim keeps only red, the next only red + green.
	# It's the lens's, not the face's: round, a touch wider when the spot is stretched.
	var halo := HALO_RADIUS * size * sqrt(stretch)
	draw_circle(Vector2.ZERO, halo * (1.0 + DISPERSION), Color(_color.r, 0.0, 0.0, 0.13 * a))
	draw_circle(Vector2.ZERO, halo, Color(0.0, _color.g, 0.0, 0.13 * a))
	draw_circle(Vector2.ZERO, halo * (1.0 - DISPERSION), Color(0.0, 0.0, _color.b, 0.13 * a))

	# On the face: x along it (stretched), y out of it.
	draw_set_transform(Vector2.ZERO, tangent.angle(), Vector2(stretch, 1.0))

	# Glow: stacked discs, wide and faint to small and bright (as ChargeExplosionFx's flash).
	for i in 3:
		var glow := _color.lerp(Color.WHITE, i * 0.25)
		glow.a = (0.3 + i * 0.15) * a
		draw_circle(Vector2.ZERO, SPOT_RADIUS * size * (2.2 - i * 0.6), glow)

	# Speckle: whole texels, on the stretched spot.
	for speckle in _speckles:
		var at := Vector2(speckle.x * stretch, speckle.y) * SPOT_RADIUS * 1.6
		var bright := _color.lerp(Color.WHITE, 0.6)
		bright.a = randf_range(0.4, 0.9) * a
		draw_set_transform(Vector2.ZERO, tangent.angle(), Vector2.ONE)
		draw_rect(Rect2((at / TEXEL).floor() * TEXEL, Vector2.ONE * TEXEL), bright)

	# Glare spikes and the core: the camera's, square to the screen.
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var spike := SPIKE_LENGTH * size * (0.6 + 0.4 * a)
	var spike_color := Color(_color.lerp(Color.WHITE, 0.4), 0.55 * a)
	var clear := Color(_color, 0.0)

	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_polyline_colors(PackedVector2Array([Vector2.ZERO, direction * spike]), PackedColorArray([spike_color, clear]), 1.0)

	draw_rect(Rect2(Vector2.ONE * -TEXEL * 0.5, Vector2.ONE * TEXEL), Color(1.0, 1.0, 1.0, a))

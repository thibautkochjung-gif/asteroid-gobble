class_name ThrusterFX
extends Sprite2D

# The flame is drawn by thruster_flame.gdshader on this sprite. Particle emitters are child nodes.
# Emitters use world coordinates and inherit the ship's velocity (inherit_velocity_ratio in their
# process material), so the exhaust leaves the nozzle at ship speed + exhaust speed, like real gas.

const MODEL_PARAMS: Array[StringName] = [&"core_color", &"mid_color", &"outer_color", &"hot_mid_color", &"hot_outer_color", &"brightness", &"flicker", &"distortion", &"shock_diamonds"] # What a model may change (apply_model)
const EXHAUST_REACH: float = 0.85 # Share of the drawn plume that counts as hot exhaust (the tip fades out)

@export var ramp_speed: float = 15.0 # How fast the flame grows and shrinks, in strength per second
@export var burn_up_time: float = 0.0 # Seconds of continuous firing to reach full burn. 0 disables burn
@export var burn_down_time: float = 1.0 # Seconds for a full burn to cool back down to 0
@export var trail_emitters: Array[GPUParticles2D] = [] # Emit while the flame is lit, density follows strength
@export var ignition_emitters: Array[GPUParticles2D] = [] # One-shot bursts when the thruster lights up

var _shown_strength: float = 0.0
var _burn: float = 0.0
var _was_firing: bool = false
var _flame_material: ShaderMaterial
var _base_scale := Vector2.ONE # The hull's flame, before a model scales it
var _base_params := {} # Shader parameter -> the hull's value, kept the first time a model changes it


func _ready() -> void:
	if _base_params.is_empty(): # Not sized by a model yet
		_flame_material = material as ShaderMaterial
		_base_scale = scale

	_flame_material.set_shader_parameter("time_offset", randf() * 100.0) # Desyncs the flicker between thrusters
	_flame_material.set_shader_parameter("strength", 0.0)

	# The sprite stays visible: hiding it would also hide the particles, which must outlive the flame.
	# At strength 0 the shader draws nothing.


func update_strength(target_strength: float, delta: float) -> void:
	var firing := target_strength > 0.0

	_shown_strength = move_toward(_shown_strength, target_strength, ramp_speed * delta)
	_update_burn(firing, delta)
	_update_particles(firing)
	_was_firing = firing

	_flame_material.set_shader_parameter("strength", _shown_strength)
	_flame_material.set_shader_parameter("burn", _burn)


func _update_burn(firing: bool, delta: float) -> void:
	if burn_up_time <= 0.0:
		return

	if firing:
		_burn = move_toward(_burn, 1.0, delta / burn_up_time)
	else:
		_burn = move_toward(_burn, 0.0, delta / maxf(burn_down_time, 0.01))


func _update_particles(firing: bool) -> void:
	if firing and not _was_firing:
		for emitter in ignition_emitters:
			emitter.restart()

	var lit := _shown_strength > 0.0

	for emitter in trail_emitters:
		emitter.emitting = lit
		emitter.amount_ratio = _shown_strength


# --- Thruster models (ThrusterModel)


# Sizes and colours the flame for a model. `use_model_look` false: the hull's own flame (a steam
# thruster burning fuel). Can run before _ready.
func apply_model(model: ThrusterModel, use_model_look: bool = true) -> void:
	if _flame_material == null:
		_flame_material = material as ShaderMaterial
		_base_scale = scale

	if _base_params.is_empty():
		for param in MODEL_PARAMS:
			_base_params[param] = _flame_material.get_shader_parameter(param)

	var looks_like_model := model != null and use_model_look
	scale = _base_scale * Vector2(model.flame_length, model.flame_width) if looks_like_model else _base_scale

	for param in MODEL_PARAMS:
		_flame_material.set_shader_parameter(param, _base_params[param])

	if not looks_like_model:
		return

	if model.recolor:
		_flame_material.set_shader_parameter(&"core_color", model.core_color)
		_flame_material.set_shader_parameter(&"mid_color", model.mid_color)
		_flame_material.set_shader_parameter(&"outer_color", model.outer_color)
		_flame_material.set_shader_parameter(&"hot_mid_color", model.hot_mid_color)
		_flame_material.set_shader_parameter(&"hot_outer_color", model.hot_outer_color)

	if model.brightness >= 0.0:
		_flame_material.set_shader_parameter(&"brightness", model.brightness)

	if model.flicker >= 0.0:
		_flame_material.set_shader_parameter(&"flicker", model.flicker)

	if model.distortion >= 0.0:
		_flame_material.set_shader_parameter(&"distortion", model.distortion)

	_flame_material.set_shader_parameter(&"shock_diamonds", model.shock_diamonds)


# How far the hot exhaust reaches at this strength, in global px: the drawn plume's length.
func get_exhaust_length(strength: float) -> float:
	var min_length: float = _get_param(&"min_length", 0.3)
	return _get_texture_size().x * global_scale.x * lerpf(min_length, 1.0, strength) * EXHAUST_REACH


# Half the plume at its widest, in global px.
func get_exhaust_half_width() -> float:
	var nozzle_width: float = _get_param(&"nozzle_width", 0.7)
	var flare: float = _get_param(&"flare", 1.0)
	return _get_texture_size().y * 0.5 * absf(global_scale.y) * nozzle_width * flare * EXHAUST_REACH


func _get_param(param: StringName, fallback: float) -> float:
	var mat := material as ShaderMaterial

	if mat == null:
		return fallback

	var value: Variant = mat.get_shader_parameter(param)
	return float(value) if value != null else fallback


func _get_texture_size() -> Vector2:
	return texture.get_size() if texture != null else Vector2.ZERO

class_name TrainGlow
extends Node2D

# Light around the mothership on the loading screen (DropLoader), drawn additively over the train:
# the reactor breathing, a halo on each deflector emitter, the running lights flashing one after
# the other, heat around the engine plumes. MothershipLights draws the plumes and the lights
# themselves; this only adds the glow. Positions in the train's space (Mothership's layout).

const REACTOR := Vector2(340.0, 0.0) # Same as MothershipArt's
const REACTOR_PERIOD: float = 5.2 # s, one breath
const EMITTER_COLOR := Color(0.55, 0.85, 0.95) # MothershipArt.SKY
const HEAT_COLOR := Color(1.0, 0.6, 0.25) # MothershipLights.FLAME
const FLASH_PERIOD: float = 1.6 # s between two flashes of the same running light
const FLASH_TIME: float = 0.22 # s a flash takes to fade
const FLASH_STAGGER: float = 0.27 # s between two lights' flashes
const PADDLE_ROOTS: Array[float] = [210.0, 470.0, 640.0] # Same as MothershipArt's
const PADDLE_TIP_Y: float = 326.0
const SPONSON_LIGHT := Vector2(70.0, 486.0)

var _time: float = 0.0
var _halo: GradientTexture2D


func _ready() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color.WHITE)
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	_halo = GradientTexture2D.new()
	_halo.gradient = gradient
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(0.5, 0.5)
	_halo.fill_to = Vector2(1.0, 0.5)
	_halo.width = 128
	_halo.height = 128

	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var breath := 0.5 + 0.5 * sin(_time * TAU / REACTOR_PERIOD)
	_glow(REACTOR, lerpf(110.0, 150.0, breath), Color(1.0, 0.85, 0.55, lerpf(0.3, 0.55, breath)))

	# The emitters pulse in a wave, like MothershipLights' rings
	var emitters := MothershipArt.get_emitters()

	for k in emitters.size():
		var pulse := 0.5 + 0.5 * sin(_time * 4.0 + k * 0.9)
		_glow(emitters[k], 40.0 + 30.0 * pulse, Color(EMITTER_COLOR, 0.2 + 0.4 * pulse))

	var lights := _get_running_lights()

	for i in lights.size():
		var since := fmod(_time + i * FLASH_STAGGER, FLASH_PERIOD)
		var flash := clampf(1.0 - since / FLASH_TIME, 0.0, 1.0)

		if flash > 0.0:
			var at: Vector2 = lights[i]
			var color := MothershipArt.LIGHT_RED if at.y < 0.0 else MothershipArt.LIGHT_GREEN
			_glow(at, 46.0, Color(color, 0.9 * flash))

	# Heat around each plume, flickering at its own rate
	for y in Mothership.ENGINE_Y:
		var flicker := 0.8 + 0.2 * sin(_time * 37.0 + y)
		var heat := Rect2(Mothership.ENGINE_EXIT_X - 300.0 * flicker, y - 60.0, 330.0 * flicker, 120.0)
		draw_texture_rect(_halo, heat, false, Color(HEAT_COLOR, 0.35 * flicker))


func _glow(at: Vector2, radius: float, color: Color) -> void:
	draw_texture_rect(_halo, Rect2(at - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, color)


# The red (port, -y) and green (starboard, +y) lights on the sponsons and the radiator tips.
func _get_running_lights() -> Array[Vector2]:
	var lights: Array[Vector2] = []

	for side: float in [-1.0, 1.0]:
		lights.append(Vector2(SPONSON_LIGHT.x, SPONSON_LIGHT.y * side))

		for root_x in PADDLE_ROOTS:
			lights.append(Vector2(root_x - 30.0, PADDLE_TIP_Y * side))

	return lights

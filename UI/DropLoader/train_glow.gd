class_name TrainGlow
extends Node2D

# Light around the mothership on the loading screen (DropLoader), drawn additively over the train:
# the stack (the reactor vent) breathing, the headlamp and the cowcatcher's marker lamps, the
# running lights flashing one after the other, heat around the engine plumes. MothershipLights
# draws the plumes and the lights themselves; this only adds the glow. Positions in the train's
# space (Mothership's layout).

const REACTOR_PERIOD: float = 5.2 # s, one breath of the stack
const LAMP_COLOR := Color(1.0, 0.95, 0.75) # MothershipArt.GLOW
const HEAT_COLOR := Color(1.0, 0.6, 0.25) # MothershipLights.FLAME
const FLASH_PERIOD: float = 1.6 # s between two flashes of the same running light
const FLASH_TIME: float = 0.22 # s a flash takes to fade
const FLASH_STAGGER: float = 0.27 # s between two lights' flashes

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
	_glow(MothershipArt.STACK, lerpf(70.0, 100.0, breath), Color(1.0, 0.7, 0.4, lerpf(0.3, 0.55, breath)))

	# The lamps up front, steady with a faint waver
	var waver := 0.9 + 0.1 * sin(_time * 3.1)
	_glow(MothershipArt.HEADLAMP, 70.0, Color(LAMP_COLOR, 0.45 * waver))

	for lamp in MothershipArt.get_marker_lamps():
		_glow(lamp, 50.0, Color(LAMP_COLOR, 0.4 * waver))

	var lights := MothershipArt.get_running_lights()

	for i in lights.size():
		var since := fmod(_time + i * FLASH_STAGGER, FLASH_PERIOD)
		var flash := clampf(1.0 - since / FLASH_TIME, 0.0, 1.0)

		if flash > 0.0:
			var at: Vector2 = lights[i]
			var color := MothershipArt.LIGHT_RED if at.y < 0.0 else MothershipArt.LIGHT_GREEN
			_glow(at, 46.0, Color(color, 0.9 * flash))

	# Heat around each plume, flickering at its own rate
	for exit in Mothership.get_engine_exits():
		var flicker := 0.8 + 0.2 * sin(_time * 37.0 + exit.origin.y)
		draw_set_transform_matrix(exit)
		draw_texture_rect(_halo, Rect2(-300.0 * flicker, -70.0, 330.0 * flicker, 140.0), false, Color(HEAT_COLOR, 0.35 * flicker))

	draw_set_transform_matrix(Transform2D.IDENTITY)


func _glow(at: Vector2, radius: float, color: Color) -> void:
	draw_texture_rect(_halo, Rect2(at - Vector2(radius, radius), Vector2(radius, radius) * 2.0), false, color)

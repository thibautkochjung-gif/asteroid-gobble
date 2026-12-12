class_name MothershipLights
extends Node2D

# The moving parts of the mothership's look, redrawn every frame: engine plumes, the player's
# slot lights, the stack (flicker, sparks), and the jump (flared engines, the streak behind the
# train).
# MothershipArt has the rest.

const FLAME := Color(1.0, 0.6, 0.25, 0.8)
const FLAME_CORE := Color(1.0, 0.92, 0.7)
const WARP_FLAME := Color(0.75, 0.9, 1.0, 0.9) # The plumes turn blue-white as the drive spools up
const WARP_PLUME_GROWTH: float = 2.5 # Plume length × (1 + this) at full spool
const STREAK_LENGTH: float = 9000.0 # px, the longest the streak behind the train gets
const PLUME_LENGTH: float = 360.0 # px
const PLUME_WIDTH: float = 46.0 # px, half, at the bell
const PLUME_CORE: float = 24.0 # px, half, at the bell
const SPARKS: int = 7
const SPARK_TRAVEL: float = 640.0 # px a spark drifts back over the boiler before it's out
const SPARK_PERIOD: float = 1.3 # s a spark lives
const STREAK_LINES: Array[float] = [-470.0, -300.0, -140.0, 0.0, 140.0, 300.0, 470.0] # y of the thin streaks

var model: Mothership # The train to draw. Null: the parent. The loading screen (DropLoader) sets a stand-in that isn't in the world
var _time: float = 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	var train := _get_train()

	if train == null:
		return

	_draw_streak(train)
	_draw_plumes(train.warp_glow)
	_draw_stack()
	_draw_slot_lights(train)


# The train to draw: the model if one is set, else the parent.
func _get_train() -> Mothership:
	if model != null:
		return model

	return get_parent() as Mothership


func _draw_plumes(glow: float) -> void:
	var flame := FLAME.lerp(WARP_FLAME, glow)

	for exit in Mothership.get_engine_exits():
		var flicker := 1.0 + 0.12 * sin(_time * 31.0 + exit.origin.y) + 0.06 * sin(_time * 53.0 + exit.origin.y * 0.3)
		var length := PLUME_LENGTH * flicker * (1.0 + glow * WARP_PLUME_GROWTH)
		var width := PLUME_WIDTH * (1.0 + glow * 0.6)
		draw_set_transform_matrix(exit)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -width), Vector2(-length, 0), Vector2(0, width)]), flame)
		draw_colored_polygon(PackedVector2Array([Vector2(0, -PLUME_CORE), Vector2(-length * 0.45, 0), Vector2(0, PLUME_CORE)]), FLAME_CORE)

	draw_set_transform_matrix(Transform2D.IDENTITY)


# The stack breathes, and sparks drift back over the boiler (the train moves ahead, they stay).
func _draw_stack() -> void:
	var stack := MothershipArt.STACK
	var flicker := 0.5 + 0.3 * sin(_time * 7.0) + 0.2 * sin(_time * 17.3)
	draw_circle(stack, 60.0 + 14.0 * flicker, Color(MothershipArt.EMBER, 0.1 + 0.08 * flicker))

	for i in SPARKS:
		var age := fmod(_time / SPARK_PERIOD + float(i) / SPARKS, 1.0)
		var drift := sin(i * 2.3 + _time * 2.0) * 26.0 * age
		var at := stack + Vector2(-age * SPARK_TRAVEL, drift + (i % 3 - 1) * 8.0)
		var size := lerpf(6.0, 2.0, age)
		draw_circle(at, size * 2.5, Color(MothershipArt.EMBER, 0.12 * (1.0 - age)))
		draw_rect(Rect2(at - Vector2(size, size) / 2.0, Vector2(size, size)), Color(MothershipArt.EMBER.lightened(0.3), 1.0 - age))


# After the jump: a pale band and thin lines trailing from the train's tail, fading out behind.
func _draw_streak(train: Mothership) -> void:
	if train.warp_trail <= 0.0:
		return

	var tail := train.extent.position.x
	var length := minf(train.warp_trail, STREAK_LENGTH)
	var bright := Color(0.85, 0.95, 1.0, 0.5)
	var clear := Color(bright, 0.0)
	var band := PackedVector2Array([Vector2(tail, -380.0), Vector2(tail, 380.0), Vector2(tail - length, 60.0), Vector2(tail - length, -60.0)])
	draw_polygon(band, PackedColorArray([bright, bright, clear, clear]))

	for k in STREAK_LINES.size():
		var y := STREAK_LINES[k]
		var line_length := length * (0.6 + 0.4 * absf(sin(k * 1.7)))
		draw_polygon(PackedVector2Array([Vector2(tail + 200.0, y - 5.0), Vector2(tail + 200.0, y + 5.0), Vector2(tail - line_length, y + 1.0), Vector2(tail - line_length, y - 1.0)]),
				PackedColorArray([Color.WHITE, Color.WHITE, Color(Color.WHITE, 0.0), Color(Color.WHITE, 0.0)]))


# Green: a chase running toward the front. Amber: blinking. Off: nothing.
func _draw_slot_lights(train: Mothership) -> void:
	var color := train.slot_light

	if color.a <= 0.0 or train.player_slot.is_empty():
		return

	var size: Vector2 = Mothership.SLOT_SIZE[train.player_slot.cls]
	var half := size / 2.0
	draw_set_transform_matrix(train.player_slot.xform)

	for i in 7:
		var x := lerpf(-half.x + 20.0, half.x - 30.0, i / 6.0)
		var lit := color

		if color == MothershipArt.LIGHT_GREEN:
			lit = color if posmod(i - floori(_time * 8.0), 3) == 0 else color.darkened(0.6)
		elif fmod(_time, 0.5) >= 0.25:
			lit = color.darkened(0.6)

		draw_rect(Rect2(x, -half.y + 6.0, 8, 6), lit)
		draw_rect(Rect2(x, half.y - 12.0, 8, 6), lit)

	draw_circle(Vector2(-half.x + 8.0, -half.y + 8.0), 6.0, color)
	draw_circle(Vector2(-half.x + 8.0, half.y - 8.0), 6.0, color)
	draw_set_transform_matrix(Transform2D.IDENTITY)

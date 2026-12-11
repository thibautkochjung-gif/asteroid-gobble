class_name MothershipLights
extends Node2D

# The moving parts of the mothership's look, redrawn every frame: engine plumes, the player's
# slot lights, the deflector emitters, and the jump (flared engines, the streak behind the train).
# MothershipArt has the rest.

const FLAME := Color(1.0, 0.6, 0.25, 0.8)
const FLAME_CORE := Color(1.0, 0.92, 0.7)
const WARP_FLAME := Color(0.75, 0.9, 1.0, 0.9) # The plumes turn blue-white as the drive spools up
const WARP_PLUME_GROWTH: float = 2.5 # Plume length × (1 + this) at full spool
const STREAK_LENGTH: float = 9000.0 # px, the longest the streak behind the train gets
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
	_draw_emitters()
	_draw_slot_lights(train)


# The train to draw: the model if one is set, else the parent.
func _get_train() -> Mothership:
	if model != null:
		return model

	return get_parent() as Mothership


func _draw_plumes(glow: float) -> void:
	var flame := FLAME.lerp(WARP_FLAME, glow)

	for y in Mothership.ENGINE_Y:
		var flicker := 1.0 + 0.12 * sin(_time * 31.0 + y) + 0.06 * sin(_time * 53.0 + y * 0.3)
		var exit := Vector2(Mothership.ENGINE_EXIT_X, y)
		var length := 320.0 * flicker * (1.0 + glow * WARP_PLUME_GROWTH)
		var width := 35.0 * (1.0 + glow * 0.6)
		draw_colored_polygon(PackedVector2Array([exit + Vector2(0, -width), exit + Vector2(-length, 0), exit + Vector2(0, width)]), flame)
		draw_colored_polygon(PackedVector2Array([exit + Vector2(0, -18), exit + Vector2(-length * 0.45, 0), exit + Vector2(0, 18)]), FLAME_CORE)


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


func _draw_emitters() -> void:
	var points := MothershipArt.get_emitters()

	for k in points.size():
		var pulse := 0.5 + 0.5 * sin(_time * 4.0 + k * 0.9)
		draw_circle(points[k], 14.0 + pulse * 6.0, Color(MothershipArt.SKY, 0.2 * pulse))
		draw_circle(points[k], 6.0, Color.WHITE)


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

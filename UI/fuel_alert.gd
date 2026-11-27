class_name FuelAlert
extends Control

# A big banner across the upper third of the screen when the fuel aboard drops to 50 %, 20 % and
# 10 %. Counts the same fuel as the cockpit's LOW FUEL light: the ship's tanks plus any drop tanks.
# Each step fires once on the way down. It can fire again only after the fuel has climbed back
# above it (an ice still, a fresh drop tank). Starting a run below a step fires it right away.
# The same warning goes to the cockpit terminal, so it's still there once the banner is gone.
# Sits full screen in the HUD and draws itself; the banner never gets wider than the screen.

const MARGIN: float = 12.0 # px kept clear on each side of the banner
const DESIGN_WIDTH: float = 760.0 # px. The banner's width on a wide screen; narrower screens scale it all down
const DESIGN_HEIGHT: float = 116.0
const STRIPE_HEIGHT: float = 10.0
const STRIPE_WIDTH: float = 12.0
const REARM_MARGIN: float = 0.03 # Fuel ratio above a step before it can fire again. No flicker around the line
const WARMUP_FRAMES: int = 2 # RunLink takes the missing fuel out a frame after the ship is ready
const TITLE_FONT: Font = preload("res://UI/Fonts/tektur_medium.ttf")
const LINE_FONT: Font = preload("res://UI/Fonts/ibm_plex_mono_bold.ttf")

@export var rooms: ShipRooms
@export var soft_points: ShipSoftPoints # Optional: drop tanks count too
@export var steps: Array[float] = [0.5, 0.2, 0.1] # Highest first
@export var titles: Array[String] = ["FUEL 50%", "FUEL 20%", "FUEL 10%"]
@export var lines: Array[String] = [
	"Half the fuel is gone. Keep enough for the way back.",
	"Fuel low. Start thinking about the pickup.",
	"Fuel critical. Call the mothership now.",
]
@export var colors: Array[Color] = [Color(1.0, 0.78, 0.2), Color(1.0, 0.52, 0.12), Color(1.0, 0.24, 0.16)]
@export var show_time: float = 4.5 # s on screen, fades included
@export var blink_time: float = 1.5 # s of blinking at the start
@export var open_time: float = 0.18 # s for the banner to slam open
@export var fade_time: float = 0.6

var _fired: Array[bool] = []
var _warmup: int = WARMUP_FRAMES
var _showing: int = -1 # Index in steps, -1: hidden
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fired.resize(steps.size())
	_fired.fill(false)


func _process(delta: float) -> void:
	if _warmup > 0:
		_warmup -= 1
		return

	_check_fuel()

	if _showing < 0:
		return

	_time += delta

	if _time >= show_time:
		_showing = -1

	queue_redraw()


func _check_fuel() -> void:
	var ratio := _get_fuel_ratio()

	if ratio < 0.0:
		return

	var crossed := -1

	for i in steps.size():
		if _fired[i]:
			if ratio > steps[i] + REARM_MARGIN:
				_fired[i] = false
		elif ratio <= steps[i]:
			_fired[i] = true
			crossed = i # Steps go highest first: the last one crossed is the most serious

	if crossed >= 0:
		_show(crossed)


# -1 if the ship carries no fuel at all.
func _get_fuel_ratio() -> float:
	if rooms == null:
		return -1.0

	var capacity := rooms.get_fuel_capacity()
	var fuel := rooms.get_fuel()

	if soft_points != null:
		capacity += soft_points.get_fuel_capacity()
		fuel += soft_points.get_fuel()

	if capacity <= 0.0:
		return -1.0

	return fuel / capacity


func _show(step: int) -> void:
	_showing = step
	_time = 0.0
	rooms.room_message.emit("Fuel down to %d%%" % roundi(steps[step] * 100.0))
	queue_redraw()


func _draw() -> void:
	if _showing < 0:
		return

	var scale_factor := minf(1.0, (size.x - MARGIN * 2.0) / DESIGN_WIDTH)
	var full_width := DESIGN_WIDTH * scale_factor
	var height := DESIGN_HEIGHT * scale_factor
	var opened := ease(clampf(_time / open_time, 0.0, 1.0), 0.4)
	var width := full_width * lerpf(0.15, 1.0, opened)
	var alpha := clampf(_time / open_time, 0.0, 1.0) * clampf((show_time - _time) / fade_time, 0.0, 1.0)
	var center := Vector2(size.x * 0.5, size.y * 0.28)
	var band := Rect2(center - Vector2(width, height) * 0.5, Vector2(width, height)).abs()
	var color := colors[_showing]
	var lit := _time > blink_time or fmod(_time, 0.3) < 0.2 or Settings.reduce_flashing

	draw_rect(band, Color(0.04, 0.04, 0.05, 0.88 * alpha))

	var stripe := STRIPE_HEIGHT * scale_factor
	_draw_hazard_strip(Rect2(band.position, Vector2(band.size.x, stripe)), color, alpha)
	_draw_hazard_strip(Rect2(band.position.x, band.end.y - stripe, band.size.x, stripe), color, alpha)

	if opened < 1.0:
		return # Text only once the banner is fully open: half-cut letters look broken

	var title_size := roundi(52.0 * scale_factor)
	var line_size := roundi(17.0 * scale_factor)
	var title_color := color if lit else color.darkened(0.6)
	var title_base := band.position.y + stripe + 6.0 * scale_factor + TITLE_FONT.get_ascent(title_size)
	var line_base := band.end.y - stripe - 12.0 * scale_factor
	var title_pos := Vector2(band.position.x, title_base)
	var line_pos := Vector2(band.position.x, line_base)

	draw_string_outline(TITLE_FONT, title_pos, titles[_showing], HORIZONTAL_ALIGNMENT_CENTER, band.size.x, title_size, roundi(6.0 * scale_factor), Color(0.0, 0.0, 0.0, alpha))
	draw_string(TITLE_FONT, title_pos, titles[_showing], HORIZONTAL_ALIGNMENT_CENTER, band.size.x, title_size, Color(title_color, alpha))
	draw_string(LINE_FONT, line_pos, lines[_showing], HORIZONTAL_ALIGNMENT_CENTER, band.size.x, line_size, Color(0.92, 0.9, 0.85, alpha))


# Black and colour diagonal stripes filling `rect`.
func _draw_hazard_strip(rect: Rect2, color: Color, alpha: float) -> void:
	draw_rect(rect, Color(0.06, 0.06, 0.06, alpha))

	var outline := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
	var slant := rect.size.y
	var x := rect.position.x

	while x - slant < rect.end.x:
		var stripe := PackedVector2Array([
			Vector2(x, rect.position.y),
			Vector2(x + STRIPE_WIDTH, rect.position.y),
			Vector2(x + STRIPE_WIDTH - slant, rect.end.y),
			Vector2(x - slant, rect.end.y),
		])

		for piece in Geometry2D.intersect_polygons(stripe, outline):
			draw_colored_polygon(piece, Color(color, alpha))

		x += STRIPE_WIDTH * 2.0

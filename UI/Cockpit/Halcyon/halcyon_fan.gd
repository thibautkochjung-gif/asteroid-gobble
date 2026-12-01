class_name HalcyonFan
extends Control

# The Halcyon cockpit's instrument: an art-deco fan of rose gold and black onyx in the bottom left
# corner, on a plinth along the bottom edge. The rest of the screen stays clear.
# - Outer band: the speed scale (it depends on the hull's lethal speed, so it is drawn live), with
#   the heavy-hit zone in rose and the lethal zone in crimson, and a polished pointer on the rim.
# - Middle band: fuel, cargo and hull gauges, filled with metal, in rose when they warn.
# - Inner band: the systems, a lamp each. Core: the radar (HudRadar, under a crystal).
# - Rim: the three warnings as stones. Plinth: speed digits and spin, the active hardpoint pair,
#   the soft points as stones.
# The metal and enamel are painted (Art/, made by _tools/halcyon/paint/fan_assets.py). Everything
# here is in design units, the fan's pivot on the bottom left corner: (0, 720) in the art, which is
# (0, size.y) on screen. HalcyonCockpit hands it `view` every frame.

const DESIGN_BOTTOM: float = 720.0
const SHEET_POSITION := Vector2(0.0, 452.0) # The base and fill sheets, in the art's coordinates
const SHEET_SIZE := Vector2(660.0, 268.0)
const R: float = 254.0 # The fan's radius
const SPEED_OUTER: float = R - 8.0
const GAUGE_INNER: float = R - 58.0
const GAUGE_OUTER: float = R - 53.0
const GAUGE_LABEL: float = R - 68.5
const GAUGE_A1: Array[float] = [86.0, 57.0, 28.0] # Fuel, cargo, hull: each fills down from here
const GAUGE_SPAN: float = 24.0
const STATUS_RADIUS: float = R - 99.5
const RADAR_CENTER := Vector2(50.912, 669.088) # 72 units from the pivot at 45°
const RADAR_GLASS: float = 39.0
const STONE_RADIUS: float = 7.2 # In the stone sprites, which are 60 units square
const PLINTH_X: float = R + 14.0
const HARD_X: float = R + 94.0
const HARD_STEP: float = 104.0
const AUX_X: float = R + 322.0
const AUX_WIDTH: float = 58.0
const AUX_STONE_RADIUS: float = 4.8
const ART := "res://UI/Cockpit/Halcyon/Art/"

@export var display_font: Font # Italiana: numerals
@export var serif_font: Font # Instrument Serif: module names
@export var italic_font: Font # Instrument Serif italic: captions
@export var mono_font: Font # DM Mono: keys, small figures
@export var sans_font: Font # Jura: system names

var view: Dictionary = {} # Set by HalcyonCockpit every frame

var _time: float = 0.0
var _base: Texture2D = load(ART + "halcyon_fan_base.png")
var _fills: Texture2D = load(ART + "halcyon_fan_fills.png")
var _pointer: Texture2D = load(ART + "halcyon_pointer.png")
var _index: Texture2D = load(ART + "halcyon_index.png")
var _bar: Texture2D = load(ART + "halcyon_bar.png")
var _stones: Dictionary[String, Texture2D] = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	for stone_name in ["crimson", "rose", "amber", "violet"]:
		for state in ["lit", "dark"]:
			_stones["%s_%s" % [stone_name, state]] = load(ART + "halcyon_stone_%s_%s.png" % [stone_name, state])


func _process(delta: float) -> void:
	_time += delta


## Art coordinates (pivot at (0, 720)) to this control's.
func at(art: Vector2) -> Vector2:
	return Vector2(art.x, art.y - DESIGN_BOTTOM + size.y)


## A point at `radius` from the pivot, `degrees` counter-clockwise from the right.
func polar(radius: float, degrees: float) -> Vector2:
	var angle := deg_to_rad(degrees)
	return Vector2(cos(angle), -sin(angle)) * radius + Vector2(0.0, size.y)


func get_radar_center() -> Vector2:
	return at(RADAR_CENTER)


## The fan and the plinth, for the cockpit's free view rect.
func get_top() -> float:
	return size.y - R - 30.0


func _draw() -> void:
	if view.is_empty():
		return

	draw_texture_rect(_base, Rect2(at(SHEET_POSITION), SHEET_SIZE), false)
	_draw_speed()
	_draw_gauges()
	_draw_status()
	_draw_warnings()
	_draw_plinth()


# --- Outer band: speed


func _draw_speed() -> void:
	var tape_max: float = view["tape_max"]
	var heavy: float = view["heavy_speed"]
	var lethal: float = view["lethal_speed"]
	var outer := SPEED_OUTER

	_draw_arc_deg(outer - 4.0, _speed_angle(lethal, tape_max), _speed_angle(heavy, tape_max), HalcyonPalette.ROSE, 2.2)
	_draw_arc_deg(outer - 4.0, _speed_angle(tape_max, tape_max), _speed_angle(lethal, tape_max), HalcyonPalette.CRIMSON, 2.2)

	var steps := _get_speed_steps(tape_max)
	var value := 0.0

	while value <= tape_max + 0.01:
		var angle := _speed_angle(value, tape_max)

		if is_zero_approx(fmod(value, steps.x)):
			draw_set_transform(polar(outer - 11.0, angle), -deg_to_rad(angle))
			draw_texture_rect(_index, Rect2(-1.5, -2.5, 12.5, 6.0), false)
			draw_set_transform(Vector2.ZERO)

			if value < tape_max - 0.01:
				# Serif figures: Italiana's 4 and 6 read as 1 and o this small
				_draw_metal_text(serif_font, polar(outer - 21.0, angle) + Vector2(0.0, 4.0), "%d" % roundi(value), 11, HORIZONTAL_ALIGNMENT_CENTER)
		else:
			draw_line(polar(outer - 1.5, angle), polar(outer - 5.5, angle), Color(HalcyonPalette.METAL, 0.8), 0.6, true)

		value += steps.y

	var speed_angle := _speed_angle(view["speed"], tape_max)
	draw_set_transform(polar(outer - 15.0, speed_angle), -deg_to_rad(speed_angle))
	draw_texture_rect(_pointer, Rect2(-4.0, -14.0, 26.0, 28.0), false)
	draw_set_transform(Vector2.ZERO)


func _speed_angle(value: float, tape_max: float) -> float:
	return 87.0 - 84.0 * clampf(value / tape_max, 0.0, 1.0)


# Major and minor steps (m/s): about six numerals on the scale.
func _get_speed_steps(tape_max: float) -> Vector2:
	for major: float in [20.0, 50.0, 100.0, 200.0, 500.0]:
		if tape_max / major <= 7.0:
			return Vector2(major, major / 5.0)

	return Vector2(1000.0, 200.0)


# --- Middle band: fuel, cargo, hull


func _draw_gauges() -> void:
	var gauges: Array = view["gauges"]

	for i in gauges.size():
		var gauge: Dictionary = gauges[i]
		var a1: float = GAUGE_A1[i]
		var ratio: float = gauge["ratio"]
		var state: int = gauge["state"]

		if ratio > 0.0:
			var points := _sector(GAUGE_INNER, GAUGE_OUTER, a1 - GAUGE_SPAN * ratio, a1)

			if state == HudAnnunciator.State.OFF:
				var uvs := PackedVector2Array()
				var origin := at(SHEET_POSITION)

				for point in points:
					uvs.append((point - origin) / SHEET_SIZE)

				draw_polygon(points, PackedColorArray([Color.WHITE]), uvs, _fills)
			else:
				var color := _warning_color(state)
				draw_colored_polygon(_sector(GAUGE_INNER - 2.0, GAUGE_OUTER + 2.0, a1 - GAUGE_SPAN * ratio - 0.5, a1), Color(color, 0.3))
				draw_colored_polygon(points, color)

		var lit := state != HudAnnunciator.State.OFF
		var label := "%s  %d%%" % [gauge["name"], roundi(ratio * 100.0)]
		_draw_text_along(italic_font, GAUGE_LABEL, a1 - GAUGE_SPAN / 2.0, label, 10, HalcyonPalette.METAL_HIGH if lit else HalcyonPalette.DIM)


# The ring between two radii, from a0 to a1 degrees.
func _sector(inner: float, outer: float, a0: float, a1: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var steps := maxi(int(absf(a1 - a0) / 1.5), 2)

	for i in steps + 1:
		points.append(polar(outer, lerpf(a0, a1, float(i) / steps)))

	for i in steps + 1:
		points.append(polar(inner, lerpf(a1, a0, float(i) / steps)))

	return points


# --- Inner band: systems


func _draw_status() -> void:
	var items: Array = view["status"]
	var step := 22.0 if items.size() <= 4 else 88.0 / items.size()

	for i in items.size():
		var item: Dictionary = items[i]
		var angle := 79.0 - i * step
		# The lamp sits just before the label's first letter, however long the label
		var half_width := sans_font.get_string_size(item["text"], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 8).x / 2.0
		var dot := polar(STATUS_RADIUS, angle + rad_to_deg((half_width + 6.0) / STATUS_RADIUS))
		var state: StringName = item["state"]
		var color := HalcyonPalette.LAMP_OFF
		var text_color := HalcyonPalette.DIM

		match state:
			&"on":
				color = HalcyonPalette.METAL_HIGH
				text_color = HalcyonPalette.TEXT
			&"warn":
				color = HalcyonPalette.ROSE
				text_color = HalcyonPalette.TEXT
			&"bad":
				color = _blink(HalcyonPalette.CRIMSON)
				text_color = HalcyonPalette.TEXT

		if state != &"off":
			draw_circle(dot, 5.0, Color(color, 0.2))
			draw_circle(dot, 3.2, Color(color, 0.3))

		draw_circle(dot, 2.0, color)
		_draw_text_along(sans_font, STATUS_RADIUS - 1.0, angle, item["text"], 8, text_color)


# --- Rim: warning stones


func _draw_warnings() -> void:
	var warnings: Array = view["warnings"]

	for i in warnings.size():
		var warning: Dictionary = warnings[i]
		var angle := 74.0 - i * 29.0
		var state: int = warning["state"]
		var lit := state == HudAnnunciator.State.CAUTION or state == HudAnnunciator.State.ALARM and fmod(_time, 0.8) < 0.5
		_draw_stone(polar(R + 2.0, angle), warning["stone"], lit, 1.0)
		var label_at := polar(R + 19.0, angle) + Vector2(0.0, 3.0)
		draw_string(italic_font, label_at, warning["text"], HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, HalcyonPalette.TEXT if state != HudAnnunciator.State.OFF else HalcyonPalette.DIM)


func _draw_stone(center: Vector2, stone: String, lit: bool, scale_factor: float) -> void:
	var texture: Texture2D = _stones["%s_%s" % [stone, "lit" if lit else "dark"]]
	var half := 30.0 * scale_factor
	draw_texture_rect(texture, Rect2(center - Vector2(half, half), Vector2(half, half) * 2.0), false)


# --- Plinth: speed digits, the active pair, soft points


func _draw_plinth() -> void:
	var speed_text := "%d" % roundi(view["speed"])
	var alert: float = view["overspeed_alert"]
	_draw_metal_text(display_font, at(Vector2(PLINTH_X, 711.0)), speed_text, 25, HORIZONTAL_ALIGNMENT_LEFT, HalcyonPalette.METAL.lerp(HalcyonPalette.CRIMSON, alert))
	var x := PLINTH_X + display_font.get_string_size(speed_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 25).x + 3.0
	draw_string(italic_font, at(Vector2(x, 699.0)), "m/s", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 10, HalcyonPalette.DIM)
	draw_string(mono_font, at(Vector2(x, 711.0)), "%+d°/s" % roundi(view["spin"]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, 7, HalcyonPalette.METAL)

	var pair_text: String = view["pair_text"]

	if not pair_text.is_empty():
		draw_string(mono_font, at(Vector2(HARD_X, 692.0)), pair_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 6, HalcyonPalette.DIM)

	var keys: Array = view["hardpoints"]

	for i in mini(keys.size(), 2):
		_draw_hardpoint(keys[i], HARD_X + i * HARD_STEP, ["I", "II"][i])

	var aux: Array = view["aux"]
	var step := 18.0 if aux.size() <= 4 else AUX_WIDTH / maxf(aux.size() - 1, 1.0)

	for i in aux.size():
		var key: Dictionary = aux[i]
		var center := at(Vector2(AUX_X + i * step, 696.0))
		var state: StringName = key["state"]
		var stone := "crimson" if state == &"broken" else "violet"
		var lit := state == &"engaged" or state == &"broken" and fmod(_time, 0.8) < 0.5
		_draw_stone(center, stone, lit, AUX_STONE_RADIUS / STONE_RADIUS)
		draw_string(mono_font, center + Vector2(-10.0, 16.5), key["key"], HORIZONTAL_ALIGNMENT_CENTER, 20.0, 6, HalcyonPalette.METAL if lit else HalcyonPalette.DIM)


func _draw_hardpoint(key: Dictionary, x: float, numeral: String) -> void:
	var state: StringName = key["state"]
	var name_color := HalcyonPalette.TEXT

	match state:
		&"cooldown":
			name_color = Color("c8b896")
		&"empty":
			name_color = HalcyonPalette.DIM
		&"broken":
			name_color = _blink(HalcyonPalette.CRIMSON)
		&"firing":
			name_color = HalcyonPalette.METAL_HIGH

	_draw_metal_text(display_font, at(Vector2(x, 707.0)), numeral, 12, HORIZONTAL_ALIGNMENT_LEFT)
	draw_string(serif_font, at(Vector2(x + 16.0, 707.0)), key["name"], HORIZONTAL_ALIGNMENT_LEFT, 64.0, 13, name_color)
	draw_string(mono_font, at(Vector2(x + 54.0, 707.0)), key["key"], HORIZONTAL_ALIGNMENT_RIGHT, 40.0, 6, HalcyonPalette.DIM)

	var bar_at := at(Vector2(x + 16.0, 710.3))
	var health: float = key["health"]
	draw_line(bar_at + Vector2(0.0, 0.8), bar_at + Vector2(78.0, 0.8), HalcyonPalette.ONYX, 1.6)

	if health >= 0.6:
		draw_texture_rect(_bar, Rect2(bar_at, Vector2(78.0 * health, 1.6)), false)
	else:
		draw_rect(Rect2(bar_at, Vector2(78.0 * health, 1.6)), HalcyonPalette.ROSE if health >= 0.2 else HalcyonPalette.CRIMSON)

	var cooldown: float = key["cooldown"]

	if cooldown > 0.0:
		draw_line(bar_at + Vector2(0.0, 3.7), bar_at + Vector2(78.0 * (1.0 - cooldown), 3.7), HalcyonPalette.DIM, 0.8)


# --- Helpers


# Applied metal lettering: a dark drop shadow, then the metal colour.
func _draw_metal_text(font: Font, baseline: Vector2, words: String, font_size: int, alignment: HorizontalAlignment, color: Color = HalcyonPalette.METAL) -> void:
	var width := -1.0
	var origin := baseline

	if alignment == HORIZONTAL_ALIGNMENT_CENTER:
		width = font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		origin.x -= width / 2.0

	draw_string(font, origin + Vector2(0.5, 0.9), words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, HalcyonPalette.SHADOW)
	draw_string(font, origin, words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)


# Text centred on a point of a circle, turned to follow it (reads left to right going clockwise).
func _draw_text_along(font: Font, radius: float, degrees: float, words: String, font_size: int, color: Color) -> void:
	var width := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var height := font.get_ascent(font_size) - font.get_descent(font_size)
	draw_set_transform(polar(radius, degrees), deg_to_rad(90.0 - degrees))
	draw_string(font, Vector2(-width / 2.0, height / 2.0), words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
	draw_set_transform(Vector2.ZERO)


func _draw_arc_deg(radius: float, from_degrees: float, to_degrees: float, color: Color, width: float) -> void:
	var steps := maxi(int(absf(to_degrees - from_degrees) / 1.5), 2)
	draw_arc(Vector2(0.0, size.y), radius, -deg_to_rad(from_degrees), -deg_to_rad(to_degrees), steps, color, width, true)


func _warning_color(state: int) -> Color:
	if state == HudAnnunciator.State.ALARM:
		return _blink(HalcyonPalette.CRIMSON)

	return HalcyonPalette.ROSE


func _blink(color: Color) -> Color:
	return color if fmod(_time, 0.8) < 0.5 else Color(color, 0.3)

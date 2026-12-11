class_name CdsSight
extends Control

# The CDS cockpit's head-up display: red gunsight symbology, no panels.
# - Bottom strip, left to right: the speed tape (it scrolls, the caret stays in the middle), the
#   spin tape (fixed, the caret moves), the magazine belt with the active hardpoint pair under it,
#   the soft point keys, fuel and cargo.
# - Left, under the radar: damage control. The hull's bar, then the worn parts, worst first. When
#   they don't all fit, the last line counts the rest.
# - Top: the status boxes on the left, the warnings in the middle. The radio log (a RichTextLabel)
#   and the guild contracts sit on the right; the radar (HudRadar) on the left edge, framed here.
# Everything is laid out from the edges and from fractions of the width, so a wide screen spreads
# the blocks apart instead of leaving empty strips.
# It knows nothing about the ship: CdsCockpit hands it `view` every frame.

const STRIP_HEIGHT: float = 104.0
const SPEED_CENTER: float = 0.15 # Fractions of the width
const SPIN_CENTER: float = 0.41
const MAGAZINE_LEFT: float = 0.53
const AUX_LEFT: float = 0.70
const STORES_LEFT: float = 0.83
const SPEED_HALF: float = 150.0 # Half the speed tape's width
const SPEED_SCALE: float = 2.2 # px per m/s on the speed tape
const SPIN_HALF: float = 110.0
const MAGAZINE_WIDTH: float = 170.0
const MAX_BELT_ROUNDS: int = 32 # Bigger magazines share ticks
const AUX_KEY: float = 30.0
const AUX_GAP: float = 6.0
const STORES_RIGHT: float = 30.0 # From the screen's right edge
const STORE_SEGMENTS: int = 24
const WARNING_SIZE := Vector2(104.0, 26.0)
const WARNING_GAP: float = 8.0
const TOP: float = 22.0
const STATUS_SIZE := Vector2(72.0, 18.0)
const STATUS_GAP: float = 6.0
const RADAR_RADIUS: float = 72.0
const RADAR_LEFT: float = 26.0 # From the screen's left edge to the scope's rim
const RADAR_HEIGHT: float = 0.42 # The scope's centre, as a fraction of the height
const DAMAGE_GAP: float = 22.0 # From the scope's rim to the damage control block
const DAMAGE_WIDTH: float = 184.0
const DAMAGE_ROW: float = 14.0
const HULL_SEGMENTS: int = 20

@export var heading_font: Font
@export var font: Font
@export var bold_font: Font

var view: Dictionary = {} # Set by CdsCockpit every frame

var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_time += delta


func _draw() -> void:
	if view.is_empty():
		return

	_draw_strip()
	_draw_speed_tape()
	_draw_spin_tape()
	_draw_magazine()
	_draw_hardpoints()
	_draw_aux()
	_draw_stores()
	_draw_status()
	_draw_warnings()
	_draw_scope_frame()
	_draw_damage_control()


func get_strip_top() -> float:
	return size.y - STRIP_HEIGHT


func get_radar_center() -> Vector2:
	return Vector2(RADAR_LEFT + RADAR_RADIUS, size.y * RADAR_HEIGHT)


# --- Pieces


func _draw_strip() -> void:
	var top := get_strip_top()
	draw_rect(Rect2(0.0, top, size.x, STRIP_HEIGHT), CdsPalette.SHADE)
	_line(Vector2(0.0, top), Vector2(size.x, top), Color(CdsPalette.RED, 0.6), 1.0)


func _draw_speed_tape() -> void:
	var speed: float = view["speed"]
	var heavy: float = view["heavy_speed"]
	var lethal: float = view["lethal_speed"]
	var center := size.x * SPEED_CENTER
	var top := get_strip_top() + 10.0
	var span := SPEED_HALF / SPEED_SCALE
	var value := maxf(floorf((speed - span) / 5.0) * 5.0, 0.0)

	while value <= speed + span:
		var x := center + (value - speed) * SPEED_SCALE
		var is_major := is_zero_approx(fmod(value, 20.0))
		var color := CdsPalette.RED if is_major else CdsPalette.DIM
		var width := 1.5

		if value >= lethal:
			color = _blink(CdsPalette.HOT)
			width = 3.0
		elif value >= heavy:
			width = 3.0

		_line(Vector2(x, top), Vector2(x, top + (12.0 if is_major else 6.0)), color, width)

		if is_major:
			_text(font, Vector2(x - 20.0, top + 28.0), "%d" % roundi(value), 11, color, false, HORIZONTAL_ALIGNMENT_CENTER, 40.0)

		value += 5.0

	# Caret and readout, under the middle of the tape
	var caret_top := top + 34.0
	draw_colored_polygon(PackedVector2Array([Vector2(center, caret_top), Vector2(center - 6.0, caret_top + 8.0), Vector2(center + 6.0, caret_top + 8.0)]), CdsPalette.RED)
	var box := Rect2(center - 44.0, caret_top + 12.0, 88.0, 34.0)
	var alert: float = view["overspeed_alert"]
	var digits_color := CdsPalette.RED.lerp(CdsPalette.HOT, alert)

	if alert > 0.0:
		digits_color = _blink(digits_color)

	_box(box, digits_color)
	_text(heading_font, Vector2(box.position.x, box.end.y - 7.0), "%03d" % mini(roundi(speed), 999), 26, digits_color, true, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
	var left := center - SPEED_HALF
	_text(heading_font, Vector2(left, box.position.y + 14.0), "SPD", 12, CdsPalette.RED)
	_text(font, Vector2(left, box.position.y + 30.0), "m/s", 10, CdsPalette.DIM)

	if speed >= lethal:
		_text(bold_font, Vector2(box.end.x + 12.0, box.position.y + 22.0), "LETHAL", 11, _blink(CdsPalette.HOT))
	elif speed >= heavy:
		_text(bold_font, Vector2(box.end.x + 12.0, box.position.y + 22.0), "HEAVY HIT", 11, CdsPalette.RED)


func _draw_spin_tape() -> void:
	var spin: float = view["spin"]
	var spin_range: float = view["spin_range"]
	var center := size.x * SPIN_CENTER
	var top := get_strip_top() + 10.0
	var steps := 30

	for i in steps + 1:
		var value := -spin_range + spin_range * 2.0 * i / steps
		var x := center + value / spin_range * SPIN_HALF
		var is_major := i % 5 == 0
		_line(Vector2(x, top), Vector2(x, top + (12.0 if is_major else 6.0)), CdsPalette.RED if is_major else CdsPalette.DIM, 1.5)

		if is_major:
			var label := "0" if is_zero_approx(value) else "%+d" % roundi(value)
			_text(font, Vector2(x - 20.0, top + 28.0), label, 11, CdsPalette.RED, false, HORIZONTAL_ALIGNMENT_CENTER, 40.0)

	var at := center + clampf(spin / spin_range, -1.0, 1.0) * SPIN_HALF
	var caret_top := top + 34.0
	draw_colored_polygon(PackedVector2Array([Vector2(at, caret_top), Vector2(at - 6.0, caret_top + 8.0), Vector2(at + 6.0, caret_top + 8.0)]), CdsPalette.RED)
	var turning := ""

	if spin > 0.5:
		turning = " ↻"
	elif spin < -0.5:
		turning = " ↺"

	var readout := "ROT %d °/s%s" % [absi(roundi(spin)), turning]
	_text(heading_font, Vector2(center - 100.0, caret_top + 30.0), readout, 14, CdsPalette.RED, true, HORIZONTAL_ALIGNMENT_CENTER, 200.0)


# The rounds in the weapons' magazines as a belt of ticks, the reserve beside the count.
func _draw_magazine() -> void:
	var left := size.x * MAGAZINE_LEFT
	var top := get_strip_top() + 8.0
	var capacity: int = view["magazine_capacity"]

	if capacity <= 0:
		_text(heading_font, Vector2(left, top + 12.0), "NO MAGAZINE", 12, CdsPalette.DIM)
		return

	var loaded: int = view["magazine_loaded"]
	_text(heading_font, Vector2(left, top + 12.0), "MAG %d / %d" % [loaded, capacity], 12, CdsPalette.RED)
	_text(font, Vector2(left, top + 12.0), "+%d" % view["ammo_reserve"], 11, CdsPalette.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT, MAGAZINE_WIDTH)
	var ticks := mini(capacity, MAX_BELT_ROUNDS)
	var lit := roundi(float(loaded) / capacity * ticks)
	var pitch := MAGAZINE_WIDTH / ticks

	for i in ticks:
		var rect := Rect2(left + i * pitch, top + 18.0, maxf(pitch - 2.0, 1.0), 12.0)
		draw_rect(rect, CdsPalette.RED if i < lit else CdsPalette.OFF)


# The active pair's two keys under the belt: key, weapon, a health line.
func _draw_hardpoints() -> void:
	var left := size.x * MAGAZINE_LEFT
	var top := get_strip_top() + 46.0
	var keys: Array = view["hardpoints"]
	var chip_width := (MAGAZINE_WIDTH - 6.0) / 2.0

	for i in keys.size():
		var rect := Rect2(left + i * (chip_width + 6.0), top, chip_width, 26.0)
		_draw_chip(rect, keys[i])

	_text(font, Vector2(left, top + 44.0), view["pair_text"], 10, CdsPalette.DIM)


func _draw_chip(rect: Rect2, key: Dictionary) -> void:
	var state: StringName = key["state"]
	var color := CdsPalette.RED
	var ink := CdsPalette.RED

	match state:
		&"empty":
			color = CdsPalette.DIM
			ink = CdsPalette.DIM
		&"broken":
			color = _blink(CdsPalette.HOT)
			ink = color
		&"cooldown":
			ink = CdsPalette.DIM

	if state == &"firing":
		draw_rect(rect, CdsPalette.RED)
		ink = CdsPalette.INK
	else:
		draw_rect(rect, CdsPalette.SHADE)

		if state == &"cooldown":
			var ready_part: float = 1.0 - key["cooldown"]
			draw_rect(Rect2(rect.position, Vector2(rect.size.x * ready_part, rect.size.y)), Color(CdsPalette.RED, 0.18))

	_box(rect, color)
	var key_text: String = key["key"]
	var key_width := bold_font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	_text(bold_font, rect.position + Vector2(6.0, 16.0), key_text, 10, ink)
	var name_left := 6.0 + key_width + 6.0
	var name_width := rect.size.x - name_left - 6.0
	var name_text: String = key["name"]
	var name_size := HudText.fit_size(heading_font, name_text, name_width, 12)
	_text(heading_font, rect.position + Vector2(name_left, 16.0), name_text, name_size, ink)

	if state != &"empty":
		var line := Rect2(rect.position + Vector2(6.0, rect.size.y - 5.0), Vector2(rect.size.x - 12.0, 2.0))
		draw_rect(line, CdsPalette.OFF)
		var health: float = key["health"]
		draw_rect(Rect2(line.position, Vector2(line.size.x * health, line.size.y)), _health_color(health, state == &"broken"))


func _draw_aux() -> void:
	var left := size.x * AUX_LEFT
	var right := size.x * STORES_LEFT - 20.0
	var top := get_strip_top() + 12.0
	var keys: Array = view["aux"]
	var key_size := AUX_KEY

	if not keys.is_empty():
		key_size = minf(AUX_KEY, (right - left) / keys.size() - AUX_GAP)

	for i in keys.size():
		var key: Dictionary = keys[i]
		var state: StringName = key["state"]
		var rect := Rect2(left + i * (key_size + AUX_GAP), top, key_size, key_size)
		var color := CdsPalette.RED
		var ink := CdsPalette.RED

		match state:
			&"empty":
				color = CdsPalette.DIM
				ink = CdsPalette.DIM
			&"broken":
				color = _blink(CdsPalette.HOT)
				ink = color

		if state == &"engaged":
			draw_rect(rect, CdsPalette.RED)
			ink = CdsPalette.INK
		else:
			draw_rect(rect, CdsPalette.SHADE)

		_box(rect, color)
		_text(heading_font, Vector2(rect.position.x, rect.end.y - 8.0), key["key"], 16, ink, false, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)
		var name_text: String = key["short"]
		var name_size := HudText.fit_size(font, name_text, rect.size.x + AUX_GAP, 10)
		_text(font, Vector2(rect.position.x - AUX_GAP / 2.0, rect.end.y + 14.0), name_text, name_size, color, false, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x + AUX_GAP)

	_text(font, Vector2(left, top + key_size + 34.0), view["door_text"], 10, view["door_color"])


func _draw_stores() -> void:
	var left := size.x * STORES_LEFT
	var width := size.x - STORES_RIGHT - left
	var top := get_strip_top() + 10.0
	_draw_store(left, top, width, "FUEL", view["fuel_text"], view["fuel"], view["fuel_state"])
	_draw_store(left, top + 40.0, width, "CARGO", view["cargo_text"], view["cargo"], view["cargo_state"])


func _draw_store(left: float, top: float, width: float, label: String, value: String, ratio: float, state: int) -> void:
	var color := _warning_color(state)
	_text(heading_font, Vector2(left, top + 10.0), label, 12, color)
	_text(heading_font, Vector2(left, top + 10.0), value, 12, color, false, HORIZONTAL_ALIGNMENT_RIGHT, width)
	var pitch := width / STORE_SEGMENTS
	var lit := roundi(ratio * STORE_SEGMENTS)

	for i in STORE_SEGMENTS:
		draw_rect(Rect2(left + i * pitch, top + 16.0, maxf(pitch - 2.0, 1.0), 8.0), color if i < lit else CdsPalette.OFF)


func _draw_status() -> void:
	var items: Array = view["status"]

	for i in items.size():
		var item: Dictionary = items[i]
		var column := i % 2
		var row := floori(i / 2.0)
		var rect := Rect2(Vector2(24.0 + column * (STATUS_SIZE.x + STATUS_GAP), TOP + row * (STATUS_SIZE.y + STATUS_GAP)), STATUS_SIZE)
		var color := CdsPalette.DIM

		match item["state"]:
			&"on":
				color = CdsPalette.RED
			&"warn":
				color = CdsPalette.HOT
			&"bad":
				color = _blink(CdsPalette.HOT)

		draw_rect(rect, CdsPalette.SHADE)
		_box(rect, color)
		_text(heading_font, Vector2(rect.position.x, rect.end.y - 5.0), item["text"], 11, color, false, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)


# Off: a dark outline. Caution: a bright outline. Alarm: filled, blinking.
func _draw_warnings() -> void:
	var warnings: Array = view["warnings"]
	var total := WARNING_SIZE.x * warnings.size() + WARNING_GAP * (warnings.size() - 1)
	var left := (size.x - total) / 2.0

	for i in warnings.size():
		var warning: Dictionary = warnings[i]
		var state: int = warning["state"]
		var rect := Rect2(Vector2(left + i * (WARNING_SIZE.x + WARNING_GAP), TOP), WARNING_SIZE)
		var ink := CdsPalette.DIM

		if state == HudAnnunciator.State.ALARM and fmod(_time, 0.5) < 0.3:
			draw_rect(rect, CdsPalette.RED)
			ink = CdsPalette.INK
		else:
			draw_rect(rect, CdsPalette.SHADE)

			if state != HudAnnunciator.State.OFF:
				ink = CdsPalette.HOT if state == HudAnnunciator.State.CAUTION else CdsPalette.RED

		_box(rect, CdsPalette.RED if state != HudAnnunciator.State.OFF else CdsPalette.DIM, 2.0 if state == HudAnnunciator.State.CAUTION else 1.0)
		_text(heading_font, Vector2(rect.position.x, rect.end.y - 8.0), warning["text"], 13, ink, false, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)


# Spokes and a rim around the radar, with its range above.
func _draw_scope_frame() -> void:
	var center := get_radar_center()
	draw_circle(center, RADAR_RADIUS, CdsPalette.SHADE)
	_arc(center, RADAR_RADIUS, Color(CdsPalette.RED, 0.8), 1.5)
	_arc(center, RADAR_RADIUS * 2.0 / 3.0, Color(CdsPalette.DIM, 0.8), 1.0)

	for i in 8:
		var direction := Vector2.from_angle(TAU * i / 8.0)
		var inner := RADAR_RADIUS - (10.0 if i % 2 == 0 else 5.0)
		draw_line(center + direction * inner, center + direction * RADAR_RADIUS, CdsPalette.RED, 1.5)

	_text(heading_font, Vector2(center.x - 80.0, center.y - RADAR_RADIUS - 10.0), "SCOPE " + view["radar_range"], 12, CdsPalette.RED, false, HORIZONTAL_ALIGNMENT_CENTER, 160.0)


# Under the scope, down to the strip.
func _draw_damage_control() -> void:
	var left := RADAR_LEFT
	var top := get_radar_center().y + RADAR_RADIUS + DAMAGE_GAP
	var bottom := get_strip_top() - 12.0
	var hull: float = view["hull"]
	var hull_color := _warning_color(view["hull_state"])
	var parts: Array = view["worn_parts"]
	var rows_top := top + 46.0
	var max_rows := maxi(floori((bottom - rows_top) / DAMAGE_ROW), 1)
	var rows := clampi(parts.size(), 1, max_rows)
	var panel := Rect2(left - 8.0, top - 6.0, DAMAGE_WIDTH + 16.0, rows_top - top + rows * DAMAGE_ROW + 12.0)
	draw_rect(panel, CdsPalette.SHADE)
	_text(heading_font, Vector2(left, top + 10.0), "DMG CONTROL", 12, CdsPalette.RED)
	_text(heading_font, Vector2(left, top + 28.0), "HULL", 12, hull_color)
	_text(heading_font, Vector2(left, top + 28.0), "%d%%" % roundi(hull * 100.0), 12, hull_color, false, HORIZONTAL_ALIGNMENT_RIGHT, DAMAGE_WIDTH)
	var pitch := DAMAGE_WIDTH / HULL_SEGMENTS
	var lit := ceili(hull * HULL_SEGMENTS) # A scratched hull still lights its last segment

	for i in HULL_SEGMENTS:
		draw_rect(Rect2(left + i * pitch, top + 34.0, maxf(pitch - 2.0, 1.0), 8.0), hull_color if i < lit else CdsPalette.OFF)

	if parts.is_empty():
		_text(font, Vector2(left, rows_top + 11.0), "PARTS NOMINAL", 10, CdsPalette.DIM)
		return

	var shown := parts.size() if parts.size() <= max_rows else max_rows - 1

	for i in shown:
		var part: Dictionary = parts[i]
		var baseline := Vector2(left, rows_top + i * DAMAGE_ROW + 11.0)
		var color := _health_color(part["ratio"], part["broken"])
		var value := "DEAD" if part["broken"] else "%d%%" % part["percent"]
		var value_width := 40.0
		var name_text: String = part["name"]
		var name_size := HudText.fit_size(font, name_text, DAMAGE_WIDTH - value_width - 6.0, 10)
		_text(font, baseline, name_text, name_size, color)
		_text(bold_font, baseline, value, 10, color, false, HORIZONTAL_ALIGNMENT_RIGHT, DAMAGE_WIDTH)

	if shown < parts.size():
		var baseline := Vector2(left, rows_top + shown * DAMAGE_ROW + 11.0)
		_text(font, baseline, "+%d MORE WORN" % (parts.size() - shown), 10, CdsPalette.DIM)


# --- Drawing helpers


# A line with a soft red halo under it, like the symbology glowing on the glass.
func _line(from: Vector2, to: Vector2, color: Color, width: float) -> void:
	draw_line(from, to, Color(CdsPalette.GLOW, CdsPalette.GLOW.a * color.a), width + 4.0)
	draw_line(from, to, color, width)


func _arc(center: Vector2, radius: float, color: Color, width: float) -> void:
	draw_arc(center, radius, 0.0, TAU, 72, Color(CdsPalette.GLOW, CdsPalette.GLOW.a * color.a), width + 4.0)
	draw_arc(center, radius, 0.0, TAU, 72, color, width)


func _box(rect: Rect2, color: Color, width: float = 1.0) -> void:
	draw_rect(rect.grow(1.0), Color(CdsPalette.GLOW, CdsPalette.GLOW.a * color.a * 0.6), false, 3.0)
	draw_rect(rect, color, false, width)


# Text on the sight. `glow` adds a soft red halo, for the big readouts.
func _text(used_font: Font, baseline: Vector2, text: String, font_size: int, color: Color, glow: bool = false, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	if glow:
		draw_string_outline(used_font, baseline, text, alignment, width, font_size, 6, Color(CdsPalette.GLOW, CdsPalette.GLOW.a * color.a))

	draw_string(used_font, baseline, text, alignment, width, font_size, color)


func _blink(color: Color) -> Color:
	return color if fmod(_time, 0.5) < 0.3 else Color(color, color.a * 0.35)


func _warning_color(state: int) -> Color:
	match state:
		HudAnnunciator.State.CAUTION:
			return CdsPalette.HOT
		HudAnnunciator.State.ALARM:
			return _blink(CdsPalette.HOT)

	return CdsPalette.RED


func _health_color(health: float, is_broken: bool) -> Color:
	if is_broken or health < 0.2:
		return _blink(CdsPalette.HOT)

	if health < 0.5:
		return CdsPalette.HOT

	return CdsPalette.RED

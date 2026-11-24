class_name KestrelCanopy
extends Control

# The Kestrel cockpit's head-up display: cyan lines projected on the canopy, no panels.
# - Left edge: the speed tape, a bowed scale from 0 (bottom) to past lethal speed (top). Ticks turn
#   amber where a head-on hit gets heavy and red where it kills. The readout sits inside the bow.
# - Right edge: the spin tape, zero in the middle, clockwise up. Readout inside the bow.
# - Top centre: the warnings box (impact, cargo, low fuel) and the status lights under it.
# - Bottom centre: the radar ring (HudRadar draws the scope), the hull's wireframe at its centre
#   with a dot per thruster, fuel and cargo as segmented arcs around it, hardpoint keys on its
#   left, soft point keys on its right.
# The same layer is drawn twice: once normally, once as a faint rufous ghost a few px off
# (is_ghost), like the HUD reflecting off the canopy's inner pane.
# It knows nothing about the ship: KestrelCockpit hands it `view` every frame.

const FRAME_INSET: float = 14.0
const FRAME_ARM: float = 46.0
const TAPE_INSET: float = 190.0 # From the screen edge to the ends of a tape
const TAPE_BOW: float = 120.0 # How far the bezier's control point sits outside the ends
const TAPE_TOP: float = 200.0 # Above the screen's middle
const TAPE_BOTTOM: float = 190.0 # Below the screen's middle
const TAPE_STEPS: int = 40
const READOUT_INSET: float = 156.0 # Readouts start this far from the screen edge, clear of the tape and its caret
const RADAR_RADIUS: float = 96.0
const RADAR_BOTTOM: float = 120.0 # From the screen's bottom to the radar's centre
const GAUGE_GAP: float = 14.0 # From the radar's rim to the fuel and cargo arcs
const GAUGE_SEGMENTS: int = 14
const WIRE_SIZE: float = 58.0 # The hull's longest side, in px, at the radar's centre
const CHIP_SIZE := Vector2(150.0, 28.0)
const CHIP_GAP: float = 6.0
const CHIP_BLOCK_GAP: float = 196.0 # From the screen's middle to the near edge of a key block
const CHIP_BOTTOM: float = 30.0 # From the screen's bottom to the lowest row of keys
const CAUTION_SIZE := Vector2(300.0, 26.0)
const CAUTION_TOP: float = 22.0
const STATUS_BASELINE: float = 72.0
const GHOST_MIN_TEXT_SIZE: int = 13 # Smaller text has no ghost: doubled, it stops being readable

@export var is_ghost: bool = false
@export_range(0.0, 1.0) var ghost_alpha: float = 0.32
@export var heading_font: Font
@export var font: Font
@export var bold_font: Font

var view: Dictionary = {} # Set by KestrelCockpit every frame

var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_time += delta


func _draw() -> void:
	if view.is_empty():
		return

	_draw_frame()
	_draw_speed_tape()
	_draw_spin_tape()
	_draw_cautions()
	_draw_status()
	_draw_radar_ring()
	_draw_wire()
	_draw_gauges()
	_draw_hardpoint_keys()
	_draw_aux_keys()
	_draw_footer()


# --- Pieces


func _draw_frame() -> void:
	var color := _c(Color(KestrelPalette.CYAN, 0.45))
	var corners := [Vector2(FRAME_INSET, FRAME_INSET), Vector2(size.x - FRAME_INSET, FRAME_INSET), Vector2(FRAME_INSET, size.y - FRAME_INSET), Vector2(size.x - FRAME_INSET, size.y - FRAME_INSET)]

	for corner: Vector2 in corners:
		var along_x := Vector2(FRAME_ARM if corner.x < size.x / 2.0 else -FRAME_ARM, 0.0)
		var along_y := Vector2(0.0, FRAME_ARM if corner.y < size.y / 2.0 else -FRAME_ARM)
		draw_polyline(PackedVector2Array([corner + along_y, corner, corner + along_x]), color, 2.0)


func _draw_speed_tape() -> void:
	var speed: float = view["speed"]
	var tape_max: float = view["tape_max"]
	var heavy: float = view["heavy_speed"]
	var lethal: float = view["lethal_speed"]
	var side := -1.0
	_draw_tape_line(side, 0.0, 1.0, Color(KestrelPalette.CYAN, 0.5), 1.5)
	var at := 1.0 - clampf(speed / tape_max, 0.0, 1.0)
	var fill_color := KestrelPalette.CYAN

	if speed >= lethal:
		fill_color = KestrelPalette.BAD
	elif speed >= heavy:
		fill_color = KestrelPalette.WARN

	_draw_tape_line(side, at, 1.0, fill_color, 3.0)
	var step := 25.0
	var value := 0.0

	while value <= tape_max + 0.1:
		var is_major := is_zero_approx(fmod(value, 100.0))
		var color := KestrelPalette.CYAN

		if value >= lethal:
			color = KestrelPalette.BAD
		elif value >= heavy:
			color = KestrelPalette.WARN

		_draw_tick(side, 1.0 - value / tape_max, 12.0 if is_major else 6.0, Color(color, 0.9 if is_major else 0.5), "%d" % roundi(value) if is_major else "")
		value += step

	_draw_caret(side, at, fill_color)

	# Readout, inside the bow
	var left := READOUT_INSET
	var top := size.y / 2.0 - 48.0
	var digits_color: Color = KestrelPalette.TEXT.lerp(KestrelPalette.BAD, view["overspeed_alert"])
	_text(font, Vector2(left, top + 10.0), "VEL", 10, KestrelPalette.DIM)
	_text(heading_font, Vector2(left - 2.0, top + 50.0), "%03d" % mini(roundi(speed), 999), 40, digits_color, true)
	_text(font, Vector2(left, top + 66.0), "m/s %+d/s" % roundi(view["accel"]), 11, KestrelPalette.DIM)
	_text(font, Vector2(left, top + 82.0), "MAX ACC %d m/s²" % roundi(view["max_accel"]), 11, KestrelPalette.CYAN)

	if speed >= lethal:
		_text(bold_font, Vector2(left, top + 98.0), "LETHAL", 11, _blink(KestrelPalette.BAD))
	elif speed >= heavy:
		_text(bold_font, Vector2(left, top + 98.0), "HEAVY HIT", 11, KestrelPalette.WARN)
	else:
		_text(font, Vector2(left, top + 98.0), "HEAVY > %d" % roundi(heavy), 10, Color(KestrelPalette.WARN, 0.75))


func _draw_spin_tape() -> void:
	var spin: float = view["spin"]
	var spin_range: float = view["spin_range"]
	var side := 1.0
	_draw_tape_line(side, 0.0, 1.0, Color(KestrelPalette.CYAN, 0.5), 1.5)
	var at := 0.5 - clampf(spin / spin_range, -1.0, 1.0) * 0.5
	_draw_tape_line(side, minf(at, 0.5), maxf(at, 0.5), KestrelPalette.CYAN, 3.0)
	var step := spin_range / 6.0
	var value := -spin_range

	while value <= spin_range + 0.1:
		var is_major := is_zero_approx(fmod(absf(value), spin_range / 2.0))
		var label := ""

		if is_major:
			label = "0" if is_zero_approx(value) else "%+d" % roundi(value)

		_draw_tick(side, 0.5 - value / spin_range * 0.5, 12.0 if is_major else 6.0, Color(KestrelPalette.CYAN, 0.9 if is_major else 0.5), label)
		value += step

	_draw_caret(side, at, KestrelPalette.CYAN)

	var right := size.x - READOUT_INSET
	var top := size.y / 2.0 - 48.0
	var width := 140.0
	var turning := "CW" if spin > 0.5 else ("CCW" if spin < -0.5 else "")
	_text(font, Vector2(right - width, top + 10.0), "SPIN", 10, KestrelPalette.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT, width)
	_text(heading_font, Vector2(right - width + 2.0, top + 50.0), "%d" % absi(roundi(spin)), 40, KestrelPalette.TEXT, true, HORIZONTAL_ALIGNMENT_RIGHT, width)
	_text(font, Vector2(right - width, top + 66.0), ("°/s " + turning).strip_edges(), 11, KestrelPalette.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT, width)
	_text(font, Vector2(right - width, top + 82.0), "HDG %03d°" % roundi(view["heading"]), 11, KestrelPalette.CYAN, false, HORIZONTAL_ALIGNMENT_RIGHT, width)


# The warnings, boxed with corner brackets that take the colour of the worst one.
func _draw_cautions() -> void:
	var rect := Rect2(Vector2((size.x - CAUTION_SIZE.x) / 2.0, CAUTION_TOP), CAUTION_SIZE)
	var warnings: Array = view["warnings"]
	var worst := 0

	for warning: Dictionary in warnings:
		worst = maxi(worst, warning["state"])

	var bracket_color := Color(KestrelPalette.LINE, 1.0)

	if worst == HudAnnunciator.State.ALARM:
		bracket_color = KestrelPalette.BAD
	elif worst == HudAnnunciator.State.CAUTION:
		bracket_color = KestrelPalette.WARN

	_draw_brackets(rect, bracket_color, 8.0)
	var slot_width := rect.size.x / warnings.size()

	for i in warnings.size():
		var warning: Dictionary = warnings[i]
		var state: int = warning["state"]
		var color := Color(KestrelPalette.DIM, 0.45)
		var used_font := font

		if state == HudAnnunciator.State.CAUTION:
			color = KestrelPalette.WARN
			used_font = bold_font
		elif state == HudAnnunciator.State.ALARM:
			color = _blink(KestrelPalette.BAD)
			used_font = bold_font

		var origin := Vector2(rect.position.x + slot_width * i, rect.position.y + 17.0)
		_text(used_font, origin, warning["text"], 11, color, state != HudAnnunciator.State.OFF, HORIZONTAL_ALIGNMENT_CENTER, slot_width)


# A row of lights under the warnings: a diamond (filled when on) and a name each.
func _draw_status() -> void:
	var items: Array = view["status"]
	var gap := 18.0
	var widths: Array[float] = []
	var total := 0.0

	for item: Dictionary in items:
		var width: float = 12.0 + font.get_string_size(item["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
		widths.append(width)
		total += width

	total += gap * maxi(items.size() - 1, 0)
	var x := (size.x - total) / 2.0

	for i in items.size():
		var item: Dictionary = items[i]
		var color := Color(KestrelPalette.DIM, 0.6)
		var is_lit := true

		match item["state"]:
			&"on":
				color = KestrelPalette.CYAN
			&"warn":
				color = KestrelPalette.WARN
			&"bad":
				color = _blink(KestrelPalette.BAD)
			_:
				is_lit = false

		var center := Vector2(x + 4.0, STATUS_BASELINE - 4.0)
		var diamond := PackedVector2Array([center + Vector2(0.0, -4.0), center + Vector2(4.0, 0.0), center + Vector2(0.0, 4.0), center + Vector2(-4.0, 0.0)])

		if is_lit:
			draw_colored_polygon(diamond, _c(color))
		else:
			diamond.append(diamond[0])
			draw_polyline(diamond, _c(color), 1.0)

		_text(font, Vector2(x + 12.0, STATUS_BASELINE), item["text"], 10, color)
		x += widths[i] + gap


func _draw_radar_ring() -> void:
	var center := get_radar_center()
	draw_arc(center, RADAR_RADIUS, 0.0, TAU, 96, _c(Color(KestrelPalette.CYAN, 0.7)), 1.5)
	var caption := "HULL %d%%" % roundi(view["hull"] * 100.0)
	var caption_color := KestrelPalette.DIM

	if view["hull"] < 0.25:
		caption_color = KestrelPalette.BAD
	elif view["hull"] < 0.5:
		caption_color = KestrelPalette.WARN

	_text(font, Vector2(center.x - 100.0, center.y - RADAR_RADIUS - 8.0), caption, 10, caption_color, false, HORIZONTAL_ALIGNMENT_CENTER, 200.0)
	_text(font, Vector2(center.x - 100.0, center.y + RADAR_RADIUS - 10.0), view["radar_range"], 9, KestrelPalette.DIM, false, HORIZONTAL_ALIGNMENT_CENTER, 200.0)


# The hull seen from above at the radar's centre, turned like the ship (the radar is north-up),
# with a dot per thruster in its health colour: Kestrel jets are fragile.
func _draw_wire() -> void:
	var center := get_radar_center()
	var wire_transform := Transform2D(view["rotation"], center).scaled_local(Vector2.ONE * view["wire_scale"])
	var outline := _c(Color(KestrelPalette.CYAN, 0.55))

	for polygon: PackedVector2Array in view["hull_polygons"]:
		var points := wire_transform * polygon
		points.append(points[0])
		draw_polyline(points, outline, 1.0)

	for thruster: Dictionary in view["thrusters"]:
		var at: Vector2 = wire_transform * (thruster["position"] as Vector2)
		draw_rect(Rect2(at - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), _c(_health_color(thruster["health"], thruster["broken"])))


# Fuel on the left of the radar, cargo on the right, each a segmented arc filling from the bottom.
func _draw_gauges() -> void:
	var center := get_radar_center()
	var radius := RADAR_RADIUS + GAUGE_GAP
	_draw_segments(center, radius, 110.0, 250.0, view["fuel"], view["fuel_color"])
	_draw_segments(center, radius, 70.0, -70.0, view["cargo"], view["cargo_color"])
	var label_width := 70.0
	var left := center.x - radius - 18.0 - label_width
	var right := center.x + radius + 18.0
	_text(font, Vector2(left, center.y + 36.0), "FUEL", 9, KestrelPalette.DIM, false, HORIZONTAL_ALIGNMENT_RIGHT, label_width)
	_text(bold_font, Vector2(left, center.y + 52.0), view["fuel_text"], 13, view["fuel_color"], false, HORIZONTAL_ALIGNMENT_RIGHT, label_width)
	_text(font, Vector2(right, center.y + 36.0), "CARGO", 9, KestrelPalette.DIM)
	_text(bold_font, Vector2(right, center.y + 52.0), view["cargo_text"], 13, view["cargo_color"])


func _draw_hardpoint_keys() -> void:
	var keys: Array = view["hardpoints"]
	var block_width := CHIP_SIZE.x * 2.0 + CHIP_GAP
	var left := size.x / 2.0 - CHIP_BLOCK_GAP - block_width
	var top := _draw_key_block(keys, left)
	_text(font, Vector2(left, top - 8.0), view["pair_text"], 10, KestrelPalette.CYAN)


func _draw_aux_keys() -> void:
	var keys: Array = view["aux"]
	var block_width := CHIP_SIZE.x * 2.0 + CHIP_GAP
	var left := size.x / 2.0 + CHIP_BLOCK_GAP
	var top := _draw_key_block(keys, left)
	_text(font, Vector2(left, top - 8.0), "AUX", 10, KestrelPalette.CYAN)
	_text(font, Vector2(left, top - 8.0), view["door_text"], 10, view["door_color"], false, HORIZONTAL_ALIGNMENT_RIGHT, block_width)


func _draw_footer() -> void:
	var baseline := size.y - 12.0
	_text(font, Vector2(40.0, baseline), view["hint_text"], 10, Color(KestrelPalette.DIM, 0.8))
	_text(font, Vector2(size.x - 340.0, baseline), "KESTREL DYNAMICS", 9, Color(KestrelPalette.DIM, 0.45), false, HORIZONTAL_ALIGNMENT_RIGHT, 300.0)


# --- Keys


# Two keys per row, the last row CHIP_BOTTOM above the screen's bottom. Returns the top of the block.
func _draw_key_block(keys: Array, left: float) -> float:
	var rows := maxi(ceili(keys.size() / 2.0), 1)
	var bottom := size.y - CHIP_BOTTOM
	var top := bottom - rows * CHIP_SIZE.y - (rows - 1) * CHIP_GAP

	for i in keys.size():
		var column := i % 2
		var row := floori(i / 2.0)
		var at := Vector2(left + column * (CHIP_SIZE.x + CHIP_GAP), top + row * (CHIP_SIZE.y + CHIP_GAP))
		_draw_chip(Rect2(at, CHIP_SIZE), keys[i])

	return top


# One key: side bars, the key's name, the module's name, a health line at the bottom.
func _draw_chip(rect: Rect2, key: Dictionary) -> void:
	var state: StringName = key["state"]
	var alpha := 1.0 if key.get("active", true) else 0.45
	var bar_color := KestrelPalette.CYAN
	var name_color := KestrelPalette.TEXT

	match state:
		&"empty":
			bar_color = KestrelPalette.LINE
			name_color = KestrelPalette.DIM
		&"broken":
			bar_color = KestrelPalette.BAD
			name_color = KestrelPalette.BAD
		&"cooldown":
			name_color = KestrelPalette.DIM

	draw_rect(rect, _c(Color(KestrelPalette.GLASS, 0.5 * alpha)))

	if state == &"firing" or state == &"engaged":
		draw_rect(rect, _c(Color(KestrelPalette.CYAN, 0.22 * alpha)))
	elif state == &"cooldown":
		var ready_part: float = 1.0 - key["cooldown"]
		draw_rect(Rect2(rect.position, Vector2(rect.size.x * ready_part, rect.size.y)), _c(Color(KestrelPalette.CYAN, 0.1 * alpha)))

	draw_rect(Rect2(rect.position, Vector2(2.0, rect.size.y)), _c(Color(bar_color, alpha)))
	draw_rect(Rect2(Vector2(rect.end.x - 2.0, rect.position.y), Vector2(2.0, rect.size.y)), _c(Color(bar_color, alpha)))
	var key_text: String = key["key"]
	var key_width := bold_font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
	_text(bold_font, rect.position + Vector2(8.0, 17.0), key_text, 10, Color(bar_color, alpha))
	var name_left := 8.0 + key_width + 8.0
	var name_width := rect.size.x - name_left - 8.0
	var name_text: String = key["name"]
	var name_font := font if state == &"empty" else heading_font # Tektur's Y reads as a V this small
	var name_size := HudText.fit_size(name_font, name_text, name_width, 11)
	_text(name_font, rect.position + Vector2(name_left, 17.0), name_text, name_size, Color(name_color, alpha))

	if state != &"empty":
		var line := Rect2(rect.position + Vector2(8.0, rect.size.y - 4.0), Vector2(rect.size.x - 16.0, 2.0))
		draw_rect(line, _c(Color(KestrelPalette.LINE, alpha)))
		var health: float = key["health"]
		draw_rect(Rect2(line.position, Vector2(line.size.x * health, line.size.y)), _c(Color(_health_color(health, state == &"broken"), alpha)))


# --- Drawing helpers


func get_radar_center() -> Vector2:
	return Vector2(size.x / 2.0, size.y - RADAR_BOTTOM)


# A point on a tape. u = 0 at the top end, 1 at the bottom end. side = -1 left edge, 1 right edge.
func _tape_point(side: float, u: float) -> Vector2:
	var end_x := TAPE_INSET if side < 0.0 else size.x - TAPE_INSET
	var control_x := end_x + side * TAPE_BOW
	var top := size.y / 2.0 - TAPE_TOP
	var bottom := size.y / 2.0 + TAPE_BOTTOM
	var x := (1.0 - u) * (1.0 - u) * end_x + 2.0 * (1.0 - u) * u * control_x + u * u * end_x
	var y := lerpf(top, bottom, u) # The control point sits halfway down, so y is linear in u
	return Vector2(x, y)


# Unit vector pointing out of the screen (away from the middle) at u.
func _tape_outward(side: float, u: float) -> Vector2:
	var tangent := _tape_point(side, minf(u + 0.01, 1.0)) - _tape_point(side, maxf(u - 0.01, 0.0))
	return Vector2(tangent.y, -tangent.x).normalized() * side


func _draw_tape_line(side: float, from_u: float, to_u: float, color: Color, width: float) -> void:
	if to_u - from_u <= 0.0:
		return

	var points := PackedVector2Array()
	var steps := maxi(ceili(TAPE_STEPS * (to_u - from_u)), 1)

	for i in steps + 1:
		points.append(_tape_point(side, lerpf(from_u, to_u, float(i) / steps)))

	draw_polyline(points, _c(color), width)


func _draw_tick(side: float, u: float, length: float, color: Color, label: String) -> void:
	var at := _tape_point(side, u)
	var outward := _tape_outward(side, u)
	draw_line(at, at + outward * length, _c(color), 1.5)

	if label.is_empty():
		return

	var label_at := at + outward * 30.0
	_text(font, Vector2(label_at.x - 20.0, label_at.y + 4.0), label, 10, Color(color, 0.85), false, HORIZONTAL_ALIGNMENT_CENTER, 40.0)


# A triangle on the inner side of a tape, pointing at the current value.
func _draw_caret(side: float, u: float, color: Color) -> void:
	var at := _tape_point(side, u)
	var inward := -_tape_outward(side, u)
	var along := inward.orthogonal()
	var tip := at + inward * 4.0
	var base := at + inward * 15.0
	draw_colored_polygon(PackedVector2Array([tip, base + along * 6.0, base - along * 6.0]), _c(color))


func _draw_segments(center: Vector2, radius: float, from_degrees: float, to_degrees: float, ratio: float, color: Color) -> void:
	var span := (to_degrees - from_degrees) / GAUGE_SEGMENTS

	for i in GAUGE_SEGMENTS:
		var start := deg_to_rad(from_degrees + span * i)
		var end := deg_to_rad(from_degrees + span * (i + 0.72))
		var is_on := i < roundi(ratio * GAUGE_SEGMENTS)
		var segment_color := color if is_on else KestrelPalette.LINE
		draw_arc(center, radius, minf(start, end), maxf(start, end), 4, _c(segment_color), 7.0)


func _draw_brackets(rect: Rect2, color: Color, arm: float) -> void:
	var c := _c(color)
	var p := rect.position
	var e := rect.end
	draw_polyline(PackedVector2Array([Vector2(p.x, p.y + arm), p, Vector2(p.x + arm, p.y)]), c, 1.5)
	draw_polyline(PackedVector2Array([Vector2(e.x - arm, p.y), Vector2(e.x, p.y), Vector2(e.x, p.y + arm)]), c, 1.5)
	draw_polyline(PackedVector2Array([Vector2(e.x, e.y - arm), e, Vector2(e.x - arm, e.y)]), c, 1.5)
	draw_polyline(PackedVector2Array([Vector2(p.x + arm, e.y), Vector2(p.x, e.y), Vector2(p.x, e.y - arm)]), c, 1.5)


# Text on the canopy. `glow` adds a soft cyan halo (not on the ghost, which is faint already).
# The ghost only doubles the big readouts: small text doubled a few px off turns to mush.
func _text(used_font: Font, baseline: Vector2, text: String, font_size: int, color: Color, glow: bool = false, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
	if is_ghost and font_size < GHOST_MIN_TEXT_SIZE:
		return

	if glow and not is_ghost:
		draw_string_outline(used_font, baseline, text, alignment, width, font_size, 6, KestrelPalette.GLOW)

	draw_string(used_font, baseline, text, alignment, width, font_size, _c(color))


# Every colour goes through here, so the ghost can repaint the whole layer in rufous.
func _c(color: Color) -> Color:
	if is_ghost:
		return Color(KestrelPalette.RUFOUS, color.a * ghost_alpha)

	return color


func _blink(color: Color) -> Color:
	return color if fmod(_time, 0.5) < 0.3 else Color(color, color.a * 0.35)


static func _health_color(health: float, is_broken: bool) -> Color:
	if is_broken or health < 0.2:
		return KestrelPalette.BAD

	if health < 0.5:
		return KestrelPalette.WARN

	return KestrelPalette.CYAN

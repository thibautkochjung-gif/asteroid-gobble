extends "res://_tools/halcyon/halcyon_face.gd"

# MOCKUP. Proposal C · Spectrograph: everything in one lacquered ribbon across the top, the
# bottom of the screen left open except the radar.
# - Ribbon, left to right: speed (big numerals over a hairline scale), the spectrograph, the
#   active pair and the soft points, then fuel, cargo and hull.
# - The spectrograph is the built-in scanner at work: one emission line per material, as tall
#   as the amount of it in every rock within reach. Gold and platinum at a glance, before you
#   even pick a rock.
# - The richest rock in reach gets a fine bracket in the view, and a bearing needle on the radar.
# - Warnings hang under the ribbon like tags. The log sits on the right, under the ribbon.

const RIBBON_HEIGHT: float = 96.0
const SPEED_WIDTH: float = 230.0
const KEYS_WIDTH: float = 250.0
const STORES_WIDTH: float = 210.0
const RADAR_RADIUS: float = 70.0
const SPECTRUM := {
	CellMaterials.Id.WATER_ICE: 0.07,
	CellMaterials.Id.IRON: 0.21,
	CellMaterials.Id.COBALT: 0.36,
	CellMaterials.Id.GOLD: 0.52,
	CellMaterials.Id.PLATINUM: 0.67,
	CellMaterials.Id.TANZANITE: 0.81,
	CellMaterials.Id.RUBY: 0.93,
}


func place(cockpit: Control) -> void:
	var radar: Control = cockpit.get("radar")
	radar.size = Vector2.ONE * RADAR_RADIUS * 2.0
	radar.position = _radar_center() - radar.size / 2.0
	var terminal: Control = cockpit.get("terminal")
	terminal.position = Vector2(size.x - terminal.size.x - 26.0, RIBBON_HEIGHT + 18.0)


func get_free_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2(0.0, RIBBON_HEIGHT + 50.0, cockpit_size.x, cockpit_size.y - RIBBON_HEIGHT - 60.0)


func get_key_hints_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2((cockpit_size.x - 700.0) / 2.0, cockpit_size.y - 70.0, 700.0, 48.0)


func get_contracts_position(cockpit: Control) -> Vector2:
	return Vector2(cockpit.size.x - 26.0 - HudContracts.WIDTH, RIBBON_HEIGHT + 120.0)


func _radar_center() -> Vector2:
	return Vector2(34.0 + RADAR_RADIUS, size.y - 34.0 - RADAR_RADIUS)


func _draw() -> void:
	if view.is_empty():
		return

	_draw_best_rock()
	_draw_ribbon()
	_draw_speed()
	_draw_spectrum()
	_draw_keys()
	_draw_stores()
	_draw_tags()
	_draw_radar_bezel()


# --- The ribbon


func _draw_ribbon() -> void:
	draw_rect(Rect2(0.0, 0.0, size.x, RIBBON_HEIGHT + 6.0), Color(0.0, 0.0, 0.0, 0.3))
	draw_rect(Rect2(0.0, 0.0, size.x, RIBBON_HEIGHT), Color(PALETTE.LACQUER, 0.94))

	# A faint sheen along the top: lacquer, not glass
	draw_rect(Rect2(0.0, 0.0, size.x, 2.0), Color(PALETTE.LACQUER_HIGH, 1.0))
	_line(Vector2(0.0, RIBBON_HEIGHT), Vector2(size.x, RIBBON_HEIGHT), PALETTE.CHAMPAGNE, 1.0)
	_line(Vector2(0.0, RIBBON_HEIGHT - 4.0), Vector2(size.x, RIBBON_HEIGHT - 4.0), Color(PALETTE.CHAMPAGNE, 0.25), 1.0)

	for x: float in [SPEED_WIDTH, _keys_left(), _stores_left()]:
		_line(Vector2(x, 14.0), Vector2(x, RIBBON_HEIGHT - 16.0), PALETTE.PLUM, 1.0)


func _keys_left() -> float:
	return size.x - STORES_WIDTH - KEYS_WIDTH


func _stores_left() -> float:
	return size.x - STORES_WIDTH


func _draw_speed() -> void:
	var speed: float = view["speed"]
	var alert: float = view["overspeed_alert"]
	var x := 26.0
	var color := PALETTE.IVORY.lerp(PALETTE.CRIMSON, alert)
	_text(display, Vector2(x, 54.0), "%d" % roundi(speed), 46, color)
	var number_width := _text_width(display, "%d" % roundi(speed), 46)
	_text(italic, Vector2(x + number_width + 6.0, 54.0), "m/s", 16, PALETTE.MAUVE)
	_text(mono, Vector2(x, 54.0), "%+d°/s" % roundi(view["spin"]), 11, PALETTE.CHAMPAGNE_DIM, HORIZONTAL_ALIGNMENT_RIGHT, SPEED_WIDTH - 52.0)
	_text(italic, Vector2(x, 36.0), "spin", 11, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, SPEED_WIDTH - 52.0)

	# Hairline scale with the heavy and lethal zones
	var width := SPEED_WIDTH - 52.0
	var y := 72.0
	var tape_max: float = view["tape_max"]
	var heavy: float = view["heavy_speed"]
	var lethal: float = view["lethal_speed"]
	_line(Vector2(x, y), Vector2(x + width, y), Color(PALETTE.CHAMPAGNE, 0.4), 1.0)
	_line(Vector2(x + width * heavy / tape_max, y), Vector2(x + width * lethal / tape_max, y), PALETTE.ROSE, 3.0)
	_line(Vector2(x + width * lethal / tape_max, y), Vector2(x + width, y), PALETTE.CRIMSON, 3.0)
	var steps := _speed_steps(tape_max)
	var value := 0.0

	while value <= tape_max + 0.01:
		var tick_x := x + width * value / tape_max
		var is_major := is_zero_approx(fmod(value, steps.x))
		_line(Vector2(tick_x, y - (4.0 if is_major else 2.0)), Vector2(tick_x, y + (4.0 if is_major else 2.0)), PALETTE.CHAMPAGNE_DIM, 1.0)
		value += steps.y

	var caret_x := x + width * clampf(speed / tape_max, 0.0, 1.0)
	draw_colored_polygon(PackedVector2Array([Vector2(caret_x, y + 2.0), Vector2(caret_x - 4.0, y + 9.0), Vector2(caret_x + 4.0, y + 9.0)]), PALETTE.IVORY)


# --- The spectrograph


func _draw_spectrum() -> void:
	var assay: Dictionary = view["assay"]
	var left := SPEED_WIDTH + 24.0
	var right := _keys_left() - 24.0
	var band := Rect2(left, 30.0, right - left, 32.0)

	_text(serif, Vector2(left, 22.0), "Spectrograph", 14, PALETTE.CHAMPAGNE)

	if not assay.is_empty():
		_text(mono, Vector2(left, 22.0), "%d rocks within %.1f km" % [assay["rocks"], 1.8], 9, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, band.size.x)

	# The band: a dark spectrum, violet to red
	draw_rect(band, PALETTE.INK)
	var slices := 64

	for i in slices:
		var t := float(i) / slices
		var hue := lerpf(0.53, 0.98, t)
		draw_rect(Rect2(band.position.x + band.size.x * t, band.position.y, band.size.x / slices + 1.0, band.size.y), Color.from_hsv(fposmod(hue, 1.0), 0.6, 0.55, 0.14))

	draw_rect(band, Color(PALETTE.CHAMPAGNE, 0.5), false, 1.0)

	if assay.is_empty():
		return

	var totals: Dictionary = assay["totals"]
	var most := 1

	for id: int in totals:
		most = maxi(most, totals[id])

	for id: int in SPECTRUM:
		var x: float = band.position.x + band.size.x * SPECTRUM[id]
		var count: int = totals.get(id, 0)
		var color := _material_color(id)

		# Unlit position marks under the band, lit lines inside it
		_line(Vector2(x, band.end.y), Vector2(x, band.end.y + 3.0), PALETTE.CHAMPAGNE_DIM, 1.0)

		if count > 0:
			var height := band.size.y * clampf(log(count + 1.0) / log(most + 1.0), 0.15, 1.0)
			var from := Vector2(x, band.end.y)
			var to := Vector2(x, band.end.y - height)
			_line(from, to, Color(color, 0.25), 7.0)
			_line(from, to, color.lightened(0.3), 2.0)

		var label_color := PALETTE.IVORY if count > 0 else Color(PALETTE.MAUVE, 0.6)
		_text(italic, Vector2(x - 40.0, band.end.y + 16.0), _material_name(id), 12, label_color, HORIZONTAL_ALIGNMENT_CENTER, 80.0)

		if count > 0:
			_text(mono, Vector2(x - 40.0, band.end.y + 27.0), "%d" % count, 8, PALETTE.CHAMPAGNE_DIM, HORIZONTAL_ALIGNMENT_CENTER, 80.0)


# --- The active pair and the soft points


func _draw_keys() -> void:
	var keys: Array = view["hardpoints"]
	var x := _keys_left() + 20.0
	var width := KEYS_WIDTH - 40.0
	var y := 28.0
	var pair_text: String = view["pair_text"]

	if not pair_text.is_empty():
		_text(mono, Vector2(x, 14.0), pair_text, 8, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, width)

	for key: Dictionary in keys:
		var color := _key_color(key["state"])
		_text(mono, Vector2(x, y), key["key"], 9, PALETTE.MAUVE)
		_text(serif, Vector2(x + 32.0, y + 1.0), key["name"], 16, color)
		var health: float = key["health"]
		_line(Vector2(x + 32.0, y + 6.0), Vector2(x + width, y + 6.0), PALETTE.PLUM, 1.0)
		_line(Vector2(x + 32.0, y + 6.0), Vector2(x + 32.0 + (width - 32.0) * health, y + 6.0), PALETTE.CHAMPAGNE if health >= 0.6 else PALETTE.ROSE, 1.0)
		y += 24.0

	# Soft points as small engraved keys
	var aux: Array = view["aux"]
	var key_x := x

	for key: Dictionary in aux:
		var rect := Rect2(key_x, 70.0, 22.0, 15.0)
		var color := _key_color(key["state"])
		draw_rect(rect, Color(color, 0.85) if key["state"] == &"engaged" else Color(PALETTE.LACQUER_HIGH, 1.0))
		draw_rect(rect, color if key["state"] != &"empty" else PALETTE.PLUM, false, 1.0)
		_text(mono, rect.position + Vector2(0.0, 11.0), key["key"], 8, PALETTE.INK if key["state"] == &"engaged" else PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_CENTER, rect.size.x)
		key_x += 26.0

	var door: String = view["door_text"]
	_text(italic, Vector2(key_x + 6.0, 82.0), door, 11, PALETTE.CHAMPAGNE if view["door_open"] else PALETTE.MAUVE)


# --- Fuel, cargo, hull


func _draw_stores() -> void:
	var x := _stores_left() + 20.0
	var width := STORES_WIDTH - 44.0
	var y := 26.0
	var rows := [
		["Fuel", view["fuel"], view["fuel_state"]],
		["Cargo", view["cargo"], view["cargo_state"]],
		["Hull", view["hull"], HudAnnunciator.State.OFF if view["hull"] >= 0.3 else HudAnnunciator.State.ALARM],
	]

	for row: Array in rows:
		var ratio: float = row[1]
		var color := PALETTE.CHAMPAGNE if row[2] == HudAnnunciator.State.OFF else _state_color(row[2])
		_text(italic, Vector2(x, y), row[0], 13, PALETTE.MAUVE)
		_text(mono, Vector2(x, y), "%d%%" % roundi(ratio * 100.0), 10, color, HORIZONTAL_ALIGNMENT_RIGHT, width)
		_line(Vector2(x, y + 5.0), Vector2(x + width, y + 5.0), PALETTE.PLUM, 1.0)
		_line(Vector2(x, y + 5.0), Vector2(x + width * ratio, y + 5.0), color, 2.0)
		y += 24.0


# --- Under the ribbon: warning tags and systems


func _draw_tags() -> void:
	var x := 24.0

	for warning: Dictionary in view["warnings"]:
		var lit := _is_lit(warning["state"])
		var width := _text_width(serif, warning["text"], 13) + 20.0
		var tag := Rect2(x, RIBBON_HEIGHT, width, 24.0)
		var color := _state_color(warning["state"])

		if lit:
			draw_rect(tag, color)
			_text(serif, tag.position + Vector2(10.0, 17.0), warning["text"], 13, PALETTE.INK)
		else:
			draw_rect(tag, Color(PALETTE.LACQUER, 0.85))
			draw_rect(Rect2(tag.position.x, tag.position.y - 1.0, tag.size.x, tag.size.y + 1.0), PALETTE.PLUM, false, 1.0)
			_text(serif, tag.position + Vector2(10.0, 17.0), warning["text"], 13, PALETTE.MAUVE)

		x += width + 6.0

	x += 14.0

	for item: Dictionary in view["status"]:
		var color := _status_color(item["state"])
		var lit: bool = item["state"] != &"off"
		draw_circle(Vector2(x + 3.0, RIBBON_HEIGHT + 13.0), 3.0, color if lit else Color(PALETTE.PLUM, 0.8))
		_text(italic, Vector2(x + 11.0, RIBBON_HEIGHT + 17.0), item["text"], 12, PALETTE.IVORY if lit else PALETTE.MAUVE)
		x += _text_width(italic, item["text"], 12) + 26.0


# --- Bottom left: radar, with the bearing to the richest rock


func _draw_radar_bezel() -> void:
	var center := _radar_center()
	_ring(center, RADAR_RADIUS + 2.0, PALETTE.CHAMPAGNE, 1.0)
	_ring(center, RADAR_RADIUS + 7.0, Color(PALETTE.CHAMPAGNE, 0.3), 1.0)

	for i in 36:
		var length := 5.0 if i % 9 == 0 else 2.0
		_line(_polar(center, RADAR_RADIUS + 7.0, i * 10.0), _polar(center, RADAR_RADIUS + 7.0 + length, i * 10.0), PALETTE.CHAMPAGNE_DIM, 1.0)

	var assay: Dictionary = view["assay"]
	var caption := "radar · %s" % view["radar_range"]
	_text(italic, center + Vector2(RADAR_RADIUS + 18.0, -10.0), caption, 12, PALETTE.MAUVE)

	if assay.is_empty() or assay["best"] == null:
		return

	var color := _material_color(assay["best_type"])
	var bearing: float = assay["best_bearing"]
	_line(_polar(center, RADAR_RADIUS + 10.0, bearing), _polar(center, RADAR_RADIUS + 22.0, bearing), color, 2.0)
	draw_circle(_polar(center, RADAR_RADIUS + 24.0, bearing), 3.0, color)
	_text(serif, center + Vector2(RADAR_RADIUS + 18.0, 12.0), "Richest · %s" % _material_name(assay["best_type"]), 15, PALETTE.IVORY)
	_text(mono, center + Vector2(RADAR_RADIUS + 18.0, 28.0), "%03d°  %d m  ~%s" % [roundi(bearing), roundi(assay["best_distance"]), format_credits(assay["best_value"])], 9, PALETTE.CHAMPAGNE_DIM)


# A fine bracket around the richest rock, in the view.
func _draw_best_rock() -> void:
	var assay: Dictionary = view["assay"]

	if assay.is_empty() or not is_instance_valid(assay["best"]):
		return

	var rock: Asteroid = assay["best"]
	var center := _to_face(rock.global_position)
	var radius := rock.get_bound_radius() * _world_scale() + 8.0

	if not Rect2(Vector2.ZERO, size).grow(radius).has_point(center):
		return

	var color := _material_color(assay["best_type"])

	for i in 4:
		var angle := 45.0 + i * 90.0
		_arc(center, radius, angle - 14.0, angle + 14.0, Color(color, 0.85), 1.0)

	_text(italic, center + Vector2(radius * 0.72 + 6.0, -radius * 0.72), _material_name(assay["best_type"]), 13, color)

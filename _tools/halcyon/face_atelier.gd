extends "res://_tools/halcyon/halcyon_face.gd"

# MOCKUP. Proposal A · Atelier: the cockpit as a watch.
# One asymmetric cluster in the bottom right corner, the rest of the view left open:
# - The chronograph: speed on the big hand over a 270° scale (rose gold where hits get heavy,
#   crimson where they kill), digits in a date window at 6 o'clock, three subdials: heading at 12,
#   spin at 9, hull at 3.
# - A vertical plaque left of the dial for the active hardpoint pair, one slot per trigger, each
#   linked to its pusher on the bezel (10 and 8 o'clock).
# - The radar as a second dial, with fuel and cargo as two "power reserve" arcs on its bezel, and
#   the soft points as a row of cabochons under it.
# - Warnings and systems as lamps in an enamel cartouche, top left. The log in italics, top right.

const DIAL_RADIUS: float = 132.0
const DIAL_FROM_RIGHT: float = 190.0
const DIAL_FROM_BOTTOM: float = 172.0
const SWEEP: float = 135.0 # Degrees each side of 12 o'clock
const SUB_RADIUS: float = 29.0
const SUB_OFFSET: float = 64.0
const RADAR_OFFSET := Vector2(-440.0, 30.0)
const RADAR_BEZEL: float = 76.0
const RESERVE_RADIUS: float = 88.0


func place(cockpit: Control) -> void:
	var radar: Control = cockpit.get("radar")
	radar.size = Vector2.ONE * 140.0
	radar.position = _radar_center() - radar.size / 2.0
	var terminal: Control = cockpit.get("terminal")
	terminal.position = Vector2(size.x - terminal.size.x - 26.0, 22.0)


func get_free_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2(0.0, 70.0, cockpit_size.x, cockpit_size.y - 90.0)


func get_key_hints_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2(24.0, cockpit_size.y - 76.0, 560.0, 48.0)


func get_contracts_position(cockpit: Control) -> Vector2:
	return Vector2(cockpit.size.x - 26.0 - HudContracts.WIDTH, 130.0)


func _dial_center() -> Vector2:
	return Vector2(size.x - DIAL_FROM_RIGHT, size.y - DIAL_FROM_BOTTOM)


func _radar_center() -> Vector2:
	return _dial_center() + RADAR_OFFSET


func _draw() -> void:
	if view.is_empty():
		return

	_draw_cartouche()
	_draw_radar_bezel()
	_draw_cabochons()
	_draw_dial()
	_draw_plaque()


# --- The chronograph


func _draw_dial() -> void:
	var center := _dial_center()
	var radius := DIAL_RADIUS

	draw_circle(center + Vector2(0.0, 6.0), radius + 10.0, PALETTE.SHADOW)
	draw_circle(center, radius + 4.0, PALETTE.CHAMPAGNE_DIM)
	draw_circle(center, radius + 2.0, PALETTE.LACQUER)
	_ring(center, radius + 3.0, PALETTE.CHAMPAGNE, 1.5)
	_ring(center, radius - 6.0, Color(PALETTE.CHAMPAGNE, 0.35), 1.0)

	# Guilloché: fine rings in the lacquer
	var ring := 10.0

	while ring < radius - 34.0:
		_ring(center, ring, Color(PALETTE.LACQUER_HIGH, 0.9), 1.0)
		ring += 5.0

	var speed: float = view["speed"]
	var tape_max: float = view["tape_max"]
	var heavy: float = view["heavy_speed"]
	var lethal: float = view["lethal_speed"]

	_arc(center, radius - 13.0, _speed_angle(heavy, tape_max), _speed_angle(lethal, tape_max), PALETTE.ROSE, 4.0)
	_arc(center, radius - 13.0, _speed_angle(lethal, tape_max), SWEEP, _blink(PALETTE.CRIMSON, 0.8) if speed >= lethal else PALETTE.CRIMSON, 4.0)

	var steps := _speed_steps(tape_max)
	var value := 0.0

	while value <= tape_max + 0.01:
		var angle := _speed_angle(value, tape_max)
		var is_major := is_zero_approx(fmod(value, steps.x))
		var outer := radius - 7.0
		var inner := outer - (10.0 if is_major else 5.0)
		_line(_polar(center, inner, angle), _polar(center, outer, angle), PALETTE.CHAMPAGNE if is_major else PALETTE.CHAMPAGNE_DIM, 1.5 if is_major else 1.0)

		if is_major:
			var at := _polar(center, radius - 32.0, angle)
			_text(display, at + Vector2(-20.0, 6.0), "%d" % roundi(value), 16, PALETTE.IVORY, HORIZONTAL_ALIGNMENT_CENTER, 40.0)

		value += steps.y

	# Maker's mark between the top subdial and the hub
	_text(display, center + Vector2(-60.0, -22.0), "HALCYON", 13, PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_CENTER, 120.0)
	_text(italic, center + Vector2(-60.0, -11.0), "flight chronograph", 10, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_CENTER, 120.0)

	_draw_subdials(center)
	_draw_date_window(center, speed)

	# The hand
	var angle := _speed_angle(minf(speed, tape_max), tape_max)
	var tip := _polar(center, radius - 16.0, angle)
	var tail := _polar(center, 26.0, angle + 180.0)
	_line(tail, tip, PALETTE.SHADOW, 4.0)
	_line(tail, tip, PALETTE.CHAMPAGNE, 2.0)
	draw_circle(tail, 4.0, PALETTE.CHAMPAGNE)
	draw_circle(center, 6.0, PALETTE.CHAMPAGNE)
	draw_circle(center, 2.5, PALETTE.LACQUER)


func _speed_angle(value: float, tape_max: float) -> float:
	return -SWEEP + clampf(value / tape_max, 0.0, 1.0) * SWEEP * 2.0


func _draw_subdials(center: Vector2) -> void:
	# Heading, at 12: a full turn, north up
	var heading_center := center + Vector2(0.0, -SUB_OFFSET)
	_draw_subdial_face(heading_center)

	for i in 8:
		var angle := i * 45.0
		_line(_polar(heading_center, SUB_RADIUS - 5.0, angle), _polar(heading_center, SUB_RADIUS - 1.0, angle), PALETTE.CHAMPAGNE_DIM, 1.0)

	_text(serif, heading_center + Vector2(-10.0, -SUB_RADIUS + 15.0), "N", 9, PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_CENTER, 20.0)
	_draw_subdial_hand(heading_center, view["heading"])

	# Spin, at 9: ±range over 240°
	var spin_center := center + Vector2(-SUB_OFFSET, 0.0)
	_draw_subdial_face(spin_center)
	var spin_range: float = view["spin_range"]

	for i in 5:
		var angle := -120.0 + i * 60.0
		_line(_polar(spin_center, SUB_RADIUS - 6.0, angle), _polar(spin_center, SUB_RADIUS - 1.0, angle), PALETTE.CHAMPAGNE_DIM, 1.0)

	_text(italic, spin_center + Vector2(-20.0, 14.0), "spin", 10, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	_text(mono, spin_center + Vector2(-20.0, 23.0), "%+d°/s" % roundi(view["spin"]), 8, PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	_draw_subdial_hand(spin_center, clampf(view["spin"] / spin_range, -1.0, 1.0) * 120.0)

	# Hull, at 3: a reserve from 0 to 100 over 240°
	var hull_center := center + Vector2(SUB_OFFSET, 0.0)
	_draw_subdial_face(hull_center)
	var hull: float = view["hull"]
	_arc(hull_center, SUB_RADIUS - 4.0, -120.0, -72.0, Color(PALETTE.CRIMSON, 0.8), 2.0)

	for i in 6:
		var angle := -120.0 + i * 48.0
		_line(_polar(hull_center, SUB_RADIUS - 6.0, angle), _polar(hull_center, SUB_RADIUS - 1.0, angle), PALETTE.CHAMPAGNE_DIM, 1.0)

	_text(italic, hull_center + Vector2(-20.0, 14.0), "hull", 10, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	_text(mono, hull_center + Vector2(-20.0, 23.0), "%d%%" % roundi(hull * 100.0), 8, PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
	_draw_subdial_hand(hull_center, -120.0 + hull * 240.0)


func _draw_subdial_face(at: Vector2) -> void:
	draw_circle(at, SUB_RADIUS, Color(PALETTE.LACQUER, 1.0))

	var ring := 4.0

	while ring < SUB_RADIUS - 2.0:
		_ring(at, ring, PALETTE.LACQUER_HIGH, 1.0)
		ring += 3.0

	_ring(at, SUB_RADIUS, PALETTE.CHAMPAGNE_DIM, 1.0)


func _draw_subdial_hand(at: Vector2, degrees: float) -> void:
	_line(at, _polar(at, SUB_RADIUS - 5.0, degrees), PALETTE.CHAMPAGNE, 1.5)
	draw_circle(at, 2.5, PALETTE.CHAMPAGNE)


func _draw_date_window(center: Vector2, speed: float) -> void:
	var box := Rect2(center + Vector2(-34.0, 50.0), Vector2(68.0, 24.0))
	var alert: float = view["overspeed_alert"]
	var color := PALETTE.IVORY.lerp(PALETTE.CRIMSON, alert)
	draw_rect(box, PALETTE.INK)
	draw_rect(box, PALETTE.CHAMPAGNE, false, 1.0)
	_text(mono, box.position + Vector2(0.0, 17.0), "%03d" % roundi(speed), 15, color, HORIZONTAL_ALIGNMENT_CENTER, box.size.x)
	_text(italic, center + Vector2(-50.0, 90.0), "metres per second", 10, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_CENTER, 100.0)


# --- The plaque left of the dial: the active pair, one above the other, and pushers on the bezel


const PLAQUE_SIZE := Vector2(132.0, 150.0)
const PLAQUE_GAP: float = 26.0 # Between the plaque and the bezel


func _plaque_rect() -> Rect2:
	var center := _dial_center()
	var right := center.x - DIAL_RADIUS - PLAQUE_GAP
	return Rect2(right - PLAQUE_SIZE.x, center.y - PLAQUE_SIZE.y / 2.0, PLAQUE_SIZE.x, PLAQUE_SIZE.y)


func _draw_plaque() -> void:
	var center := _dial_center()
	var keys: Array = view["hardpoints"]
	var plaque := _plaque_rect()

	draw_rect(Rect2(plaque.position + Vector2(0.0, 5.0), plaque.size), PALETTE.SHADOW)
	draw_rect(plaque, Color(PALETTE.LACQUER, 0.94))
	draw_rect(plaque, PALETTE.CHAMPAGNE_DIM, false, 1.0)
	draw_rect(plaque.grow(-3.0), Color(PALETTE.CHAMPAGNE, 0.25), false, 1.0)

	var numerals := ["I", "II"]
	var slot_height := plaque.size.y / 2.0
	var x := plaque.position.x + 14.0
	var width := plaque.size.x - 28.0
	var pusher_angles := [300.0, 240.0] # 10 and 8 o'clock, in degrees clockwise from 12

	for i in mini(keys.size(), 2):
		var key: Dictionary = keys[i]
		var color := _key_color(key["state"])
		var top := plaque.position.y + slot_height * i

		if i > 0:
			_line(Vector2(x, top), Vector2(x + width, top), PALETTE.PLUM, 1.0)

		_text(display, Vector2(x, top + 28.0), numerals[i], 18, PALETTE.CHAMPAGNE_DIM)
		_text(mono, Vector2(x, top + 26.0), key["key"], 9, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, width)
		_text(serif, Vector2(x, top + 50.0), key["name"], 17, color)

		var bar_from := Vector2(x, top + 60.0)
		var health: float = key["health"]
		_line(bar_from, bar_from + Vector2(width, 0.0), PALETTE.PLUM, 1.0)
		_line(bar_from, bar_from + Vector2(width * health, 0.0), PALETTE.CHAMPAGNE if health >= 0.6 else PALETTE.ROSE, 1.0)

		var cooldown: float = key["cooldown"]

		if cooldown > 0.0:
			_line(bar_from + Vector2(0.0, 3.0), bar_from + Vector2(width * (1.0 - cooldown), 3.0), PALETTE.MAUVE, 1.0)

		# The pusher on the bezel, linked to its slot by a hairline
		var pressed: bool = key["state"] == &"firing"
		var angle: float = pusher_angles[i]
		var base := _polar(center, DIAL_RADIUS + 4.0, angle)
		var tip := _polar(center, DIAL_RADIUS + (9.0 if pressed else 14.0), angle)
		_line(base, tip, PALETTE.CHAMPAGNE_DIM, 9.0)
		_line(tip - (tip - base).normalized() * 2.0, tip, PALETTE.CHAMPAGNE, 9.0)
		var anchor := Vector2(plaque.end.x, top + slot_height / 2.0)
		_line(anchor, Vector2(tip.x - 6.0, anchor.y), Color(PALETTE.CHAMPAGNE, 0.3), 1.0)
		_line(Vector2(tip.x - 6.0, anchor.y), tip, Color(PALETTE.CHAMPAGNE, 0.3), 1.0)

	var pair_text: String = view["pair_text"]

	if not pair_text.is_empty():
		_text(italic, Vector2(plaque.position.x, plaque.position.y - 8.0), pair_text, 11, PALETTE.MAUVE)


# --- The radar dial, with fuel and cargo on its bezel


func _draw_radar_bezel() -> void:
	var center := _radar_center()
	draw_circle(center + Vector2(0.0, 5.0), RADAR_BEZEL + 6.0, PALETTE.SHADOW)
	draw_circle(center, RADAR_BEZEL, PALETTE.LACQUER)
	_ring(center, RADAR_BEZEL, PALETTE.CHAMPAGNE, 1.5)
	_ring(center, RADAR_BEZEL - 5.0, Color(PALETTE.CHAMPAGNE, 0.3), 1.0)

	for i in 12:
		var angle := i * 30.0
		_line(_polar(center, RADAR_BEZEL - 5.0, angle), _polar(center, RADAR_BEZEL - 1.0, angle), PALETTE.CHAMPAGNE_DIM, 1.0)

	_text(italic, center + Vector2(-60.0, -RESERVE_RADIUS - 12.0), "radar · %s" % view["radar_range"], 11, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_CENTER, 120.0)

	# Fuel on the left half, cargo on the right half, filling up from the bottom
	var fuel: float = view["fuel"]
	var cargo: float = view["cargo"]
	_arc(center, RESERVE_RADIUS, 205.0, 335.0, PALETTE.PLUM, 3.0)
	_arc(center, RESERVE_RADIUS, 205.0, 205.0 + 130.0 * fuel, _reserve_color(view["fuel_state"]), 3.0)
	_arc(center, RESERVE_RADIUS, 25.0, 155.0, PALETTE.PLUM, 3.0)
	_arc(center, RESERVE_RADIUS, 155.0 - 130.0 * cargo, 155.0, _reserve_color(view["cargo_state"]), 3.0)

	for degrees: float in [205.0, 270.0, 335.0, 25.0, 90.0, 155.0]:
		_line(_polar(center, RESERVE_RADIUS - 4.0, degrees), _polar(center, RESERVE_RADIUS + 4.0, degrees), PALETTE.CHAMPAGNE_DIM, 1.0)

	_text(italic, _polar(center, RESERVE_RADIUS + 14.0, 270.0) + Vector2(-46.0, 4.0), "fuel", 11, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, 30.0)
	_text(mono, _polar(center, RESERVE_RADIUS + 14.0, 270.0) + Vector2(-46.0, 16.0), "%d%%" % roundi(fuel * 100.0), 9, PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_RIGHT, 30.0)
	_text(italic, _polar(center, RESERVE_RADIUS + 14.0, 90.0) + Vector2(16.0, 4.0), "cargo", 11, PALETTE.MAUVE)
	_text(mono, _polar(center, RESERVE_RADIUS + 14.0, 90.0) + Vector2(16.0, 16.0), "%d%%" % roundi(cargo * 100.0), 9, PALETTE.CHAMPAGNE)


func _reserve_color(state: int) -> Color:
	return PALETTE.CHAMPAGNE if state == HudAnnunciator.State.OFF else _state_color(state)


# Soft points: one stone per mount, under the radar.
func _draw_cabochons() -> void:
	var keys: Array = view["aux"]

	if keys.is_empty():
		return

	var center := _radar_center()
	var gap := 40.0
	var x := center.x - (keys.size() - 1) * gap / 2.0
	var y := center.y + RADAR_BEZEL + 18.0

	for key: Dictionary in keys:
		var lit: bool = key["state"] == &"engaged"
		var color := _key_color(key["state"])
		var at := Vector2(x, y - 4.0)
		draw_circle(at, 7.0, PALETTE.LACQUER)
		draw_circle(at, 5.0, color if lit else Color(color, 0.35))
		_ring(at, 7.0, PALETTE.CHAMPAGNE_DIM, 1.0)
		_text(mono, at + Vector2(-20.0, -10.0), key["key"], 8, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_CENTER, 40.0)
		x += gap


# --- Top left: the enamel cartouche


func _draw_cartouche() -> void:
	var items: Array[Dictionary] = []

	for warning: Dictionary in view["warnings"]:
		items.append({ "text": warning["text"], "color": _state_color(warning["state"]), "lit": _is_lit(warning["state"]) })

	for status: Dictionary in view["status"]:
		items.append({ "text": status["text"], "color": _status_color(status["state"]), "lit": status["state"] != &"off" })

	var width := 24.0

	for item in items:
		width += _text_width(serif, item["text"], 14) + 30.0

	var box := Rect2(24.0, 22.0, width, 34.0)
	draw_rect(box, Color(PALETTE.LACQUER, 0.9))
	draw_rect(box, PALETTE.CHAMPAGNE_DIM, false, 1.0)
	draw_rect(box.grow(-3.0), Color(PALETTE.CHAMPAGNE, 0.2), false, 1.0)

	var x := box.position.x + 16.0

	for i in items.size():
		var item: Dictionary = items[i]
		var lamp := Vector2(x + 4.0, box.get_center().y)
		draw_circle(lamp, 4.5, item["color"] if item["lit"] else Color(PALETTE.PLUM, 0.6))

		if item["lit"]:
			draw_circle(lamp, 8.0, Color(item["color"], 0.18))

		_text(serif, Vector2(x + 14.0, box.get_center().y + 5.0), item["text"], 14, PALETTE.IVORY if item["lit"] else PALETTE.MAUVE)
		x += _text_width(serif, item["text"], 14) + 30.0

		if i == 2:
			_line(Vector2(x - 9.0, box.position.y + 9.0), Vector2(x - 9.0, box.end.y - 9.0), PALETTE.PLUM, 1.0)

	_text(italic, Vector2(box.position.x + 2.0, box.end.y + 16.0), view["door_text"], 11, PALETTE.MAUVE)

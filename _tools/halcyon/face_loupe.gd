extends "res://_tools/halcyon/halcyon_face.gd"

# MOCKUP. Proposal B · Loupe: no panels at all, hairlines and fine serif type straight on the view,
# and one instrument that only Halcyon has: a loupe.
# - Right: the loupe magnifies the rock under the mouse ×3, and the built-in precision scanner
#   outlines every ore and gem cell in it. Under it, the assay: what the rock is made of, and
#   roughly what it's worth.
# - Left edge: the speed scale (rose gold where hits get heavy, crimson where they kill), the speed
#   in big thin numerals at the bottom, spin and hull under it.
# - Top: warnings as words that light up, systems under them. Log top left, radar top right.
# - Bottom centre: the active pair and the soft points, as text on hairlines.
# The Loupe node (a ColorRect with loupe.gdshader) sits under this face in the scene.

const LOUPE_RADIUS: float = 112.0
const LOUPE_FROM_RIGHT: float = 168.0
const LOUPE_HEIGHT: float = 0.43
const ZOOM: float = 3.0
const SCALE_X: float = 38.0
const SCALE_TOP: float = 150.0
const SCALE_BOTTOM: float = 170.0 # From the bottom
const CORNER: float = 26.0


func place(cockpit: Control) -> void:
	var radar: Control = cockpit.get("radar")
	radar.size = Vector2.ONE * 120.0
	radar.position = Vector2(size.x - LOUPE_FROM_RIGHT - 60.0, 26.0)
	var terminal: Control = cockpit.get("terminal")
	terminal.position = Vector2(30.0, 26.0)
	var loupe := _get_loupe()

	if loupe != null:
		loupe.size = Vector2.ONE * LOUPE_RADIUS * 2.0
		loupe.position = _loupe_center() - loupe.size / 2.0


func get_free_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2(70.0, 90.0, cockpit_size.x - 70.0 - LOUPE_FROM_RIGHT * 2.0, cockpit_size.y - 180.0)


func get_key_hints_rect(cockpit_size: Vector2) -> Rect2:
	return Rect2((cockpit_size.x - 700.0) / 2.0, cockpit_size.y - 150.0, 700.0, 48.0)


func get_contracts_position(cockpit: Control) -> Vector2:
	return Vector2(30.0, 130.0)


func _get_loupe() -> ColorRect:
	return get_parent().get_node_or_null("Loupe") as ColorRect


func _loupe_center() -> Vector2:
	return Vector2(size.x - LOUPE_FROM_RIGHT, size.y * LOUPE_HEIGHT)


func _process(delta: float) -> void:
	super(delta)
	var loupe := _get_loupe()

	if loupe == null or view.is_empty():
		return

	var hover: Dictionary = view["hover"]
	var target: Vector2 = hover["center"] if not hover.is_empty() else view["ship_position"]
	var screen: Vector2 = view["canvas"] * target
	var viewport_size := get_viewport_rect().size
	var shader := loupe.material as ShaderMaterial
	shader.set_shader_parameter("target_uv", screen / viewport_size)
	shader.set_shader_parameter("zoom", ZOOM)
	shader.set_shader_parameter("rect_pixels", loupe.size * get_parent().scale)


func _draw() -> void:
	if view.is_empty():
		return

	_draw_corners()
	_draw_warnings()
	_draw_speed()
	_draw_loupe()
	_draw_assay()
	_draw_keys()
	_draw_stores()


func _draw_corners() -> void:
	var inset := 14.0
	var corners := [Vector2(inset, inset), Vector2(size.x - inset, inset), Vector2(inset, size.y - inset), Vector2(size.x - inset, size.y - inset)]

	for corner: Vector2 in corners:
		var x_sign := 1.0 if corner.x < size.x / 2.0 else -1.0
		var y_sign := 1.0 if corner.y < size.y / 2.0 else -1.0
		_line(corner, corner + Vector2(CORNER * x_sign, 0.0), Color(PALETTE.CHAMPAGNE, 0.6), 1.0)
		_line(corner, corner + Vector2(0.0, CORNER * y_sign), Color(PALETTE.CHAMPAGNE, 0.6), 1.0)


# --- Top: words that light up


func _draw_warnings() -> void:
	var warnings: Array = view["warnings"]
	var gap := 34.0
	var total := 0.0

	for warning: Dictionary in warnings:
		total += _text_width(italic, warning["text"], 20) + gap

	var x := (size.x - total + gap) / 2.0

	for warning: Dictionary in warnings:
		var width := _text_width(italic, warning["text"], 20)
		var lit := _is_lit(warning["state"])
		var color := _state_color(warning["state"]) if lit else Color(PALETTE.MAUVE, 0.5)
		_text(italic, Vector2(x, 44.0), warning["text"], 20, color)

		if lit:
			_line(Vector2(x, 51.0), Vector2(x + width, 51.0), color, 1.0)

		x += width + gap

	# Systems, small, under the warnings
	var status: Array = view["status"]
	var line := ""

	for item: Dictionary in status:
		line += item["text"] + ("  ●     " if item["state"] != &"off" else "  ○     ")

	_text(mono, Vector2(0.0, 72.0), line.strip_edges(), 10, PALETTE.CHAMPAGNE_DIM, HORIZONTAL_ALIGNMENT_CENTER, size.x)


# --- Left edge: speed


func _draw_speed() -> void:
	var top := SCALE_TOP
	var bottom := size.y - SCALE_BOTTOM
	var tape_max: float = view["tape_max"]
	var speed: float = view["speed"]
	var heavy: float = view["heavy_speed"]
	var lethal: float = view["lethal_speed"]

	_line(Vector2(SCALE_X, top), Vector2(SCALE_X, bottom), Color(PALETTE.CHAMPAGNE, 0.4), 1.0)
	_line(Vector2(SCALE_X, _speed_y(heavy, top, bottom, tape_max)), Vector2(SCALE_X, _speed_y(lethal, top, bottom, tape_max)), PALETTE.ROSE, 3.0)
	_line(Vector2(SCALE_X, _speed_y(lethal, top, bottom, tape_max)), Vector2(SCALE_X, top), PALETTE.CRIMSON, 3.0)

	var steps := _speed_steps(tape_max)
	var value := 0.0

	while value <= tape_max + 0.01:
		var y := _speed_y(value, top, bottom, tape_max)
		var is_major := is_zero_approx(fmod(value, steps.x))
		_line(Vector2(SCALE_X, y), Vector2(SCALE_X + (10.0 if is_major else 5.0), y), PALETTE.CHAMPAGNE if is_major else PALETTE.CHAMPAGNE_DIM, 1.0)

		if is_major:
			_text(thin, Vector2(SCALE_X + 14.0, y + 4.0), "%d" % roundi(value), 11, PALETTE.CHAMPAGNE_DIM)

		value += steps.y

	var caret_y := _speed_y(minf(speed, tape_max), top, bottom, tape_max)
	draw_colored_polygon(PackedVector2Array([Vector2(SCALE_X - 3.0, caret_y), Vector2(SCALE_X - 12.0, caret_y - 5.0), Vector2(SCALE_X - 12.0, caret_y + 5.0)]), PALETTE.IVORY)

	# The big numerals
	var alert: float = view["overspeed_alert"]
	var color := PALETTE.IVORY.lerp(PALETTE.CRIMSON, alert)
	var base := Vector2(SCALE_X - 6.0, size.y - 74.0)
	_text(display, base, "%d" % roundi(speed), 64, color)
	var number_width := _text_width(display, "%d" % roundi(speed), 64)
	_text(italic, base + Vector2(number_width + 8.0, 0.0), "m/s", 18, PALETTE.MAUVE)

	# Spin and hull, on one hairline under it
	var spin_from := Vector2(SCALE_X - 4.0, size.y - 46.0)
	var spin_width := 170.0
	var spin_range: float = view["spin_range"]
	var spin_ratio := clampf(view["spin"] / spin_range, -1.0, 1.0)
	_line(spin_from, spin_from + Vector2(spin_width, 0.0), Color(PALETTE.CHAMPAGNE, 0.4), 1.0)
	_line(spin_from + Vector2(spin_width / 2.0, -4.0), spin_from + Vector2(spin_width / 2.0, 4.0), PALETTE.CHAMPAGNE_DIM, 1.0)
	var spin_x := spin_from.x + spin_width / 2.0 + spin_ratio * spin_width / 2.0
	draw_colored_polygon(PackedVector2Array([Vector2(spin_x, spin_from.y - 2.0), Vector2(spin_x - 4.0, spin_from.y - 9.0), Vector2(spin_x + 4.0, spin_from.y - 9.0)]), PALETTE.IVORY)
	_text(italic, spin_from + Vector2(0.0, 18.0), "spin  %+d°/s" % roundi(view["spin"]), 12, PALETTE.MAUVE)
	_text(italic, spin_from + Vector2(spin_width, 18.0) - Vector2(80.0, 0.0), "hull  %d%%" % roundi(view["hull"] * 100.0), 12, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, 80.0)


func _speed_y(value: float, top: float, bottom: float, tape_max: float) -> float:
	return bottom - clampf(value / tape_max, 0.0, 1.0) * (bottom - top)


# --- Right: the loupe and the assay


func _draw_loupe() -> void:
	var center := _loupe_center()
	var hover: Dictionary = view["hover"]

	# Ore and gem cells the scanner sees, outlined in the magnified view
	if not hover.is_empty():
		var target: Vector2 = _to_face(hover["center"])
		var cells: Array = hover["ore_cells"]
		var colors: Array = hover["ore_colors"]
		var cell_size := 4.0 * _world_scale() * ZOOM

		for i in cells.size():
			var at: Vector2 = center + (_to_face(cells[i]) - target) * ZOOM

			if at.distance_to(center) < LOUPE_RADIUS - 6.0:
				draw_rect(Rect2(at - Vector2.ONE * cell_size / 2.0, Vector2.ONE * cell_size), Color(colors[i], 0.9), false, 1.0)

	# Bezel, graduated
	_ring(center, LOUPE_RADIUS, PALETTE.CHAMPAGNE, 1.5)
	_ring(center, LOUPE_RADIUS + 6.0, Color(PALETTE.CHAMPAGNE, 0.35), 1.0)

	for i in 72:
		var angle := i * 5.0
		var length := 6.0 if i % 6 == 0 else 3.0
		_line(_polar(center, LOUPE_RADIUS + 6.0, angle), _polar(center, LOUPE_RADIUS + 6.0 + length, angle), PALETTE.CHAMPAGNE_DIM, 1.0)

	# Fine reticle, broken in the middle
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_line(center + direction * 18.0, center + direction * (LOUPE_RADIUS - 10.0), Color(PALETTE.CHAMPAGNE, 0.35), 1.0)

	_text(italic, center + Vector2(-LOUPE_RADIUS, -LOUPE_RADIUS - 18.0), "loupe  ×%d" % roundi(ZOOM), 13, PALETTE.CHAMPAGNE)
	_text(mono, center + Vector2(0.0, -LOUPE_RADIUS - 18.0), "precision scan", 9, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, LOUPE_RADIUS)


func _draw_assay() -> void:
	var center := _loupe_center()
	var hover: Dictionary = view["hover"]
	var x := center.x - LOUPE_RADIUS - 6.0
	var width := LOUPE_RADIUS * 2.0 + 12.0
	var y := center.y + LOUPE_RADIUS + 34.0

	if hover.is_empty():
		_text(italic, Vector2(x, y), "Hover a rock to assay it", 15, PALETTE.MAUVE)
		return

	draw_rect(Rect2(x - 10.0, y - 24.0, width + 20.0, size.y - y + 4.0), PALETTE.GLASS)
	_text(serif, Vector2(x, y), "Assay", 18, PALETTE.CHAMPAGNE)
	_text(mono, Vector2(x, y), "%d cells · %d m" % [hover["cells"], roundi(hover["distance"])], 10, PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, width)
	y += 10.0
	_line(Vector2(x, y), Vector2(x + width, y), Color(PALETTE.CHAMPAGNE, 0.5), 1.0)
	y += 20.0

	var counts: Dictionary = hover["counts"]
	var ids := counts.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return counts[a] > counts[b])
	var total: float = hover["cells"]

	for id: int in ids.slice(0, 4):
		var share: float = counts[id] / maxf(total, 1.0)
		var is_valuable := CellMaterials.is_valuable_ore(id) or CellMaterials.is_gem(id)
		_text(serif, Vector2(x, y), _material_name(id), 15, PALETTE.IVORY if is_valuable else PALETTE.MAUVE)
		_text(mono, Vector2(x, y), "%.1f %%" % (share * 100.0), 11, PALETTE.CHAMPAGNE if is_valuable else PALETTE.MAUVE, HORIZONTAL_ALIGNMENT_RIGHT, width)
		_line(Vector2(x, y + 6.0), Vector2(x + width, y + 6.0), Color(PALETTE.PLUM, 0.7), 1.0)
		_line(Vector2(x, y + 6.0), Vector2(x + width * maxf(share, 0.01), y + 6.0), _material_color(id), 2.0)
		y += 26.0

	_text(italic, Vector2(x, y + 4.0), "worth about", 13, PALETTE.MAUVE)
	_text(display, Vector2(x, y + 6.0), format_credits(hover["value"]), 22, PALETTE.CHAMPAGNE, HORIZONTAL_ALIGNMENT_RIGHT, width)


# --- Bottom centre: the active pair and the soft points


func _draw_keys() -> void:
	var keys: Array = view["hardpoints"]
	var aux: Array = view["aux"]
	var y := size.y - 58.0
	var x := size.x * 0.30

	for key: Dictionary in keys:
		var color := _key_color(key["state"])
		_text(mono, Vector2(x, y), key["key"], 10, PALETTE.MAUVE)
		_text(serif, Vector2(x + 34.0, y + 1.0), key["name"], 19, color)
		var health: float = key["health"]
		_line(Vector2(x, y + 10.0), Vector2(x + 170.0, y + 10.0), PALETTE.PLUM, 1.0)
		_line(Vector2(x, y + 10.0), Vector2(x + 170.0 * health, y + 10.0), PALETTE.CHAMPAGNE if health >= 0.6 else PALETTE.ROSE, 1.0)
		var cooldown: float = key["cooldown"]

		if cooldown > 0.0:
			_line(Vector2(x, y + 13.0), Vector2(x + 170.0 * (1.0 - cooldown), y + 13.0), PALETTE.MAUVE, 1.0)

		x += 200.0

	var pair_text: String = view["pair_text"]

	if not pair_text.is_empty():
		_text(italic, Vector2(size.x * 0.30, y - 24.0), pair_text, 12, PALETTE.MAUVE)

	# Soft points and doors on a second line
	var line := ""

	for key: Dictionary in aux:
		var module_name: String = key["name"] if key["state"] != &"empty" else "—"
		line += "%s %s    " % [key["key"], module_name]

	line += view["door_text"]
	_text(italic, Vector2(size.x * 0.30, size.y - 24.0), line, 13, PALETTE.CHAMPAGNE_DIM)


# Fuel and cargo: two hairlines, bottom right.
func _draw_stores() -> void:
	var x := size.x - LOUPE_FROM_RIGHT - LOUPE_RADIUS - 6.0
	var width := LOUPE_RADIUS * 2.0 + 12.0
	var y := size.y - 44.0

	for store: Array in [["Fuel", view["fuel"], view["fuel_state"]], ["Cargo", view["cargo"], view["cargo_state"]]]:
		var ratio: float = store[1]
		var color := PALETTE.CHAMPAGNE if store[2] == HudAnnunciator.State.OFF else _state_color(store[2])
		_text(italic, Vector2(x, y), store[0], 13, PALETTE.MAUVE)
		_text(mono, Vector2(x, y), "%d%%" % roundi(ratio * 100.0), 10, color, HORIZONTAL_ALIGNMENT_RIGHT, width)
		_line(Vector2(x, y + 6.0), Vector2(x + width, y + 6.0), PALETTE.PLUM, 1.0)
		_line(Vector2(x, y + 6.0), Vector2(x + width * ratio, y + 6.0), color, 2.0)
		y += 26.0

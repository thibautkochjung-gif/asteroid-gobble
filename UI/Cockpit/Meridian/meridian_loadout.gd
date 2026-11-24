class_name MeridianLoadout
extends HudLoadout

# The ship's diagram in the Meridian cockpit: drawn like a blueprint on the screen at the bottom
# centre, in sky blue and sentence case. Same diagram as Garrow's (HudLoadout), other paint.


func _init() -> void:
	outline_color = Color(MeridianPalette.SKY, 0.85)
	accent_color = MeridianPalette.SKY
	text_color = MeridianPalette.TEXT
	off_text_color = MeridianPalette.DIMMER
	hull_title_color = MeridianPalette.DIM
	hull_ok_color = MeridianPalette.TEXT
	warn_color = MeridianPalette.WARN
	alarm_color = MeridianPalette.BAD
	shadow_color = Color(0.0, 0.0, 0.0, 0.0) # On a screen, not over space: no drop shadow needed
	mark_outline_color = MeridianPalette.GLASS
	uppercase = false


func _draw_mount_mark(at: Vector2) -> void:
	draw_circle(at, 2.5, accent_color)


func _draw_key(rect: Rect2, text: String, is_used: bool) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = MeridianPalette.SKY if is_used else MeridianPalette.RAISED
	box.set_corner_radius_all(4)
	draw_style_box(box, rect)
	var ink := MeridianPalette.INK if is_used else MeridianPalette.DIMMER
	HudText.draw_centered(self, _font_or_default(title_font), text, rect, font_size - 2, ink)


# Garrow's diagram floats over space and has room; this one sits on a small screen, and hulls with
# many mounts close together (the Harvester) would print their names over each other. So every key
# cap goes in first, then each name takes the first free spot: the usual side of its key, else the
# other side, else it's left out (the auxiliary keys next door show every name anyway).
func _draw_soft_points() -> void:
	var hull_top := _origin.y
	var hull_bottom := _origin.y + _bounds.size.y * _scale
	var middle_x := _bounds.get_center().x
	var used_font := _font_or_default(font)
	var taken: Array[Rect2] = [_get_readout_rect()]
	var key_rects: Array[Rect2] = []

	for i in soft_points.get_mount_count():
		var local := ship.to_local(soft_points.mounts[i].global_position)
		var at := _to_view(local)
		var is_port := local.y < 0.0 # Port side is drawn on top, nose to the right
		var key_y := hull_top - KEY_GAP - KEY_SIZE.y if is_port else hull_bottom + KEY_GAP
		var key_rect := Rect2(at.x - KEY_SIZE.x / 2.0, key_y, KEY_SIZE.x, KEY_SIZE.y)
		var leader_end := key_rect.end.y if is_port else key_rect.position.y

		draw_line(at, Vector2(at.x, leader_end), Color(accent_color, 0.5), 1.0)
		_draw_mount_mark(at)
		var key_text := soft_key_texts[i] if i < soft_key_texts.size() else "?"
		_draw_key(key_rect, key_text, soft_points.get_module(i) != null)
		key_rects.append(key_rect)
		taken.append(key_rect)

	var area := Rect2(Vector2.ZERO, size)

	for i in soft_points.get_mount_count():
		var module := soft_points.get_module(i)
		var text := _case("Empty")
		var color := off_text_color

		if module != null:
			text = _case(module.get_type_name())
			color = text_color

			if module.get_part_health().is_broken():
				text += " · " + _case("Broken")
				color = alarm_color
			elif module.is_engaged():
				text += " · " + module.get_status_text()
				color = accent_color

		var key_rect := key_rects[i]
		var width := used_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var left := Rect2(key_rect.position.x - LABEL_GAP - width, key_rect.position.y, width, KEY_SIZE.y)
		var right := Rect2(key_rect.end.x + LABEL_GAP, key_rect.position.y, width, KEY_SIZE.y)
		var local_x := ship.to_local(soft_points.mounts[i].global_position).x
		var choices: Array[Rect2] = [left, right]

		if local_x >= middle_x:
			choices.reverse()

		for choice in choices:
			if area.encloses(choice) and not _overlaps(choice, taken):
				_draw_text(used_font, text, Vector2(choice.position.x, key_rect.position.y + KEY_SIZE.y - 3.0), font_size, color)
				taken.append(choice)
				break


# Labels in a column right of the nose, one line apart even when the hardpoints are close together,
# each with a leader to its hardpoint.
func _draw_hardpoints() -> void:
	var used_font := _font_or_default(font)
	var label_x := _origin.x + _bounds.size.x * _scale + 10.0
	var line_height := float(font_size) + 3.0
	var order: Array[int] = []

	for i in hardpoints.get_slot_count():
		order.append(i)

	order.sort_custom(func(a: int, b: int) -> bool: return _get_hardpoint_at(a).y < _get_hardpoint_at(b).y)

	# Spread top to bottom, then pull the column back up if it runs off the bottom
	var label_ys: Dictionary[int, float] = {}
	var next_y := -INF

	for i in order:
		var y := maxf(_get_hardpoint_at(i).y, next_y)
		label_ys[i] = y
		next_y = y + line_height

	var overflow := next_y - line_height - (size.y - line_height * 0.5)

	if overflow > 0.0:
		for i in order:
			label_ys[i] -= overflow

	for i in order:
		var at := _get_hardpoint_at(i)
		var weapon := hardpoints.get_weapon(i)
		var key_text := hard_key_texts[i] if i < hard_key_texts.size() else "?"
		var text := "%s  %s" % [key_text, _case(weapon.get_part_name()) if weapon != null else _case("Empty")]
		var color := text_color

		if weapon == null:
			color = off_text_color
		elif weapon.get_part_health().is_broken():
			color = alarm_color

		if not hardpoints.is_slot_active(i):
			color.a *= 0.4 # The other pair: LMB and RMB don't fire it right now

		var y: float = label_ys[i]
		draw_polyline(PackedVector2Array([at, Vector2(label_x - 10.0, y), Vector2(label_x - 4.0, y)]), Color(text_color, 0.3), 1.0)
		_draw_text(used_font, text, Vector2(label_x, y + 5.0), font_size, color)


func _get_hardpoint_at(slot_index: int) -> Vector2:
	return _to_view(ship.to_local(hardpoints.slots[slot_index].global_position))


# Where the hull readout (Hull 100%, the worst part) is drawn: to the left of the hull, mid-height.
func _get_readout_rect() -> Rect2:
	var middle := _origin.y + _bounds.size.y * _scale / 2.0
	return Rect2(0.0, middle - 40.0, margin_left - 8.0, 76.0)


static func _overlaps(rect: Rect2, others: Array[Rect2]) -> bool:
	for other in others:
		if rect.intersects(other):
			return true

	return false

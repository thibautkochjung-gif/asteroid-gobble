class_name CommsPanel
extends CanvasLayer

# The radio on the HUD (CommsChannel). Doesn't pause the game: talking happens while flying.
# - Nobody on the channel: nothing shows.
# - Someone spoke: a small bar at the top of the free view, with the last thing said, and an
#   INCOMING lamp until the player opens the panel. The bar goes away TOAST_TIME s after the last
#   line; the HAIL marker stays, so the player can still open the panel with H.
# - The comms key (H) opens the panel: the contact's last lines and the answers, numbered. Keys
#   1-4 answer (soft points don't get them meanwhile: CommsChannel.takes_number_keys). H closes.
# - Over each contact's ship, a bracket and a tag: HAIL when they wait for an answer, HOSTILE when
#   they shoot. Off screen, an arrow on the edge of the free view.
# Built in code, in the flown hull's menu skin (MenuSkin), like the call prompt.

const ACTION: StringName = &"comms"
const WIDTH: float = 470.0
const TOP_MARGIN: float = 14.0
const SHOWN_LINES: int = 5
const TOAST_TIME: float = 20.0 # s the closed bar stays after the last line
const ANSWER_KEYS: Array[Key] = [KEY_1, KEY_2, KEY_3, KEY_4]
const BRACKET: float = 10.0 # px, length of a marker's corner strokes

var comms: CommsChannel # Set before add_child()
var is_open: bool = false

var style: MenuSkin
var _root: Control
var _overlay: Control
var _frame: PanelContainer
var _column: VBoxContainer
var _toast_time: float = 0.0
var _blink: float = 0.0
var _needs_rebuild: bool = true


func _ready() -> void:
	_ensure_action()
	layer = 5 # Over the cockpit, under the menus and prompts
	style = MenuSkin.use_ship_brand()

	_root = Control.new()
	_root.theme = style.get_theme()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.draw.connect(_draw_markers)
	_root.add_child(_overlay)

	_frame = PanelContainer.new()
	_frame.theme_type_variation = &"MenuWindow"
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.custom_minimum_size.x = WIDTH
	_root.add_child(_frame)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 6)
	_frame.add_child(_column)

	comms.changed.connect(_on_changed)
	comms.hailed.connect(_on_hailed)
	_rebuild()


func _exit_tree() -> void:
	CommsChannel.takes_number_keys = false


# The comms key lives in the project's Input Map (H). Added here too if it's missing, so an editor
# that saved its own copy of the settings can't leave the panel without a key.
static func _ensure_action() -> void:
	if InputMap.has_action(ACTION):
		return

	InputMap.add_action(ACTION)
	var key := InputEventKey.new()
	key.keycode = KEY_H
	InputMap.action_add_event(ACTION, key)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(ACTION):
		if is_open or not comms.contacts.is_empty():
			get_viewport().set_input_as_handled()
			_set_open(not is_open)

		return

	if not is_open:
		return

	var key := event as InputEventKey

	if key == null or not key.pressed or key.echo:
		return

	var index := ANSWER_KEYS.find(key.physical_keycode)

	if index < 0:
		return

	get_viewport().set_input_as_handled()
	comms.answer(comms.get_focus(), index)


func _process(delta: float) -> void:
	_blink += delta

	if _toast_time > 0.0:
		_toast_time = maxf(0.0, _toast_time - delta)

		if _toast_time == 0.0 and not is_open:
			_needs_rebuild = true # The closed bar goes away

	if is_open and comms.contacts.is_empty():
		_set_open(false)

	if _needs_rebuild:
		_rebuild()

	_place_frame()
	_overlay.queue_redraw()


func _set_open(value: bool) -> void:
	is_open = value
	CommsChannel.takes_number_keys = value

	if is_open and comms.get_focus() != null:
		comms.get_focus().is_unread = false

	_needs_rebuild = true


func _on_changed() -> void:
	_needs_rebuild = true


func _on_hailed(contact: CommsChannel.Contact) -> void:
	_toast_time = TOAST_TIME

	if is_open and contact == comms.get_focus():
		contact.is_unread = false


# --- The frame


func _rebuild() -> void:
	_needs_rebuild = false

	for child in _column.get_children():
		child.queue_free()

	var focus := comms.get_focus()
	_frame.visible = focus != null and (is_open or _toast_time > 0.0)

	if not _frame.visible:
		return

	var key := Cockpit.get_key_text(ACTION)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	header.add_child(style.make_label(style.shout("Comms"), &"MenuHeading"))
	header.add_child(style.make_label(focus.callsign, &"MenuValue", style.bad if focus.is_hostile else style.accent))
	header.add_child(style.make_spacer())

	if not is_open and comms.has_unread():
		header.add_child(style.make_lamp(style.warn, style.shout("Incoming"), &"MenuSmall"))

	if comms.contacts.size() > 1:
		header.add_child(style.make_label("+%d" % [comms.contacts.size() - 1], &"MenuSmall", style.dim))

	header.add_child(style.make_key(key))
	_column.add_child(header)

	if not is_open:
		if not focus.lines.is_empty():
			var last := focus.lines[focus.lines.size() - 1]
			var line := style.make_label(last, &"MenuSmall", style.text)
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_column.add_child(line)

		if not focus.replies.is_empty():
			_column.add_child(style.make_label("Press %s to answer" % key, &"MenuSmall", style.dim))

		return

	var first := maxi(0, focus.lines.size() - SHOWN_LINES)

	for i in range(first, focus.lines.size()):
		var text := focus.lines[i]
		var is_mine := text.begins_with("> ")
		var label := style.make_label(text.substr(2) if is_mine else text, &"MenuSmall", style.dim if is_mine else style.text)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

		if is_mine:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

		_column.add_child(label)

	if focus.replies.is_empty():
		_column.add_child(style.make_label("No answer expected.", &"MenuSmall", style.dim))
	else:
		for i in mini(focus.replies.size(), ANSWER_KEYS.size()):
			_column.add_child(_make_reply_row(i, focus.replies[i]))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	footer.add_child(style.make_spacer())
	footer.add_child(style.make_key(key))
	footer.add_child(style.make_label(style.shout("Close"), &"MenuSmall"))
	_column.add_child(footer)


func _make_reply_row(index: int, reply: CommsChannel.Reply) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(style.make_key(str(index + 1)))
	var words := reply.text

	if not reply.is_enabled and not reply.refusal.is_empty():
		words += "  (%s)" % reply.refusal

	var label := style.make_label(words, &"MenuValue" if reply.is_enabled else &"MenuSmall", style.text if reply.is_enabled else style.dim)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	return row


func _place_frame() -> void:
	if not _frame.visible:
		return

	var area := _get_free_rect()
	var width := minf(WIDTH, area.size.x - UiFit.MARGIN * 2.0)
	_frame.custom_minimum_size.x = width
	_frame.size = Vector2(width, 0.0) # Shrinks to its content
	_frame.position = Vector2(area.position.x + (area.size.x - width) * 0.5, area.position.y + TOP_MARGIN)


func _get_free_rect() -> Rect2:
	var cockpit := get_tree().get_first_node_in_group(&"cockpit") as Cockpit

	if cockpit != null:
		return cockpit.get_free_view_rect()

	return _root.get_viewport_rect()


# --- Markers over the ships


func _draw_markers() -> void:
	var area := _get_free_rect().grow(-8.0)
	var canvas := _overlay.get_viewport().get_canvas_transform()
	var zoom := canvas.get_scale().x
	var font := _overlay.get_theme_default_font()

	for contact in comms.contacts:
		if contact.is_retired or not contact.has_body():
			continue

		var at := canvas * contact.get_center()
		var radius := 40.0
		var pilot := NpcPilot.of(contact.body)

		if pilot != null:
			radius = pilot.get_size_radius() * zoom + 8.0

		var color := style.bad if contact.is_hostile else style.warn if not contact.replies.is_empty() else style.accent
		var tag := "HOSTILE" if contact.is_hostile else "HAIL [%s]" % Cockpit.get_key_text(ACTION) if not contact.replies.is_empty() else contact.callsign.to_upper()

		if contact.is_unread and fmod(_blink, 0.8) > 0.4:
			color = Color(color, 0.4)

		if area.has_point(at):
			_draw_bracket(at, radius, color)
			_overlay.draw_string(font, at + Vector2(-radius, -radius - 6.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, color)
		else:
			_draw_edge_arrow(area, at, color, tag, font)


func _draw_bracket(at: Vector2, radius: float, color: Color) -> void:
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var tip: Vector2 = at + corner * radius
		_overlay.draw_line(tip, tip - Vector2(corner.x, 0.0) * BRACKET, color, 2.0)
		_overlay.draw_line(tip, tip - Vector2(0.0, corner.y) * BRACKET, color, 2.0)


func _draw_edge_arrow(area: Rect2, at: Vector2, color: Color, tag: String, font: Font) -> void:
	var center := area.get_center()
	var direction := (at - center).normalized()
	var half := area.size * 0.5
	var scale_x := half.x / maxf(absf(direction.x), 0.001)
	var scale_y := half.y / maxf(absf(direction.y), 0.001)
	var tip := center + direction * minf(scale_x, scale_y)
	var side := direction.orthogonal() * 7.0
	var back := tip - direction * 14.0
	_overlay.draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), color)
	var text_size := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12)
	var text_at := back - direction * 10.0 - text_size * 0.5 + Vector2(0.0, text_size.y * 0.75)
	text_at.x = clampf(text_at.x, area.position.x, area.end.x - text_size.x)
	text_at.y = clampf(text_at.y, area.position.y + text_size.y, area.end.y)
	_overlay.draw_string(font, text_at, tag, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12, color)

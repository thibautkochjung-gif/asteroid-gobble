class_name FeedbackForm
extends CanvasLayer

# The feedback window (Feedback.open_form()), in the station's look (HubStyle, "Ring Terminal").
# Over everything, the pause menu included. It pauses the game while it's open, and puts the pause
# back as it was when it closes.
# The player picks a mood and what it's about (both optional), writes a message, and chooses whether
# to attach the screenshot and the game data. Send needs a message or a mood.
# Escape cancels, except while sending.
# Feedback does the sending, then calls show_result(). A report that went closes on its own.

signal submitted(mood: int, category: int, message: String, with_shot: bool, with_data: bool)
signal closed

const LAYER: int = 110 # Over the pause menu (100), under Settings' colour filter (128)
const PANEL_WIDTH: float = HubStyle.DIALOG_WIDTH
const MESSAGE_HEIGHT: float = 150.0 # px
const THUMB_SIZE := Vector2(192.0, 108.0)
const ROW_HEIGHT: float = 34.0
const CLOSE_DELAY: float = 1.6 # s, real time, after a report went
const BACKDROP_SHADER: Shader = preload("res://UI/Pause/pause_backdrop.gdshader")

var _shot: Image
var _is_local: bool # No server: the report is saved on this computer
var _was_paused: bool = false
var _owns_oversampling: bool = false
var _is_busy: bool = false # Sending: can't be closed
var _fit_pending: bool = false
var _is_closed: bool = false

var _panel: HubFrame
var _mood_group := ButtonGroup.new()
var _category_group := ButtonGroup.new()
var _message: TextEdit
var _shot_check: CheckBox
var _data_check: CheckBox
var _status: Label
var _footer: HBoxContainer
var _send: Button


func _init(shot: Image, is_local: bool) -> void:
	_shot = shot
	_is_local = is_local


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_was_paused = get_tree().paused
	get_tree().paused = true
	_owns_oversampling = get_viewport().oversampling_override == 0.0

	_build()
	get_viewport().size_changed.connect(_fit_panel)
	_fit_panel()
	_message.grab_focus.call_deferred()


# Escape closes the form before the pause menu or the station's panels see it. While it's open,
# nothing else gets Escape.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey

	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return

	get_viewport().set_input_as_handled()

	if not _is_busy:
		close()


func close() -> void:
	if _is_closed:
		return # The auto-close timer, after the player closed it

	_is_closed = true
	get_tree().paused = _was_paused

	if _owns_oversampling:
		get_viewport().oversampling_override = 0.0

	get_viewport().gui_release_focus()
	closed.emit()
	queue_free()


# After sending. `folder`: where the report was saved on this computer ("" when it went to the server).
func show_result(is_sent: bool, text: String, folder: String) -> void:
	_is_busy = false
	_status.text = text
	_status.add_theme_color_override(&"font_color", HubStyle.GOOD if is_sent else HubStyle.WARN)

	for child in _footer.get_children():
		if child != _status:
			_footer.remove_child(child)
			child.queue_free()

	if not folder.is_empty():
		var open := HubStyle.button("Open folder", HubStyle.BUTTON_SIZE)
		open.custom_minimum_size.y = ROW_HEIGHT
		open.pressed.connect(OS.shell_open.bind(folder))
		_footer.add_child(open)

	var done := HubStyle.primary("Close")
	done.custom_minimum_size = Vector2(110.0, ROW_HEIGHT)
	done.pressed.connect(close)
	_footer.add_child(done)
	done.grab_focus.call_deferred()

	if is_sent and folder.is_empty():
		get_tree().create_timer(CLOSE_DELAY, true, false, true).timeout.connect(close)


# --- Building


func _build() -> void:
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)

	var backdrop_material := ShaderMaterial.new()
	backdrop_material.shader = BACKDROP_SHADER
	backdrop_material.set_shader_parameter(&"amount", 1.0)
	var backdrop := ColorRect.new()
	backdrop.material = backdrop_material
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var root := Control.new()
	root.theme = HubStyle.get_theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	_panel = HubFrame.new("SEND FEEDBACK", "To the developer", true)
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0.0)
	_panel.close_requested.connect(_on_close_requested)
	_panel.minimum_size_changed.connect(_queue_fit)
	root.add_child(_panel)
	var content := _panel.content

	content.add_child(HubStyle.caption("How's the game going?"))
	content.add_child(_make_segments(Feedback.MOODS, _mood_group))
	content.add_child(HubStyle.caption("What is it about?"))
	content.add_child(_make_segments(Feedback.CATEGORIES, _category_group))

	_message = TextEdit.new()
	_message.placeholder_text = "What happened? What did you expect? Anything you'd change?"
	_message.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_message.custom_minimum_size = Vector2(0.0, MESSAGE_HEIGHT)
	_message.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_message(_message)
	_message.text_changed.connect(_on_message_changed)
	content.add_child(_message)

	content.add_child(_make_attachments())

	var note := HubStyle.label("Your name isn't sent. The game's version, your system (OS, processor, graphics card) and a random tester number are.", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(note)

	content.add_child(HubStyle.rule(HubStyle.RULE))
	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override(&"separation", 10)
	content.add_child(_footer)

	_status = HubStyle.label("", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_footer.add_child(_status)

	var cancel := HubStyle.button("Cancel", HubStyle.BUTTON_SIZE)
	cancel.custom_minimum_size = Vector2(100.0, ROW_HEIGHT)
	cancel.pressed.connect(close)
	_footer.add_child(cancel)

	_send = HubStyle.primary("Save report" if _is_local else "Send")
	_send.custom_minimum_size = Vector2(130.0, ROW_HEIGHT)
	_send.pressed.connect(_on_send_pressed)
	_footer.add_child(_send)

	_mood_group.pressed.connect(func(_button: BaseButton) -> void: _update_send())
	_update_send()


# A row of segments, none picked at first. Clicking the picked one unpicks it.
func _make_segments(labels: Array[String], group: ButtonGroup) -> HBoxContainer:
	group.allow_unpress = true
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)

	for text in labels:
		var segment := HubStyle.segment(text, group)
		segment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(segment)

	return row


# The screenshot's thumbnail and the two checkboxes.
func _make_attachments() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)

	if _shot != null:
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override(&"panel", HubStyle.frame())
		row.add_child(frame)

		var thumb := TextureRect.new()
		thumb.texture = ImageTexture.create_from_image(_shot)
		thumb.custom_minimum_size = THUMB_SIZE
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.add_child(thumb)

	var checks := VBoxContainer.new()
	checks.add_theme_constant_override(&"separation", 6)
	checks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	checks.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(checks)

	_shot_check = CheckBox.new()
	_shot_check.text = "Attach this screenshot"
	_shot_check.button_pressed = _shot != null
	_shot_check.disabled = _shot == null
	checks.add_child(_shot_check)

	_data_check = CheckBox.new()
	_data_check.text = "Attach game data"
	_data_check.tooltip_text = "Your save as it is now, what happened in the last minutes of play, the game's log and your settings. Helps a lot with bugs."
	_data_check.button_pressed = true
	checks.add_child(_data_check)

	return row


# The station's text field look (HubStyle styles LineEdit, not TextEdit).
func _style_message(field: TextEdit) -> void:
	field.add_theme_stylebox_override(&"normal", HubStyle.box(HubStyle.WELL_BG, HubStyle.FAINT_LINE, 1, 8))
	field.add_theme_stylebox_override(&"focus", HubStyle.box(Color.TRANSPARENT, HubStyle.ACCENT, 1, 8))
	field.add_theme_stylebox_override(&"read_only", HubStyle.box(Color.TRANSPARENT, HubStyle.RULE, 1, 8))
	field.add_theme_color_override(&"font_color", HubStyle.TEXT)
	field.add_theme_color_override(&"font_readonly_color", HubStyle.MUTED)
	field.add_theme_color_override(&"font_placeholder_color", HubStyle.DIM)
	field.add_theme_color_override(&"caret_color", HubStyle.ACCENT)
	field.add_theme_color_override(&"selection_color", Color(HubStyle.LINE, 0.3))
	HubStyle.style_scroll_bar(field.get_v_scroll_bar())


# --- Layout


func _queue_fit() -> void:
	if _fit_pending:
		return

	_fit_pending = true
	_fit_panel.call_deferred()


# As the pause menu: at the station's scale, shrunk only if it doesn't fit, centred.
func _fit_panel() -> void:
	_fit_pending = false
	var view := get_viewport().get_visible_rect().size
	var stage_scale := HubStyle.get_stage_scale(view) * Settings.ui_scale
	_panel.reset_size()
	var shown := UiFit.shrink_to_fit(_panel, view, stage_scale)
	_panel.position = ((view - shown) * 0.5).round()

	if _owns_oversampling:
		HubStyle.sharpen_text(get_viewport(), stage_scale)


# --- Actions


func _on_message_changed() -> void:
	if _message.text.length() > Feedback.MAX_MESSAGE_LENGTH:
		var line := _message.get_caret_line()
		var column := _message.get_caret_column()
		_message.text = _message.text.left(Feedback.MAX_MESSAGE_LENGTH)
		_message.set_caret_line(line)
		_message.set_caret_column(column)

	_update_send()


func _update_send() -> void:
	var has_mood := _mood_group.get_pressed_button() != null
	_send.disabled = _message.text.strip_edges().is_empty() and not has_mood


func _on_close_requested() -> void:
	if not _is_busy:
		close()


func _on_send_pressed() -> void:
	_is_busy = true
	_message.editable = false
	_shot_check.disabled = true
	_data_check.disabled = true

	for button in _mood_group.get_buttons() + _category_group.get_buttons():
		button.disabled = true

	for child in _footer.get_children():
		if child is Button:
			child.disabled = true

	_status.text = "Saving…" if _is_local else "Sending…"
	var mood := _get_index(_mood_group)
	var category := _get_index(_category_group)
	submitted.emit(mood, category, _message.text.strip_edges(), _shot_check.button_pressed, _data_check.button_pressed)


func _get_index(group: ButtonGroup) -> int:
	var picked := group.get_pressed_button()
	return group.get_buttons().find(picked) if picked != null else -1

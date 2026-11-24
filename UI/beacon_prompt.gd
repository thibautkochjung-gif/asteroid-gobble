class_name BeaconPrompt
extends CanvasLayer

# Asked when a beacon is dropped in a real run (BeaconKeeper): a name for the spot and, past the
# beacon limit, which beacon to switch off. The game is paused while it's open.
# Enter drops the beacon. Escape drops it with the default name, or, at the limit, calls the drop
# off (the beacon goes back in its rack).
# Fill the exports before add_child(). Everything is built in code, in the flown hull's menu skin
# (MenuSkin), like the ship menu.

signal confirmed(beacon_name: String, replaced: BeaconRecord) # replaced: null below the limit
signal cancelled

const WIDTH: float = 520.0
const NAME_MAX_LENGTH: int = 24
const DIM_COLOR := Color(0.0, 0.0, 0.0, 0.55)

var default_name: String = ""
var depth: float = 0.0 # km, shown with the name
var to_replace: Array[BeaconRecord] = [] # Empty: below the limit, nothing to switch off

var _name_edit: LineEdit
var _drop_button: Button
var _replace_group := ButtonGroup.new()
var _replace_buttons: Array[Button] = []
var _was_paused: bool = false
var _frame: PanelContainer
var style: MenuSkin


func _ready() -> void:
	layer = 20 # Over the HUD and the menus
	process_mode = Node.PROCESS_MODE_ALWAYS
	_was_paused = get_tree().paused
	get_tree().paused = true
	_build()
	_name_edit.grab_focus.call_deferred()
	_name_edit.select_all.call_deferred()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()

		if to_replace.is_empty():
			_confirm()
		else:
			_cancel()


func _build() -> void:
	style = MenuSkin.use_ship_brand()
	var root := Control.new()
	root.theme = style.get_theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(root)

	var dim := ColorRect.new()
	dim.color = DIM_COLOR
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var frame := PanelContainer.new()
	frame.theme_type_variation = &"MenuWindow"
	frame.custom_minimum_size.x = WIDTH
	center.add_child(frame)
	# A long list of beacons to replace could make it taller than the window (UiFit).
	_frame = frame
	frame.resized.connect(_fit_frame)
	get_viewport().size_changed.connect(_fit_frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	frame.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	header.add_child(style.make_label(style.prompt_title_text, &"MenuTitle"))
	header.add_child(style.make_label("%d km into the belt" % roundi(depth), &"MenuSmall"))
	header.add_child(style.make_spacer())
	header.add_child(style.make_lamp(style.warn, "Paused"))
	column.add_child(header)

	var name_card := MenuCard.new()
	column.add_child(name_card)
	name_card.body.add_child(style.make_heading_row("Name this spot", "You can drop back here from the undock screen. Rename it later in the ship menu."))
	_name_edit = style.make_line_edit(default_name, NAME_MAX_LENGTH)
	_name_edit.placeholder_text = default_name
	_name_edit.text_submitted.connect(func(_text: String) -> void: _confirm())
	name_card.body.add_child(_name_edit)

	if not to_replace.is_empty():
		column.add_child(_make_replace_card())

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var cancel_button := Button.new()
	cancel_button.text = style.shout("Call off the drop")
	cancel_button.focus_mode = Control.FOCUS_NONE
	cancel_button.pressed.connect(_cancel)
	buttons.add_child(cancel_button)
	buttons.add_child(style.make_spacer())
	_drop_button = Button.new()
	_drop_button.theme_type_variation = &"MenuBig"
	_drop_button.text = style.shout("Drop beacon")
	_drop_button.focus_mode = Control.FOCUS_NONE
	_drop_button.disabled = not to_replace.is_empty()
	_drop_button.pressed.connect(_confirm)
	buttons.add_child(_drop_button)

	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 8)
	keys.add_child(style.make_key("Enter"))
	keys.add_child(style.make_label(style.shout("Drop"), &"MenuSmall"))
	keys.add_child(style.make_key("Esc"))
	keys.add_child(style.make_label(style.shout("Call off") if not to_replace.is_empty() else style.shout("Drop, default name"), &"MenuSmall"))
	column.add_child(keys)


func _make_replace_card() -> MenuCard:
	var card := MenuCard.new()
	var limit := "%d / %d" % [to_replace.size(), GameState.MAX_BEACONS]
	card.body.add_child(style.make_heading_row("Switch one off", "You lose that spot, and what you changed in its field unless another beacon is there. If it floats nearby, it stays as a plain marker you can pick up.", style.make_lamp(style.bad, limit)))

	for record in to_replace:
		var button := Button.new()
		button.theme_type_variation = &"MenuListItem"
		button.toggle_mode = true
		button.button_group = _replace_group
		button.focus_mode = Control.FOCUS_NONE
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.text = "%s   ·   %d km   ·   run %d" % [record.name, roundi(record.get_depth()), record.run_number]
		button.toggled.connect(func(on: bool) -> void: _drop_button.disabled = not on and _get_replaced() == null)
		card.body.add_child(button)
		_replace_buttons.append(button)

	return card


func _get_replaced() -> BeaconRecord:
	for i in _replace_buttons.size():
		if _replace_buttons[i].button_pressed:
			return to_replace[i]

	return null


func _confirm() -> void:
	var replaced := _get_replaced()

	if not to_replace.is_empty() and replaced == null:
		return # Pick one to switch off first

	var beacon_name := _name_edit.text.strip_edges()
	confirmed.emit(beacon_name if not beacon_name.is_empty() else default_name, replaced)
	_close()


func _cancel() -> void:
	cancelled.emit()
	_close()


func _close() -> void:
	get_tree().paused = _was_paused
	get_viewport().gui_release_focus()
	queue_free()


func _fit_frame() -> void:
	UiFit.shrink_centered(_frame, get_viewport().get_visible_rect().size)

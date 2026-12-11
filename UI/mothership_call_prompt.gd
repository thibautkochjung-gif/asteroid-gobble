class_name MothershipCallPrompt
extends CanvasLayer

# Asked when the call key is pressed (MothershipDispatch), so a stray press doesn't cost a pickup
# fee. The game is paused while it's open.
# Enter or the call key again: call. Escape: no call.
# With is_recovery (dry tanks), it offers the recovery tug instead: dearer, and the cargo is lost.
# Fill the variables before add_child(). Built in code, in the flown hull's menu skin (MenuSkin),
# like the beacon prompt.

signal confirmed
signal cancelled

const WIDTH: float = 440.0
const DIM_COLOR := Color(0.0, 0.0, 0.0, 0.55)

var fee: int = 0
var is_recovery: bool = false
var wait_time: float = 0.0 # s the mothership waits before it leaves
var call_action: StringName = &"call_mothership"

var _was_paused: bool = false
var _frame: PanelContainer
var style: MenuSkin


func _ready() -> void:
	layer = 20 # Over the HUD and the menus
	process_mode = Node.PROCESS_MODE_ALWAYS
	_was_paused = get_tree().paused
	get_tree().paused = true
	_build()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		_cancel()
	elif event.is_action_pressed(call_action) or _is_enter(event):
		get_viewport().set_input_as_handled()
		_confirm()


# Not ui_accept: it also holds Space, which the player may be pressing for something else.
func _is_enter(event: InputEvent) -> bool:
	var key := event as InputEventKey

	if key == null or not key.pressed or key.echo:
		return false

	return key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER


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

	_frame = PanelContainer.new()
	_frame.theme_type_variation = &"MenuWindow"
	_frame.custom_minimum_size.x = WIDTH
	center.add_child(_frame)
	_frame.resized.connect(_fit_frame)
	get_viewport().size_changed.connect(_fit_frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_frame.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	header.add_child(style.make_label(style.shout("Call recovery" if is_recovery else "Call pickup"), &"MenuTitle"))
	header.add_child(style.make_spacer())
	header.add_child(style.make_lamp(style.warn, "Paused"))
	column.add_child(header)

	var card := MenuCard.new()
	column.add_child(card)

	if is_recovery:
		var recovery_tip := "A tug hauls the ship back to the mothership. The salvage crew keeps everything aboard, on top of the fee."
		card.body.add_child(style.make_heading_row("Tanks dry. Call the recovery tug?", recovery_tip))
		card.body.add_child(style.make_row(style.make_label("Recovery fee"), style.make_label(MenuSkin.format_credits(fee), &"MenuValue", style.accent)))
		card.body.add_child(style.make_row(style.make_label("Cargo"), style.make_label("Lost", &"MenuValue", style.bad)))
	else:
		var tip := "She turns up already moving, away from you or across your path, and waits %d minutes. Miss her and you pay again." % roundi(wait_time / 60.0)
		card.body.add_child(style.make_heading_row("Call the mothership?", tip))
		card.body.add_child(style.make_row(style.make_label("Pickup fee"), style.make_label(MenuSkin.format_credits(fee), &"MenuValue", style.accent)))

	card.body.add_child(style.make_row(style.make_label("Credits", &"MenuSmall"), style.make_label(MenuSkin.format_credits(GameState.credits), &"MenuSmall")))

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	column.add_child(buttons)
	var cancel_button := Button.new()
	cancel_button.text = style.shout("Not now")
	cancel_button.focus_mode = Control.FOCUS_NONE
	cancel_button.pressed.connect(_cancel)
	buttons.add_child(cancel_button)
	buttons.add_child(style.make_spacer())
	var call_button := Button.new()
	call_button.theme_type_variation = &"MenuBig"
	call_button.text = style.shout("Call the recovery tug" if is_recovery else "Call the mothership")
	call_button.focus_mode = Control.FOCUS_NONE
	call_button.pressed.connect(_confirm)
	buttons.add_child(call_button)

	var keys := HBoxContainer.new()
	keys.add_theme_constant_override("separation", 8)
	keys.add_child(style.make_key("Enter"))
	keys.add_child(style.make_key(Cockpit.get_key_text(call_action)))
	keys.add_child(style.make_label(style.shout("Call"), &"MenuSmall"))
	keys.add_child(style.make_key("Esc"))
	keys.add_child(style.make_label(style.shout("Not now"), &"MenuSmall"))
	column.add_child(keys)


func _confirm() -> void:
	_close()
	confirmed.emit()


func _cancel() -> void:
	_close()
	cancelled.emit()


func _close() -> void:
	get_tree().paused = _was_paused
	get_viewport().gui_release_focus()
	queue_free()


func _fit_frame() -> void:
	UiFit.shrink_centered(_frame, get_viewport().get_visible_rect().size)

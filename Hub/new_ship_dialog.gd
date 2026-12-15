class_name NewShipDialog
extends Control

# Opens over the shipyard after a hull is bought: congratulates the player, shows the ship as
# delivered, and asks whether to fly it now. If they do and their current ship has hardpoints or
# soft points that can move (not built in), a second step asks whether those come along
# (GameState.switch_ship). "Not now" or Esc keeps the current ship.
# Like SellDialog, it covers the window it's added to, and a scrim stops clicks behind it.

signal finished # Switched or not. The dialog frees itself right after

const WIDTH: float = 520.0
const PREVIEW_SIZE := Vector2(484.0, 220.0)

var _ship_index: int = -1
var _hull_name: String = ""
var _column: VBoxContainer
var _answers: HBoxContainer
var _question: Label


func setup(ship_index: int) -> void:
	_ship_index = ship_index
	_hull_name = GameState.ECONOMY.get_hull(GameState.ships[ship_index].hull_id).display_name


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var scrim := ColorRect.new()
	scrim.color = HubStyle.SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var box := PanelContainer.new()
	var style := HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 18)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 12
	box.add_theme_stylebox_override(&"panel", style)
	box.custom_minimum_size = Vector2(WIDTH, 0.0)
	center.add_child(box)

	_column = VBoxContainer.new()
	_column.add_theme_constant_override(&"separation", 12)
	box.add_child(_column)

	_column.add_child(HubStyle.caption("Delivered to the outer drydock"))
	_column.add_child(HubStyle.strong("The %s is yours." % _hull_name, HubStyle.HEADING_SIZE))

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override(&"panel", HubStyle.frame())
	_column.add_child(frame)
	var preview := ShipPreview.new()
	preview.custom_minimum_size = PREVIEW_SIZE
	frame.add_child(preview)
	preview.show_loadout(GameState.ships[_ship_index])

	_question = HubStyle.label("Fly it now? You can switch ships here any time.", HubStyle.BODY_SIZE, HubStyle.TEXT)
	_question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_column.add_child(_question)
	_column.add_child(HubStyle.rule())

	_answers = HBoxContainer.new()
	_answers.add_theme_constant_override(&"separation", 8)
	_column.add_child(_answers)
	_show_first_step()


# Esc keeps the current ship, and closes the dialog rather than the shipyard behind it.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _show_first_step() -> void:
	_clear_answers()
	var later := HubStyle.button("Not now")
	later.pressed.connect(_close)
	_answers.add_child(later)
	var fly := HubStyle.primary("FLY THE %s" % _hull_name.to_upper())
	fly.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fly.pressed.connect(_on_fly)
	_answers.add_child(fly)
	fly.grab_focus.call_deferred()


func _on_fly() -> void:
	if not _has_movable_modules():
		_switch(false)
		return

	_question.text = "Bring your hardpoints and soft points over? What doesn't fit goes to the spares."
	_clear_answers()
	var back := HubStyle.button("Back")
	back.pressed.connect(func() -> void:
		_question.text = "Fly it now? You can switch ships here any time."
		_show_first_step())
	_answers.add_child(back)
	var leave := HubStyle.button("Leave them")
	leave.pressed.connect(_switch.bind(false))
	_answers.add_child(leave)
	var bring := HubStyle.primary("BRING THEM")
	bring.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bring.pressed.connect(_switch.bind(true))
	_answers.add_child(bring)
	bring.grab_focus.call_deferred()


# Hardpoints or soft points on the current ship that aren't built into its hull.
func _has_movable_modules() -> bool:
	var layout := GameState.get_hull_layout()
	var ship := GameState.loadout

	for i in ship.hardpoints.size():
		var is_fixed: bool = i < layout.fixed_hardpoints.size() and layout.fixed_hardpoints[i]

		if ship.hardpoints[i] != ShipLoadout.EMPTY and not is_fixed:
			return true

	for i in ship.soft_points.size():
		var is_fixed: bool = i < layout.fixed_soft_points.size() and layout.fixed_soft_points[i]

		if ship.soft_points[i] != ShipLoadout.EMPTY and not is_fixed:
			return true

	return false


func _clear_answers() -> void:
	for child in _answers.get_children():
		child.queue_free()


func _switch(move_modules: bool) -> void:
	GameState.switch_ship(_ship_index, move_modules)
	_close()


func _close() -> void:
	finished.emit()
	queue_free()

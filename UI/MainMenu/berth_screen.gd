class_name BerthScreen
extends HubFrame

# The main menu's saves, as the ring's berths: one card per berth (GameState.BERTH_COUNT), each
# with its bay (BerthBay: the save's ship parked in it, or empty) and where the save stands.
# NEW mode (New game): a free berth starts a game there; a taken one can be overwritten, after a
# warning. LOAD mode (Load game): load, rename or delete a save. A save this version can't read
# shows as unreadable: it can only be deleted or overwritten.
# Naming, renaming and deleting happen on the card itself, which lights up meanwhile.
# A new game starts with the shakedown run (GameState.start_shakedown: a guided first run, which
# changes the scene itself) or skips it and goes to the station. Enter in the name field picks the
# shakedown.

signal started # A game was loaded or started: the main menu goes to the station
signal berths_changed # A save was renamed or deleted: the main menu rebuilds its Continue card

enum Mode { NEW, LOAD }
enum Edit { NONE, NAMING, RENAMING, DELETING }

const COLUMNS: int = 3
const CARD_WIDTH: float = 236.0
const BAY_HEIGHT: float = 112.0
const MONTHS: Array[String] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

var _mode: Mode
var _grid: GridContainer
var _editing: int = -1 # The berth whose card is being edited
var _edit: Edit = Edit.NONE
var _name_field: LineEdit


func _init(mode: Mode) -> void:
	super("BERTHS", "Union Ring Four · %s" % ("pick a berth for the new game" if mode == Mode.NEW else "pick a save"), true)
	_mode = mode

	_grid = GridContainer.new()
	_grid.columns = COLUMNS
	_grid.add_theme_constant_override(&"h_separation", 12)
	_grid.add_theme_constant_override(&"v_separation", 12)
	content.add_child(_grid)

	if mode == Mode.NEW:
		content.add_child(HubStyle.caption("Each berth keeps one game: its money, its ships and its beacons"))

	_rebuild()


func _rebuild() -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()

	_name_field = null

	for i in GameState.BERTH_COUNT:
		_grid.add_child(_build_card(i, GameState.get_berth_info(i)))

	if _name_field != null:
		_name_field.grab_focus.call_deferred()
		_name_field.select_all.call_deferred()


# --- Cards


func _build_card(index: int, info: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.card(index == _editing))

	var lines := VBoxContainer.new()
	lines.custom_minimum_size.x = CARD_WIDTH
	lines.add_theme_constant_override(&"separation", 4)
	card.add_child(lines)

	var bay := BerthBay.new(index, info.get("ship") as ShipLoadout)
	bay.custom_minimum_size.y = BAY_HEIGHT
	lines.add_child(bay)
	lines.add_child(_gap(2.0))

	if info.is_empty():
		lines.add_child(HubStyle.strong("Free berth", HubStyle.SUBHEAD_SIZE, HubStyle.MUTED))
		lines.add_child(HubStyle.label("No save here", HubStyle.SMALL_SIZE, HubStyle.MUTED))
		lines.add_child(HubStyle.caption(" "))
	elif not info.readable:
		lines.add_child(HubStyle.strong("Unreadable save", HubStyle.SUBHEAD_SIZE, HubStyle.BAD))
		lines.add_child(HubStyle.label("Made by an older version", HubStyle.SMALL_SIZE, HubStyle.MUTED))
		lines.add_child(HubStyle.caption(format_saved_at(info.saved_at)))
	else:
		var hull := GameState.ECONOMY.get_hull((info.ship as ShipLoadout).hull_id)
		var fleet := " · %d ships" % info.ship_count if info.ship_count > 1 else ""
		lines.add_child(HubStyle.strong(info.name, HubStyle.SUBHEAD_SIZE))
		lines.add_child(HubStyle.label("%s%s · %s · run %d" % [hull.display_name, fleet, HubStyle.format_credits(info.credits), info.run_count], HubStyle.SMALL_SIZE, HubStyle.MUTED))
		lines.add_child(HubStyle.caption("%s played · %s" % [format_play_time(info.play_time), format_saved_at(info.saved_at)]))

	lines.add_child(_gap(4.0))

	if index == _editing:
		_add_edit(lines, index, info)
	else:
		_add_actions(lines, index, info)

	return card


func _add_actions(lines: VBoxContainer, index: int, info: Dictionary) -> void:
	var row := _row(lines)

	if _mode == Mode.NEW:
		if info.is_empty():
			row.add_child(_action(HubStyle.button("Start here", HubStyle.COMPACT_BUTTON_SIZE), _begin.bind(index, Edit.NAMING)))
		else:
			row.add_child(_action(HubStyle.danger("Overwrite", HubStyle.COMPACT_BUTTON_SIZE), _begin.bind(index, Edit.NAMING)))

		return

	if info.is_empty():
		var spacer := _gap(0.0)
		spacer.custom_minimum_size.y = 28.0 # As tall as a row of buttons: the cards line up
		row.add_child(spacer)
		return

	if info.readable:
		row.add_child(_action(HubStyle.button("Load", HubStyle.COMPACT_BUTTON_SIZE), _load.bind(index)))
		row.add_child(_action(HubStyle.button("Rename", HubStyle.COMPACT_BUTTON_SIZE), _begin.bind(index, Edit.RENAMING)))

	row.add_child(_action(HubStyle.danger("Delete", HubStyle.COMPACT_BUTTON_SIZE), _begin.bind(index, Edit.DELETING)))


func _add_edit(lines: VBoxContainer, index: int, info: Dictionary) -> void:
	if _edit == Edit.DELETING:
		lines.add_child(HubStyle.label("Delete this save for good?", HubStyle.SMALL_SIZE, HubStyle.BAD))
		var row := _row(lines)
		row.add_child(_action(HubStyle.button("Cancel", HubStyle.COMPACT_BUTTON_SIZE), _cancel))
		row.add_child(_action(HubStyle.danger("Delete", HubStyle.COMPACT_BUTTON_SIZE), _confirm_delete.bind(index)))
		return

	if _edit == Edit.NAMING and not info.is_empty():
		lines.add_child(HubStyle.label("Replaces the save in this berth", HubStyle.SMALL_SIZE, HubStyle.BAD))

	_name_field = LineEdit.new()
	_name_field.max_length = GameState.MAX_SAVE_NAME_LENGTH
	_name_field.placeholder_text = GameState.get_default_save_name(index)
	_name_field.text = info.name if _edit == Edit.RENAMING else GameState.get_default_save_name(index)
	_name_field.text_submitted.connect(func(_text: String) -> void: _confirm_name(index))
	lines.add_child(_name_field)

	if _edit == Edit.NAMING:
		lines.add_child(HubStyle.label("New to the belt? Fly the shakedown.", HubStyle.SMALL_SIZE, HubStyle.DIM))
		var start_row := _row(lines)
		start_row.add_child(_action(HubStyle.button("Shakedown run", HubStyle.COMPACT_BUTTON_SIZE), _start_game.bind(index, true)))
		var other_row := _row(lines)
		other_row.add_child(_action(HubStyle.button("Cancel", HubStyle.COMPACT_BUTTON_SIZE), _cancel))
		other_row.add_child(_action(HubStyle.button("Skip it", HubStyle.COMPACT_BUTTON_SIZE), _start_game.bind(index, false)))
		return

	var row := _row(lines)
	row.add_child(_action(HubStyle.button("Cancel", HubStyle.COMPACT_BUTTON_SIZE), _cancel))
	row.add_child(_action(HubStyle.button("Rename", HubStyle.COMPACT_BUTTON_SIZE), _confirm_name.bind(index)))


func _row(lines: VBoxContainer) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	lines.add_child(row)
	return row


func _action(button: Button, callback: Callable) -> Button:
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 28.0
	button.pressed.connect(callback)
	return button


func _gap(height: float) -> Control:
	var result := Control.new()
	result.custom_minimum_size.y = height
	return result


# --- Actions


func _begin(index: int, edit: Edit) -> void:
	_editing = index
	_edit = edit
	_rebuild()


func _cancel() -> void:
	_editing = -1
	_edit = Edit.NONE
	_rebuild()


func _confirm_name(index: int) -> void:
	var new_name := _name_field.text if _name_field != null else ""

	if _edit == Edit.NAMING:
		_start_game(index, true)
		return

	GameState.rename_berth(index, new_name)
	_cancel()
	berths_changed.emit()


# The shakedown loads the field itself; skipping it goes to the station like a loaded game.
func _start_game(index: int, with_shakedown: bool) -> void:
	var new_name := _name_field.text if _name_field != null else ""
	GameState.start_berth(index, new_name)

	if with_shakedown:
		GameState.start_shakedown()
		return

	GameState.mark_seen(GameState.SHAKEDOWN_LESSON)
	GameState.save_game()
	started.emit()


func _confirm_delete(index: int) -> void:
	GameState.delete_berth(index)
	_cancel()
	berths_changed.emit()


func _load(index: int) -> void:
	if GameState.load_berth(index):
		started.emit()
	else:
		_rebuild() # It broke since the screen was built: it shows as unreadable now


# --- Formatting


# "today 10:12", "6 Dec 18:40", "6 Dec 2025" for another year. In the player's time zone.
static func format_saved_at(unix_time: float) -> String:
	var bias_minutes: int = Time.get_time_zone_from_system().get("bias", 0)
	var saved := Time.get_datetime_dict_from_unix_time(int(unix_time) + bias_minutes * 60)
	var today := Time.get_date_dict_from_system()

	if saved.year == today.year and saved.month == today.month and saved.day == today.day:
		return "today %02d:%02d" % [saved.hour, saved.minute]

	if saved.year != today.year:
		return "%d %s %d" % [saved.day, MONTHS[saved.month - 1], saved.year]

	return "%d %s %02d:%02d" % [saved.day, MONTHS[saved.month - 1], saved.hour, saved.minute]


# "12 min", "3 h 05 min".
static func format_play_time(seconds: float) -> String:
	var minutes := int(seconds / 60.0)

	if minutes < 60:
		return "%d min" % minutes

	return "%d h %02d min" % [minutes / 60, minutes % 60]

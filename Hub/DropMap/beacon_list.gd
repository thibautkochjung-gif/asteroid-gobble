class_name BeaconList
extends PanelContainer

# The undock screen's other way to pick a drop: the active beacons. Each beacon's field has its own
# seed, so beacons don't sit on today's map: they get this list instead.
# A row: the name (edit it to rename), depth and run, the fee, a choice button, and a button to
# switch the beacon off (pressed twice: it can't be undone).

signal beacon_picked(record: BeaconRecord)
signal beacon_unpicked # The picked beacon was switched off, and none is left

var picked: BeaconRecord

var _title: Label
var _rows: VBoxContainer
var _group := ButtonGroup.new()
var _armed_switch_off: BeaconRecord # Pressed once, waiting for the second press


func _init() -> void:
	add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.FRAME_BG, HubStyle.FAINT_LINE, 1, 12))
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 10)
	add_child(column)

	_title = HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.ACCENT)
	column.add_child(_title)
	var hint := HubStyle.label("The mothership drops you next to the beacon. Its field keeps its own rocks, as you left them, whatever today's route.", HubStyle.SMALL_SIZE, HubStyle.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)

	var scroll := HubStyle.scroll()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override(&"separation", 8)
	scroll.add_child(_rows)


func _ready() -> void:
	rebuild()


func has_beacons() -> bool:
	return not GameState.beacons.is_empty()


# Picks this beacon, or the first one if it's gone. Nothing if there are none.
func pick(record: BeaconRecord) -> void:
	if not GameState.beacons.has(record):
		record = GameState.beacons[0] if has_beacons() else null

	picked = record
	rebuild()

	if picked != null:
		beacon_picked.emit(picked)
	else:
		beacon_unpicked.emit()


func rebuild() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()

	_title.text = "ACTIVE BEACONS  ·  %d / %d" % [GameState.beacons.size(), GameState.MAX_BEACONS]

	if not has_beacons():
		var empty := HubStyle.label("No beacons yet. Drop one in the field and name the spot: you can come back to it from here.", HubStyle.BODY_SIZE, HubStyle.DIM)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_rows.add_child(empty)
		return

	for record in GameState.beacons:
		_rows.add_child(_make_row(record))


func _make_row(record: BeaconRecord) -> PanelContainer:
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override(&"panel", HubStyle.card(record == picked))

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	frame.add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override(&"separation", 2)
	row.add_child(info)
	var name_edit := _make_name_edit(record)
	info.add_child(name_edit)
	var quote := DropQuote.create_for_beacon(record)
	info.add_child(HubStyle.label("%d km into the belt  ·  dropped on run %d  ·  %s" % [roundi(record.get_depth()), record.run_number, HubStyle.format_credits(quote.fee)], HubStyle.SMALL_SIZE, HubStyle.DIM))
	info.add_child(_make_survey_label(record))

	var choice := HubStyle.segment("Drop here" if record != picked else "Picked", _group)
	choice.custom_minimum_size.x = 110.0
	choice.set_pressed_no_signal(record == picked)
	choice.pressed.connect(pick.bind(record))
	row.add_child(choice)

	var switch_off := HubStyle.danger("Sure?" if record == _armed_switch_off else "Switch off", HubStyle.COMPACT_BUTTON_SIZE)
	switch_off.tooltip_text = "Forgets the spot, and what you changed in its field unless another beacon is there."
	switch_off.pressed.connect(_on_switch_off.bind(record))
	row.add_child(switch_off)
	return frame


# What was scanned around the beacon: "Surveyed: Cobalt 140 · Iron 60" (ore cells seen).
func _make_survey_label(record: BeaconRecord) -> Label:
	var parts: Array[String] = []

	for entry in record.get_survey_sorted():
		parts.append("%s %d" % [CellMaterials.get_material(entry[0]).display_name, entry[1]])

	if parts.is_empty():
		return HubStyle.label("Not surveyed", HubStyle.SMALL_SIZE, HubStyle.DIM)

	var label := HubStyle.label("Surveyed: " + "  ·  ".join(parts), HubStyle.SMALL_SIZE, HubStyle.ACCENT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.tooltip_text = "Ore cells scanned around the beacon, by any ship. Counted when the run ends."
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	return label


func _make_name_edit(record: BeaconRecord) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = record.name
	edit.max_length = BeaconPrompt.NAME_MAX_LENGTH
	edit.add_theme_font_size_override(&"font_size", HubStyle.SUBHEAD_SIZE)
	# Plain text until clicked: the theme's field outline shows only while typing.
	edit.add_theme_stylebox_override(&"normal", HubStyle.box(Color.TRANSPARENT, Color.TRANSPARENT, 1, 6))
	edit.tooltip_text = "Click to rename"
	edit.text_submitted.connect(func(text: String) -> void: _rename(record, text, edit))
	edit.focus_exited.connect(func() -> void: _rename(record, edit.text, edit))
	return edit


func _rename(record: BeaconRecord, text: String, edit: LineEdit) -> void:
	if text.strip_edges() == record.name:
		return

	GameState.rename_beacon(record, text)
	edit.text = record.name # An empty name keeps the old one
	edit.release_focus()

	if record == picked:
		beacon_picked.emit(record) # The side panel shows the name


func _on_switch_off(record: BeaconRecord) -> void:
	if _armed_switch_off != record:
		_armed_switch_off = record
		rebuild()
		return

	_armed_switch_off = null
	GameState.remove_beacon(record)

	if record == picked:
		pick(null)
	else:
		rebuild()

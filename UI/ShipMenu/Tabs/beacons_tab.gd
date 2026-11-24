class_name BeaconsTab
extends ShipMenuTab

# The active beacons, kept between runs: rename them, switch them off. Beacons in this field show how far
# they are. In a test run nothing is kept between runs, so the tab only says so.

func get_title() -> String:
	return "Beacons"


func refresh() -> void:
	clear()

	var left := add_column()
	var right := add_column(320.0)
	_add_list(left)
	_add_stock(right)


func _add_list(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var count := "%d / %d" % [GameState.beacons.size(), GameState.MAX_BEACONS]
	var tip := "Each beacon keeps its spot and its rocks as you leave them. Drop back there from the undock screen."
	card.body.add_child(style.make_heading_row("Active beacons", tip, style.make_label(count, &"MenuValue", style.accent)))
	var keeper := BeaconKeeper.find(get_tree())

	if keeper == null:
		card.body.add_child(style.make_label("Test run: beacons are lost when the run ends.", &"MenuSmall"))
		return

	if GameState.beacons.is_empty():
		card.body.add_child(style.make_label("No beacons yet.", &"MenuSmall"))
		return

	for record in GameState.beacons:
		card.body.add_child(_make_row(record, keeper))


func _make_row(record: BeaconRecord, keeper: BeaconKeeper) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var name_edit := style.make_line_edit(record.name, BeaconPrompt.NAME_MAX_LENGTH)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_submitted.connect(func(text: String) -> void: _rename(record, text, name_edit))
	name_edit.focus_exited.connect(func() -> void: _rename(record, name_edit.text, name_edit))
	row.add_child(name_edit)

	row.add_child(style.make_label("%d km" % roundi(record.get_depth()), &"MenuValue"))
	row.add_child(style.make_label("run %d" % record.run_number, &"MenuSmall"))
	row.add_child(_make_place(record, keeper))

	var scrap := Button.new()
	scrap.theme_type_variation = &"MenuDanger"
	scrap.text = style.shout("Switch off")
	scrap.focus_mode = Control.FOCUS_NONE
	scrap.pressed.connect(_on_switch_off.bind(record, keeper))
	row.add_child(scrap)
	return row


# Here: how far it is. Elsewhere: another field.
func _make_place(record: BeaconRecord, keeper: BeaconKeeper) -> Control:
	if not keeper.is_in_this_field(record):
		return style.make_label("other field", &"MenuSmall")

	var beacon := keeper.find_beacon(record)

	if beacon == null or menu.ship == null:
		return style.make_lamp(style.accent, "here")

	var distance := menu.ship.global_position.distance_to(beacon.global_position) / BeltSettings.PX_PER_KM
	return style.make_lamp(style.accent, "%.1f km" % distance)


func _rename(record: BeaconRecord, text: String, edit: LineEdit) -> void:
	GameState.rename_beacon(record, text)
	edit.text = record.name # An empty name keeps the old one
	edit.release_focus()


func _on_switch_off(record: BeaconRecord, keeper: BeaconKeeper) -> void:
	keeper.switch_off(record)
	refresh()


func _add_stock(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.body.add_child(style.make_heading_row("Aboard", "Beacons are bought at undock, like fuel. One left in space or switched off isn't refilled for free."))
	var soft_points: ShipSoftPoints = null

	if menu.ship != null:
		soft_points = menu.ship.get_node_or_null("SoftPoints") as ShipSoftPoints

	if soft_points == null or soft_points.get_beacon_capacity() == 0:
		card.body.add_child(style.make_label("No beacon rack fitted.", &"MenuSmall"))
		return

	var count := soft_points.get_beacon_count()
	var capacity := soft_points.get_beacon_capacity()
	card.body.add_child(make_line("Beacons in the racks", "%d / %d" % [count, capacity], style.accent))
	card.body.add_child(style.make_bar(float(count) / capacity))

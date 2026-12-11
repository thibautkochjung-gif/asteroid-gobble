class_name ModulesTab
extends ShipMenuTab

# Modules with settings: a list on the left, the picked module's settings on the right.
# Today: the grinder's triage (saved as the loadout's `discarded`, GameState.set_discarded_materials),
# each grabber's filter (Grabber.skipped_materials), what each smelter takes (SmelterRoom.skipped_materials),
# and the rooms that work on their own (WorkRoom: on/off switch, plus the fab shop's products).
# On ships with a scanner: the scan readout's filter (ScanReadout.get_filter), for the whole ship.
# Rooms' settings are saved in the loadout's module_settings.
# A new configurable module: an entry in _list_modules() and a _build_..._settings() function.

const LIST_WIDTH: float = 240.0

var _entries: Array[Dictionary] = [] # { "kind", "name", "build" (Callable taking the settings column) }
var _selected: int = 0


func get_title() -> String:
	return "Modules"


func refresh() -> void:
	clear()
	_list_modules()

	var list := add_column(LIST_WIDTH)
	list.add_theme_constant_override("separation", 4)
	var group := ButtonGroup.new()
	var last_kind := ""
	_selected = clampi(_selected, 0, maxi(_entries.size() - 1, 0))

	for i in _entries.size():
		var entry := _entries[i]

		if entry.kind != last_kind:
			last_kind = entry.kind
			var kind_label := style.make_label(entry.kind, &"MenuSmall")
			kind_label.uppercase = style.uppercase
			list.add_child(kind_label)

		var item := Button.new()
		item.theme_type_variation = &"MenuListItem"
		item.toggle_mode = true
		item.button_group = group
		item.button_pressed = i == _selected
		item.text = entry.name
		item.alignment = HORIZONTAL_ALIGNMENT_LEFT
		item.focus_mode = Control.FOCUS_NONE
		item.pressed.connect(_select.bind(i))
		list.add_child(item)

	var settings := add_column()

	if _entries.is_empty():
		settings.add_child(style.make_label("Nothing to set up on this ship.", &"MenuSmall"))
		return

	_entries[_selected].build.call(settings)


func _select(index: int) -> void:
	_selected = index
	refresh()


func _list_modules() -> void:
	_entries.clear()

	if menu.grinder != null:
		_entries.append({ "kind": "Rooms", "name": "Grinder", "build": _build_grinder_settings })

	if menu.rooms != null:
		for i in menu.rooms.get_slot_count():
			var room := menu.rooms.get_room(i)

			if room != null and room.has_switch():
				var room_name: String = Room.TYPE_NAMES.get(room.room_type, "Room")
				_entries.append({ "kind": "Rooms", "name": "%s · slot %d" % [room_name, i + 1], "build": _build_work_room_settings.bind(room, i) })
			elif room is SmelterRoom:
				var smelter_name: String = Room.TYPE_NAMES.get(room.room_type, "Smelter")
				_entries.append({ "kind": "Rooms", "name": "%s · slot %d" % [smelter_name, i + 1], "build": _build_smelter_settings.bind(room, i) })
			elif room is MuleBayRoom:
				_entries.append({ "kind": "Rooms", "name": "Mule bay · slot %d" % [i + 1], "build": _build_mule_bay_settings.bind(room, i) })

	if _has_scanner():
		_entries.append({ "kind": "Displays", "name": "Scan readout", "build": _build_scan_readout_settings })

	if menu.hardpoints == null:
		return

	for i in menu.hardpoints.get_slot_count():
		var weapon := menu.hardpoints.get_weapon(i)

		if weapon is Grabber:
			_entries.append({ "kind": "Hardpoints", "name": "Grabber · " + _get_side(i), "build": _build_grabber_settings.bind(weapon, i) })


func _get_side(slot_index: int) -> String:
	return "LMB" if menu.hardpoints.get_trigger_action(slot_index) == ShipHardpoints.LEFT_ACTION else "RMB"


# --- Grinder


func _build_grinder_settings(column: VBoxContainer) -> void:
	var grinder := menu.grinder
	var state := style.make_lamp(style.accent if grinder.is_working else style.dim, grinder.get_status_text())
	var model_name := grinder.model.display_name if grinder.model != null else "Basic drum"
	column.add_child(_make_header("Grinder", "%s · sorts the cells for the ore bins" % model_name, state))
	column.add_child(style.make_heading_row("What to keep", "Ticked cells go to the ore bins. The rest is ground to dust and blown out the back."))
	column.add_child(_make_chips(func(id: int) -> bool: return not grinder.is_discarded(id), _on_grinder_toggled, false))
	column.add_child(_make_presets([["Ore and salvage", _set_grinder_kept.bind(CellMaterials.ORES + CellMaterials.SALVAGE)], ["Everything", _set_grinder_kept.bind(CellMaterials.CELL_IDS)]]))
	column.add_child(style.make_heading_row("Wreck modules", "On: a piece of wreck holding a module with no cell missing is never ground or binned. It waits in the hold for a specimen room, or for you to clear the hold."))
	var whole := _make_toggle("Keep whole modules", grinder.keeps_whole_modules)
	whole.toggled.connect(_on_keep_whole_toggled.bind(whole))
	column.add_child(whole)


func _on_keep_whole_toggled(is_on: bool, chip: Button) -> void:
	chip.text = style.chip_marks[0 if is_on else 1] + "Keep whole modules"
	menu.grinder.keeps_whole_modules = is_on

	if menu.rooms != null:
		menu.rooms.keeps_whole_modules = is_on

	GameState.set_keeps_whole_modules(is_on)


func _on_grinder_toggled(is_kept: bool, id: int) -> void:
	var grinder := menu.grinder

	if is_kept:
		grinder.discarded_materials.erase(id)
	elif not grinder.is_discarded(id):
		grinder.discarded_materials.append(id)

	GameState.set_discarded_materials(grinder.discarded_materials)


func _set_grinder_kept(kept: Array) -> void:
	var grinder := menu.grinder
	grinder.discarded_materials.clear()

	for id in CellMaterials.CELL_IDS:
		if not kept.has(id):
			grinder.discarded_materials.append(id)

	GameState.set_discarded_materials(grinder.discarded_materials)
	refresh()


# --- Rooms that work on their own (WorkRoom)


func _build_work_room_settings(column: VBoxContainer, room: Room, slot_index: int) -> void:
	var room_name: String = Room.TYPE_NAMES.get(room.room_type, "Room")
	var state := style.make_lamp(style.accent if room.is_on else style.dim, room.get_status_text())
	column.add_child(_make_header(room_name, "Room slot %d" % [slot_index + 1], state))

	var switch := _make_toggle("Running" if room.is_on else "Switched off", room.is_on)
	switch.toggled.connect(_on_room_switched.bind(room))
	column.add_child(switch)

	if room is FabShopRoom:
		_build_fab_shop_settings(column, room)
	elif room is RepairRoom:
		_build_repair_settings(column, room)


func _on_room_switched(is_on: bool, room: Room) -> void:
	room.is_on = is_on
	_save_room(room)
	refresh()


func _build_fab_shop_settings(column: VBoxContainer, shop: FabShopRoom) -> void:
	column.add_child(style.make_heading_row("Keep topped up", "The shop works on the ticked item whose stores are the emptiest. Each batch takes rock cells from the ore bins."))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)

	for product in FabShopRoom.Product.values():
		var stock := shop.get_stock(product)
		var text: String = FabShopRoom.PRODUCT_NAMES[product]

		if stock.y > 0:
			text += "  %d / %d · %d rock" % [stock.x, stock.y, shop.rock_costs.get(product, 0)]
		else:
			text += "  (nowhere to put it)"

		var chip := _make_toggle(text, shop.wanted.get(product, false))
		chip.disabled = stock.y <= 0
		chip.toggled.connect(_on_fab_product_toggled.bind(shop, product))
		grid.add_child(chip)

	column.add_child(grid)


func _on_fab_product_toggled(is_wanted: bool, shop: FabShopRoom, product: int) -> void:
	shop.wanted[product] = is_wanted
	_save_room(shop)
	refresh()


func _build_repair_settings(column: VBoxContainer, shop: RepairRoom) -> void:
	column.add_child(style.make_heading_row("Priorities", "The most urgent kind of part first. Within a kind, the most damaged part, until it works again, then 10 points at a time. Never the hull."))
	column.add_child(style.make_label("%d damaged part%s aboard" % [shop.count_damaged_parts(), "" if shop.count_damaged_parts() == 1 else "s"], &"MenuSmall"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)

	for kind in RepairRoom.Kind.values():
		if kind == RepairRoom.Kind.OTHER:
			continue

		grid.add_child(style.make_label(RepairRoom.KIND_NAMES[kind], &"MenuSmall"))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var group := ButtonGroup.new()

		for priority in RepairRoom.Priority.values():
			var button := Button.new()
			button.theme_type_variation = &"MenuChip"
			button.toggle_mode = true
			button.button_group = group
			button.focus_mode = Control.FOCUS_NONE
			button.text = RepairRoom.PRIORITY_NAMES[priority]
			button.set_pressed_no_signal(shop.priorities.get(kind, RepairRoom.Priority.NORMAL) == priority)
			button.pressed.connect(_on_repair_priority_set.bind(shop, kind, priority))
			row.add_child(button)

		grid.add_child(row)

	column.add_child(grid)


func _on_repair_priority_set(shop: RepairRoom, kind: int, priority: int) -> void:
	shop.priorities[kind] = priority
	shop.target = null # Looks again with the new order
	_save_room(shop)


# --- Smelters


func _build_smelter_settings(column: VBoxContainer, smelter: SmelterRoom, slot_index: int) -> void:
	var room_name: String = Room.TYPE_NAMES.get(smelter.room_type, "Smelter")
	var state := style.make_lamp(style.accent if smelter.is_working else style.dim, smelter.get_status_text())
	column.add_child(_make_header(room_name, "Room slot %d" % [slot_index + 1], state))

	var tip := "The furnace uses one ice cell of water for every %d cells it melts. Dry, it stops. Ice from the mouth goes in first, then ice from the ore bins. Full or not filling, ice goes to the ice still or the ore bins, or out as dust." % roundi(smelter.cells_per_ice)
	column.add_child(style.make_heading_row("Water tank", tip))
	column.add_child(style.make_bar(smelter.get_water_ratio()))
	column.add_child(style.make_label("%d / %d ice cells" % [floori(smelter.water), roundi(smelter.get_reservoir_capacity())], &"MenuSmall"))
	var fill := _make_toggle("Fill the tank with ice", smelter.fills_reservoir)
	fill.toggled.connect(_on_smelter_water_toggled.bind(smelter))
	column.add_child(fill)

	column.add_child(style.make_heading_row("What to smelt", "A chunk goes in only if everything in it is ticked. The grinder breaks the others down and sends the pieces on. Water ice is never smelted."))
	column.add_child(_make_chips(func(id: int) -> bool: return smelter.accepts_material(id), _on_smelter_toggled.bind(smelter), false, [CellMaterials.Id.WATER_ICE]))
	column.add_child(_make_presets([["Everything", _set_smelter_skipped.bind(smelter, [])]]))


func _on_smelter_water_toggled(is_on: bool, smelter: SmelterRoom) -> void:
	smelter.fills_reservoir = is_on
	_save_room(smelter)
	refresh()


func _on_smelter_toggled(is_wanted: bool, id: int, smelter: SmelterRoom) -> void:
	if is_wanted:
		smelter.skipped_materials.erase(id)
	elif not smelter.skipped_materials.has(id):
		smelter.skipped_materials.append(id)

	_save_room(smelter)


func _set_smelter_skipped(smelter: SmelterRoom, skipped: Array) -> void:
	smelter.skipped_materials.assign(skipped)
	_save_room(smelter)
	refresh()


# --- Mule bay


func _build_mule_bay_settings(column: VBoxContainer, bay: MuleBayRoom, slot_index: int) -> void:
	var state := style.make_lamp(style.accent if not bay.out.is_empty() else style.dim, bay.get_status_text())
	column.add_child(_make_header("Mule bay", "Room slot %d" % [slot_index + 1], state))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var fetch := _make_toggle("Fetch loose chunks", bay.does_fetch)
	fetch.toggled.connect(func(is_on: bool) -> void: _set_mule_job(bay, is_on, bay.does_mine))
	row.add_child(fetch)
	var mine := _make_toggle("Dig out marked cells", bay.does_mine)
	mine.toggled.connect(func(is_on: bool) -> void: _set_mule_job(bay, bay.does_fetch, is_on))
	row.add_child(mine)
	column.add_child(row)

	var control := menu.rooms.drone_control
	var marked := control.count_marked_cells() if control != null else 0
	var key := Cockpit.get_key_text(DroneControl.ACTION)
	column.add_child(style.make_label("%d cells marked. Hold %s in flight: LMB marks, RMB erases." % [marked, key], &"MenuSmall"))

	column.add_child(style.make_heading_row("What to fetch", "Mules only tow chunks with at least one ticked material in them, as you see them: hidden ore looks like rock."))
	column.add_child(_make_chips(func(id: int) -> bool: return not bay.skipped_materials.has(id), _on_mule_filter_toggled.bind(bay)))

	var recall := Button.new()
	recall.text = style.shout("Call every mule home")
	recall.focus_mode = Control.FOCUS_NONE
	recall.disabled = control == null or bay.out.is_empty()
	recall.pressed.connect(func() -> void:
		control.recall_all()
		refresh())
	column.add_child(recall)


func _set_mule_job(bay: MuleBayRoom, fetches: bool, mines: bool) -> void:
	bay.does_fetch = fetches
	bay.does_mine = mines
	_save_room(bay)
	refresh()


func _on_mule_filter_toggled(is_wanted: bool, id: int, bay: MuleBayRoom) -> void:
	if is_wanted:
		bay.skipped_materials.erase(id)
	elif not bay.skipped_materials.has(id):
		bay.skipped_materials.append(id)

	_save_room(bay)


func _save_room(room: Room) -> void:
	GameState.set_module_settings(room.settings_key, room.get_settings())


# --- Grabber


func _build_grabber_settings(column: VBoxContainer, grabber: Grabber, slot_index: int) -> void:
	var where := "Hardpoint %d · %s" % [slot_index + 1, _get_side(slot_index)]

	if menu.hardpoints.get_pair_count() > 1:
		where = "Hardpoint %d · pair %d · %s" % [slot_index + 1, menu.hardpoints.get_pair(slot_index) + 1, _get_side(slot_index)]

	var state := style.make_lamp(style.accent if grabber.is_running else style.dim, "Running" if grabber.is_running else "Off")
	column.add_child(_make_header("Grabber", where, state))
	column.add_child(style.make_heading_row("What to pick up", "The claw only goes for chunks with at least one ticked material in them."))
	column.add_child(_make_chips(func(id: int) -> bool: return not grabber.is_skipped(id), _on_grabber_toggled.bind(grabber)))

	var copy_grinder := Callable()

	if menu.grinder != null:
		copy_grinder = _set_grabber_wanted.bind(grabber, CellMaterials.CELL_IDS.filter(func(id: int) -> bool: return not menu.grinder.is_discarded(id)))

	var presets := [["Ore, gems, salvage", _set_grabber_wanted.bind(grabber, CellMaterials.ORES + CellMaterials.GEMS + CellMaterials.SALVAGE)], ["Everything", _set_grabber_wanted.bind(grabber, CellMaterials.CELL_IDS)]]

	if copy_grinder.is_valid():
		presets.append(["Same as grinder", copy_grinder])

	column.add_child(_make_presets(presets))


# toggled gives the new state; the bound values come after it.
func _on_grabber_toggled(is_wanted: bool, id: int, grabber: Grabber) -> void:
	grabber.set_skipped(id, not is_wanted)
	GameState.set_module_settings(grabber.settings_key, grabber.get_settings())


func _set_grabber_wanted(grabber: Grabber, wanted: Array) -> void:
	for id in CellMaterials.CELL_IDS:
		grabber.set_skipped(id, not wanted.has(id))

	GameState.set_module_settings(grabber.settings_key, grabber.get_settings())
	refresh()


# --- Scan readout


func _has_scanner() -> bool:
	if menu.hardpoints != null:
		for i in menu.hardpoints.get_slot_count():
			if menu.hardpoints.get_weapon(i) is Scanner:
				return true

	return menu.ship != null and _has_side_scan(menu.ship)


static func _has_side_scan(node: Node) -> bool:
	for child in node.get_children():
		if child is SideScanArray or _has_side_scan(child):
			return true

	return false


func _build_scan_readout_settings(column: VBoxContainer) -> void:
	var filter := ScanReadout.get_filter()
	var hidden: Array = filter.get("hidden", [])
	column.add_child(_make_header("Scan readout", "The tags scanners put next to the rocks they cross", Control.new()))

	column.add_child(style.make_heading_row("Ores to show", "A rock only gets a tag if what's found in it is ticked. With the basic scanner, if one of its guesses is ticked."))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)

	for id in CellMaterials.VALUABLE_ORES + CellMaterials.GEMS:
		var cell_material := CellMaterials.get_material(id)
		var chip := _make_toggle(cell_material.display_name, not hidden.has(id))
		chip.icon = style.get_swatch(cell_material.color)
		chip.toggled.connect(_on_scan_ore_toggled.bind(id))
		grid.add_child(chip)

	column.add_child(grid)

	column.add_child(style.make_heading_row("Lowest value", "Precision scanners only. Rocks whose finds are worth less get no tag. The basic scanner can't tell what a rock is worth."))
	var steps := HBoxContainer.new()
	steps.add_theme_constant_override("separation", 8)
	var group := ButtonGroup.new()
	var min_value := int(filter.get("min_value", 0))

	for step in ScanReadout.MIN_VALUE_STEPS:
		var button := Button.new()
		button.theme_type_variation = &"MenuChip"
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_NONE
		button.text = "Any" if step == 0 else MenuSkin.format_credits(step)
		button.set_pressed_no_signal(step == min_value)
		button.pressed.connect(_set_scan_filter.bind("min_value", step))
		steps.add_child(button)

	column.add_child(steps)

	column.add_child(style.make_heading_row("Empty rocks", "Off: a rock with nothing in it keeps its brackets but no tag."))
	var empty := _make_toggle("Tag rocks with no ore", filter.get("show_empty", false))
	empty.toggled.connect(func(is_on: bool) -> void: _set_scan_filter("show_empty", is_on))
	column.add_child(empty)

	var gold_up := CellMaterials.VALUABLE_ORES.filter(func(id: int) -> bool: return CellMaterials.get_material(id).value < CellMaterials.get_material(CellMaterials.Id.GOLD).value)
	column.add_child(_make_presets([["Show everything", _set_scan_filter.bind("hidden", [])], ["Gold and up, gems", _set_scan_filter.bind("hidden", gold_up)]]))


func _on_scan_ore_toggled(is_on: bool, id: int) -> void:
	var hidden: Array = ScanReadout.get_filter().get("hidden", []).duplicate()

	if is_on:
		hidden.erase(id)
	elif not hidden.has(id):
		hidden.append(id)

	_set_scan_filter("hidden", hidden)


func _set_scan_filter(key: String, value: Variant) -> void:
	var filter := ScanReadout.get_filter().duplicate(true)
	filter[key] = value
	GameState.set_module_settings(ScanReadout.SETTINGS_KEY, filter)
	refresh()


# --- Building blocks


func _make_header(title: String, subtitle: String, right: Control) -> HBoxContainer:
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	var title_label := style.make_label(title, &"MenuTitle")
	title_label.uppercase = style.uppercase
	names.add_child(title_label)
	names.add_child(style.make_label(subtitle, &"MenuSmall"))
	var row := style.make_row(names, right)
	row.add_theme_constant_override("separation", 10)
	return row


# One toggle per material, three columns. is_ticked(id) gives each one's state;
# on_toggled(is_ticked, id) is called when the player clicks one. with_gems: false for the grinder,
# which never touches gems. Wreck salvage gets one chip for all its kinds (there are a dozen).
# excluded: CellMaterials.Id left out of the grid.
func _make_chips(is_ticked: Callable, on_toggled: Callable, with_gems: bool = true, excluded: Array[int] = []) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)

	for id in CellMaterials.CELL_IDS:
		if not with_gems and CellMaterials.is_gem(id):
			continue

		if CellMaterials.is_salvage(id) or excluded.has(id):
			continue

		var cell_material := CellMaterials.get_material(id)
		var chip := Button.new()
		chip.theme_type_variation = &"MenuChip"
		chip.toggle_mode = true
		chip.icon = style.get_swatch(cell_material.color)
		chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
		chip.focus_mode = Control.FOCUS_NONE
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.set_pressed_no_signal(is_ticked.call(id))
		_label_chip(chip, cell_material.display_name)
		chip.toggled.connect(_on_chip_toggled.bind(chip, cell_material.display_name, on_toggled, id))
		grid.add_child(chip)

	var salvage_chip := Button.new()
	salvage_chip.theme_type_variation = &"MenuChip"
	salvage_chip.toggle_mode = true
	salvage_chip.icon = style.get_swatch(CellMaterials.get_material(CellMaterials.Id.ELECTRONICS).color)
	salvage_chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
	salvage_chip.focus_mode = Control.FOCUS_NONE
	salvage_chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	salvage_chip.tooltip_text = "Every part pulled out of a wreck"
	salvage_chip.set_pressed_no_signal(is_ticked.call(CellMaterials.SALVAGE[0]))
	_label_chip(salvage_chip, "Salvage")
	var on_salvage := func(is_on: bool, _id: int) -> void:
		for id in CellMaterials.SALVAGE:
			on_toggled.call(is_on, id)
	salvage_chip.toggled.connect(_on_chip_toggled.bind(salvage_chip, "Salvage", on_salvage, -1))
	grid.add_child(salvage_chip)
	return grid


# toggled gives the new state; the bound values come after it.
func _on_chip_toggled(is_on: bool, chip: Button, material_name: String, on_toggled: Callable, id: int) -> void:
	_label_chip(chip, material_name)
	on_toggled.call(is_on, id)


func _label_chip(chip: Button, material_name: String) -> void:
	chip.text = style.chip_marks[0 if chip.button_pressed else 1] + material_name


# A chip that toggles, with the tick mark of the skin in front of its text.
func _make_toggle(text: String, is_pressed: bool) -> Button:
	var chip := Button.new()
	chip.theme_type_variation = &"MenuChip"
	chip.toggle_mode = true
	chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
	chip.focus_mode = Control.FOCUS_NONE
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.set_pressed_no_signal(is_pressed)
	chip.text = style.chip_marks[0 if is_pressed else 1] + text
	return chip


# presets: [label, Callable] pairs.
func _make_presets(presets: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(style.make_label("Presets", &"MenuSmall"))

	for preset in presets:
		var button := Button.new()
		button.text = preset[0]
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(preset[1])
		row.add_child(button)

	return row

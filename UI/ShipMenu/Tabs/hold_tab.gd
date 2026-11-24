class_name HoldTab
extends ShipMenuTab

# The ore bins by material, with their value at today's (frozen) prices and a dump button that
# needs two clicks; the grinder at work; the ingot hold; and the run ledger: what the run has cost
# and what it would bring in if the player docked now.

const NAME_WIDTH: float = 120.0
const NUMBER_WIDTH: float = 80.0

var _armed_dump: int = -1 # Material whose DUMP was clicked once: the second click dumps it
var _chute_target: int = 0 # Index in the chute's target list: 0 = beside the ship, then the beacons out here


func get_title() -> String:
	return "Hold"


func refresh() -> void:
	clear()

	var left := add_column()
	_add_bins(left)

	var right := add_column(320.0)
	_add_ledger(right)
	_add_ingots(right)
	_add_specimens(right)
	_add_chute(right)


# --- Ore bins


func _add_bins(column: VBoxContainer) -> void:
	var rooms := menu.rooms

	if rooms == null or not rooms.has_ore_bin():
		column.add_child(style.make_heading_row("Ore bins"))
		column.add_child(style.make_label("No ore bin aboard.", &"MenuSmall"))
		return

	var cells := rooms.get_ore_bin_cells()
	var capacity := rooms.get_ore_bin_capacity()
	var fill := style.make_label("%d / %d cells" % [cells, capacity], &"MenuValue")
	column.add_child(style.make_heading_row("Ore bins", "Values at today's hub prices. They don't move while you're out here.", fill))
	column.add_child(style.make_bar(float(cells) / capacity if capacity > 0 else 0.0, style.accent, 14.0))

	var by_material := rooms.get_ore_bin_by_material()

	if by_material.is_empty():
		column.add_child(style.make_label("Empty.", &"MenuSmall"))
	else:
		column.add_child(_make_bin_table(by_material, capacity))

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(spacer)

	if menu.grinder != null:
		_add_grinder(column)


func _make_bin_table(by_material: Dictionary[int, int], capacity: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)

	for heading in ["", style.shout("Material"), "", style.shout("Cells"), style.shout("Value"), ""]:
		grid.add_child(style.make_label(heading, &"MenuSmall"))

	var values := _get_value_by_material()
	var ids := by_material.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return by_material[a] > by_material[b])

	for id: int in ids:
		var cell_material := CellMaterials.get_material(id)
		grid.add_child(style.make_swatch(cell_material.color))

		var name_label := style.make_label(cell_material.display_name)
		name_label.custom_minimum_size.x = NAME_WIDTH
		grid.add_child(name_label)

		var max_cells := maxi(capacity, 1)
		grid.add_child(style.make_bar(float(by_material[id]) / max_cells, cell_material.color, 8.0))

		var count := style.make_label(str(by_material[id]), &"MenuValue")
		count.custom_minimum_size.x = NUMBER_WIDTH
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(count)

		var value := style.make_label(MenuSkin.format_credits(values.get(id, 0)), &"MenuValue", style.accent)
		value.custom_minimum_size.x = NUMBER_WIDTH
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		grid.add_child(value)

		var dump := Button.new()
		dump.theme_type_variation = &"MenuDanger"
		dump.text = style.shout("Sure?") if _armed_dump == id else style.shout("Dump")
		dump.custom_minimum_size.x = 64.0
		dump.focus_mode = Control.FOCUS_NONE
		dump.pressed.connect(_on_dump_pressed.bind(id))
		grid.add_child(dump)

	return grid


# CellMaterials.Id -> credits. Rock is worth a trace of its asteroid's ore (OreBinRoom).
func _get_value_by_material() -> Dictionary[int, int]:
	var units: Dictionary[int, Dictionary] = {} # Material -> { ore id -> units }

	for room in menu.rooms.rooms:
		var bin := room as OreBinRoom

		if bin == null:
			continue

		for entry in bin.contents:
			var amount := 1.0 if CellMaterials.is_ore(entry.x) else bin.rock_trace_yield

			if not units.has(entry.x):
				units[entry.x] = {}

			units[entry.x][entry.y] = units[entry.x].get(entry.y, 0.0) + amount

	var values: Dictionary[int, int] = {}

	for material_id in units:
		var total := 0

		for ore_id in units[material_id]:
			total += int(GameState.get_sale_quote(ore_id, units[material_id][ore_id]).revenue)

		values[material_id] = total

	return values


func _on_dump_pressed(material_id: int) -> void:
	if _armed_dump != material_id:
		_armed_dump = material_id
		refresh()
		return

	_armed_dump = -1
	var count := menu.rooms.dump_material(material_id)

	if count > 0 and menu.grinder != null:
		menu.grinder.puff_dust(CellMaterials.get_material(material_id).color)

	refresh()


func _add_grinder(column: VBoxContainer) -> void:
	var grinder := menu.grinder
	var card := add_card(column)
	var lamp := style.make_lamp(style.accent if grinder.is_working else style.dim, "Grinder")
	card.body.add_child(style.make_row(lamp, style.make_label(grinder.get_status_text(), &"MenuSmall")))
	card.body.add_child(style.make_bar(grinder.progress if grinder.is_working else 0.0, style.warn, 8.0))

	var hangar := grinder.hangar
	var in_hold := hangar.get_chunks_inside().size()
	var clear := Button.new()
	clear.theme_type_variation = &"MenuDanger"
	clear.text = style.shout("Clear the hold (%d)" % in_hold)
	clear.tooltip_text = "Opens the doors and pushes every chunk in the hold out of the mouth."
	clear.disabled = in_hold == 0
	clear.focus_mode = Control.FOCUS_NONE
	clear.pressed.connect(_on_clear_hold.bind(hangar))
	card.body.add_child(clear)


func _on_clear_hold(hangar: Hangar) -> void:
	if hangar.clear_hold() < 0:
		menu.rooms.room_message.emit("Hold: doors jammed shut") # To the terminal

	refresh()


# --- Ledger


func _add_ledger(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.body.add_child(style.make_heading_row("Run ledger", "What this run has cost so far, and what it would bring in if you docked now."))

	if not GameState.is_run_active:
		card.body.add_child(style.make_label("Test run: nothing is paid.", &"MenuSmall"))
		return

	var paid := GameState.run_fees
	var pickup := 0
	var pickup_text := "Pickup, when called"

	if menu.dispatch != null:
		pickup = menu.dispatch.fees_paid if menu.dispatch.fees_paid > 0 else menu.dispatch.call_fee

		if menu.dispatch.fees_paid > 0:
			pickup_text = "Pickup"

	var income := _get_income()
	var net: int = income.cargo + income.contracts - paid - pickup

	card.body.add_child(make_line("Paid at undock", MenuSkin.format_credits(-paid), style.bad))
	card.body.add_child(make_line(pickup_text, MenuSkin.format_credits(-pickup), style.bad))
	card.body.add_child(HSeparator.new())
	card.body.add_child(make_line("Cargo, if sold", "+" + MenuSkin.format_credits(income.cargo), style.accent))
	card.body.add_child(make_line("Contracts ready", "+" + MenuSkin.format_credits(income.contracts), style.accent))
	card.body.add_child(HSeparator.new())

	var total := style.make_label(MenuSkin.format_credits(net), &"MenuTitle", style.accent if net >= 0 else style.bad)
	card.body.add_child(style.make_row(style.make_heading("If you dock now"), total))


# Cargo value at today's prices, minus the ore the ready deliveries will take; and their rewards.
func _get_income() -> Dictionary:
	var aboard := menu.rooms.get_ore_aboard()
	var left_over: Dictionary[int, float] = {}

	for ore_id in aboard:
		left_over[ore_id] = aboard[ore_id]

	var contracts := 0

	for contract in GameState.guild.active:
		if not ContractsTab.is_ready(contract, aboard):
			continue

		contracts += contract.reward

		if contract.is_delivery():
			var owed := contract.target - contract.progress
			left_over[contract.ore_id] = maxf(left_over.get(contract.ore_id, 0.0) - owed, 0.0)

	var cargo := 0

	for ore_id in left_over:
		if left_over[ore_id] > 0.0:
			cargo += int(GameState.get_sale_quote(ore_id, left_over[ore_id]).revenue)

	return { "cargo": cargo, "contracts": contracts }


# --- Specimens (gem chunks, kept whole)


func _add_specimens(column: VBoxContainer) -> void:
	var rooms := menu.rooms

	if rooms == null or not rooms.has_specimen_room():
		return

	var card := add_card(column)
	var used := 0
	var capacity := 0

	for room in rooms.get_specimen_rooms():
		used += room.get_used_cells()
		capacity += room.get_capacity_cells()

	var fill := style.make_label("%d / %d cells" % [used, capacity], &"MenuValue")
	card.body.add_child(style.make_heading_row("Specimens", "Gems sell whole at the exchange: the bigger the stone, the more each cell is worth. Rock still stuck to a stone takes room for nothing. Samples for Core sample contracts come here too; one no contract takes sells as ore.", fill))
	card.body.add_child(style.make_bar(float(used) / capacity if capacity > 0 else 0.0, style.accent, 8.0))

	var count := 0

	for room in rooms.get_specimen_rooms():
		for i in room.specimens.size():
			var specimen: Dictionary = room.specimens[i]
			var words := ""
			var worth := 0

			if specimen.gem >= 0:
				var rock_cells: int = specimen.cells - specimen.gem_cells
				words = "%s %d" % [CellMaterials.get_material(specimen.gem).display_name, specimen.gem_cells]

				if rock_cells > 0:
					words += " +%d rock" % rock_cells

				worth = GameState.get_gem_quote(specimen.gem, specimen.gem_cells)
			else:
				words = "Sample, %d cells:" % specimen.cells

				for ore_id in specimen.seen:
					if CellMaterials.is_ore(int(ore_id)):
						words += " %d %s" % [specimen.seen[ore_id], CellMaterials.get_material(int(ore_id)).display_name.to_lower()]

				for ore_id in specimen.ore:
					worth += GameState.get_sale_quote(int(ore_id), specimen.ore[ore_id]).revenue

			var value := style.make_label(MenuSkin.format_credits(worth), &"MenuValue", style.accent)
			var drop := Button.new()
			drop.theme_type_variation = &"MenuDanger"
			drop.text = style.shout("Out")
			drop.tooltip_text = "Jettison it out of the mouth. You can pick it up again."
			drop.focus_mode = Control.FOCUS_NONE
			drop.pressed.connect(_on_jettison_specimen.bind(room, i))
			var row := style.make_row(style.make_label(words, &"MenuSmall"), value)
			row.add_child(drop)
			card.body.add_child(row)
			count += 1

	if count == 0:
		card.body.add_child(style.make_label("Empty.", &"MenuSmall"))


func _on_jettison_specimen(room: SpecimenRoom, index: int) -> void:
	room.jettison(index)
	refresh()


# --- Cache chute


func _add_chute(column: VBoxContainer) -> void:
	var rooms := menu.rooms

	if rooms == null or rooms.get_canister_capacity() <= 0:
		return

	var card := add_card(column)
	var fill := style.make_label("%d / %d canisters" % [rooms.get_canister_count(), rooms.get_canister_capacity()], &"MenuValue")
	card.body.add_child(style.make_heading_row("Cache chute", "Packs %d cells or units into a canister and sends it to a beacon, up to %d km away. Grab it into the hold to unpack it." % [roundi(CacheChuteRoom.CANISTER_CAPACITY), roundi(CacheChuteRoom.MAX_TRAVEL / BeltSettings.PX_PER_KM)], fill))

	var targets := _get_chute_targets()
	var picker := OptionButton.new()
	picker.focus_mode = Control.FOCUS_NONE
	picker.add_item("Beside the ship")

	for beacon in targets:
		var distance := beacon.global_position.distance_to(menu.ship.global_position) / BeltSettings.PX_PER_KM
		var label: String = beacon.get_marker_text() if beacon.get_marker_text() != "" else "Beacon B%d" % beacon.number
		picker.add_item("%s · %.1f km" % [label, distance])

	_chute_target = clampi(_chute_target, 0, targets.size())
	picker.select(_chute_target)
	picker.item_selected.connect(func(index: int) -> void: _chute_target = index)
	card.body.add_child(picker)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	for cargo in [CargoCanister.Cargo.ORE, CargoCanister.Cargo.INGOTS]:
		var send := Button.new()
		send.text = style.shout("Send ore" if cargo == CargoCanister.Cargo.ORE else "Send ingots")
		send.focus_mode = Control.FOCUS_NONE
		send.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		send.disabled = rooms.get_canister_count() <= 0
		send.pressed.connect(_on_chute_send.bind(cargo))
		row.add_child(send)

	card.body.add_child(row)


# Beacons out in this field, nearest first.
func _get_chute_targets() -> Array[Beacon]:
	var beacons: Array[Beacon] = []

	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		if node is Beacon and not node.is_queued_for_deletion():
			beacons.append(node)

	var ship_position := menu.ship.global_position
	beacons.sort_custom(func(a: Beacon, b: Beacon) -> bool: return a.global_position.distance_squared_to(ship_position) < b.global_position.distance_squared_to(ship_position))
	return beacons


func _on_chute_send(cargo: CargoCanister.Cargo) -> void:
	var targets := _get_chute_targets()
	var target: Node2D = targets[_chute_target - 1] if _chute_target > 0 and _chute_target <= targets.size() else null

	for room in menu.rooms.rooms:
		if room is CacheChuteRoom and (room as CacheChuteRoom).canisters > 0:
			(room as CacheChuteRoom).send(cargo, target)
			break

	refresh()


# --- Ingots


func _add_ingots(column: VBoxContainer) -> void:
	var rooms := menu.rooms
	var card := add_card(column)

	if rooms == null or rooms.get_ingot_capacity() <= 0.0:
		card.body.add_child(style.make_heading_row("Ingot hold", "Fit a smelter and an ingot hold at the mechanic to pack ore tighter."))
		card.body.add_child(style.make_label("No ingot hold aboard.", &"MenuSmall"))
		return

	var fill := style.make_label("%d / %d u" % [roundi(rooms.get_ingot_units()), roundi(rooms.get_ingot_capacity())], &"MenuValue")
	card.body.add_child(style.make_heading_row("Ingot hold", "", fill))
	card.body.add_child(style.make_bar(rooms.get_ingot_units() / rooms.get_ingot_capacity(), style.accent, 8.0))

	var ingots := rooms.get_ingots_by_ore()

	for ore_id in ingots:
		var ore_name := CellMaterials.get_material(ore_id).display_name
		var value := int(GameState.get_sale_quote(ore_id, ingots[ore_id]).revenue)
		card.body.add_child(make_line("%s  %d u" % [ore_name, roundi(ingots[ore_id])], MenuSkin.format_credits(value), style.accent))

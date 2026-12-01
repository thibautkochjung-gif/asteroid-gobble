extends RefCounted

# Developer menu: the pause menu's DEV page, in the field. Swaps any module in flight (rooms,
# hardpoints, soft points, computer, thrusters), refuels, repairs and empties the cargo.
# Swaps only last for this sortie: the saved loadout isn't touched, so docking brings back the
# ship's real fit.
# Developer tool, never in a release build: it lives in res://_dev/, the pause menu loads it by
# path and only in debug builds (OS.is_debug_build()), and the Dev tools export plugin
# (addons/dev_tools_export) leaves the folder out of release exports.

const EMPTY_ID: int = 9999 # Picker id for "nothing fitted". OptionButton ids can't be negative
const LIST_HEIGHT: float = 300.0
const PICKER_WIDTH: float = 230.0


# Fills `parent`. `refresh` rebuilds the page after a change. Returns the module list's scroll box,
# so the page can keep its place across rebuilds.
static func build(parent: Container, run_link: RunLink, refresh: Callable) -> ScrollContainer:
	var ship := run_link.ship_rooms.get_parent()
	_build_actions(parent, run_link, ship, refresh)

	var scroll := HubStyle.scroll(LIST_HEIGHT)
	parent.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override(&"separation", 0)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	_build_rooms(list, run_link.ship_rooms, refresh)
	_build_hardpoints(list, run_link.hardpoints, refresh)
	_build_soft_points(list, run_link.get_soft_points(), refresh)
	_build_computer(list, ship.get_node_or_null(^"Computer") as ShipComputer, refresh)
	_build_thrusters(list, ship.get_node_or_null(^"Thrusters"), refresh)
	return scroll


static func _build_actions(parent: Container, run_link: RunLink, ship: Node, refresh: Callable) -> void:
	var rows := HFlowContainer.new()
	rows.add_theme_constant_override(&"h_separation", 8)
	rows.add_theme_constant_override(&"v_separation", 8)
	parent.add_child(rows)

	_add_action(rows, "Refuel & restock", run_link.refill_for_testing, refresh)
	_add_action(rows, "Repair all", run_link.ship_damage.repair_all, refresh)
	_add_action(rows, "Empty cargo rooms", run_link.ship_rooms.empty_cargo, refresh)

	var hangar := ship.get_node_or_null(^"Hangar") as Hangar

	if hangar != null:
		_add_action(rows, "Eject hold", func() -> void: hangar.clear_hold(), refresh)

	_add_action(rows, "+10,000 cr", GameState.earn.bind(10000), refresh)


static func _add_action(parent: Container, text: String, action: Callable, refresh: Callable) -> void:
	var button := HubStyle.button(text, HubStyle.COMPACT_BUTTON_SIZE)
	button.pressed.connect(func() -> void:
		action.call()
		refresh.call()
	)
	parent.add_child(button)


# --- Modules


static func _build_rooms(list: Container, rooms: ShipRooms, refresh: Callable) -> void:
	list.add_child(_heading("Rooms"))

	for i in rooms.get_slot_count():
		var room := rooms.get_room(i)
		var size := rooms.get_slot_size(i) / Room.TEXEL
		var label := "Slot %d (%dx%d)" % [i + 1, size.x, size.y]
		var current := room.room_type as int if room != null else EMPTY_ID
		_add_picker(list, label, ModuleCatalog.Kind.ROOM, current, false, func(type: int) -> void: rooms.install_room(i, type as Room.Type), refresh)


static func _build_hardpoints(list: Container, hardpoints: ShipHardpoints, refresh: Callable) -> void:
	if hardpoints.get_slot_count() == 0:
		return

	list.add_child(_heading("Hardpoints"))

	for i in hardpoints.get_slot_count():
		var weapon := hardpoints.get_weapon(i)
		var label := "Slot %d (pair %d)" % [i + 1, hardpoints.get_pair(i) + 1]
		var current := weapon.weapon_type as int if weapon != null else EMPTY_ID
		_add_picker(list, label, ModuleCatalog.Kind.HARDPOINT, current, false, func(type: int) -> void: hardpoints.install_weapon(i, type as HardpointWeapon.Type), refresh)


static func _build_soft_points(list: Container, soft_points: ShipSoftPoints, refresh: Callable) -> void:
	if soft_points == null or soft_points.get_mount_count() == 0:
		return

	list.add_child(_heading("Soft points"))

	for i in soft_points.get_mount_count():
		var module := soft_points.get_module(i)
		var current := module.soft_point_type as int if module != null else EMPTY_ID
		var on_pick := func(type: int) -> void:
			if type == EMPTY_ID:
				soft_points.clear_mount(i)
			else:
				soft_points.install(i, type as SoftPoint.Type)

		_add_picker(list, soft_points.get_mount_name(i), ModuleCatalog.Kind.SOFT_POINT, current, true, on_pick, refresh)


static func _build_computer(list: Container, computer: ShipComputer, refresh: Callable) -> void:
	if computer == null:
		return

	list.add_child(_heading("Computer"))
	var current := _find_type(ModuleCatalog.Kind.COMPUTER, computer.module, func(type: int) -> Resource: return ComputerModule.load_type(type))
	_add_picker(list, "Model", ModuleCatalog.Kind.COMPUTER, current, false, func(type: int) -> void: computer.module = ComputerModule.load_type(type), refresh)


# Main engines and RCS each get one model for the whole set, like at the mechanic.
static func _build_thrusters(list: Container, group: Node, refresh: Callable) -> void:
	if group == null:
		return

	var main_model: Resource = null
	var rcs_model: Resource = null

	for child in group.get_children():
		if not child.has_method(&"set_model"):
			continue

		if child.call(&"is_main"):
			main_model = child.get(&"model")
		else:
			rcs_model = child.get(&"model")

	list.add_child(_heading("Thrusters"))
	var load_model := func(type: int) -> Resource: return ThrusterModel.load_type(type)
	var main_current := _find_type(ModuleCatalog.Kind.MAIN_THRUSTER, main_model, load_model)
	var rcs_current := _find_type(ModuleCatalog.Kind.RCS_THRUSTER, rcs_model, load_model)
	_add_picker(list, "Main engines", ModuleCatalog.Kind.MAIN_THRUSTER, main_current, false, _set_thrusters.bind(group, true), refresh)
	_add_picker(list, "RCS", ModuleCatalog.Kind.RCS_THRUSTER, rcs_current, false, _set_thrusters.bind(group, false), refresh)


# Bound arguments come after the picked type.
static func _set_thrusters(type: int, group: Node, is_main: bool) -> void:
	var model := ThrusterModel.load_type(type)

	for child in group.get_children():
		if child.has_method(&"set_model") and child.call(&"is_main") == is_main:
			child.call(&"set_model", model)


# The type whose resource is `fitted`. Null counts as the first type (stock, basic). -1 if none matches.
static func _find_type(kind: int, fitted: Resource, load_type: Callable) -> int:
	var types := ModuleCatalog.get_types(kind)

	if fitted == null:
		return types[0] if not types.is_empty() else -1

	for type in types:
		if load_type.call(type) == fitted:
			return type

	return -1


# --- Rows


static func _heading(text: String) -> Label:
	var heading := HubStyle.caption(text, HubStyle.LINE)
	heading.custom_minimum_size.y = 30.0
	heading.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return heading


static func _add_picker(list: Container, text: String, kind: int, current: int, allow_empty: bool, on_pick: Callable, refresh: Callable) -> void:
	var line := PanelContainer.new()
	line.add_theme_stylebox_override(&"panel", HubStyle.row(3))
	list.add_child(line)

	var items := HBoxContainer.new()
	items.add_theme_constant_override(&"separation", 8)
	line.add_child(items)

	var name_label := HubStyle.label(text, HubStyle.BODY_SIZE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	items.add_child(name_label)

	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(PICKER_WIDTH, 28.0)
	picker.add_theme_font_size_override(&"font_size", HubStyle.COMPACT_BUTTON_SIZE)
	picker.add_theme_stylebox_override(&"normal", HubStyle.box(Color.TRANSPARENT, HubStyle.FAINT_LINE, 1, 6))
	picker.add_theme_stylebox_override(&"hover", HubStyle.box(Color(HubStyle.LINE, 0.1), HubStyle.LINE, 1, 6))
	picker.add_theme_stylebox_override(&"pressed", HubStyle.box(Color(HubStyle.LINE, 0.2), HubStyle.LINE, 1, 6))
	picker.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())

	if allow_empty:
		picker.add_item("Empty", EMPTY_ID)

	for type in ModuleCatalog.get_types(kind):
		picker.add_item(ModuleCatalog.get_type_name(kind, type), type)

	picker.select(picker.get_item_index(current) if current >= 0 else -1)
	picker.item_selected.connect(func(index: int) -> void:
		on_pick.call(picker.get_item_id(index))
		refresh.call()
	)
	items.add_child(picker)

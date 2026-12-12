extends RefCounted

# Developer menu: the pause menu's DEV page, in the field. Swaps any module in flight (rooms,
# hardpoints, soft points, computer, thrusters), refuels, repairs, fills the ore bins and empties the cargo,
# and turns on the clean view (no HUD, no mouse look: clean_view.gd) for screenshots.
# Swaps only last for this sortie: the saved loadout isn't touched, so docking brings back the
# ship's real fit.
# Developer tool, never in a release build: it lives in res://_dev/, the pause menu loads it by
# path and only in debug builds (OS.is_debug_build()), and the Dev tools export plugin
# (addons/dev_tools_export) leaves the folder out of release exports.

const EMPTY_ID: int = 9999 # Picker id for "nothing fitted". OptionButton ids can't be negative
const LIST_HEIGHT: float = 300.0
const PICKER_WIDTH: float = 230.0
const ASTEROID_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
const GAS_ROCK_SIZE_SCALE: float = 2.0 # Pocket sizes, like the belt's at its reference depth (BeltSettings)
const CLEAN_VIEW: GDScript = preload("res://_dev/clean_view.gd")
const ORE_FILL_CELLS: int = 20 # "+20 ore in bins": cells per press
const PROMO_GIANT_RADIUS: float = 150.0 # Cells. The biggest a field giant gets (belt_default.tres, Giant)
const PROMO_HEART_CELLS: int = 1000 # Platinum heart, both lumps together. A field giant's tops out at 900 (AsteroidBlueprint.HEART_MAX_ORE_CELLS)
const PROMO_HEART_LUMPS: int = 2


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
	_build_grinder(list, ship.get_node_or_null(^"Grinder") as Grinder, refresh)
	_build_thrusters(list, ship.get_node_or_null(^"Thrusters"), refresh)
	return scroll


static func _build_actions(parent: Container, run_link: RunLink, ship: Node, refresh: Callable) -> void:
	var rows := HFlowContainer.new()
	rows.add_theme_constant_override(&"h_separation", 8)
	rows.add_theme_constant_override(&"v_separation", 8)
	parent.add_child(rows)

	var clean_state := "on" if _find_clean_view(ship.get_tree()) != null else "off"
	_add_action(rows, "Clean view: %s" % clean_state, _toggle_clean_view.bind(ship.get_tree()), refresh)
	_add_action(rows, "Refuel & restock", run_link.refill_for_testing, refresh)
	_add_action(rows, "Repair all", run_link.ship_damage.repair_all, refresh)
	_add_action(rows, "Empty cargo rooms", run_link.ship_rooms.empty_cargo, refresh)

	if run_link.ship_rooms.has_ore_bin():
		_add_action(rows, "+%d ore in bins" % ORE_FILL_CELLS, _fill_ore_bins.bind(run_link.ship_rooms), refresh)

	var hangar := ship.get_node_or_null(^"Hangar") as Hangar

	if hangar != null:
		_add_action(rows, "Eject hold", func() -> void: hangar.clear_hold(), refresh)

	_add_action(rows, "+10,000 cr", GameState.earn.bind(10000), refresh)
	_add_action(rows, "Spawn wreck", _spawn_wreck.bind(ship), refresh)
	_add_action(rows, "Promo giant: platinum heart", _spawn_platinum_giant.bind(ship), refresh)

	for kind: StringName in EncounterDirector.KINDS:
		_add_action(rows, "Encounter: %s" % String(kind).capitalize(), _start_encounter.bind(ship, kind), refresh)

	for gas in CellMaterials.GASES:
		var gas_name := CellMaterials.get_material(gas).display_name
		_add_action(rows, "Gas rock: %s" % gas_name, _spawn_gas_rock.bind(ship, gas), refresh)


# No HUD, no mouse look (clean_view.gd). Off again on the next press, or when the scene changes.
static func _toggle_clean_view(tree: SceneTree) -> void:
	var running := _find_clean_view(tree)

	if running != null:
		running.get_parent().remove_child(running) # Out of the tree now, so the page rebuilt right after reads "off"
		running.queue_free()
		return

	if tree.current_scene == null:
		return

	var view: Node = CLEAN_VIEW.new()
	view.name = CLEAN_VIEW.NODE_NAME
	tree.current_scene.add_child(view)


static func _find_clean_view(tree: SceneTree) -> Node:
	if tree.current_scene == null:
		return null

	return tree.current_scene.get_node_or_null(NodePath(String(CLEAN_VIEW.NODE_NAME)))


# ORE_FILL_CELLS ore cells into the ore bins, a mix of 2 or 3 ores picked at random among the
# valuable ones (no water ice), at least one cell of each. Bins only: when they're full it stops there
# rather than spill into the ore canisters.
static func _fill_ore_bins(rooms: ShipRooms) -> void:
	var ores: Array[int] = CellMaterials.VALUABLE_ORES.duplicate()
	ores.shuffle()
	ores.resize(randi_range(2, 3))

	var cells: Array[int] = ores.duplicate()

	while cells.size() < ORE_FILL_CELLS:
		cells.append(ores.pick_random())

	cells.shuffle() # Mixed in the bin, not in bands

	for ore in cells:
		if not rooms.store_ore_cell(ore, ore, false):
			push_warning("Dev menu: the ore bins are full")
			return


# Starts an encounter now, whatever the rest levels and the run's count say. Prints why if it can't.
static func _start_encounter(ship: Node, kind: StringName) -> void:
	var director := EncounterDirector.find(ship.get_tree())

	if director == null:
		push_warning("Dev menu: no EncounterDirector in this scene")
		return

	if director.active != null:
		director.active.finish()

	if not director.start(kind):
		push_warning("Dev menu: %s can't start here (no rock to use?)" % kind)


# A random wreck 450 px ahead of the ship, any hull, any condition (WreckSalvage).
static func _spawn_wreck(ship: Node) -> void:
	var body := ship as Node2D
	var field := AsteroidField.find(ship.get_tree())
	var parent: Node = field if field != null else ship.get_parent()
	var at := body.global_position + body.global_transform.x.normalized() * 450.0
	var rolls := RandomNumberGenerator.new()
	rolls.randomize()
	var hull := WreckSalvage.pick_hull(rolls.randf(), rolls)

	if field != null:
		at = field.find_clear_spot(at, 200.0)

	var local := (parent as Node2D).to_local(at) if parent is Node2D else at
	WreckSalvage.spawn(parent, local, hull, rolls.randi(), rolls.randf())


# A rock 450 px ahead of the ship, sure to hold pockets of this gas (AsteroidBlueprint._place_gas_pockets).
# The pockets stay hidden, as in the field: a scanner or the hiss finds them.
static func _spawn_gas_rock(ship: Node, gas: int) -> void:
	var body := ship as Node2D
	var field := AsteroidField.find(ship.get_tree())
	var parent: Node = field if field != null else ship.get_parent()
	var at := body.global_position + body.global_transform.x.normalized() * 450.0

	if field != null:
		at = field.find_clear_spot(at, 200.0)

	var rock := ASTEROID_SCENE.instantiate() as Asteroid
	rock.gas_chance = 1.0
	var plan := rock.make_blueprint()
	plan.vitriol_share = 1.0 if gas == CellMaterials.Id.VITRIOL else 0.0
	plan.helium_share = 1.0 if gas == CellMaterials.Id.HELIUM_3 else 0.0
	plan.gas_size_scale = GAS_ROCK_SIZE_SCALE
	plan.build()

	rock.blueprint = plan
	rock.was_cut = true # Not a field rock: the field must never swap it for a blueprint
	rock.position = (parent as Node2D).to_local(at) if parent is Node2D else at
	parent.add_child(rock)


# For promotional shots: the biggest giant the field makes, with a platinum heart of PROMO_HEART_CELLS
# in PROMO_HEART_LUMPS lumps, buried as usual: a precision scanner or cutting in shows it. Ahead of the ship, on the nearest spot clear of rocks, planned ones included.
# Built like a field giant (AsteroidField._make_blueprint), on a worker thread: a giant takes a few
# seconds to build and the game must not freeze. It appears when done, even with the menu open.
static func _spawn_platinum_giant(ship: Node) -> void:
	var tree := ship.get_tree()
	var plan := AsteroidBlueprint.new()
	plan.generation_seed = randi() | 1
	plan.radius_in_cells = PROMO_GIANT_RADIUS
	plan.ore_type = CellMaterials.Id.PLATINUM
	plan.heart_kind = AsteroidBlueprint.Heart.ORE
	plan.heart_material = CellMaterials.Id.PLATINUM
	plan.heart_ore_cells = PROMO_HEART_CELLS
	plan.heart_ore_lumps = PROMO_HEART_LUMPS
	plan.ice_chance = 0.0 # Nothing to steal the shot
	var task := WorkerThreadPool.add_task(plan.build, false, "Build promo giant")

	while not WorkerThreadPool.is_task_completed(task):
		await tree.process_frame # Emitted while paused too

	WorkerThreadPool.wait_for_task_completion(task)

	if not is_instance_valid(ship) or not ship.is_inside_tree():
		return # Left the field while it was building

	var rock := ASTEROID_SCENE.instantiate() as Asteroid
	var body := ship as Node2D
	var field := AsteroidField.find(tree)
	var parent: Node = field if field != null else ship.get_parent()
	var reach := PROMO_GIANT_RADIUS * rock.cell_size * (1.0 + plan.shape_roughness) # px, its farthest cell at most
	var at := body.global_position + body.global_transform.x.normalized() * (reach + 300.0)

	if field != null:
		at = field.find_clear_spot(at, reach)

	rock.blueprint = plan
	rock.was_cut = true # Not a field rock: the field must never swap it for a blueprint
	rock.position = (parent as Node2D).to_local(at) if parent is Node2D else at
	parent.add_child(rock)
	print("Dev menu: promo giant at %s, %d px from the ship" % [at.round(), roundi(at.distance_to(body.global_position))])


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


# Swapping the grinder changes the ship's mass: ShipMass reads it every frame.
static func _build_grinder(list: Container, grinder: Grinder, refresh: Callable) -> void:
	if grinder == null:
		return

	list.add_child(_heading("Grinder"))
	var current := _find_type(ModuleCatalog.Kind.GRINDER, grinder.model, func(type: int) -> Resource: return GrinderModel.load_type(type))
	_add_picker(list, "Model", ModuleCatalog.Kind.GRINDER, current, false, func(type: int) -> void: grinder.model = GrinderModel.load_type(type), refresh)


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

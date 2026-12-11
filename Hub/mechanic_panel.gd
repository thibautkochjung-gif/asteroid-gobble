class_name MechanicPanel
extends HubPanel

# The mechanic: fit the ship, buy modules, sell spares, repair the hull.
# Left: the ship as it is (ShipPreview) with a marker on each slot, then the same slots as a list
# of buttons (what's fitted in each), the ship's stats and the repairs. Click a slot, on the ship or
# in the list. The balance toggle sits on the ship view; the lever arms show over it.
# Right: what can go in the selected slot, then the spares in storage, each list in its own recessed
# box that scrolls on its own. The panel as a whole never scrolls (scrolls_body), so there's never a
# scroll box inside another: the left column sets the panel's height, the lists share what's left.
#
# Rooms are made of room equipment, one unit per cell of their slot (GameState.get_room_units): a
# room takes its units from storage and the mechanic sells the missing ones; a room taken out puts
# its units back. Hardpoints, soft points, computers and grinders move to and from the spares, each
# spare with its own condition (salvaged ones come in worn).
# Condition: a worn module shows its percentage in the slot list; "Repair modules" brings every
# fitted one back to 100% (GameState.repair_modules).
# Disassembly (the tab over the right column): spares, room equipment and the salvage locker's
# modules are taken apart into ores and salvage parts for the storage bay (GameState.get_disassembly_yield).
# All the rules (prices, what goes where) are in GameState; this panel only shows and asks.
#
# Module previews: click a module's row (not its button) to see it at work. The ship view turns into
# a live demo (ModuleDemo, scripts in ModuleDemos) and the slot list makes way for what the module
# does, how to use it and a tip (ModuleGuide). "Back to ship" or picking another slot ends it.
# The fitted module has its own Preview button, next to its name.

const BalanceMath := preload("res://Ship/balance_math.gd")
const KIND_NAMES := ["Room slot", "Hardpoint", "Soft point mount", "Computer", "Main engine", "RCS set", "Grinder"]
const BALANCE_TIP := "Show balance: each input's lever arm, how far its push misses the centre of mass"
const PREVIEW_SIZE := Vector2(600.0, 300.0) # Kept short so the panel fits the stage
const OPTIONS_MIN_HEIGHT: float = 200.0
const SPARES_MIN_HEIGHT: float = 90.0
const OPTIONS_SHARE: float = 2.0 # The options list gets twice the spares' height
const CORNER_MARGIN: float = 8.0 # px between the ship view's edge and what sits in its corners
const NOT_PREVIEWING: int = -2 # _previewed when no demo plays (ShipLoadout.EMPTY is -1)

var _preview: ShipPreview
var _slot_list: VBoxContainer
var _slot_group := ButtonGroup.new()
var _stats: Label
var _hull_label: Label
var _repair: Button
var _repair_modules: Button
var _view_group := ButtonGroup.new()
var _fitting_view: VBoxContainer # Options, then spares
var _disassembly_view: VBoxContainer
var _disassembly_list: VBoxContainer
var _is_disassembling: bool = false
var _slot_caption: Label
var _slot_title: Label
var _options: VBoxContainer
var _spares: VBoxContainer
var _kind: int = ModuleCatalog.Kind.ROOM
var _index: int = 0
var _balance_button: Button
var _balance_box: PanelContainer
var _balance_grid: GridContainer
var _ballast_mass: float = BallastPod.DEFAULT_MASS # The weight the slider shows for the selected mount
var _ballast_status: Label
var _ballast_button: Button
var _ballast_warning: String = "" # Shown over the ballast controls once, right after the first fit
var _demo: ModuleDemo
var _previewed: int = NOT_PREVIEWING # The module type the demo shows
var _option_rows: Dictionary[int, Control] = {} # Module type -> its row in the options list
var _preview_current: Button # Next to the fitted module's name
var _guide_box: VBoxContainer
var _guide_title: Label
var _guide_does: Label
var _guide_use: Label
var _guide_tip: Label


func _init() -> void:
	super("MECHANIC", "Rim deck · repair hangar")
	scrolls_body = false
	custom_minimum_size = Vector2(HubStyle.WIDE_WIDTH, 0.0)
	size = custom_minimum_size


func _build() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 20)
	body.add_child(columns)
	columns.add_child(_build_ship_column())
	columns.add_child(_build_list_column())

	GameState.loadout_changed.connect(_on_loadout_changed)
	GameState.credits_changed.connect(refresh)


# Left: the ship, its slots, its stats, the repairs.
func _build_ship_column() -> VBoxContainer:
	var left := VBoxContainer.new()
	left.add_theme_constant_override(&"separation", 10)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override(&"panel", HubStyle.frame())
	left.add_child(frame)
	_preview = ShipPreview.new()
	_preview.custom_minimum_size = PREVIEW_SIZE
	_preview.slot_pressed.connect(_on_slot_pressed)
	_preview.built.connect(_refresh_stats)
	frame.add_child(_preview)
	_add_balance_overlay()

	_demo = ModuleDemo.new() # Same place as the ship view: shown instead of it
	_demo.custom_minimum_size = PREVIEW_SIZE
	_demo.visible = false
	frame.add_child(_demo)

	_slot_list = VBoxContainer.new()
	_slot_list.add_theme_constant_override(&"separation", 0)
	left.add_child(_slot_list)
	left.add_child(_build_guide_box())

	_stats = HubStyle.figure("", HubStyle.SMALL_SIZE, HubStyle.MUTED)
	_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_stats.mouse_filter = Control.MOUSE_FILTER_PASS # For its tooltip
	left.add_child(_stats)

	var repair_row := HBoxContainer.new()
	repair_row.add_theme_constant_override(&"separation", 12)
	left.add_child(repair_row)
	_hull_label = HubStyle.label("", HubStyle.BODY_SIZE)
	_hull_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repair_row.add_child(_hull_label)
	_repair = HubStyle.primary("")
	_repair.custom_minimum_size.x = HubPanel.MAIN_BUTTON_WIDTH
	_repair.pressed.connect(func() -> void: GameState.repair_hull())
	repair_row.add_child(_repair)
	_repair_modules = HubStyle.button("", HubStyle.BUTTON_SIZE)
	_repair_modules.tooltip_text = "Brings every fitted module back to 100%"
	_repair_modules.pressed.connect(func() -> void: GameState.repair_modules())
	repair_row.add_child(_repair_modules)
	return left


# Right: what can go in the selected slot, then the spares.
func _build_list_column() -> VBoxContainer:
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override(&"separation", 18)
	column.add_child(tabs)

	for view in [["Fitting", false], ["Disassembly", true]]:
		var tab := HubStyle.tab(view[0], _view_group)
		tab.set_pressed_no_signal(view[1] == _is_disassembling)
		tab.pressed.connect(_on_view_pressed.bind(view[1]))
		tabs.add_child(tab)

	var right := VBoxContainer.new()
	right.add_theme_constant_override(&"separation", 8)
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(right)
	_fitting_view = right

	_disassembly_view = VBoxContainer.new()
	_disassembly_view.add_theme_constant_override(&"separation", 8)
	_disassembly_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_disassembly_view.visible = false
	column.add_child(_disassembly_view)
	var disassembly_title := HBoxContainer.new()
	_disassembly_view.add_child(disassembly_title)
	var disassembly_caption := HubStyle.caption("Take modules apart")
	disassembly_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	disassembly_title.add_child(disassembly_caption)
	disassembly_title.add_child(HubStyle.label("ores and parts go to your bay, worth about %d%% of the module" % roundi(GameState.ECONOMY.disassembly_share * 100.0), HubStyle.SMALL_SIZE, HubStyle.DIM))
	_disassembly_list = _add_list(_disassembly_view, OPTIONS_MIN_HEIGHT + SPARES_MIN_HEIGHT, 1.0)

	var slot_name := VBoxContainer.new()
	slot_name.add_theme_constant_override(&"separation", 0)
	right.add_child(slot_name)
	_slot_caption = HubStyle.caption("")
	slot_name.add_child(_slot_caption)
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override(&"separation", 12)
	slot_name.add_child(title_row)
	_slot_title = HubStyle.strong("", HubStyle.HEADING_SIZE)
	title_row.add_child(_slot_title)
	_preview_current = HubStyle.button("Preview", HubStyle.COMPACT_BUTTON_SIZE)
	_preview_current.tooltip_text = "See it at work"
	_preview_current.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_preview_current.pressed.connect(func() -> void: _show_module(GameState.get_slots(_kind)[_index]))
	title_row.add_child(_preview_current)
	_options = _add_list(right, OPTIONS_MIN_HEIGHT, OPTIONS_SHARE)

	var spares_title := HBoxContainer.new()
	right.add_child(spares_title)
	var spares_caption := HubStyle.caption("Spares in storage")
	spares_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spares_title.add_child(spares_caption)
	spares_title.add_child(HubStyle.label("sell for %d%% of the price, by condition" % roundi(GameState.ECONOMY.sell_back_rate * 100.0), HubStyle.SMALL_SIZE, HubStyle.DIM))
	_spares = _add_list(right, SPARES_MIN_HEIGHT, 1.0)
	return column


func _on_view_pressed(is_disassembly: bool) -> void:
	_is_disassembling = is_disassembly
	_fitting_view.visible = not is_disassembly
	_disassembly_view.visible = is_disassembly
	refresh()


# A list in a recessed box (HubStyle.well) that scrolls on its own. It takes `share` of the column's
# free height, and never asks for more than `min_height`: the left column sets the panel's height.
func _add_list(column: VBoxContainer, min_height: float, share: float) -> VBoxContainer:
	var well := PanelContainer.new()
	well.add_theme_stylebox_override(&"panel", HubStyle.well())
	well.custom_minimum_size = Vector2(0.0, min_height)
	well.size_flags_vertical = Control.SIZE_EXPAND_FILL
	well.size_flags_stretch_ratio = share
	column.add_child(well)

	var scroll := HubStyle.scroll()
	well.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 0)
	scroll.add_child(list)
	return list


# The balance toggle in the ship view's top right corner and, while it's on, the lever arms in its
# bottom left corner. Drawn over the view so the panel keeps its height.
func _add_balance_overlay() -> void:
	_balance_button = HubStyle.icon_button(HubIcon.Glyph.BALANCE, BALANCE_TIP)
	_balance_button.toggle_mode = true
	_balance_button.toggled.connect(_on_balance_toggled)
	_preview.add_child(_balance_button)
	_pin_to_corner(_balance_button, Control.PRESET_TOP_RIGHT)

	_balance_box = PanelContainer.new()
	_balance_box.add_theme_stylebox_override(&"panel", HubStyle.well())
	_balance_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_balance_box.visible = false
	_preview.add_child(_balance_box)
	_pin_to_corner(_balance_box, Control.PRESET_BOTTOM_LEFT)
	_balance_grid = GridContainer.new()
	_balance_grid.columns = 2
	_balance_grid.add_theme_constant_override(&"h_separation", 14)
	_balance_grid.add_theme_constant_override(&"v_separation", 0)
	_balance_box.add_child(_balance_grid)


# Pins `control` in a corner of the ship view, CORNER_MARGIN in, growing away from the corner as
# big as its minimum size. Offsets are set by hand: the preset helpers read the minimum size, which
# isn't known yet when the control has just been made.
func _pin_to_corner(control: Control, corner: Control.LayoutPreset) -> void:
	control.set_anchors_preset(corner)
	var is_right := control.anchor_left > 0.5
	var is_bottom := control.anchor_top > 0.5
	var x := -CORNER_MARGIN if is_right else CORNER_MARGIN
	var y := -CORNER_MARGIN if is_bottom else CORNER_MARGIN
	control.offset_left = x
	control.offset_right = x
	control.offset_top = y
	control.offset_bottom = y
	control.grow_horizontal = Control.GROW_DIRECTION_BEGIN if is_right else Control.GROW_DIRECTION_END
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN if is_bottom else Control.GROW_DIRECTION_END


func _ready() -> void:
	super()
	_preview.show_loadout(GameState.loadout)
	_on_slot_pressed(_kind, _index)


func refresh() -> void:
	if _options == null:
		return

	var repair_cost := GameState.get_repair_cost()
	var is_damaged := GameState.has_repairs()
	_hull_label.text = "Hull %d%%" % roundi(GameState.hull_ratio * 100.0) + ("" if is_damaged else " · no repairs needed")

	if GameState.get_cutter_wear_total() > 0.0:
		_hull_label.text += " · cutters %d%% worn" % roundi(100.0 * GameState.get_cutter_wear_total() / GameState.loadout.cutter_wear.size())
	_hull_label.add_theme_color_override(&"font_color", HubStyle.BAD if GameState.needs_repair() else HubStyle.TEXT)
	# Only there when there's something to repair: then it's the panel's main action.
	_repair.visible = is_damaged
	_repair.text = "REPAIR · %s" % HubStyle.format_credits(repair_cost)
	_repair.disabled = not GameState.can_afford(repair_cost)
	var repair_floor := GameState.loadout.repair_floor

	if is_damaged and repair_floor < 1.0:
		_repair.tooltip_text = "You pay up to %d%%. The insurer covers the rest." % roundi(repair_floor * 100.0)
		_hull_label.text += " · insured from %d%%" % roundi(repair_floor * 100.0)
	else:
		_repair.tooltip_text = ""

	var module_repairs := GameState.get_module_repair_cost()
	_repair_modules.visible = module_repairs > 0
	_repair_modules.text = "Repair modules · %s" % HubStyle.format_credits(module_repairs)
	_repair_modules.disabled = not GameState.can_afford(module_repairs)

	_refresh_slot_list()
	_refresh_options()
	_refresh_spares()
	_refresh_disassembly()
	_refresh_balance()


func _on_loadout_changed() -> void:
	_preview.show_loadout(GameState.loadout)
	_preview.select(_kind, _index)

	if _previewed != NOT_PREVIEWING:
		_play_demo() # The demo ship follows the fit

	refresh()


func _on_slot_pressed(kind: int, index: int) -> void:
	_close_preview()
	_kind = kind
	_index = index
	_ballast_warning = ""

	if kind == ModuleCatalog.Kind.SOFT_POINT:
		_ballast_mass = GameState.get_ballast_mass(index)

	_preview.select(kind, index)
	refresh()


# One row per kind of slot: a button for each, named after what's fitted in it.
func _refresh_slot_list() -> void:
	for child in _slot_list.get_children():
		child.queue_free()

	var rows := [
		[ModuleCatalog.Kind.HARDPOINT, "HARDPOINTS"],
		[ModuleCatalog.Kind.SOFT_POINT, "SOFT POINTS"],
		[ModuleCatalog.Kind.ROOM, "ROOMS"],
		[ModuleCatalog.Kind.COMPUTER, "COMPUTER"],
		[ModuleCatalog.Kind.MAIN_THRUSTER, "MAIN ENGINE"],
		[ModuleCatalog.Kind.RCS_THRUSTER, "RCS"],
		[ModuleCatalog.Kind.GRINDER, "GRINDER"],
	]

	for row_info in rows:
		var kind: int = row_info[0]
		var line := PanelContainer.new()
		line.add_theme_stylebox_override(&"panel", HubStyle.row(3))
		_slot_list.add_child(line)
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 8)
		line.add_child(row)

		var title := HubStyle.caption(row_info[1], ShipPreview.KIND_COLORS[kind])
		title.custom_minimum_size = Vector2(110.0, 0.0)
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(title)

		var flow := HFlowContainer.new()
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.add_theme_constant_override(&"h_separation", 14)
		flow.add_theme_constant_override(&"v_separation", 0)
		row.add_child(flow)

		var slots := GameState.get_slots(kind)

		for index in slots.size():
			var type: int = slots[index]
			var type_name := "empty" if type == ShipLoadout.EMPTY else ModuleCatalog.get_type_name(kind, type)
			var condition := GameState.get_condition(kind, index)

			if type != ShipLoadout.EMPTY and condition < 0.995:
				type_name += " %d%%" % roundi(condition * 100.0)
			# Text with a line under it, green once picked: a tab, but in the normal text colour.
			var button := HubStyle.tab("%s%d  %s" % [ShipPreview.KIND_LETTERS[kind], index + 1, type_name], _slot_group)
			button.custom_minimum_size = Vector2(0.0, 28.0)
			button.add_theme_font_size_override(&"font_size", HubStyle.BUTTON_SIZE)
			button.add_theme_font_override(&"font", HubStyle.body_font())
			button.add_theme_color_override(&"font_color", HubStyle.TEXT if type != ShipLoadout.EMPTY else HubStyle.MUTED)
			button.set_pressed_no_signal(kind == _kind and index == _index)
			button.pressed.connect(_on_slot_pressed.bind(kind, index))
			flow.add_child(button)


func _refresh_stats() -> void:
	var stats := _preview.get_stats()
	_stats.text = "Mass %.1f   Ore bins %d cells   Ingots %d u   Smelter %d cells   Fuel %d   Ammo %d" % [stats.mass, stats.ore_bin, stats.ingots, stats.smelter, stats.fuel, stats.ammo]


func _refresh_options() -> void:
	_option_rows.clear()

	for child in _options.get_children():
		child.queue_free()

	var slots := GameState.get_slots(_kind)

	if _index >= slots.size():
		return

	var current: int = slots[_index]
	var title := "%s %d" % [KIND_NAMES[_kind], _index + 1]

	if ModuleCatalog.is_thruster_kind(_kind):
		title = KIND_NAMES[_kind] + " · every nozzle at once"

	if _kind == ModuleCatalog.Kind.ROOM:
		var slot_size: Vector2 = GameState.get_hull_layout().room_sizes[_index] / Room.TEXEL
		title += " · %d×%d" % [slot_size.x, slot_size.y]

	_slot_caption.text = title.to_upper()
	_slot_title.text = "Empty" if current == ShipLoadout.EMPTY else ModuleCatalog.get_type_name(_kind, current)
	_preview_current.visible = current != ShipLoadout.EMPTY

	if GameState.is_slot_fixed(_kind, _index):
		_options.add_child(_note("Built into the hull: it stays."))
		return

	if ModuleCatalog.is_thruster_kind(_kind):
		_options.add_child(_note(_get_thruster_text(current)))
	elif _kind == ModuleCatalog.Kind.GRINDER:
		_options.add_child(_note("Fitted: %s. Better grinders are heavier: the ship's mass goes up by the share shown." % GrinderModel.load_type(current).get_summary()))

	var always_fitted := ModuleCatalog.is_always_fitted(_kind) # Swapped, never taken off

	if current != ShipLoadout.EMPTY and GameState.get_condition(_kind, _index) < 0.995:
		var condition := GameState.get_condition(_kind, _index)
		var repair_cost := GameState.get_slot_repair_cost(_kind, _index)
		_options.add_child(_note("Fitted at %d%%: it works at that share (nothing under %d%%). Repair modules brings it to 100%% for %s." % [roundi(condition * 100.0), roundi(PartHealth.BROKEN_RATIO * 100.0), HubStyle.format_credits(repair_cost)]))

	if current != ShipLoadout.EMPTY and not always_fitted:
		if _kind == ModuleCatalog.Kind.ROOM:
			_add_option("Take it out", "%d units to storage" % GameState.get_room_units(_index), "Remove", ShipLoadout.EMPTY, true)
		else:
			_add_option("Take it off", "to the spares", "Remove", ShipLoadout.EMPTY, true)

	for group in ModuleCatalog.get_type_groups(_kind):
		var listed := []

		for type in group[1]:
			if _is_listed(type, current):
				listed.append(type)

		if listed.is_empty():
			continue

		var group_caption := HubStyle.caption(group[0])
		group_caption.custom_minimum_size = Vector2(0.0, 28.0)
		group_caption.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		_options.add_child(group_caption)

		for type in listed:
			_add_type_option(type)

	if _kind == ModuleCatalog.Kind.SOFT_POINT and GameState.is_for_sale(_kind, SoftPoint.Type.BALLAST):
		_add_ballast_controls(current)


func _on_balance_toggled(on: bool) -> void:
	_preview.set_balance_shown(on)
	_balance_button.tooltip_text = "Hide balance" if on else BALANCE_TIP
	_refresh_balance()


func _refresh_balance() -> void:
	var is_shown := _preview.is_balance_shown()
	_balance_box.visible = is_shown

	for child in _balance_grid.get_children():
		_balance_grid.remove_child(child)
		child.queue_free()

	if not is_shown:
		return

	var levers := _preview.get_levers()

	for role in BalanceMath.INPUT_ROLES:
		var lever: float = levers[role]
		var is_balanced := absf(lever) < 1.0
		var text := "balanced" if is_balanced else "lever %.0f px %s" % [absf(lever), "cw" if lever > 0.0 else "ccw"]
		_balance_grid.add_child(HubStyle.label(BalanceView.ROLE_NAMES[role], HubStyle.SMALL_SIZE, HubStyle.DIM))
		_balance_grid.add_child(HubStyle.label(text, HubStyle.SMALL_SIZE, HubStyle.GOOD if is_balanced else HubStyle.TEXT))


# A ballast balances the ship as it is now. Whatever in the ship changes weight during a run drifts the
# balance away from it. "" when nothing does.
func _ballast_warning_text() -> String:
	var names := _preview.get_variable_mass_names()

	if names.is_empty():
		return ""

	return "A ballast balances the ship only as it is now. These change weight during a run, so the balance drifts as they fill and empty:\n- " + "\n- ".join(names)


# A ballast pod is fitted by its weight: a slider, what that weight does to the balance, AUTO-BALANCE
# (the weight that leaves the ship closest to balanced) and FIT or SET WEIGHT.
func _add_ballast_controls(current: int) -> void:
	var is_fitted := current == SoftPoint.Type.BALLAST
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 6)
	_options.add_child(box)

	if is_fitted and not _ballast_warning.is_empty():
		box.add_child(_make_ballast_warning())

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	box.add_child(row)
	row.add_child(HubStyle.label("Ballast weight", HubStyle.BODY_SIZE))
	var slider := HSlider.new()
	slider.min_value = BallastPod.MIN_MASS
	slider.max_value = BallastPod.MAX_MASS
	slider.step = 0.5
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	slider.value = _ballast_mass
	row.add_child(slider)
	var value_label := HubStyle.label("", HubStyle.BODY_SIZE)
	value_label.custom_minimum_size = Vector2(56.0, 0.0)
	row.add_child(value_label)

	_ballast_status = HubStyle.label("", HubStyle.SMALL_SIZE)
	box.add_child(_ballast_status)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 8)
	box.add_child(buttons)

	var auto := HubStyle.button("Auto-balance", HubStyle.BUTTON_SIZE)
	auto.tooltip_text = "The weight that leaves the ship closest to balanced, with this ballast on this mount"
	auto.pressed.connect(func() -> void: slider.value = _preview.find_ballast_mass(_index))
	buttons.add_child(auto)

	var cost := GameState.get_fit_cost(ModuleCatalog.Kind.SOFT_POINT, _index, SoftPoint.Type.BALLAST)
	_ballast_button = HubStyle.button("", HubStyle.BUTTON_SIZE)
	buttons.add_child(_ballast_button)

	var preview := HubStyle.button("Preview", HubStyle.BUTTON_SIZE)
	preview.tooltip_text = "See it at work"
	preview.pressed.connect(_show_module.bind(SoftPoint.Type.BALLAST))
	buttons.add_child(preview)

	if is_fitted:
		_ballast_button.pressed.connect(func() -> void: GameState.set_ballast_mass(_index, _ballast_mass))
	else:
		_ballast_button.pressed.connect(_on_fit_ballast)
		_ballast_button.disabled = cost > 0 and not GameState.can_afford(cost)

	var show_weight := func(value: float) -> void:
		_ballast_mass = value
		value_label.text = "%.1f" % value
		var largest := BalanceMath.get_largest_lever(_preview.get_ballast_levers(_index, value))
		_ballast_status.text = "Balanced" if largest < 1.0 else "Largest lever arm %.0f px" % largest

		if is_fitted:
			_ballast_button.text = "Set weight"
			_ballast_button.disabled = is_equal_approx(value, GameState.get_ballast_mass(_index))
		elif GameState.get_spare_count(ModuleCatalog.Kind.SOFT_POINT, SoftPoint.Type.BALLAST) > 0:
			_ballast_button.text = "Fit ballast from the spares"
		else:
			_ballast_button.text = "Fit ballast · %s" % HubStyle.format_credits(cost) if cost > 0 else "Fit ballast"

	slider.value_changed.connect(show_weight)
	show_weight.call(_ballast_mass)


# Types the mechanic lists for the selected slot: not the fitted one, and not sold here.
# The ballast pod has its own controls below the list.
func _is_listed(type: int, current: int) -> bool:
	var has_spare := _kind == ModuleCatalog.Kind.ROOM and GameState.get_equipment_units(type) > 0 or _kind != ModuleCatalog.Kind.ROOM and GameState.get_spare_count(_kind, type) > 0

	if type == current or not GameState.is_for_sale(_kind, type) and not has_spare:
		return false

	return _kind != ModuleCatalog.Kind.SOFT_POINT or type != SoftPoint.Type.BALLAST


func _add_type_option(type: int) -> void:
	var cost := GameState.get_fit_cost(_kind, _index, type)
	var type_name := ModuleCatalog.get_type_name(_kind, type)

	var refusal := GameState.get_fit_refusal(_kind, _index, type)

	if not refusal.is_empty():
		HubStyle.add_action_row(_options, type_name, refusal, "", "")
		_make_previewable(_options.get_child(_options.get_child_count() - 1), type)
		return

	var detail := ""
	var tooltip := ""

	if ModuleCatalog.is_thruster_kind(_kind):
		var model := ThrusterModel.load_type(type)
		detail = model.get_summary()
		tooltip = _get_thruster_text(type)
	elif _kind == ModuleCatalog.Kind.GRINDER:
		detail = GrinderModel.load_type(type).get_summary()

	var button: Button

	if _kind == ModuleCatalog.Kind.ROOM:
		var units := GameState.get_room_units(_index)
		var stored := GameState.get_equipment_units(type)

		if stored >= units:
			button = _add_option(type_name, "%d units stored · %d%%" % [units, roundi(GameState.get_equipment_condition(type) * 100.0)], "Fit", type, false, detail)
		elif stored > 0:
			button = _add_option(type_name, HubStyle.format_credits(cost), "Fit", type, false, "%d stored + %d new" % [stored, units - stored])
		elif not GameState.is_for_sale(_kind, type):
			HubStyle.add_action_row(_options, type_name, "%d units needed, not sold here" % units, "", "")
		else:
			button = _add_option(type_name, HubStyle.format_credits(cost), "Fit", type, false, "%d units" % units)
	elif not ModuleCatalog.is_sold_back(_kind) and GameState.get_spare_count(_kind, type) > 0:
		var best: float = GameState.get_spare_conditions(_kind, type)[0]
		button = _add_option(type_name, "spare · %d%%" % roundi(best * 100.0), "Fit", type, false, detail)

		if GameState.is_for_sale(_kind, type):
			var new_cost := GameState.get_fit_cost(_kind, _index, type, false)
			var new_button := HubStyle.add_action_row(_options, type_name + " (new)", detail, HubStyle.format_credits(new_cost), "Fit")
			new_button.disabled = new_cost > 0 and not GameState.can_afford(new_cost)
			new_button.pressed.connect(func() -> void: GameState.fit(_kind, _index, type, -1.0, false))
	elif cost < 0:
		button = _add_option(type_name, "+%s back" % HubStyle.format_credits(-cost), "Fit", type, false, detail)
	else:
		button = _add_option(type_name, HubStyle.format_credits(cost), "Fit", type, false, detail)

	_make_previewable(_options.get_child(_options.get_child_count() - 1), type)

	if button != null and not tooltip.is_empty():
		button.get_parent().get_parent().tooltip_text = tooltip


# What a thruster model does, in two lines: its description, then how it compares to stock.
func _get_thruster_text(type: int) -> String:
	var model := ThrusterModel.load_type(type)
	var maker := model.maker + ". " if not model.maker.is_empty() else ""
	return "%s%s\nThrust %d%% of stock, fuel efficiency %d%%." % [maker, model.description, roundi(model.thrust_ratio * 100.0), roundi(model.get_efficiency() * 100.0)]


# Fitting a ballast: the first time, explain that its balance drifts during a run. Shown once, never again.
func _on_fit_ballast() -> void:
	var fitted := GameState.fit(ModuleCatalog.Kind.SOFT_POINT, _index, SoftPoint.Type.BALLAST, _ballast_mass)

	if fitted and not PlayerSettings.is_ballast_warning_seen() and not _preview.get_variable_mass_names().is_empty():
		PlayerSettings.mark_ballast_warning_seen()
		_ballast_warning = _ballast_warning_text()
		_refresh_options()


# The first-fit warning, in an amber card over the ballast controls, until "Got it".
func _make_ballast_warning() -> Control:
	var card := PanelContainer.new()
	var style := HubStyle.card()
	style.border_color = HubStyle.WARN
	card.add_theme_stylebox_override(&"panel", style)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	card.add_child(column)
	column.add_child(HubStyle.caption("Ballast", HubStyle.WARN))
	var text := HubStyle.label(_ballast_warning, HubStyle.SMALL_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(text)

	var got_it := HubStyle.button("Got it", HubStyle.COMPACT_BUTTON_SIZE)
	got_it.size_flags_horizontal = Control.SIZE_SHRINK_END
	got_it.pressed.connect(func() -> void:
		_ballast_warning = ""
		card.queue_free()
	)
	column.add_child(got_it)
	return card


# A line of the options list: what it is, what it costs, and the button that does it.
func _add_option(text: String, figure_text: String, action: String, type: int, is_danger: bool = false, detail: String = "") -> Button:
	var button := HubStyle.add_action_row(_options, text, detail, figure_text, action, is_danger)
	var cost := GameState.get_fit_cost(_kind, _index, type)
	button.disabled = cost > 0 and not GameState.can_afford(cost)
	button.pressed.connect(func() -> void: GameState.fit(_kind, _index, type))
	return button


func _note(text: String) -> Label:
	var result := HubStyle.label(text, HubStyle.BODY_SIZE, HubStyle.MUTED)
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return result


const SPARE_KINDS: Array[int] = [ModuleCatalog.Kind.HARDPOINT, ModuleCatalog.Kind.SOFT_POINT, ModuleCatalog.Kind.COMPUTER, ModuleCatalog.Kind.GRINDER]


# One row per spare (each with its condition), then one per type of room equipment.
func _refresh_spares() -> void:
	for child in _spares.get_children():
		child.queue_free()

	if GameState.spares.is_empty() and GameState.room_equipment.is_empty():
		_spares.add_child(_note("Nothing in storage."))
		return

	for kind in SPARE_KINDS:
		for type in ModuleCatalog.get_types(kind):
			var conditions := GameState.get_spare_conditions(kind, type)

			for i in conditions.size():
				var text := "%s · %d%%" % [ModuleCatalog.get_type_name(kind, type), roundi(float(conditions[i]) * 100.0)]
				var price := HubStyle.format_credits(GameState.get_module_sell_price(kind, type, 0, conditions[i]))
				var button := HubStyle.add_action_row(_spares, text, "", price, "Sell")
				button.pressed.connect(GameState.sell_spare.bind(kind, type, i))

	for type in GameState.room_equipment:
		var text := "%s equipment ×%d · %d%%" % [Room.TYPE_NAMES.get(type, "?"), GameState.get_equipment_units(type), roundi(GameState.get_equipment_condition(type) * 100.0)]
		var button := HubStyle.add_action_row(_spares, text, "", HubStyle.format_credits(GameState.get_equipment_sell_price(type)), "Sell")
		button.pressed.connect(GameState.sell_equipment.bind(type))


# --- Disassembly: everything that can be taken apart, with what it gives at today's prices.


func _refresh_disassembly() -> void:
	if _disassembly_list == null:
		return

	for child in _disassembly_list.get_children():
		child.queue_free()

	var any := false

	for kind in SPARE_KINDS:
		for type in ModuleCatalog.get_types(kind):
			var conditions := GameState.get_spare_conditions(kind, type)

			for i in conditions.size():
				any = true
				var parts := GameState.get_spare_disassembly(kind, type, conditions[i])
				var text := "%s · %d%%" % [ModuleCatalog.get_type_name(kind, type), roundi(float(conditions[i]) * 100.0)]
				_add_disassembly_row(text, "spare", parts, GameState.disassemble_spare.bind(kind, type, i))

	for type in GameState.room_equipment:
		any = true
		var text := "%s equipment ×%d · %d%%" % [Room.TYPE_NAMES.get(type, "?"), GameState.get_equipment_units(type), roundi(GameState.get_equipment_condition(type) * 100.0)]
		_add_disassembly_row(text, "room equipment", GameState.get_equipment_disassembly(type), GameState.disassemble_equipment.bind(type))

	for i in GameState.salvaged.size():
		any = true
		var entry: Dictionary = GameState.salvaged[i]
		var state := "%d%%" % roundi(float(entry.get("condition", 1.0)) * 100.0) if GameState.is_locker_whole(entry) else "cells missing"
		_add_disassembly_row("%s · %s" % [entry.get("name", "Module"), state], "locker", GameState.get_locker_disassembly(entry), GameState.disassemble_locker_item.bind(i))

	if not any:
		_disassembly_list.add_child(_note("Nothing to take apart. Spares, room equipment and the salvage locker's modules show up here."))


func _add_disassembly_row(text: String, source: String, parts: Dictionary, action: Callable) -> void:
	var button := HubStyle.add_action_row(_disassembly_list, text, source, "~" + HubStyle.format_credits(GameState.get_parts_quote(parts)), "Take apart", true)
	button.tooltip_text = _describe_parts(parts)
	button.pressed.connect(action)


# "Electronics 1.2 u, Iron 3.4 u, …": what a disassembly gives, biggest first.
func _describe_parts(parts: Dictionary) -> String:
	var ids: Array = parts.keys()
	ids.sort_custom(func(a: int, b: int) -> bool: return parts[a] > parts[b])
	var words := PackedStringArray()

	for id in ids:
		if float(parts[id]) >= 0.05:
			words.append("%s %.1f u" % [CellMaterials.get_material(int(id)).display_name, float(parts[id])])

	return "Gives " + ", ".join(words) if not words.is_empty() else "Gives next to nothing"


# --- Module previews


# Takes the slot list's place while a demo plays: the module's name, then what it does, how to use
# it and a tip.
func _build_guide_box() -> VBoxContainer:
	_guide_box = VBoxContainer.new()
	_guide_box.add_theme_constant_override(&"separation", 2)
	_guide_box.visible = false

	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 12)
	_guide_box.add_child(header)
	_guide_title = HubStyle.strong("", HubStyle.HEADING_SIZE)
	_guide_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_guide_title)
	var back := HubStyle.button("Back to ship", HubStyle.COMPACT_BUTTON_SIZE)
	back.pressed.connect(_close_preview)
	header.add_child(back)
	_guide_box.add_child(HubStyle.rule())

	_guide_does = _add_guide_part("WHAT IT DOES")
	_guide_use = _add_guide_part("HOW TO USE IT")
	_guide_tip = _add_guide_part("TIP")
	return _guide_box


func _add_guide_part(title: String) -> Label:
	var caption := HubStyle.caption(title)
	caption.custom_minimum_size = Vector2(0.0, 18.0)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_guide_box.add_child(caption)
	var text := HubStyle.label("", HubStyle.SMALL_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide_box.add_child(text)
	return text


# A row of the options list that starts the demo of its module when clicked (its button still
# does what it says).
func _make_previewable(row: Control, type: int) -> void:
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.tooltip_text = "Click to see it at work"
	_option_rows[type] = row
	_light_row(row, type == _previewed)
	row.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton

		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			_show_module(type)
	)


func _show_module(type: int) -> void:
	if type == ShipLoadout.EMPTY:
		return

	_previewed = type
	var slot := ModuleDemos.pick_slot(_kind, _index, type)
	var entry := ModuleGuide.get_entry(_kind, type, slot, GameState.get_slots(ModuleCatalog.Kind.HARDPOINT).size())
	_guide_title.text = ModuleCatalog.get_type_name(_kind, type)
	_guide_does.text = entry.get("does", "")
	_guide_use.text = entry.get("use", "")
	_guide_tip.text = entry.get("tip", "")
	_keep_options_scroll()
	_set_previewing(true)
	_play_demo()
	_light_rows()


func _play_demo() -> void:
	_demo.play(GameState.loadout, _kind, ModuleDemos.pick_slot(_kind, _index, _previewed), _previewed)


func _close_preview() -> void:
	if _previewed == NOT_PREVIEWING:
		return

	_previewed = NOT_PREVIEWING
	_demo.stop()
	_keep_options_scroll()
	_set_previewing(false)
	_light_rows()


# The left column changes when the demo comes and goes: the right column is laid out again and its
# list scrolls back to the top. Puts it back where the player had it, once the layout has settled.
func _keep_options_scroll() -> void:
	var scroll := _options.get_parent() as ScrollContainer

	if scroll == null:
		return

	var value := scroll.scroll_vertical
	await get_tree().process_frame
	await get_tree().process_frame
	scroll.scroll_vertical = value


# Restyles the rows in place: rebuilding the list would lose its scroll position.
func _light_rows() -> void:
	for type in _option_rows:
		if is_instance_valid(_option_rows[type]):
			_light_row(_option_rows[type], type == _previewed)


func _light_row(row: Control, is_lit: bool) -> void:
	row.add_theme_stylebox_override(&"panel", HubStyle.lit_row(is_lit, 5))


func _set_previewing(on: bool) -> void:
	if on and _slot_list.visible:
		# Takes the slot list's size, so the panel doesn't jump
		var separation := (_slot_list.get_parent() as VBoxContainer).get_theme_constant(&"separation")
		_guide_box.custom_minimum_size = Vector2(_slot_list.size.x, _slot_list.size.y + separation + _stats.size.y)

	_preview.visible = not on
	_demo.visible = on
	_slot_list.visible = not on
	_stats.visible = not on
	_guide_box.visible = on

class_name ShipyardPanel
extends HubPanel

# The shipyard: buy hulls, and pick which of your ships you fly.
# Left: the hulls for sale. Each is shown as it's delivered, with its rooms but no hardpoints or
# soft points (that's the mechanic's job). Right: your ships.
# Switching ships asks whether the hardpoints and soft points come along (GameState.switch_ship).

const SHIP_LIST_HEIGHT: float = 380.0

var _hulls: Array[HullDefinition] = Edition.get_hulls(GameState.ECONOMY) # For sale in this edition
var _hull_buttons: Array[Button] = []
var _hull_group := ButtonGroup.new()
var _preview: ShipPreview
var _hull_info: Label
var _buy: Button
var _ships: VBoxContainer
var _selected_hull: int = 0
var _pending_switch: int = -1 # Ship waiting for the "bring the modules?" answer


func _init() -> void:
	super("SHIPYARD", "Outer drydock")
	custom_minimum_size = Vector2(HubStyle.WIDE_WIDTH, 0.0)
	size = custom_minimum_size


func _build() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 20)
	body.add_child(columns)

	var left := VBoxContainer.new()
	left.add_theme_constant_override(&"separation", 8)
	columns.add_child(left)
	var hulls_title := HBoxContainer.new()
	left.add_child(hulls_title)
	var hulls_caption := HubStyle.caption("Hulls for sale")
	hulls_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hulls_title.add_child(hulls_caption)
	hulls_title.add_child(HubStyle.label("delivered with their rooms, nothing else fitted", HubStyle.SMALL_SIZE, HubStyle.DIM))

	# Wraps onto more lines as hulls are added, instead of widening the panel.
	var list := HFlowContainer.new()
	list.add_theme_constant_override(&"h_separation", 6)
	list.add_theme_constant_override(&"v_separation", 6)
	left.add_child(list)

	for i in _hulls.size():
		var hull := _hulls[i]
		var button := HubStyle.segment("%s · %s" % [hull.display_name, HubStyle.format_credits(hull.price)], _hull_group)
		button.toggled.connect(func(on: bool) -> void:
			if on:
				_select_hull(i))
		list.add_child(button)
		_hull_buttons.append(button)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override(&"panel", HubStyle.frame())
	left.add_child(frame)
	_preview = ShipPreview.new()
	_preview.custom_minimum_size = Vector2(600.0, 320.0)
	frame.add_child(_preview)

	_hull_info = HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.MUTED)
	_hull_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hull_info.custom_minimum_size = Vector2(600.0, 0.0)
	left.add_child(_hull_info)

	_buy = HubStyle.primary("")
	_buy.pressed.connect(_on_buy)
	left.add_child(HubStyle.rule())
	left.add_child(HubPanel.make_footer(_buy))

	var right := VBoxContainer.new()
	right.add_theme_constant_override(&"separation", 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	right.add_child(HubStyle.caption("Your ships"))
	# Scrolls once the fleet outgrows it, so the panel doesn't get taller than the stage.
	var scroll := HubStyle.scroll(SHIP_LIST_HEIGHT)
	right.add_child(scroll)
	_ships = VBoxContainer.new()
	_ships.add_theme_constant_override(&"separation", 0)
	_ships.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_ships)

	GameState.credits_changed.connect(refresh)
	GameState.loadout_changed.connect(refresh)


func _ready() -> void:
	super()
	_hull_buttons[0].button_pressed = true


func refresh() -> void:
	if _ships == null:
		return

	var hull := _hulls[_selected_hull]
	_buy.text = "BUY %s · %s" % [hull.display_name.to_upper(), HubStyle.format_credits(hull.price)]
	_buy.disabled = not GameState.can_afford(hull.price)
	_refresh_ships()


func _select_hull(index: int) -> void:
	_selected_hull = index
	var hull := _hulls[index]
	var delivered := GameState.make_ship(hull.id, false)
	_preview.show_loadout(delivered)
	var stats := _preview.get_stats()
	_hull_info.text = "%s\n%d room slots · %d hardpoints · %d soft points · mass %.1f empty · ore bins %d cells · ingots %d u · fuel %d" % [
		hull.description, delivered.rooms.size(), delivered.hardpoints.size(), delivered.soft_points.size(),
		stats.mass, stats.ore_bin, stats.ingots, stats.fuel]
	refresh()


func _refresh_ships() -> void:
	for child in _ships.get_children():
		child.queue_free()

	for i in GameState.ships.size():
		var ship := GameState.ships[i]
		var hull := GameState.ECONOMY.get_hull(ship.hull_id)
		var fitted := ship.hardpoints.filter(func(t: int) -> bool: return t != ShipLoadout.EMPTY).size() + ship.soft_points.filter(func(t: int) -> bool: return t != ShipLoadout.EMPTY).size()
		var line := PanelContainer.new()
		line.add_theme_stylebox_override(&"panel", HubStyle.row(10))
		_ships.add_child(line)
		var row := VBoxContainer.new()
		row.add_theme_constant_override(&"separation", 6)
		line.add_child(row)
		row.add_child(_wrapped(HubStyle.strong(hull.display_name, HubStyle.SUBHEAD_SIZE)))
		row.add_child(_wrapped(HubStyle.label("Hull %d%% · %d modules fitted" % [roundi(ship.hull_ratio * 100.0), fitted], HubStyle.SMALL_SIZE, HubStyle.MUTED)))

		if i == GameState.active_ship:
			row.add_child(HubStyle.label("You're flying this one.", HubStyle.SMALL_SIZE, HubStyle.GOOD))
		elif i == _pending_switch:
			row.add_child(_wrapped(HubStyle.label("Bring your hardpoints and soft points over? What doesn't fit goes to the spares.", HubStyle.SMALL_SIZE, HubStyle.TEXT)))
			var answers := HBoxContainer.new()
			answers.add_theme_constant_override(&"separation", 6)
			row.add_child(answers)
			_add_answer(answers, "Bring them", func() -> void: _switch(i, true))
			_add_answer(answers, "Leave them", func() -> void: _switch(i, false))
			_add_answer(answers, "Cancel", func() -> void:
				_pending_switch = -1
				refresh())
		else:
			_add_answer(row, "Fly this one", func() -> void:
				_pending_switch = i
				refresh())


# Labels in the ship list wrap, so a long hull name can't push the panel wider.
func _wrapped(label: Label) -> Label:
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _add_answer(parent: Container, text: String, action: Callable) -> void:
	var button := HubStyle.button(text, HubStyle.COMPACT_BUTTON_SIZE)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.custom_minimum_size.x = 100.0
	button.pressed.connect(action)
	parent.add_child(button)


func _switch(index: int, move_modules: bool) -> void:
	_pending_switch = -1
	GameState.switch_ship(index, move_modules)


func _on_buy() -> void:
	GameState.buy_hull(_hulls[_selected_hull].id)

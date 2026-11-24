class_name MapTab
extends ShipMenuTab

# The field as the player has seen it: rocks that have been on screen, the ore found on them,
# the drop-off spot, beacons, the mothership when one is out, and the ship. Ores can be picked
# on the right: rocks that have them (or may have them, after a basic scan) stand out.
# The M key (map action) opens the ship menu on this tab. ShipMenu handles that.
# The drawing is MapView. The picked ores and the framing are kept between openings (static).

const SIDE_WIDTH: float = 290.0
const MIN_FRAME_KM: float = 3.0 # "Fit all" never frames less than this

static var _picked: Dictionary[int, bool] = {}
static var _has_view: bool = false
static var _view_center := Vector2.ZERO
static var _view_zoom: float = 0.05

var _view: MapView
var _field: AsteroidField
var _hover_box: VBoxContainer


func get_title() -> String:
	return "Map"


func refresh() -> void:
	_save_view()
	clear()
	_field = AsteroidField.find(get_tree())

	var left := add_column()
	var right := add_column(SIDE_WIDTH)
	_add_map(left)

	if _field == null:
		return

	_fill_view()
	_add_highlight(right)
	_add_hover(right)
	_add_legend(right)


# --- Map


func _add_map(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 6)
	buttons.add_child(_make_button("Ship", _center_on_ship))
	buttons.add_child(_make_button("Fit all", _fit_all))
	var tip := "Rocks you've had on screen, and what you found on them. Wheel: zoom. Drag: move."
	card.body.add_child(style.make_heading_row("Field map", tip, buttons))

	if _field == null:
		card.body.add_child(style.make_label("No field here.", &"MenuSmall"))
		return

	_view = MapView.new()
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.custom_minimum_size = Vector2(400.0, 300.0)
	_view.hovered.connect(_on_hovered)
	card.body.add_child(_view)


func _make_button(words: String, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.text = style.shout(words)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(on_pressed)
	return button


func _fill_view() -> void:
	_view.chart = _field.get_chart()
	_view.highlight = _picked

	if menu.ship != null:
		_view.has_ship = true
		_view.ship_position = _field.to_local(menu.ship.global_position)
		_view.ship_rotation = menu.ship.global_rotation - _field.global_rotation

	if menu.dispatch != null and menu.dispatch.has_drop_off_point:
		_view.has_drop_off = true
		_view.drop_off = _field.to_local(menu.dispatch.drop_off_point)
	else:
		_view.has_drop_off = true
		_view.drop_off = _field.clear_center # Where the field keeps the drop-off spot clear

	_view.beacons.clear()

	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		var beacon := node as Beacon

		if beacon != null and not beacon.is_queued_for_deletion():
			_view.beacons.append({ "position": _field.to_local(beacon.global_position), "name": beacon.get_marker_text() })

	var pickup: Mothership = menu.dispatch.get_pickup() if menu.dispatch != null else null
	_view.has_mothership = pickup != null

	if pickup != null:
		_view.mothership = _field.to_local(pickup.get_marker_position())

	# The view gets its size after the layout pass
	_view.resized.connect(_place_view, CONNECT_ONE_SHOT)


func _place_view() -> void:
	if _has_view:
		_view.center = _view_center
		_view.zoom = _view_zoom
		_view.queue_redraw()
	else:
		_fit_all()


func _save_view() -> void:
	if _view != null and is_instance_valid(_view) and _view.size != Vector2.ZERO:
		_has_view = true
		_view_center = _view.center
		_view_zoom = _view.zoom


func _center_on_ship() -> void:
	if _view == null:
		return

	_view.center = _view.ship_position
	_view.queue_redraw()
	_save_view()


# Frames everything charted, the ship, the drop-off and the beacons.
func _fit_all() -> void:
	if _view == null:
		return

	var area := Rect2(_view.ship_position, Vector2.ZERO)

	for entry in _view.chart:
		area = area.expand(entry.position)

	if _view.has_drop_off:
		area = area.expand(_view.drop_off)

	for beacon in _view.beacons:
		area = area.expand(beacon["position"])

	var min_span := MIN_FRAME_KM * BeltSettings.PX_PER_KM
	area = area.grow_individual(maxf(0.0, (min_span - area.size.x) * 0.5), maxf(0.0, (min_span - area.size.y) * 0.5), maxf(0.0, (min_span - area.size.x) * 0.5), maxf(0.0, (min_span - area.size.y) * 0.5))
	_view.frame(area)
	_save_view()


# --- Highlight


func _add_highlight(column: VBoxContainer) -> void:
	var card := add_card(column)
	var tip := "Pick ores to make the rocks that hold them stand out. A basic scan only gives guesses: those rocks get a dashed ring."
	var clear_button := _make_button("Clear", _on_clear)
	card.body.add_child(style.make_heading_row("Highlight ore", tip, clear_button))

	var known: Dictionary[int, int] = {}
	var possible: Dictionary[int, int] = {}

	for entry in _view.chart:
		if entry.ore_state == FieldSurvey.OreState.KNOWN:
			known[entry.ore_type] = known.get(entry.ore_type, 0) + 1
		elif entry.ore_state == FieldSurvey.OreState.POSSIBLE:
			for ore in entry.guesses:
				possible[ore] = possible.get(ore, 0) + 1

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)

	for ore in CellMaterials.ORES:
		if not known.has(ore) and not possible.has(ore):
			continue

		grid.add_child(_make_chip(ore, known.get(ore, 0), possible.get(ore, 0)))

	if grid.get_child_count() == 0:
		card.body.add_child(style.make_label("No ore found yet.", &"MenuSmall"))
		grid.free()
		return

	card.body.add_child(grid)


func _make_chip(ore: int, known_count: int, possible_count: int) -> Button:
	var cell_material := CellMaterials.get_material(ore)
	var chip := Button.new()
	chip.theme_type_variation = &"MenuChip"
	chip.toggle_mode = true
	chip.icon = style.get_swatch(cell_material.color)
	chip.alignment = HORIZONTAL_ALIGNMENT_LEFT
	chip.focus_mode = Control.FOCUS_NONE
	chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chip.set_pressed_no_signal(_picked.has(ore))

	var count := str(known_count)

	if possible_count > 0:
		count += " +%d?" % possible_count

	var words := "%s %s" % [cell_material.display_name, count]
	_label_chip(chip, words)
	chip.toggled.connect(_on_chip_toggled.bind(chip, words, ore))
	return chip


func _label_chip(chip: Button, words: String) -> void:
	chip.text = style.chip_marks[0 if chip.button_pressed else 1] + words


func _on_chip_toggled(is_on: bool, chip: Button, words: String, ore: int) -> void:
	_label_chip(chip, words)

	if is_on:
		_picked[ore] = true
	else:
		_picked.erase(ore)

	_view.queue_redraw()


func _on_clear() -> void:
	_picked.clear()
	refresh()


# --- Hovered rock


func _add_hover(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.body.add_child(style.make_heading("Rock"))
	_hover_box = VBoxContainer.new()
	_hover_box.add_theme_constant_override("separation", 4)
	card.body.add_child(_hover_box)
	_on_hovered(null)


func _on_hovered(entry: FieldSurvey.Entry) -> void:
	if _hover_box == null:
		return

	for child in _hover_box.get_children():
		_hover_box.remove_child(child)
		child.queue_free()

	if entry == null:
		_hover_box.add_child(style.make_label("Point at a rock.", &"MenuSmall"))
		return

	# 1 px = 1 m (BeltSettings.PX_PER_KM)
	_hover_box.add_child(make_line("Size", "%d m" % roundi(entry.radius * 2.0)))
	var distance := entry.position.distance_to(_view.ship_position) / BeltSettings.PX_PER_KM
	_hover_box.add_child(make_line("Distance", "%.1f km" % distance))

	match entry.ore_state:
		FieldSurvey.OreState.KNOWN:
			var cell_material := CellMaterials.get_material(entry.ore_type)
			_hover_box.add_child(make_line("Ore", cell_material.display_name, cell_material.color))
			var worth := MenuSkin.format_credits(roundi(entry.ore_cells * cell_material.value))
			_hover_box.add_child(make_line("Seen", "%d cells, %s" % [entry.ore_cells, worth], style.accent))
		FieldSurvey.OreState.POSSIBLE:
			var names: Array[String] = []

			for ore in entry.guesses:
				names.append(CellMaterials.get_material(ore).display_name)

			_hover_box.add_child(make_line("Possible ore", ", ".join(names), style.warn))
		FieldSurvey.OreState.NONE:
			_hover_box.add_child(make_line("Ore", "None (scanned)", style.dim))
		FieldSurvey.OreState.SIGNAL:
			_hover_box.add_child(make_line("Ore", "Signal (sounding)", style.warn))
		_:
			_hover_box.add_child(make_line("Ore", "None seen", style.dim))


# --- Legend


func _add_legend(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.body.add_child(style.make_heading("Legend"))
	card.body.add_child(style.make_label("Colour: ore seen   Ring: possible ore", &"MenuSmall"))
	card.body.add_child(style.make_label("Grey: nothing seen   Hollow: no ore", &"MenuSmall"))
	card.body.add_child(style.make_label("Dashed ring: ore signal (sounding)", &"MenuSmall"))
	card.body.add_child(style.make_label("X: drop-off   Diamond: beacon", &"MenuSmall"))

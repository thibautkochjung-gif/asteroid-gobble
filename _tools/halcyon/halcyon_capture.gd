extends Node

# Dev tool: renders the Halcyon cockpit and ship menu proposals in the real field, then quits.
# For each proposal: flies a stand-in hull (there's no Halcyon hull yet) with that mockup cockpit,
# parks it near a rock with ore, saves captures/cockpit_<name>.png, then opens the ship menu with
# the proposal's skin and saves captures/menu_<name>_<tab>.png.
# Run this scene on its own. Changes nothing in the save or in the game's code.

const HULL_PATH: String = "res://Ship/Hulls/meridian.tscn"
const OUT: String = "res://_tools/halcyon/captures/"
const PROPOSALS: Array[Dictionary] = [
	{ "name": "atelier", "cockpit": "res://_tools/halcyon/halcyon_cockpit_atelier.tscn", "skin": "res://_tools/halcyon/skin_instrument.gd", "menu": "instrument" },
	{ "name": "loupe", "cockpit": "res://_tools/halcyon/halcyon_cockpit_loupe.tscn", "skin": "res://_tools/halcyon/skin_folio.gd", "menu": "folio" },
	{ "name": "spectrograph", "cockpit": "res://_tools/halcyon/halcyon_cockpit_spectrograph.tscn", "skin": "res://_tools/halcyon/skin_instrument.gd", "menu": "instrument" },
]
const ONLY: Array[String] = ["atelier"] # Proposals to render. Empty: all of them
const BACKDROP_ONLY: bool = true # Only save captures/backdrop.png: the field with the cockpit hidden, for painted mockups
const TABS: Dictionary[int, String] = { 1: "modules", 2: "hold", 3: "ship" }
const ROMAN: Array[String] = ["I", "II", "III", "IV", "V", "VI", "VII", "VIII"]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_window().size = Vector2i(1600, 900)

	for proposal in PROPOSALS:
		if ONLY.is_empty() or proposal["name"] in ONLY:
			await _capture(proposal)

	get_tree().quit()


func _capture(proposal: Dictionary) -> void:
	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load(HULL_PATH))
	_swap_cockpit(field, load(proposal["cockpit"]))
	add_child(field)

	for _i in 200:
		await get_tree().process_frame

	var cockpit := Cockpit._find_cockpit(field)
	_park_near_ore(cockpit)

	for _i in 50:
		await get_tree().process_frame

	if BACKDROP_ONLY:
		cockpit.visible = false

		for _i in 3:
			await get_tree().process_frame

		await _save("backdrop")
		remove_child(field)
		field.queue_free()
		await get_tree().process_frame
		return

	await _save("cockpit_%s" % proposal["name"])

	var menu: ShipMenu = field.get_node("ShipMenu")
	var skin: MenuSkin = load(proposal["skin"]).new()
	MenuSkin._by_brand[&"meridian"] = skin
	menu._open()

	match proposal["menu"]:
		"folio":
			_make_side_rail(menu)
		"instrument":
			_make_instrument(menu, cockpit)

	for tab: int in TABS:
		menu.show_tab(tab)

		for _i in 10:
			await get_tree().process_frame

		# The rail and the assay column change the frame's size after the menu fitted it
		menu._frame.reset_size()

		for _i in 2:
			await get_tree().process_frame

		menu._fit_frame()

		for _i in 2:
			await get_tree().process_frame

		await _save("menu_%s_%s" % [proposal["menu"], TABS[tab]])

	menu._close()
	MenuSkin._by_brand.erase(&"meridian")
	MenuSkin._current = null
	remove_child(field)
	field.queue_free()
	await get_tree().process_frame


# Cockpit.swap_in, with a scene of our own instead of a brand's.
func _swap_cockpit(field: Node, scene: PackedScene) -> void:
	var old_cockpit := Cockpit._find_cockpit(field)
	var new_cockpit := scene.instantiate() as Cockpit

	for property in old_cockpit.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE:
			if old_cockpit.get(property.name) is Node and property.name in new_cockpit:
				new_cockpit.set(property.name, old_cockpit.get(property.name))

	var parent := old_cockpit.get_parent()
	var index := old_cockpit.get_index()
	var cockpit_name := old_cockpit.name
	old_cockpit.name = &"OldCockpit"
	new_cockpit.name = cockpit_name
	parent.add_child(new_cockpit)
	parent.move_child(new_cockpit, index)
	new_cockpit.owner = old_cockpit.owner

	for node in Cockpit._get_all_nodes(field):
		if node == old_cockpit or old_cockpit.is_ancestor_of(node):
			continue

		for property in node.get_property_list():
			if property.usage & PROPERTY_USAGE_STORAGE and node.get(property.name) is Node and node.get(property.name) == old_cockpit:
				node.set(property.name, new_cockpit)

	parent.remove_child(old_cockpit)
	old_cockpit.free()


# Next to the richest rock nearby (gold or better if there is one), drifting slowly, and pins it
# as the rock under the mouse.
func _park_near_ore(cockpit: Cockpit) -> void:
	var ship := cockpit.ship
	var best: Asteroid = null
	var best_score := 0.0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or not rock.has_ore_cells():
			continue

		var distance := ship.global_position.distance_to(rock.global_position)

		if distance < 900.0 or distance > 6000.0 or rock.get_bound_radius() > 260.0:
			continue

		var score := rock.get_ore_cell_count() * CellMaterials.get_material(rock.ore_type).value / (1.0 + distance / 3000.0)

		if score > best_score:
			best = rock
			best_score = score

	if best == null:
		return

	ship.global_position = best.global_position + Vector2(-best.get_bound_radius() - 220.0, 140.0)
	ship.linear_velocity = Vector2(14.0, -22.0)
	ship.angular_velocity = 0.12
	ship.rotation = -PI / 2.0 + 0.5
	cockpit.set("pinned_rock", best)


# Folio: the tabs move to a violet spine on the left, as roman numerals.
func _make_side_rail(menu: ShipMenu) -> void:
	var tab_bar: Control = menu._tab_buttons[0].get_parent()
	var column: VBoxContainer = menu._frame.get_child(0)
	var band: Control = column.get_child(0)
	var stripe: Control = column.get_child(1)
	var body: Control = column.get_child(2)
	var footer: Control = column.get_child(3)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(row)

	var spine := PanelContainer.new()
	var spine_box := StyleBoxFlat.new()
	spine_box.bg_color = Color("1b1026")
	spine_box.content_margin_top = 10.0
	spine_box.content_margin_left = 14.0
	spine.add_theme_stylebox_override("panel", spine_box)
	spine.custom_minimum_size.x = 170.0
	row.add_child(spine)
	var rail := VBoxContainer.new()
	rail.add_theme_constant_override("separation", 2)
	spine.add_child(rail)

	for i in menu._tab_buttons.size():
		var button := menu._tab_buttons[i]
		button.get_parent().remove_child(button)
		button.text = "%s    %s" % [ROMAN[i], menu._tabs[i].get_title()]
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		rail.add_child(button)

	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 0)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(page)
	body.reparent(page)
	footer.reparent(page)
	page.add_child(_folio_imprint())
	tab_bar.queue_free()
	stripe.visible = false
	band.add_theme_stylebox_override("panel", _band_box())


func _band_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("1b1026")
	box.content_margin_left = 30.0
	box.content_margin_right = 30.0
	box.content_margin_top = 16.0
	box.content_margin_bottom = 14.0
	return box


func _folio_imprint() -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 30)
	margin.add_theme_constant_override("margin_top", 4)
	var label := Label.new()
	label.text = "Calibrated at the Halcyon works · serial 0417-L"
	label.add_theme_font_override("font", load("res://_tools/halcyon/fonts/instrument_serif_italic.ttf"))
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color("a8977a"))
	margin.add_child(label)
	return margin


# Instrument: a lighter veil, slow time instead of a pause, and the assay column.
func _make_instrument(menu: ShipMenu, cockpit: Cockpit) -> void:
	var veil := menu._root.get_child(0) as ColorRect
	veil.color = Color(0.03, 0.0, 0.06, 0.3)
	menu._frame.custom_minimum_size.x = 1180.0

	for label in menu._root.find_children("*", "Label", true, false):
		if (label as Label).text == "Paused":
			(label as Label).text = "Time ×0.1"

	var column: VBoxContainer = menu._frame.get_child(0)
	var body: PanelContainer = column.get_child(2)
	var pages: Control = body.get_child(0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	body.remove_child(pages)
	body.add_child(row)
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(pages)
	row.add_child(_make_assay(menu.style, cockpit))


func _make_assay(style: MenuSkin, cockpit: Cockpit) -> Control:
	var card := MenuCard.new()
	card.custom_minimum_size.x = 230.0
	card.body.add_child(style.make_heading_row("Assay", "What the built-in scanner reads within 1.8 km. Stays on every tab."))
	var view: Dictionary = cockpit.get("view")
	var assay: Dictionary = view.get("assay", {})
	var totals: Dictionary = assay.get("totals", {})
	card.body.add_child(style.make_label("%d rocks in reach" % assay.get("rocks", 0), &"MenuSmall"))

	for id: int in [CellMaterials.Id.PLATINUM, CellMaterials.Id.GOLD, CellMaterials.Id.COBALT, CellMaterials.Id.IRON, CellMaterials.Id.WATER_ICE, CellMaterials.Id.RUBY, CellMaterials.Id.TANZANITE]:
		var material := CellMaterials.get_material(id)
		var count: int = totals.get(id, 0)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.add_child(style.make_swatch(material.color))
		row.add_child(style.make_label(material.display_name, &"", style.text if count > 0 else style.dim))
		row.add_child(style.make_spacer())
		row.add_child(style.make_label(str(count) if count > 0 else "—", &"MenuValue", style.accent if count > 0 else style.dim))
		card.body.add_child(row)

	card.body.add_child(HSeparator.new())
	var best: Variant = assay.get("best")

	if best != null:
		card.body.add_child(style.make_heading("Richest rock"))
		card.body.add_child(style.make_label("%s · %d m · %03d°" % [CellMaterials.get_material(assay["best_type"]).display_name, roundi(assay["best_distance"]), roundi(assay["best_bearing"])], &"MenuValue"))
		card.body.add_child(style.make_label("about %s" % MenuSkin.format_credits(roundi(assay["best_value"])), &"MenuSmall"))
		var mark := Button.new()
		mark.text = "Mark it on the map"
		mark.theme_type_variation = &"MenuChip"
		card.body.add_child(mark)

	return card


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(OUT + shot_name + ".png")

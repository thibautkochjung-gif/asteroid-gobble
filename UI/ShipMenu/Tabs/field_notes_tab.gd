class_name FieldNotesTab
extends ShipMenuTab

# The field notes, in flight: what the captain has learned about each rock, ore and gem (OreTraits),
# the same notes as the captain's office (OfficePanel), in the ship brand's skin.
# Left: the materials. Middle: a live sample of the picked one (FieldSample) and its plain facts.
# Right: its notes, open or not yet. Rocks are known from the start; the rest open as ore is sold.

const LIST_WIDTH: float = 220.0
const SAMPLE_SIDE: float = 210.0

var _selected: int = CellMaterials.Id.SOFT_ROCK


func get_title() -> String:
	return "Field notes"


func refresh() -> void:
	clear()
	_add_list(add_column(LIST_WIDTH))
	_add_sample(add_column(SAMPLE_SIDE))
	_add_notes(add_column())


func _select(id: int) -> void:
	_selected = id
	refresh()


func _add_list(column: VBoxContainer) -> void:
	column.add_theme_constant_override("separation", 3)
	var group := ButtonGroup.new()

	for note_group in OreTraits.get_note_groups():
		var caption := style.make_label(note_group.name, &"MenuSmall")
		caption.uppercase = style.uppercase
		column.add_child(caption)

		for id: int in note_group.ids:
			column.add_child(_make_item(id, group))

	# The demo leaves gas out (Edition): the group shows, greyed, so players know it exists.
	if not Edition.has_feature(Edition.Feature.GAS):
		var gas_caption := style.make_label("Gases", &"MenuSmall")
		gas_caption.uppercase = style.uppercase
		column.add_child(gas_caption)
		column.add_child(style.make_label("Full game only", &"MenuSmall", style.dim))


# One material: its colour, its name and how many of its notes are open.
func _make_item(id: int, group: ButtonGroup) -> Button:
	var cell_material := CellMaterials.get_material(id)
	var item := Button.new()
	item.theme_type_variation = &"MenuListItem"
	item.toggle_mode = true
	item.button_group = group
	item.button_pressed = id == _selected
	item.focus_mode = Control.FOCUS_NONE
	item.alignment = HORIZONTAL_ALIGNMENT_LEFT
	item.icon = style.get_swatch(cell_material.color)
	item.text = cell_material.display_name
	item.pressed.connect(_select.bind(id))

	var total := OreTraits.get_notes(id).size()
	var open := OreTraits.count_unlocked(id, GameState.get_sold(id))
	var count := style.make_label("%d/%d" % [open, total], &"MenuSmall", style.accent if open == total else null)
	count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	count.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	count.offset_left = -48.0
	count.offset_right = -8.0
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.add_child(count)
	return item


func _add_sample(column: VBoxContainer) -> void:
	var cell_material := CellMaterials.get_material(_selected)
	var card := add_card(column)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var sample := FieldSample.new(_selected, SAMPLE_SIDE - 24.0)
	card.body.add_child(sample)
	card.body.add_child(style.make_heading(cell_material.display_name))
	card.body.add_child(_wrapped(_get_kind_text(_selected), &"MenuSmall"))
	card.body.add_child(_wrapped(OreTraits.describe_hardness(_selected), &"MenuSmall"))

	if OreTraits.is_always_known(_selected):
		return

	var sold := floori(GameState.get_sold(_selected))
	card.body.add_child(make_line("Gem cells sold" if cell_material.is_gem else "Units sold", str(sold), style.accent))


func _get_kind_text(id: int) -> String:
	var cell_material := CellMaterials.get_material(id)

	if cell_material.is_gem:
		return "Gem · from %d cr a cell, sold whole" % roundi(cell_material.value)

	if cell_material.is_ore:
		return "Ore · %d cr a unit" % roundi(cell_material.value)

	return "Rock · worth traces of its asteroid's ore"


func _add_notes(column: VBoxContainer) -> void:
	var card := add_card(column)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var notes := OreTraits.get_notes(_selected)
	var sold := GameState.get_sold(_selected)
	var open := OreTraits.count_unlocked(_selected, sold)
	var tip := "Known from the start." if OreTraits.is_always_known(_selected) else "Notes open as you sell, at the exchange or to the guild. Gems count their cells."
	card.body.add_child(style.make_heading_row("Notes", tip, style.make_label("%d / %d" % [open, notes.size()], &"MenuValue", style.accent)))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	card.body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 14)
	scroll.add_child(list)
	var next_shown := false

	for note: Dictionary in notes:
		var is_open: bool = sold >= note.at or OreTraits.is_always_known(_selected)
		var entry := VBoxContainer.new()
		entry.add_theme_constant_override("separation", 2)
		list.add_child(entry)

		var tag := style.make_label(note.kind, &"MenuSmall", style.accent if is_open else style.dim)
		tag.uppercase = style.uppercase
		entry.add_child(tag)

		if is_open:
			entry.add_child(style.make_label(note.title, &"MenuValue"))
			entry.add_child(_wrapped(note.text, &"MenuSmall", style.text))

			if note.has("link"):
				entry.add_child(_make_link(note.link))

			continue

		entry.add_child(style.make_label("Not known yet", &"MenuValue", style.dim))

		if next_shown:
			continue

		next_shown = true
		var progress := HBoxContainer.new()
		progress.add_theme_constant_override("separation", 10)
		entry.add_child(progress)
		var bar := style.make_bar(sold / note.at, style.accent, 6.0)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		progress.add_child(bar)
		progress.add_child(style.make_label("%d more to sell" % ceili(note.at - sold), &"MenuSmall"))


func _make_link(id: int) -> Button:
	var button := Button.new()
	button.theme_type_variation = &"MenuChip"
	button.text = style.shout("Open %s" % CellMaterials.get_material(id).display_name)
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(_select.bind(id))
	return button


func _wrapped(words: String, variation: StringName, color: Variant = null) -> Label:
	var label := style.make_label(words, variation, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 60.0 # Wrapping labels need a width to start from
	return label

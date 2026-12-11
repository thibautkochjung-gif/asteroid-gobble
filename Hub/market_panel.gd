class_name MarketPanel
extends HubPanel

# Commodities exchange: one row per ore, per gem and per factory product (CellMaterials.EXCHANGE), with today's price, how it moved since the last run, what
# the station holds for the player, and a sell button. Selling takes two steps: the button opens a
# SellDialog to pick how much (slider, sell all, sell half, cancel). Selling pushes the price down
# as it goes (see Market.get_sale_quote): the button shows what selling it all would pay.
# Picking an ore shows its price curve, on the right. The panel is wide, so the hub centres it. Rumours of surges and slumps are listed at the bottom:
# they never say how far or how long.
# The salvage locker (under the rumours, only when it holds something): whole wreck thrusters, which
# can't be fitted. Each sells at its price times its condition. The mechanic takes them apart instead
# (its Disassembly list). "Sell everything" leaves them alone: that choice is the player's.
# Modules with cells missing never reach the locker: they're taken apart at docking.

const PANEL_WIDTH_WIDE: float = HubStyle.MEDIUM_WIDTH
const COLUMN_WIDTHS: Array[float] = [150.0, 64.0, 84.0, 86.0, 124.0] # Ore, price, last run, held, sell
const ROW_HEIGHT: float = 34.0
const LOCKER_HEIGHT: float = 132.0 # px. The salvage locker scrolls past this

var _rows: Dictionary[int, Dictionary] = {} # Ore id -> { pick, name, price, trend, held, sell }
var _selected_ore: int = CellMaterials.ORES[0]
var _chart_title: Label
var _chart_price: Label
var _chart: MarketChart
var _news_list: VBoxContainer
var _total_label: Label
var _sell_all: Button
var _locker_caption: Label
var _locker_box: PanelContainer
var _locker_list: VBoxContainer
var _sell_dialog: SellDialog


func _init() -> void:
	super("COMMODITIES EXCHANGE", "Rim deck · exchange floor")
	custom_minimum_size = Vector2(PANEL_WIDTH_WIDE, 0.0)
	size = custom_minimum_size


func _build() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 24)
	body.add_child(columns)

	var table := VBoxContainer.new()
	table.add_theme_constant_override(&"separation", 0)
	columns.add_child(table)

	var side := VBoxContainer.new()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side.add_theme_constant_override(&"separation", 14)
	columns.add_child(side)

	# Indented like the rows' cells (see _add_row)
	var headings := MarginContainer.new()
	headings.add_theme_constant_override(&"margin_left", 10)
	headings.add_child(_make_cells(["Ore", "Price", "Last run", "Held", ""], true))
	table.add_child(headings)

	var group := ButtonGroup.new()
	var is_first_gem := true
	var is_first_product := true
	var is_first_salvage := true
	var is_first_gas := true

	for ore_id in CellMaterials.EXCHANGE:
		if not Edition.is_traded(ore_id):
			continue

		var ore_material := CellMaterials.get_material(ore_id)

		if CellMaterials.is_gem(ore_id) and is_first_gem:
			is_first_gem = false
			table.add_child(_make_group_caption("Gems · priced per cell"))

		if CellMaterials.is_product(ore_id) and is_first_product:
			is_first_product = false
			table.add_child(_make_group_caption("Factory goods"))

		if CellMaterials.is_gas(ore_id) and is_first_gas:
			is_first_gas = false
			table.add_child(_make_group_caption("Gas · per unit"))

		if CellMaterials.is_salvage(ore_id) and is_first_salvage:
			is_first_salvage = false
			table.add_child(_make_group_caption("Wreck salvage · per part"))

		_rows[ore_id] = _add_row(table, ore_id, ore_material, group)

	var chart_box := PanelContainer.new()
	chart_box.add_theme_stylebox_override(&"panel", HubStyle.well())
	side.add_child(chart_box)
	var chart_column := VBoxContainer.new()
	chart_column.add_theme_constant_override(&"separation", 6)
	chart_box.add_child(chart_column)
	var chart_header := HBoxContainer.new()
	chart_column.add_child(chart_header)
	_chart_title = HubStyle.caption("")
	_chart_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart_header.add_child(_chart_title)
	_chart_price = HubStyle.figure("", HubStyle.SMALL_SIZE, HubStyle.GOOD)
	chart_header.add_child(_chart_price)
	_chart = MarketChart.new()
	chart_column.add_child(_chart)

	side.add_child(HubStyle.caption("Heard at the exchange"))
	_news_list = VBoxContainer.new()
	_news_list.add_theme_constant_override(&"separation", 4)
	side.add_child(_news_list)

	_locker_caption = HubStyle.caption("Salvage locker · modules you can't fit")
	_locker_caption.tooltip_text = "Whole thrusters sell at their price, by condition. The mechanic can take them apart for the factories. Modules with cells missing are taken apart for their parts when you dock."
	_locker_caption.mouse_filter = Control.MOUSE_FILTER_PASS
	side.add_child(_locker_caption)
	_locker_box = PanelContainer.new()
	_locker_box.add_theme_stylebox_override(&"panel", HubStyle.well())
	side.add_child(_locker_box)
	var locker_scroll := ScrollContainer.new()
	locker_scroll.custom_minimum_size = Vector2(0.0, LOCKER_HEIGHT)
	locker_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_locker_box.add_child(locker_scroll)
	_locker_list = VBoxContainer.new()
	_locker_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_locker_list.add_theme_constant_override(&"separation", 6)
	locker_scroll.add_child(_locker_list)

	_sell_all = HubStyle.primary("SELL EVERYTHING")
	_sell_all.pressed.connect(_on_sell_all)
	_total_label = add_footer(_sell_all)

	GameState.storage_changed.connect(refresh)
	GameState.prices_changed.connect(refresh)


func _make_group_caption(text: String) -> Label:
	var caption := HubStyle.caption(text)
	caption.custom_minimum_size = Vector2(0.0, 30.0)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return caption


# A row of the table: the whole row is a button that shows the ore's price curve; the sell button
# sits on top of it, at its end.
func _add_row(table: VBoxContainer, ore_id: int, ore_material: CellMaterial, group: ButtonGroup) -> Dictionary:
	var pick := HubStyle.choice("", group)
	pick.custom_minimum_size = Vector2(0.0, ROW_HEIGHT)
	pick.tooltip_text = "Show the price curve"
	pick.button_pressed = ore_id == _selected_ore
	pick.pressed.connect(_on_pick.bind(ore_id))
	table.add_child(pick)

	var cells := _make_cells([ore_material.display_name, "", "", "", ""])
	cells.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cells.offset_left = 10.0
	pick.add_child(cells)

	# The name cell: a swatch of the ore's colour, then the name.
	var name_cell: Control = cells.get_child(0)
	var name_label := name_cell.get_child(0) as Label
	name_label.offset_left = 20.0
	var chip := HubStyle.swatch(ore_material.color, CellMaterials.is_gem(ore_id))
	chip.position = Vector2(0.0, (ROW_HEIGHT - 12.0) * 0.5)
	name_cell.add_child(chip)

	var sell := HubStyle.button("", HubStyle.COMPACT_BUTTON_SIZE)
	sell.custom_minimum_size = Vector2(0.0, 24.0)
	sell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sell.offset_top = 5.0
	sell.offset_bottom = -5.0
	sell.offset_left = 8.0
	sell.offset_right = -6.0
	sell.pressed.connect(_on_sell.bind(ore_id))
	cells.get_child(4).add_child(sell)

	return {
		"pick": pick,
		"name": name_label,
		"price": _figure_in(cells.get_child(1)),
		"trend": _figure_in(cells.get_child(2)),
		"held": _figure_in(cells.get_child(3)),
		"sell": sell,
	}


# Fixed-width cells side by side, so the rows line up as a table. Each holds a label filling it:
# text on the left for the first cell, figures on the right for the others. Headings are captions.
func _make_cells(texts: Array, is_heading: bool = false) -> HBoxContainer:
	var cells := HBoxContainer.new()
	cells.add_theme_constant_override(&"separation", 10)
	cells.mouse_filter = Control.MOUSE_FILTER_IGNORE

	for i in COLUMN_WIDTHS.size():
		var cell := Control.new()
		cell.custom_minimum_size = Vector2(COLUMN_WIDTHS[i], 22.0 if is_heading else ROW_HEIGHT)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_child(cell)
		var text: Label

		if is_heading:
			text = HubStyle.caption(texts[i])
			text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT
		elif i == 0:
			text = HubStyle.label(texts[i], HubStyle.BODY_SIZE)
		else:
			text = HubStyle.figure(texts[i], HubStyle.SMALL_SIZE)

		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cell.add_child(text)

	return cells


func _figure_in(cell: Control) -> Label:
	return cell.get_child(0) as Label


func refresh() -> void:
	for ore_id in _rows:
		var row: Dictionary = _rows[ore_id]
		var price := GameState.get_price(ore_id)
		var previous := GameState.get_previous_price(ore_id)
		var change := roundi((price / previous - 1.0) * 100.0) if previous > 0.0 else 0
		row.trend.text = HubStyle.format_change(change)
		row.trend.add_theme_color_override(&"font_color", HubStyle.change_color(change))
		var has_some := false

		if CellMaterials.is_gem(ore_id):
			# Gems sell by the stone: the price is per cell for a one-cell stone, and grows fast with size.
			# Crushed gems (grit, from the ore bins) sell by the unit at the one-cell price.
			var stones := GameState.count_gems(ore_id)
			var grit := GameState.get_stored(ore_id)
			has_some = stones > 0 or grit >= 0.1
			row.price.text = "%.0f" % price
			row.price.tooltip_text = "Per cell, for a one-cell stone. Doubles every %d cells of stone." % roundi(CellMaterials.get_material(ore_id).gem_doubling_cells)
			row.price.mouse_filter = Control.MOUSE_FILTER_PASS
			row.held.text = _describe_gems_held(stones, grit) if has_some else "–"
			row.sell.text = "Sell · %s" % HubStyle.format_credits(GameState.get_gems_quote(ore_id) + GameState.get_sale_quote(ore_id, grit).revenue) if has_some else ""
		else:
			var held := GameState.get_stored(ore_id)
			has_some = held >= 1.0
			row.price.text = "%.1f" % price
			row.held.text = "%d u" % floori(held) if has_some else "–"
			row.sell.text = "Sell · %s" % HubStyle.format_credits(GameState.get_sale_quote(ore_id, held).revenue) if has_some else ""

		# Nothing held: no button, and the row steps back.
		row.sell.visible = has_some
		var text_color := HubStyle.TEXT if has_some else HubStyle.MUTED
		row.name.add_theme_color_override(&"font_color", text_color)
		row.price.add_theme_color_override(&"font_color", text_color)
		row.held.add_theme_color_override(&"font_color", text_color if has_some else HubStyle.DIM)

	_refresh_chart()
	_refresh_news()
	_refresh_locker()

	var total := GameState.get_storage_value()
	var for_sale := GameState.get_sell_all_value()
	_total_label.text = "Held at the station: %s at today's prices · wallet %s" % [HubStyle.format_credits(total), HubStyle.format_credits(GameState.credits)]

	if not GameState.factories.get_inputs_in_use().is_empty():
		_total_label.text += ". Selling everything keeps what your factories use."

	_sell_all.text = "SELL EVERYTHING · %s" % HubStyle.format_credits(for_sale) if for_sale > 0 else "SELL EVERYTHING"
	_sell_all.disabled = for_sale <= 0


func _refresh_chart() -> void:
	var prices := GameState.get_price_history(_selected_ore)
	var ore_name := CellMaterials.get_material(_selected_ore).display_name.to_upper()
	_chart_title.text = "%s · LAST %d RUNS" % [ore_name, maxi(prices.size() - 1, 0)]
	_chart_price.text = "%.1f" % prices[-1] if not prices.is_empty() else ""
	_chart.set_prices(prices)


func _refresh_news() -> void:
	for child in _news_list.get_children():
		child.queue_free()

	if GameState.market.news.is_empty():
		_news_list.add_child(HubStyle.label("Nothing worth repeating.", HubStyle.BODY_SIZE, HubStyle.MUTED))
		return

	for item in GameState.market.news:
		var line := HubStyle.label("Run %d: %s" % [item.run, item.text], HubStyle.BODY_SIZE)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_news_list.add_child(line)


func _refresh_locker() -> void:
	for child in _locker_list.get_children():
		child.queue_free()

	var has_some := not GameState.salvaged.is_empty()
	_locker_caption.visible = has_some
	_locker_box.visible = has_some

	for i in GameState.salvaged.size():
		var module: Dictionary = GameState.salvaged[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 6)
		_locker_list.add_child(row)

		var is_whole := GameState.is_locker_whole(module)
		var state := "%d%%" % roundi(float(module.get("condition", 1.0)) * 100.0) if is_whole else "for parts"
		var words := HubStyle.label("%s · %s" % [module.name, state], HubStyle.BODY_SIZE)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.clip_text = true
		words.tooltip_text = "From a %s wreck. %s" % [module.get("hull", "?"), "Whole: it sells at its price, by condition." if is_whole else "Cells missing: it sells for its parts."]
		words.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(words)

		var sell := HubStyle.button("Sell · %s" % HubStyle.format_credits(GameState.get_locker_quote(module)), HubStyle.COMPACT_BUTTON_SIZE)
		sell.pressed.connect(_on_sell_module.bind(i))
		row.add_child(sell)


func _on_sell_module(index: int) -> void:
	GameState.sell_locker_item(index)


func _on_pick(ore_id: int) -> void:
	_selected_ore = ore_id
	_refresh_chart()


# "2 stones", "1.5 u grit", "2 stones + 1.5 u grit".
func _describe_gems_held(stones: int, grit: float) -> String:
	var parts := PackedStringArray()

	if stones > 0:
		parts.append("%d stone%s" % [stones, "" if stones == 1 else "s"])

	if grit >= 0.1:
		parts.append("%.1f u grit" % grit)

	return " + ".join(parts)


# Step one of a sale: the dialog that asks how much.
# Gems: the slider counts stones, biggest first; selling them all takes the grit along. With grit
# only, it counts grit units, by tenths.
func _on_sell(ore_id: int) -> void:
	if _sell_dialog != null:
		return

	var ore_name := CellMaterials.get_material(ore_id).display_name
	var dialog := SellDialog.new()

	if CellMaterials.is_gem(ore_id) and GameState.count_gems(ore_id) > 0:
		var stones := GameState.count_gems(ore_id)
		dialog.setup("Sell %s" % ore_name, stones, 1.0, _quote_stones.bind(ore_id, stones), _describe_stones.bind(ore_id, stones), _sell_stones.bind(ore_id, stones))
	else:
		var held := GameState.get_stored(ore_id)
		var step := 0.1 if CellMaterials.is_gem(ore_id) else 1.0
		dialog.setup("Sell %s" % ore_name, held, step, _quote_units.bind(ore_id), _describe_units.bind(step), _sell_units.bind(ore_id))

	dialog.finished.connect(func() -> void: _sell_dialog = null)
	_sell_dialog = dialog
	add_child(dialog)


func _quote_units(amount: float, ore_id: int) -> int:
	return GameState.get_sale_quote(ore_id, amount).revenue


func _describe_units(amount: float, step: float) -> String:
	return "%.1f u" % amount if step < 1.0 else "%d u" % floori(amount)


func _sell_units(amount: float, ore_id: int) -> void:
	GameState.sell(ore_id, amount)


func _quote_stones(amount: float, ore_id: int, stones: int) -> int:
	var count := roundi(amount)
	var credits := GameState.get_gems_quote(ore_id, count)

	if count >= stones:
		credits += GameState.get_sale_quote(ore_id, GameState.get_stored(ore_id)).revenue # Grit

	return credits


func _describe_stones(amount: float, ore_id: int, stones: int) -> String:
	var count := roundi(amount)
	var text := "%d stone%s" % [count, "" if count == 1 else "s"]

	if count < stones:
		text += ", biggest first"
	elif GameState.get_stored(ore_id) >= 0.1:
		text += " + %.1f u grit" % GameState.get_stored(ore_id)

	return text


func _sell_stones(amount: float, ore_id: int, stones: int) -> void:
	var count := roundi(amount)
	GameState.sell_gems(ore_id, count)

	if count >= stones:
		GameState.sell(ore_id, GameState.get_stored(ore_id)) # Grit


func _on_sell_all() -> void:
	GameState.sell_all()

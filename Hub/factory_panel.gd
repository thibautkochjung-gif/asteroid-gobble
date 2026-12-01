class_name FactoryPanel
extends HubPanel

# Fabrication deck: the factories the player leases, their recipes, and the recipe list with
# the profit each one would make at today's prices (product sold, inputs bought, staff paid). Leasing opens at a guild rank (EconomyConfig.factory_rank); below it the panel
# only shows what's coming. Rules in Factories; money and the bay in GameState.
# Picking another recipe on a factory card doesn't switch it at once: a button then says what the
# switch costs, so a stray click doesn't spend money.

const WIDTH: float = HubStyle.MEDIUM_WIDTH
const RECIPE_COLUMNS: Array[float] = [130.0, 250.0, 64.0, 96.0, 100.0, 100.0, 82.0] # Product, inputs, cycle, staff, profit per cycle, profit per hour, bay
const FIRST_FIGURE_COLUMN: int = 2 # From the cycle on, the cells are right-aligned figures
const PROFIT_COLUMNS: Array[int] = [4, 5]

var _pending: Dictionary[int, StringName] = {} # Factory index -> recipe picked on its card, not applied yet


func _init() -> void:
	super("FABRICATION DECK", "Rim deck · factory floor")
	custom_minimum_size = Vector2(WIDTH, 0.0)
	size = custom_minimum_size


func _build() -> void:
	GameState.factories_changed.connect(refresh)
	GameState.credits_changed.connect(refresh)
	GameState.storage_changed.connect(refresh)
	GameState.guild_changed.connect(refresh)


func refresh() -> void:
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()

	var intro := HubStyle.label("Factories only work while you're out in the belt. They take their inputs from your bay and put what they make back in it. Their staff are paid at the start of each cycle.", HubStyle.SMALL_SIZE, HubStyle.DIM)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(intro)

	if GameState.get_guild_rank() < GameState.ECONOMY.factory_rank:
		_add_locked()
	else:
		_add_factories()
		_add_rock_switch()

	body.add_child(HubStyle.rule())
	_add_recipes()


func _add_locked() -> void:
	var needed := GameState.ECONOMY.factory_rank
	var contracts_left := GameState.ECONOMY.rank_contracts[needed] - GameState.guild.completed_count
	body.add_child(HubStyle.strong("The guild leases factory floor from rank %s" % GuildPanel.ROMAN[needed - 1], HubStyle.SUBHEAD_SIZE, HubStyle.ACCENT))
	body.add_child(HubStyle.label("%d more completed contract%s to go." % [contracts_left, "" if contracts_left == 1 else "s"], HubStyle.BODY_SIZE))


# --- Factories


func _add_factories() -> void:
	var factories := GameState.factories
	body.add_child(HubStyle.caption("Your factories · %d/%d" % [factories.list.size(), GameState.ECONOMY.max_factories]))

	for i in factories.list.size():
		body.add_child(_make_factory_card(i, factories.list[i]))

	if not factories.can_lease_more():
		return

	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 16)
	body.add_child(line)
	var number := factories.list.size() + 1
	var text := HubStyle.label("Lease a first factory." if number == 1 else "Lease factory %d. Each one costs more than the last." % number, HubStyle.BODY_SIZE, HubStyle.MUTED)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(text)
	var price := factories.get_next_lease_price()
	var lease := HubStyle.primary("LEASE · %s" % HubStyle.format_credits(price))
	lease.custom_minimum_size.x = HubPanel.MAIN_BUTTON_WIDTH
	lease.disabled = not GameState.can_lease_factory()
	lease.pressed.connect(_on_lease)
	line.add_child(lease)


func _make_factory_card(index: int, factory: Factory) -> PanelContainer:
	var factories := GameState.factories
	var recipe := factories.get_factory_recipe(factory)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.card(recipe != null))
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	card.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := HubStyle.strong("Factory %d%s" % [index + 1, " · " + recipe.get_display_name() if recipe != null else ""], HubStyle.SUBHEAD_SIZE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var state := factories.describe(factory, GameState.storage, GameState.credits, false)
	header.add_child(HubStyle.label(state.text, HubStyle.BODY_SIZE, _tone_color(state.tone)))

	if recipe != null:
		column.add_child(HubStyle.label(_describe_recipe(recipe), HubStyle.SMALL_SIZE, HubStyle.MUTED))
		column.add_child(_make_profit_line(recipe))

	var choices := HBoxContainer.new()
	choices.add_theme_constant_override(&"separation", 6)
	column.add_child(choices)
	var group := ButtonGroup.new()
	var picked: StringName = _pending.get(index, factory.recipe_id)

	for option in GameState.ECONOMY.factory_recipes:
		var choice := HubStyle.segment(option.get_display_name(), group)
		choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		choice.button_pressed = option.id == picked
		choice.disabled = GameState.get_guild_rank() < option.guild_rank
		choice.pressed.connect(_on_pick.bind(index, option.id))
		choices.add_child(choice)

	if picked.is_empty() or picked == factory.recipe_id:
		if recipe == null:
			column.add_child(HubStyle.label("Pick a recipe. The first one is free.", HubStyle.SMALL_SIZE, HubStyle.DIM))

		return card

	var next := Factories.get_recipe(picked)
	var fee := factories.get_change_fee(factory)
	var apply_text := "Start %s · free" % next.get_display_name().to_lower()

	if fee > 0:
		apply_text = "Switch to %s · %s" % [next.get_display_name().to_lower(), HubStyle.format_credits(fee)]

	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 12)
	column.add_child(line)
	var hint := HubStyle.label(_describe_recipe(next), HubStyle.SMALL_SIZE, HubStyle.DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_child(hint)

	if fee > 0:
		hint.text += ". Then %d min of belt time retooling, with no output." % roundi(GameState.ECONOMY.factory_retool_time / 60.0)

	hint.text += "\n" + _get_profit_text(next)

	var apply := HubStyle.button(apply_text, HubStyle.COMPACT_BUTTON_SIZE)
	apply.disabled = not GameState.can_change_factory_recipe(factory, picked)
	apply.pressed.connect(_on_apply.bind(index))
	line.add_child(apply)
	return card


# "5 iron + 2 water ice → 2 steel plate every 1 min · staff 5 cr a cycle"
func _describe_recipe(recipe: FactoryRecipe) -> String:
	return "%s → %d %s every %s · staff %s a cycle" % [recipe.get_inputs_text(), recipe.output_amount, recipe.get_display_name().to_lower(), _format_time(recipe.cycle_time), HubStyle.format_credits(Factories.get_staff_cost(recipe))]


# "Expected profit: +120 cr a cycle · +7 200 cr an hour in the belt, at today's prices", green or red.
func _make_profit_line(recipe: FactoryRecipe) -> Label:
	var profit := _get_profit_per_cycle(recipe)
	return HubStyle.label(_get_profit_text(recipe), HubStyle.SMALL_SIZE, HubStyle.GOOD if profit > 0 else HubStyle.BAD)


func _get_profit_text(recipe: FactoryRecipe) -> String:
	return "Expected profit: %s a cycle · %s an hour in the belt, at today's prices" % [_format_profit(_get_profit_per_cycle(recipe)), _format_profit(_get_profit_per_hour(recipe))]


func _add_rock_switch() -> void:
	body.add_child(HubStyle.rule())
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 16)
	body.add_child(line)

	var text := VBoxContainer.new()
	text.add_theme_constant_override(&"separation", 2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(text)
	var rock := roundi(Factories.count_input(GameState.storage, CellMaterials.Id.SOFT_ROCK))
	text.add_child(HubStyle.strong("Bring rock home · %d u in your bay" % rock, HubStyle.SUBHEAD_SIZE))
	var detail := HubStyle.label("On: the rock your grinder keeps docks as rock, for the factories. Off: it sells as traces of its asteroid's ore. Rock already smelted is traces either way.", HubStyle.SMALL_SIZE, HubStyle.DIM)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_child(detail)

	var group := ButtonGroup.new()
	var keeps := GameState.factories.keeps_rock

	for is_on in [true, false]:
		var choice := HubStyle.segment("On" if is_on else "Off", group)
		choice.custom_minimum_size.x = 64.0
		choice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		choice.button_pressed = is_on == keeps
		choice.pressed.connect(GameState.set_keeps_rock.bind(is_on))
		line.add_child(choice)


# --- Recipes


func _add_recipes() -> void:
	body.add_child(HubStyle.caption("Recipes · expected profit per cycle and per hour, at today's prices and wages"))
	body.add_child(_make_cells(["Product", "Inputs → output", "Cycle", "Staff", "Per cycle", "Per hour", "In bay"], true))
	var rank := GameState.get_guild_rank()

	for recipe in GameState.ECONOMY.factory_recipes:
		var cycles := Factories.get_cycles_in_bay(recipe, GameState.storage)
		var profit := _get_profit_per_cycle(recipe)
		var row := _make_cells([
			recipe.get_display_name(),
			"%s → %d" % [recipe.get_inputs_text(), recipe.output_amount],
			_format_time(recipe.cycle_time),
			"%d · %s" % [recipe.staff, HubStyle.format_credits(Factories.get_staff_cost(recipe))],
			_format_profit(profit),
			_format_profit(_get_profit_per_hour(recipe)),
			"%d cycle%s" % [cycles, "" if cycles == 1 else "s"],
		])

		for column in PROFIT_COLUMNS:
			var profit_label := row.get_child(column) as Label
			profit_label.add_theme_color_override(&"font_color", HubStyle.GOOD if profit > 0 else HubStyle.BAD)

		if rank < recipe.guild_rank:
			row.modulate.a = 0.5

		body.add_child(row)


# What one cycle earns if its product sold and its inputs were bought at today's prices, staff paid.
# The inputs count at their price: what the player gives up by not selling them.
func _get_profit_per_cycle(recipe: FactoryRecipe) -> int:
	var profit := recipe.output_amount * GameState.get_price(recipe.output_id)

	for input_id in recipe.inputs:
		profit -= recipe.inputs[input_id] * GameState.get_price(input_id)

	return roundi(profit) - Factories.get_staff_cost(recipe)


# Per hour of time out in the belt, the only time factories work. Compares fast and slow recipes.
func _get_profit_per_hour(recipe: FactoryRecipe) -> int:
	return roundi(_get_profit_per_cycle(recipe) * 3600.0 / maxf(recipe.cycle_time, 1.0))


static func _format_profit(amount: int) -> String:
	return ("+" if amount > 0 else "") + HubStyle.format_credits(amount)


func _make_cells(texts: Array, is_heading: bool = false) -> HBoxContainer:
	var cells := HBoxContainer.new()
	cells.add_theme_constant_override(&"separation", 8)

	for i in texts.size():
		var cell: Label

		if is_heading:
			cell = HubStyle.caption(texts[i])
		elif i >= FIRST_FIGURE_COLUMN:
			cell = HubStyle.figure(texts[i], HubStyle.SMALL_SIZE)
		else:
			cell = HubStyle.label(texts[i], HubStyle.SMALL_SIZE, HubStyle.TEXT if i == 0 else HubStyle.MUTED)

		if i >= FIRST_FIGURE_COLUMN:
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

		cell.custom_minimum_size.x = RECIPE_COLUMNS[i]
		cell.clip_text = true
		cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cell.tooltip_text = texts[i] if i == 1 and not is_heading else ""
		cell.mouse_filter = Control.MOUSE_FILTER_PASS if i == 1 else Control.MOUSE_FILTER_IGNORE
		cells.add_child(cell)

	return cells


static func _format_time(seconds: float) -> String:
	if seconds < 60.0:
		return "%d s" % roundi(seconds)

	return "%d min" % roundi(seconds / 60.0)


static func _tone_color(tone: Factories.Tone) -> Color:
	match tone:
		Factories.Tone.GOOD:
			return HubStyle.GOOD
		Factories.Tone.WARN:
			return HubStyle.WARN
		Factories.Tone.BAD:
			return HubStyle.BAD

	return HubStyle.DIM


# --- Buttons


func _on_lease() -> void:
	GameState.lease_factory()


func _on_pick(index: int, recipe_id: StringName) -> void:
	_pending[index] = recipe_id
	refresh.call_deferred() # Not while the button that was pressed is still handling its click


func _on_apply(index: int) -> void:
	var factory := GameState.factories.list[index]

	if GameState.change_factory_recipe(factory, _pending[index]):
		_pending.erase(index)

class_name Factories
extends RefCounted

# The factories the player leases at the station (the fabrication deck), and their rules:
# - They only work while the player is out in the belt: GameState calls advance() with the run's
#   time, and nothing moves at the station or while the game is paused.
# - A cycle starts when the bay holds all of the recipe's inputs and the player can pay its staff.
#   Both are taken at the start; the product lands in the bay at the end. Without inputs or money
#   the factory waits (STARVED, NO_FUNDS) and tries again every frame.
# - Changing a factory's recipe costs a fee (GameState) and a retooling time with no output. The
#   first recipe of a new factory is free and needs no retooling. A cycle under way when the recipe
#   changes is lost, but its inputs go back to the bay.
# - The bay is GameState.storage. Rock (any of CellMaterials.ROCKS) only gets there when keeps_rock
#   is on: kept rock then docks as rock instead of traces of its asteroid's ore (OreBinRoom).
# run_log gathers what happened during the current run, for the run report.

enum Tone { DIM, GOOD, WARN, BAD } # How a status reads: the hub and the ship menu each have their colours

const ECONOMY: EconomyConfig = preload("res://Economy/economy.tres")
const DUST: float = 0.001

var list: Array[Factory] = []
var keeps_rock: bool = false
var run_log: Dictionary = {} # { produced: { product id: units }, events: [{ minute, text }], wages }

var _run_time: float = 0.0


func begin_run() -> void:
	_run_time = 0.0
	run_log = { "produced": {}, "events": [], "wages": 0 }


# --- Recipes and prices


static func get_recipe(recipe_id: StringName) -> FactoryRecipe:
	for recipe in ECONOMY.factory_recipes:
		if recipe.id == recipe_id:
			return recipe

	return null


func get_factory_recipe(factory: Factory) -> FactoryRecipe:
	return get_recipe(factory.recipe_id)


# What the factory at `index` (0 for the first) costs to lease. Each one costs more than the last.
static func get_lease_price(index: int) -> int:
	var price := ECONOMY.first_factory_price * pow(ECONOMY.factory_price_multiplier, index)
	return roundi(price / 100.0) * 100


func get_next_lease_price() -> int:
	return get_lease_price(list.size())


func can_lease_more() -> bool:
	return list.size() < ECONOMY.max_factories


static func get_switch_fee() -> int:
	return roundi(ECONOMY.first_factory_price * ECONOMY.recipe_switch_fee_ratio)


static func get_staff_cost(recipe: FactoryRecipe) -> int:
	return recipe.get_staff_cost(ECONOMY.staff_wage_per_hour)


# Free for a factory that has no recipe yet.
func get_change_fee(factory: Factory) -> int:
	return 0 if factory.recipe_id.is_empty() else get_switch_fee()


func lease() -> Factory:
	var factory := Factory.new()
	list.append(factory)
	return factory


func change_recipe(factory: Factory, recipe_id: StringName, storage: Dictionary[int, float]) -> void:
	var old := get_factory_recipe(factory)

	if factory.in_cycle and old != null:
		for input_id in old.inputs:
			var back_id: int = CellMaterials.Id.SOFT_ROCK if CellMaterials.is_rock(input_id) else input_id
			storage[back_id] = storage.get(back_id, 0.0) + old.inputs[input_id]

	factory.retool_left = 0.0 if factory.recipe_id.is_empty() else ECONOMY.factory_retool_time
	factory.recipe_id = recipe_id
	factory.progress = 0.0
	factory.in_cycle = false
	factory.status = Factory.Status.RETOOLING if factory.retool_left > 0.0 else Factory.Status.IDLE
	factory.missing_id = -1


# --- The bay


# Units of an input in the bay. Rock counts every kind of rock.
static func count_input(storage: Dictionary[int, float], input_id: int) -> float:
	if not CellMaterials.is_rock(input_id):
		return storage.get(input_id, 0.0)

	var total := 0.0

	for rock_id in CellMaterials.ROCKS:
		total += storage.get(rock_id, 0.0)

	return total


static func _take(storage: Dictionary[int, float], input_id: int, amount: float) -> void:
	var ids: Array[int] = [input_id]

	if CellMaterials.is_rock(input_id):
		ids = CellMaterials.ROCKS

	for id in ids:
		var taken := minf(amount, storage.get(id, 0.0))

		if taken <= 0.0:
			continue

		storage[id] -= taken
		amount -= taken

		if storage[id] <= DUST:
			storage.erase(id)

		if amount <= DUST:
			return


# The input the recipe is short of in the bay, or -1 if it has everything for a cycle.
static func get_missing_input(recipe: FactoryRecipe, storage: Dictionary[int, float]) -> int:
	for input_id in recipe.inputs:
		if count_input(storage, input_id) + DUST < recipe.inputs[input_id]:
			return input_id

	return -1


# How many cycles the bay holds the inputs for, for one factory alone.
static func get_cycles_in_bay(recipe: FactoryRecipe, storage: Dictionary[int, float]) -> int:
	var cycles := -1

	for input_id in recipe.inputs:
		var enough := floori((count_input(storage, input_id) + DUST) / recipe.inputs[input_id])
		cycles = enough if cycles < 0 else mini(cycles, enough)

	return maxi(cycles, 0)


# { text, tone } for a factory's state. `is_live`: during a run, when cycles are under way. At the
# station nothing runs, so it says whether the factory is ready for the next run.
func describe(factory: Factory, storage: Dictionary[int, float], credits: int, is_live: bool) -> Dictionary:
	var recipe := get_factory_recipe(factory)

	if recipe == null:
		return { "text": "No recipe", "tone": Tone.DIM }

	if factory.retool_left > 0.0:
		var seconds := ceili(factory.retool_left)
		return { "text": "Retooling · %d:%02d of belt time left" % [floori(seconds / 60.0), seconds % 60], "tone": Tone.WARN }

	if is_live and factory.in_cycle:
		return { "text": "Running · %d%%" % floori(factory.progress / recipe.cycle_time * 100.0), "tone": Tone.GOOD }

	var missing := get_missing_input(recipe, storage)

	if missing >= 0:
		return { "text": "Out of %s" % FactoryRecipe.get_input_name(missing).to_lower(), "tone": Tone.BAD }

	if credits < get_staff_cost(recipe):
		return { "text": "Can't pay its staff", "tone": Tone.BAD }

	var cycles := get_cycles_in_bay(recipe, storage)
	var minutes := roundi(cycles * recipe.cycle_time / 60.0)
	return { "text": "Ready · inputs for %d cycle%s, %d min" % [cycles, "" if cycles == 1 else "s", minutes], "tone": Tone.GOOD }


# Minutes of time in the belt before the bay runs out of this input, at the rate the factories
# with a recipe use it. INF if none of them use it.
func get_minutes_left(storage: Dictionary[int, float], input_id: int) -> float:
	var per_second := 0.0

	for factory in list:
		var recipe := get_factory_recipe(factory)

		if recipe != null and recipe.inputs.has(input_id):
			per_second += recipe.inputs[input_id] / recipe.cycle_time

	if per_second <= 0.0:
		return INF

	return count_input(storage, input_id) / per_second / 60.0


# Inputs any factory uses: "Sell everything" at the exchange leaves them in the bay.
func get_inputs_in_use() -> Array[int]:
	var used: Array[int] = []

	for factory in list:
		var recipe := get_factory_recipe(factory)

		if recipe == null:
			continue

		for input_id in recipe.inputs:
			var ids: Array[int] = [input_id]

			if CellMaterials.is_rock(input_id):
				ids = CellMaterials.ROCKS

			for id in ids:
				if not used.has(id):
					used.append(id)

	return used


# --- Running


# `seconds` of time in the belt went by. Takes inputs from `storage` and puts products in it.
# `credits`: what the player has, to pay the staff with. Returns { wages, messages }: the credits
# to charge, and lines for the cockpit terminal.
func advance(seconds: float, storage: Dictionary[int, float], credits: int) -> Dictionary:
	_run_time += seconds
	var wages := 0
	var messages: Array[String] = []

	for i in list.size():
		var factory := list[i]
		var recipe := get_factory_recipe(factory)

		if recipe == null:
			factory.status = Factory.Status.IDLE
			continue

		var left := seconds

		while left > 0.0:
			if factory.retool_left > 0.0:
				var retooling := minf(left, factory.retool_left)
				factory.retool_left -= retooling
				left -= retooling
				factory.status = Factory.Status.RETOOLING
				continue

			if not factory.in_cycle:
				var cost := get_staff_cost(recipe)
				var missing := get_missing_input(recipe, storage)
				var was := factory.status

				if missing >= 0:
					factory.status = Factory.Status.STARVED
					factory.missing_id = missing

					if was != Factory.Status.STARVED:
						messages.append(_log_event("Factory %d: out of %s" % [i + 1, FactoryRecipe.get_input_name(missing).to_lower()]))

					break

				if credits - wages < cost:
					factory.status = Factory.Status.NO_FUNDS

					if was != Factory.Status.NO_FUNDS:
						messages.append(_log_event("Factory %d: can't pay its staff" % [i + 1]))

					break

				for input_id in recipe.inputs:
					_take(storage, input_id, recipe.inputs[input_id])

				wages += cost
				factory.in_cycle = true
				factory.progress = 0.0
				factory.missing_id = -1

			factory.status = Factory.Status.RUNNING
			var working := minf(left, recipe.cycle_time - factory.progress)
			factory.progress += working
			left -= working

			if factory.progress >= recipe.cycle_time - DUST:
				factory.in_cycle = false
				factory.progress = 0.0
				storage[recipe.output_id] = storage.get(recipe.output_id, 0.0) + recipe.output_amount
				var produced: Dictionary = run_log.get("produced", {})
				produced[recipe.output_id] = produced.get(recipe.output_id, 0) + recipe.output_amount
				run_log["produced"] = produced

	if wages > 0:
		run_log["wages"] = run_log.get("wages", 0) + wages

	return { "wages": wages, "messages": messages }


func _log_event(text: String) -> String:
	var events: Array = run_log.get("events", [])
	events.append({ "minute": floori(_run_time / 60.0), "text": text })
	run_log["events"] = events
	return text


# --- Saving


func to_dict() -> Dictionary:
	return {
		"list": list.map(func(factory: Factory) -> Dictionary: return factory.to_dict()),
		"keeps_rock": keeps_rock,
	}


static func from_dict(data: Dictionary) -> Factories:
	var factories := Factories.new()
	factories.keeps_rock = bool(data.get("keeps_rock", false))

	for factory_data in data.get("list", []):
		var factory := Factory.from_dict(factory_data)

		if not factory.recipe_id.is_empty() and get_recipe(factory.recipe_id) == null:
			factory.recipe_id = &"" # A recipe that was removed from the game

		factories.list.append(factory)

	return factories

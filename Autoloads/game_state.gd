extends Node

# Everything that outlives a scene: money, ore stored at the station, market prices, the ship's
# loadout and spare modules, the run in progress and the ship's condition between runs.
# Autoload "GameState".
#
# Flow: the hub (Hub/hub.tscn) calls start_run(), which pays the fees and loads the field
# (main.tscn). There, RunLink reports back with end_run_docked() or end_run_lost(), which bring the
# player back to the hub with a run report.
# Saved each time the player gets back to the station and after each purchase. Never during a run:
# start_run() saves just before paying, and that save stays on disk until the run ends. A run left
# before docking (the pause menu's quit buttons, or the game closed or crashing) is cancelled:
# cancel_run() puts the game back as it was before undocking, fees and refit refunded, and a
# launch after a crash finds that same save.
#
# Saves live in berths: BERTH_COUNT folders (user://saves/berth_1 ... , user://demo_saves for the
# demo), each with the save (save.json), the save before it (save.json.bak, read if the save is
# unreadable) and the fields of its beacons (fields/, FieldChanges). `berth` is the one loaded:
# -1 before the player picks one on the main menu, and then nothing is written. At launch, the
# berth saved last is loaded, so scenes run on their own from the editor still have a game.
# A save from before berths (user://save.json and user://fields) moves into berth 1.
#
# Beacons (BeaconRecord) mark spots the player can drop back to: up to MAX_BEACONS at a time, each
# pointing at the field it was dropped in. What the player changed in those fields is saved apart
# (FieldChanges), and forgotten once no beacon points at the field any more.
#
# Prices live in `market` (Economy/market.gd): random drift, hidden surges and slumps, the player's
# own sales, and the price history. They move once per run, when the player gets back, and don't
# move while the player is out, so they can plan around them.
#
# The office (Hub/Office): debt on a credit line (interest added at each undock), the market
# newsletter (Newsletter), the cartography level (sharper drop map) and prospectors' tips
# (Prospecting).
#
# Factories (Economy/Factories): leased at the fabrication deck from guild rank II. They work from
# the station bay (storage) only while a run is under way and the game isn't paused: _process
# advances them, pays their staff and sends their messages to the cockpit (factory_message).

signal credits_changed
signal storage_changed
signal prices_changed
signal loadout_changed
signal guild_changed
signal office_changed
signal field_notes_unlocked # New notes were added to new_notes
signal factories_changed
signal factory_message(text: String) # For the cockpit terminal: a factory ran out of something
signal radio_message(text: String) # For the cockpit terminal: a line said over the comms (CommsChannel)
signal sale_made # Something was sold at the exchange (HubGuide)

const FRESH_ENCOUNTER_RUNS: int = 3 # A new career's runs since each encounter: a small chance from the start
const ECONOMY: EconomyConfig = preload("res://Economy/economy.tres")
const OLD_SAVE_PATH: String = "user://save.json" # Before berths. Moved into berth 1
const OLD_DEMO_SAVE_PATH: String = "user://demo_save.json"
const OLD_FIELDS_FOLDER: String = "user://fields"
const SAVES_FOLDER: String = "user://saves"
const DEMO_SAVES_FOLDER: String = "user://demo_saves" # The demo never reads or writes the full game's saves
const SAVE_FILE: String = "save.json"
const BACKUP_SUFFIX: String = ".bak"
const BERTH_COUNT: int = 6
const MAX_SAVE_NAME_LENGTH: int = 24
const SAVE_VERSION: int = 5 # 3: ore bins and grinder triage. 4: several ships. 5: gyro room, trim computer no longer sold. Older saves start a new game
const HUB_SCENE: String = "res://Hub/hub.tscn"
const TITLE_SCENE: String = "res://UI/MainMenu/main_menu.tscn"
const FIELD_SCENE: String = "res://main.tscn"
const SHAKEDOWN_LESSON: String = "lesson.shakedown" # tutorial_seen id of the first run's lesson
const DEMO_COMPLETE_ID: String = "demo.complete" # tutorial_seen id of the demo's "thanks for playing" panel (DemoCompletePanel)
const SHAKEDOWN_HULL: StringName = &"commuter"
const SHAKEDOWN_RUN_SEED: int = 7301 # The shakedown's belt: the same every time
const SHAKEDOWN_WORLD_SEED: int = 7302 # Its rocks
const SHAKEDOWN_DROP_KM := Vector2(4.0, 0.0) # Shallow: cheap rock, few surprises
const DUST: float = 0.001 # Units below this count as none
const MAX_BEACONS: int = 5
const ROOM_CELL_AREA: float = 16.0 # px² per unit of room equipment: one wreck cell (Asteroid.cell_size², 4 px)
const DISASSEMBLY_METALS: Dictionary[int, float] = { CellMaterials.Id.IRON: 0.5, CellMaterials.Id.COBALT: 0.35, CellMaterials.Id.GOLD: 0.15 } # Share of the metal half of a disassembly
# What a module the mechanic doesn't price is worth (a trim computer, a hull's built-in tool), for
# salvage and resale. Rooms: for a slot of ECONOMY.room_reference_area.
const UNPRICED_VALUES: Dictionary[int, int] = { ModuleCatalog.Kind.ROOM: 5000, ModuleCatalog.Kind.HARDPOINT: 9000, ModuleCatalog.Kind.SOFT_POINT: 1500, ModuleCatalog.Kind.COMPUTER: 3000, ModuleCatalog.Kind.GRINDER: 1500 }

var credits: int = 0
var storage: Dictionary[int, float] = {} # CellMaterials.Id -> units at the station
var gems: Array[Vector2i] = [] # The station's specimen locker: x = gem id (CellMaterials.GEMS), y = the stone's gem cells
var salvaged: Array[Dictionary] = [] # The salvage locker: whole wreck thrusters (no refit system yet). See the "Salvage locker" section
var market := Market.create() # Prices and their history. Saved under "market"
var run_count: int = 0

# The player's ships, and the one they fly. Modules taken off go to `spares`, shared by all ships.
# Rooms go to `room_equipment` instead: units of equipment per room type (see "Spares" below).
var ships: Array[ShipLoadout] = []
var active_ship: int = 0
var spares: Dictionary[String, Array] = {} # "kind:type" (see _spare_key) -> the condition of each spare (0..1), best first
var room_equipment: Dictionary[int, Dictionary] = {} # Room.Type -> { "units": int, "condition": float }
var guild := Guild.new() # Contracts. Saved under "guild"; saves without it get a fresh board
var beacons: Array[BeaconRecord] = [] # Active beacons, oldest first
var beacon_count: int = 0 # Beacons ever kept: gives ids and default names ("Spot 7")
var debt: int = 0 # Owed on the credit line
var chart_level: int = 0 # Cartography upgrades bought (0 to ECONOMY.chart_prices.size() - 1)
var chart_committed: Dictionary[int, float] = {} # CellMaterials.Id -> units taken out of storage and set aside for the next chart upgrade. The exchange can't sell them
var newsletter := Newsletter.new()
var prospecting := Prospecting.create()
var sold: Dictionary[int, float] = {} # CellMaterials.Id -> units ever sold or delivered (gem cells for gems). Unlocks the field notes (OreTraits)
var new_notes: Array[Vector2i] = [] # Notes unlocked and not shown yet: x = ore id, y = note index. Not saved
var factories := Factories.new() # Saved under "factories"
var encounter_runs: Dictionary[StringName, int] = {} # Encounter kind -> runs since it was last met (EncounterDirector). Missing: FRESH_ENCOUNTER_RUNS
var tutorial_seen: Dictionary[String, bool] = {} # Lessons, tips and station cards already shown (see the "Tutorial" section). Saved under "tutorial"
var acquired: Dictionary[String, bool] = {} # Everything the player has owned once: "hull:<id>" and modules by _spare_key. See the "Demo" section. Saved under "acquired"
var is_shakedown: bool = false # The run under way is the shakedown (start_shakedown). Not saved
var shakedown_facts: Dictionary = {} # What the player did in the shakedown (TutorialDirector), kept over a respawn. Not saved
var run_abandoned: bool = false # The player just quit a run (cancel_run): the station says what that cost, once. Not saved

var loadout: ShipLoadout:
	get:
		return ships[active_ship]

# The active ship's condition between runs, kept on its ShipLoadout. What's missing is bought back
# on the undock screen.
var fuel_missing: float:
	get:
		return loadout.fuel_missing
	set(value):
		loadout.fuel_missing = value
var ammo_missing: int:
	get:
		return loadout.ammo_missing
	set(value):
		loadout.ammo_missing = value
var hull_ratio: float:
	get:
		return loadout.hull_ratio
	set(value):
		loadout.hull_ratio = value

# The run in progress. A run started from the field scene alone (F6) is a test run: not active.
var is_run_active: bool = false
var run_drop: DropQuote # Where the mothership dropped the player, and what it cost
var run_seed: int = 0 # The run's belt: route, richness and rocks
var run_beacon: BeaconRecord # The beacon the run went to. Null for a drop on the map
var run_field_seed: int = 0 # World seed of the field the player is in. Set by RunLink
var run_insurance_index: int = 0
var run_fees: int = 0 # Paid at undock: drop fee, premium, refit
var _pre_undock_save: Dictionary = {} # The game just before the run's fees, as save data. cancel_run() goes back to it
var _pending_field_erasures: Array[int] = [] # Fields whose last beacon went during the run: forgotten once the run ends, kept if it's cancelled

# Shown once by the hub when the player arrives, then cleared. Not saved.
var last_report: Dictionary = {}

var berth: int = -1 # The berth loaded (0 to BERTH_COUNT - 1). -1: none, nothing is saved
var save_name: String = ""
var play_time: float = 0.0 # s played in this save, title screen and pauses not counted

var _hull_layouts: Dictionary[StringName, Dictionary] = {}
var _delivered_ships: Dictionary[StringName, ShipLoadout] = {} # Each hull as the shipyard delivers it, see _get_delivered_ship()
var _route: BeltRoute # The next run's, cached: see get_next_route()
var _route_seed: int = 0
var _saves_folder: String = SAVES_FOLDER # Or DEMO_SAVES_FOLDER. Set in _ready, from the edition
var _save_path: String = "" # The loaded berth's save. Empty: no berth


func _ready() -> void:
	Edition.add_watermark(get_tree().root)
	_saves_folder = DEMO_SAVES_FOLDER if Edition.is_demo() else SAVES_FOLDER
	_move_old_save()
	var latest := get_latest_berth()

	if latest < 0 or not load_berth(latest):
		_use_berth(-1)
		new_game() # In memory only: nothing is saved without a berth


# Factories only work while the player is out in the belt. The tree pauses with the pause menu
# and the ship menu, and this node with it.
func _process(delta: float) -> void:
	if berth >= 0 and _is_in_game():
		play_time += delta

	if not is_run_active or factories.list.is_empty():
		return

	var result := factories.advance(delta, storage, credits)

	if result.wages > 0:
		charge(result.wages)

	for text: String in result.messages:
		factory_message.emit(text)


func new_game() -> void:
	credits = ECONOMY.starting_credits
	storage.clear()
	gems.clear()
	salvaged.clear()
	market = Market.create()
	run_count = 0
	ships = [make_ship(ECONOMY.starting_hull, true)]
	active_ship = 0
	spares.clear()
	room_equipment.clear()
	acquired.clear()
	_note_owned()
	encounter_runs.clear()
	tutorial_seen.clear()
	is_shakedown = false
	shakedown_facts = {}
	run_abandoned = false
	guild = Guild.new()
	guild.refresh_offers(get_guild_rank())
	beacons.clear()
	beacon_count = 0
	debt = 0
	chart_level = 0
	chart_committed.clear()
	newsletter = Newsletter.new()
	sold.clear()
	new_notes.clear()
	prospecting = Prospecting.create()
	prospecting.refresh(run_count)
	factories = Factories.new()
	FieldChanges.erase_all()
	is_run_active = false
	save_game()
	credits_changed.emit()
	storage_changed.emit()
	prices_changed.emit()
	loadout_changed.emit()
	office_changed.emit()
	factories_changed.emit()


# --- Money


func can_afford(amount: int) -> bool:
	return credits >= amount


# Takes the money even if the player can't afford it: a pickup must always be possible.
# Credits can go below zero, and the next sale pays the debt back first.
func charge(amount: int) -> void:
	credits -= amount
	credits_changed.emit()


func earn(amount: int) -> void:
	credits += amount
	credits_changed.emit()



# --- Encounters (EncounterDirector)


# Runs since this kind was last met. A new career starts at FRESH_ENCOUNTER_RUNS.
func get_encounter_runs(kind: StringName) -> int:
	return encounter_runs.get(kind, FRESH_ENCOUNTER_RUNS)


# A kind was just met: no chance of it on the next run.
func reset_encounter_runs(kind: StringName) -> void:
	encounter_runs[kind] = 0


# One more run went by without meeting this kind.
func count_encounter_run(kind: StringName) -> void:
	encounter_runs[kind] = get_encounter_runs(kind) + 1


# --- Market


func get_base_price(ore_id: int) -> float:
	return CellMaterials.get_material(ore_id).value


func get_price_factor(ore_id: int) -> float:
	return market.get_factor(ore_id)


# Prices at the end of each past run, in credits per unit, oldest first. The last one is today's.
func get_price_history(ore_id: int) -> Array[float]:
	var base := get_base_price(ore_id)
	var prices: Array[float] = []

	for factor in market.get_history(ore_id):
		prices.append(base * factor)

	return prices


func get_previous_price(ore_id: int) -> float:
	return get_base_price(ore_id) * market.get_previous_factor(ore_id)


func get_price(ore_id: int) -> float:
	return get_base_price(ore_id) * get_price_factor(ore_id)


func get_stored(ore_id: int) -> float:
	return storage.get(ore_id, 0.0)


func get_storage_value() -> int:
	var total := 0

	for ore_id in storage:
		total += get_sale_quote(ore_id, storage[ore_id]).revenue

	for stone in gems:
		total += get_gem_quote(stone.x, stone.y)

	for module in salvaged:
		total += get_locker_quote(module)

	return total


# What selling `units` would pay. Accounts for the price sliding down during the sale itself.
func get_sale_quote(ore_id: int, units: float) -> Dictionary:
	return market.get_sale_quote(ore_id, units)


# Returns the credits earned.
func sell(ore_id: int, units: float) -> int:
	units = minf(units, get_stored(ore_id))

	if units <= DUST:
		return 0

	var revenue := market.sell(ore_id, units)
	storage[ore_id] -= units
	record_sale(ore_id, units)
	Feedback.log_event("sold", "%.0f u of %s for %d cr" % [units, _material_name(ore_id), revenue])

	if storage[ore_id] <= DUST:
		storage.erase(ore_id)

	earn(revenue)
	save_game()
	storage_changed.emit()
	prices_changed.emit()
	sale_made.emit()
	return revenue


# Leaves the inputs of the factories' recipes in the bay, and rock (the exchange doesn't buy it).
func sell_all() -> int:
	var total := 0

	for ore_id in _get_sell_all_ids():
		total += sell(ore_id, storage[ore_id])

	for gem_id in CellMaterials.GEMS:
		total += sell_gems(gem_id)

	return total


# What sell_all() would pay.
func get_sell_all_value() -> int:
	var total := 0

	for ore_id in _get_sell_all_ids():
		total += get_sale_quote(ore_id, storage[ore_id]).revenue

	for gem_id in CellMaterials.GEMS:
		total += get_gems_quote(gem_id)

	return total


func _get_sell_all_ids() -> Array[int]:
	var ids: Array[int] = []
	var kept := factories.get_inputs_in_use()

	for ore_id in storage:
		if CellMaterials.EXCHANGE.has(ore_id) and not kept.has(ore_id):
			ids.append(ore_id)

	return ids


# --- Gems: sold one stone at a time, whole (Market.get_gem_quote)


func get_gem_quote(gem_id: int, cells: int) -> int:
	return market.get_gem_quote(gem_id, cells).revenue


func count_gems(gem_id: int) -> int:
	return gems.filter(func(stone: Vector2i) -> bool: return stone.x == gem_id).size()


# What the stones of this gem in the locker are worth at today's price: all of them, or the `count`
# biggest. Selling them pays a bit less: each sale nudges the price down for the next one.
func get_gems_quote(gem_id: int, count: int = -1) -> int:
	var total := 0
	var stones := _get_stones_biggest_first(gem_id)

	if count >= 0:
		stones = stones.slice(0, count)

	for stone in stones:
		total += get_gem_quote(stone.x, stone.y)

	return total


# Sells the stones of this gem, biggest first: all of them, or the `count` biggest. Returns the credits.
func sell_gems(gem_id: int, count: int = -1) -> int:
	var stones := _get_stones_biggest_first(gem_id)

	if count >= 0:
		stones = stones.slice(0, count)

	if stones.is_empty():
		return 0

	var total := 0

	for stone in stones:
		total += market.sell_gem(stone.x, stone.y)
		gems.erase(stone)
		record_sale(stone.x, stone.y)

	Feedback.log_event("sold", "%d %s stone(s) for %d cr" % [stones.size(), _material_name(gem_id), total])
	earn(total)
	save_game()
	storage_changed.emit()
	prices_changed.emit()
	sale_made.emit()
	return total


func _get_stones_biggest_first(gem_id: int) -> Array[Vector2i]:
	var stones: Array[Vector2i] = []
	stones.assign(gems.filter(func(stone: Vector2i) -> bool: return stone.x == gem_id))
	stones.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y)
	return stones


# --- Salvage locker: wreck modules brought home that can't be fitted: whole thrusters (no refit
# system yet: they sell well, whole). Modules with cells missing never come here: they're taken
# apart for their parts at docking (_receive_salvaged_modules). Saves from before that may still
# hold some: _apply_save_data takes them apart too. Each entry:
# { name, hull, kind, type, condition, complete, value, parts: CellMaterials.Id -> units }.
# value: a whole thruster's price (its share of its hull's set), before its condition. parts: what
# the module's salvage and plating are worth as parts. See WreckSalvage.extract_modules.
# Sold at the exchange (get_locker_quote) or taken apart at the mechanic (disassemble_locker_item).


# A whole thruster: its price × its condition. Anything else: its parts, sold today.
func get_locker_quote(entry: Dictionary) -> int:
	if is_locker_whole(entry):
		return roundi(float(entry.get("value", 0.0)) * float(entry.get("condition", 1.0)))

	return get_module_parts_quote(entry)


# About what a wreck module brought home is worth (WreckSalvage.list_modules entry): a whole module
# at its resale price, a whole thruster at its price, a broken one for its parts. For readouts.
func get_salvaged_module_quote(module: Dictionary) -> int:
	var kind := int(module.get("kind", -1))
	var condition := float(module.get("condition", 1.0))

	if not bool(module.get("complete", false)) or kind < 0:
		return get_module_parts_quote(module)

	if ModuleCatalog.is_thruster_kind(kind):
		return roundi(float(module.get("value", 0.0)) * condition)

	if kind == ModuleCatalog.Kind.ROOM:
		return roundi(int(module.get("units", 0)) * get_room_unit_price(int(module.type)) * ECONOMY.sell_back_rate * condition)

	return get_module_sell_price(kind, int(module.type), 0, condition)


func is_locker_whole(entry: Dictionary) -> bool:
	return bool(entry.get("complete", false)) and float(entry.get("value", 0.0)) > 0.0


# What selling its parts right away would pay.
func get_module_parts_quote(module: Dictionary) -> int:
	var total := 0
	var parts: Dictionary = module.get("parts", {})

	for id in parts:
		total += get_sale_quote(int(id), float(parts[id])).revenue

	return total


func sell_locker_item(index: int) -> int:
	if index < 0 or index >= salvaged.size():
		return 0

	var revenue := get_locker_quote(salvaged[index])
	var entry: Dictionary = salvaged.pop_at(index)
	Feedback.log_event("sold", "Salvaged %s for %d cr" % [entry.get("name", "module"), revenue])

	if not is_locker_whole(entry): # Sold as parts: the exchange sees the parts go through
		for id in entry.get("parts", {}):
			record_sale(int(id), float(entry.parts[id]))

	earn(revenue)
	save_game()
	storage_changed.emit()
	return revenue


# Taken apart at the mechanic: a whole thruster gives ores and parts (get_disassembly_yield), a
# broken module its own parts. Everything goes to the storage bay.
func disassemble_locker_item(index: int) -> void:
	if index < 0 or index >= salvaged.size():
		return

	var entry: Dictionary = salvaged.pop_at(index)
	Feedback.log_event("disassembled", "Salvaged %s" % entry.get("name", "module"))
	var parts: Dictionary = entry.get("parts", {})

	if is_locker_whole(entry):
		parts = get_disassembly_yield(int(entry.get("kind", ModuleCatalog.Kind.MAIN_THRUSTER)), float(entry.value) * float(entry.get("condition", 1.0)))

	_store_parts(parts)


# What the mechanic's disassembly would give for this locker entry.
func get_locker_disassembly(entry: Dictionary) -> Dictionary:
	if is_locker_whole(entry):
		return get_disassembly_yield(int(entry.get("kind", ModuleCatalog.Kind.MAIN_THRUSTER)), float(entry.value) * float(entry.get("condition", 1.0)))

	return entry.get("parts", {})


func _store_parts(parts: Dictionary) -> void:
	_add_parts_to_storage(parts)
	save_game()
	storage_changed.emit()
	loadout_changed.emit()


# --- Disassembly (the mechanic): a module turns into ores and salvage parts worth
# ECONOMY.disassembly_share of `credits` (what the module itself is worth), at base prices: half in
# the parts a wreck's module of that kind holds (WreckSalvage.PART_LOOT), half in metals.
# CellMaterials.Id -> units.
func get_disassembly_yield(kind: int, credits_worth: float) -> Dictionary[int, float]:
	var out: Dictionary[int, float] = {}
	var total := maxf(credits_worth, 0.0) * ECONOMY.disassembly_share

	if total <= 0.0:
		return out

	var loot: Dictionary = WreckSalvage.get_loot_for_kind(kind)
	var loot_weight := 0.0

	for id in loot:
		loot_weight += float(loot[id])

	for id in loot:
		var credits_share := total * 0.5 * float(loot[id]) / loot_weight
		out[int(id)] = out.get(int(id), 0.0) + credits_share / CellMaterials.get_material(int(id)).value

	for metal in DISASSEMBLY_METALS:
		var credits_share: float = total * 0.5 * DISASSEMBLY_METALS[metal]
		out[metal] = out.get(metal, 0.0) + credits_share / CellMaterials.get_material(metal).value

	return out


# What the parts would sell for today. For the mechanic's quotes.
func get_parts_quote(parts: Dictionary) -> int:
	return get_module_parts_quote({ "parts": parts })


func disassemble_spare(kind: ModuleCatalog.Kind, type: int, index: int) -> void:
	var list: Array = spares.get(_spare_key(kind, type), [])

	if index < 0 or index >= list.size():
		return

	var condition: float = list[index]
	Feedback.log_event("disassembled", "Spare %s (%d%%)" % [ModuleCatalog.get_type_name(kind, type), roundi(condition * 100.0)])
	_remove_spare_at(kind, type, index)
	_store_parts(get_disassembly_yield(kind, get_module_value(kind, type) * condition))


func get_spare_disassembly(kind: ModuleCatalog.Kind, type: int, condition: float) -> Dictionary[int, float]:
	return get_disassembly_yield(kind, get_module_value(kind, type) * condition)


# All the equipment of that room type.
func disassemble_equipment(type: int) -> void:
	var parts := get_equipment_disassembly(type)

	if not room_equipment.has(type):
		return

	room_equipment.erase(type)
	Feedback.log_event("disassembled", "Room equipment: %s" % ModuleCatalog.get_type_name(ModuleCatalog.Kind.ROOM, type))
	_store_parts(parts)


func get_equipment_disassembly(type: int) -> Dictionary[int, float]:
	var units := get_equipment_units(type)
	return get_disassembly_yield(ModuleCatalog.Kind.ROOM, units * get_room_unit_price(type) * get_equipment_condition(type))


func _advance_market() -> void:
	market.advance_run(run_count)
	prices_changed.emit()


# --- Ship services


func get_insured_value(plan: InsurancePlan) -> int:
	var value := get_hull().price

	if plan.covers_modules:
		value += get_fitted_value()

	return value


func get_premium(plan_index: int) -> int:
	var plan := ECONOMY.insurance_plans[plan_index]
	return roundi(get_insured_value(plan) * plan.premium_ratio)


func get_refit_cost() -> int:
	return ceili(fuel_missing * ECONOMY.fuel_price + ammo_missing * ECONOMY.ammo_price + get_beacons_missing() * ECONOMY.beacon_price + get_canisters_missing() * ECONOMY.canister_price + get_drones_missing() * ECONOMY.drone_price)


# Beacons to buy back. Never more than the racks fitted now hold: the mechanic may have swapped them.
func get_beacons_missing() -> int:
	return clampi(loadout.beacons_missing, 0, get_beacon_capacity())


# Cache chute canisters to buy back. Never more than the chutes fitted now hold.
func get_canisters_missing() -> int:
	return clampi(loadout.canisters_missing, 0, get_canister_capacity())


# Mules to buy back. Never more than the bays fitted now hold.
func get_drones_missing() -> int:
	return clampi(loadout.drones_missing, 0, get_drone_capacity())


func get_drone_capacity() -> int:
	var sizes: Array[Vector2] = get_hull_layout().room_sizes
	var total := 0

	for i in mini(loadout.rooms.size(), sizes.size()):
		if loadout.rooms[i] == Room.Type.MULE_BAY:
			total += MuleBayRoom.get_capacity_for(sizes[i])

	return total


func get_canister_capacity() -> int:
	var sizes: Array[Vector2] = get_hull_layout().room_sizes
	var total := 0

	for i in mini(loadout.rooms.size(), sizes.size()):
		if loadout.rooms[i] == Room.Type.CACHE_CHUTE:
			total += CacheChuteRoom.get_capacity_for(sizes[i])

	return total


func get_beacon_capacity() -> int:
	return loadout.soft_points.count(SoftPoint.Type.BEACON_RACK) * BeaconRack.CAPACITY


# The player pays up to the repair floor (the last run's insurance covers the rest), or to 100%.
# Worn cutter drones (the Lyre's) are rebuilt at the same time, always at the player's cost.
func get_repair_cost() -> int:
	return _get_hull_repair_cost(loadout)


# Same, for any of the player's ships.
func _get_hull_repair_cost(ship: ShipLoadout) -> int:
	var paid_to := minf(ship.repair_floor, 1.0)
	var hull_cost := ECONOMY.get_hull(ship.hull_id).price * maxf(paid_to - ship.hull_ratio, 0.0) * ECONOMY.repair_cost_ratio
	return ceili(hull_cost + get_cutter_wear_total(ship) * ECONOMY.cutter_repair_price)


# Sum of the cutter drones' wear: 1 = one drone fully worn. No ship given: the one the player flies.
func get_cutter_wear_total(ship: ShipLoadout = null) -> float:
	if ship == null:
		ship = loadout

	var total := 0.0

	for wear in ship.cutter_wear:
		total += wear

	return total


# Something for the mechanic to fix: the hull, or worn cutters.
func has_repairs() -> bool:
	return hull_ratio < 1.0 or get_cutter_wear_total() > 0.0


func needs_repair() -> bool:
	return hull_ratio < ECONOMY.repair_reminder_threshold


# Returns false if the player can't pay.
func repair_hull() -> bool:
	var cost := get_repair_cost()

	if not has_repairs() or not can_afford(cost):
		return false

	# Hull first: charge() emits credits_changed, and the screens refresh on it
	hull_ratio = 1.0
	loadout.repair_floor = 1.0
	loadout.cutter_wear.fill(0.0)
	Feedback.log_event("repaired", "Hull, %d cr" % cost)
	charge(cost)
	save_game()
	return true


# After a run: the run's insurance repairs the hull for free from its threshold up. Below it, the
# player will pay up to the threshold (get_repair_cost()). Returns the hull ratio after.
func _apply_insured_repairs(hull_left: float) -> float:
	var plan := ECONOMY.insurance_plans[run_insurance_index] if is_run_active else ECONOMY.insurance_plans[0]
	loadout.repair_floor = 1.0

	if not plan.covers_repairs or hull_left >= 1.0:
		return hull_left

	if hull_left >= plan.repairs_from:
		return 1.0

	loadout.repair_floor = plan.repairs_from
	return hull_left


func get_pickup_fee() -> int:
	if run_drop == null:
		return 0

	var fee: float = run_drop.fee * ECONOMY.pickup_fee_multiplier
	var hull := get_hull()

	if hull != null and hull.iff_pickup:
		fee *= 0.5

	return roundi(fee)


# --- Ship and modules


func get_hull() -> HullDefinition:
	return ECONOMY.get_hull(loadout.hull_id)


# Slot sizes and counts of a hull, read once from its scene.
func get_hull_layout(hull_id: StringName = &"") -> Dictionary:
	if hull_id == &"":
		hull_id = loadout.hull_id

	if not _hull_layouts.has(hull_id):
		var ship := ECONOMY.get_hull(hull_id).get_scene().instantiate()
		var sizes: Array[Vector2] = []
		var fixed: Array[bool] = []
		var openings: Array[bool] = []
		var starting_rooms: Array[int] = []
		starting_rooms.assign(ship.get_node("Rooms").starting_layout)

		for child in ship.get_node("Rooms").get_children():
			if child is RoomSlot:
				sizes.append((child as RoomSlot).size)
				fixed.append((child as RoomSlot).fixed)
				openings.append((child as RoomSlot).opening != RoomSlot.Opening.NONE)

		var hardpoints: ShipHardpoints = ship.get_node("Hardpoints")
		var soft_points: ShipSoftPoints = ship.get_node("SoftPoints")
		var hardpoint_count := hardpoints.get_children().filter(func(n: Node) -> bool: return n is Node2D).size()
		var soft_point_count := soft_points.get_children().filter(func(n: Node) -> bool: return n is SoftPointMount).size()
		var starting_hardpoints: Array[int] = []
		starting_hardpoints.assign(hardpoints.starting_layout)
		var starting_soft_points: Array[int] = []
		starting_soft_points.assign(soft_points.starting_layout)
		var left_hardpoints := _get_left_hardpoint_flags(hardpoints)
		var hardpoint_names: Array[String] = []
		var soft_point_names: Array[String] = []
		var main_thruster_names: Array[String] = []
		var rcs_thruster_count := 0

		for child in hardpoints.get_children():
			if child is Node2D:
				hardpoint_names.append(String(child.name))

		for child in soft_points.get_children():
			if child is SoftPointMount:
				soft_point_names.append(String(child.name))

		var thrusters := ship.get_node_or_null("Thrusters")

		if thrusters != null:
			for child in thrusters.get_children():
				if child.has_method(&"is_main") and child.call(&"is_main"):
					main_thruster_names.append(String(child.name))
				elif child.has_method(&"is_main"):
					rcs_thruster_count += 1

		_hull_layouts[hull_id] = {
			"room_sizes": sizes,
			"fixed_rooms": fixed,
			"room_openings": openings,
			"starting_rooms": starting_rooms,
			"hardpoint_count": hardpoint_count,
			"soft_point_count": soft_point_count,
			"fixed_hardpoints": _get_fixed_flags(hardpoints.fixed_slots, hardpoint_count),
			"left_hardpoints": left_hardpoints, # Fired by LMB, see _get_left_hardpoint_flags()
			"hardpoint_names": hardpoint_names, # Node names, in slot order. Wrecks name their parts from them
			"soft_point_names": soft_point_names,
			"main_thruster_names": main_thruster_names,
			"rcs_thruster_count": rcs_thruster_count,
			"fixed_soft_points": _get_fixed_flags(soft_points.fixed_slots, soft_point_count),
			"starting_hardpoints": starting_hardpoints,
			"starting_soft_points": starting_soft_points,
			"built_in_fuel": (ship.get_node("Rooms") as ShipRooms).built_in_fuel_capacity,
			"main_thrust": _sum_stock_thrust(ship, true),
			"rcs_thrust": _sum_stock_thrust(ship, false),
		}
		ship.free()

	return _hull_layouts[hull_id]


# For each hardpoint slot: does LMB fire it? Same rule as ShipHardpoints._get_pair_slot(): in each
# pair, the slot on the ship's left (lower y). Lets the mechanic name the right button without a ship.
static func _get_left_hardpoint_flags(hardpoints: Node2D) -> Array[bool]:
	var slots: Array[Node2D] = []

	for child in hardpoints.get_children():
		if child is Node2D:
			slots.append(child)

	var flags: Array[bool] = []

	for i in slots.size():
		var other := i + 1 if i % 2 == 0 else i - 1

		if other >= slots.size():
			flags.append(i % 2 == 0)
			continue

		var is_first := i % 2 == 0
		var is_higher := slots[i].position.y < slots[other].position.y
		var is_level := is_equal_approx(slots[i].position.y, slots[other].position.y)
		flags.append(is_first if is_level else is_higher)

	return flags


# Total stock thrust of the hull's main engines (is_main) or of its RCS set. Prices thruster sets.
# Reads the nozzles by method, not as Thruster: naming that class here would make this autoload
# load the whole field (asteroids, materials) before the game starts.
static func _sum_stock_thrust(ship: Node, is_main: bool) -> float:
	var total := 0.0
	var group := ship.get_node_or_null("Thrusters")

	if group == null:
		return total

	for child in group.get_children():
		if child.has_method(&"get_base_thrust") and child.call(&"is_main") == is_main:
			total += child.call(&"get_base_thrust")

	return total


# One nozzle of a hull's set, for a thruster salvaged from a wreck of that hull: the set's price
# shared between its nozzles.
func get_nozzle_price(kind: ModuleCatalog.Kind, type: int, hull_id: StringName) -> int:
	var layout := get_hull_layout(hull_id)
	var count: int = layout.main_thruster_names.size() if kind == ModuleCatalog.Kind.MAIN_THRUSTER else layout.rcs_thruster_count
	return roundi(get_thruster_price(kind, type, hull_id) / float(maxi(count, 1)))


# A thruster set's price on a hull: its stock thrust × credits per thrust × the model's ratio.
func get_thruster_price(kind: ModuleCatalog.Kind, type: int, hull_id: StringName = &"") -> int:
	var layout := get_hull_layout(hull_id)
	var is_main := kind == ModuleCatalog.Kind.MAIN_THRUSTER
	var thrust: float = layout.main_thrust if is_main else layout.rcs_thrust
	var per_thrust := ECONOMY.main_thruster_price_per_thrust if is_main else ECONOMY.rcs_thruster_price_per_thrust
	return roundi(thrust * per_thrust * ThrusterModel.load_type(type).price_ratio)


# One flag per slot: true for the indices listed in fixed_slots.
static func _get_fixed_flags(fixed_slots: Array[int], count: int) -> Array[bool]:
	var flags: Array[bool] = []
	flags.resize(count)
	flags.fill(false)

	for index in fixed_slots:
		if index >= 0 and index < count:
			flags[index] = true

	return flags


# True if the slot holds a module that comes with the hull (the Commuter's computer, the Harvester's
# smelter, the Harrier's discombobulator): the mechanic can't swap it or sell it.
func is_slot_fixed(kind: ModuleCatalog.Kind, slot_index: int) -> bool:
	if kind == ModuleCatalog.Kind.COMPUTER:
		return get_hull().integrated_computer

	var fixed := _get_fixed_list(get_hull_layout(), kind)
	return slot_index < fixed.size() and fixed[slot_index]


static func _get_fixed_list(layout: Dictionary, kind: ModuleCatalog.Kind) -> Array[bool]:
	match kind:
		ModuleCatalog.Kind.ROOM:
			return layout.fixed_rooms
		ModuleCatalog.Kind.HARDPOINT:
			return layout.fixed_hardpoints
		ModuleCatalog.Kind.SOFT_POINT:
			return layout.fixed_soft_points

	return []


func get_slots(kind: ModuleCatalog.Kind) -> Array[int]:
	return _get_ship_slots(loadout, kind)


static func _get_ship_slots(ship: ShipLoadout, kind: ModuleCatalog.Kind) -> Array[int]:
	match kind:
		ModuleCatalog.Kind.ROOM:
			return ship.rooms
		ModuleCatalog.Kind.HARDPOINT:
			return ship.hardpoints
		ModuleCatalog.Kind.COMPUTER:
			return ship.computers
		ModuleCatalog.Kind.MAIN_THRUSTER:
			return ship.main_thrusters
		ModuleCatalog.Kind.RCS_THRUSTER:
			return ship.rcs_thrusters
		ModuleCatalog.Kind.GRINDER:
			return ship.grinders

	return ship.soft_points


# Room prices scale with the slot's area. slot_index is only used for rooms. hull_id: the hull the
# module sits on (rooms and thrusters depend on it), empty for the one the player flies.
func get_module_price(kind: ModuleCatalog.Kind, type: int, slot_index: int = 0, hull_id: StringName = &"") -> int:
	match kind:
		ModuleCatalog.Kind.ROOM:
			var size: Vector2 = get_hull_layout(hull_id).room_sizes[slot_index]
			return roundi(ECONOMY.room_prices.get(type, 0) * size.x * size.y / ECONOMY.room_reference_area)
		ModuleCatalog.Kind.HARDPOINT:
			return ECONOMY.hardpoint_prices.get(type, 0)
		ModuleCatalog.Kind.COMPUTER:
			return ECONOMY.computer_prices.get(type, 0)
		ModuleCatalog.Kind.MAIN_THRUSTER, ModuleCatalog.Kind.RCS_THRUSTER:
			return get_thruster_price(kind, type, hull_id)
		ModuleCatalog.Kind.GRINDER:
			return ECONOMY.grinder_prices.get(type, 0)

	return ECONOMY.soft_point_prices.get(type, 0)


# False for a room with a hatch (Room.NEEDS_OPENING) in a slot that isn't on the hull's edge.
func can_fit_in_slot(kind: ModuleCatalog.Kind, slot_index: int, type: int) -> bool:
	return get_fit_refusal(kind, slot_index, type).is_empty()


# Why the module can't go in that slot, for the mechanic's list. Empty: it fits.
func get_fit_refusal(kind: ModuleCatalog.Kind, slot_index: int, type: int) -> String:
	if type == ShipLoadout.EMPTY:
		return ""

	if kind == ModuleCatalog.Kind.ROOM and Room.needs_opening(type) and not get_hull_layout().room_openings[slot_index]:
		return "needs a slot on the hull's edge"

	return ""


# False for modules the mechanic doesn't sell: a computer with no price only comes built into a hull.
func is_for_sale(kind: ModuleCatalog.Kind, type: int) -> bool:
	if ModuleCatalog.NATIVE_ONLY.get(kind, []).has(type):
		return false

	if not Edition.allows_module(kind, type):
		return false

	if kind == ModuleCatalog.Kind.COMPUTER:
		return ECONOMY.computer_prices.has(type)

	if kind == ModuleCatalog.Kind.GRINDER:
		return ECONOMY.grinder_prices.has(type)

	return true


# The sell-back rate of what the module is worth (get_module_value), times its condition.
func get_module_sell_price(kind: ModuleCatalog.Kind, type: int, slot_index: int = 0, condition: float = 1.0) -> int:
	return roundi(get_module_value(kind, type, slot_index) * ECONOMY.sell_back_rate * clampf(condition, 0.0, 1.0))


# What a module is worth new: its price, or UNPRICED_VALUES for one the mechanic doesn't sell (a
# trim computer from a wreck). Rooms: for that slot of the hull (hull_id, empty for the current one).
func get_module_value(kind: ModuleCatalog.Kind, type: int, slot_index: int = 0, hull_id: StringName = &"") -> int:
	var price := get_module_price(kind, type, slot_index, hull_id)

	if price > 0 or ModuleCatalog.is_thruster_kind(kind):
		return price

	if kind == ModuleCatalog.Kind.ROOM:
		var size: Vector2 = get_hull_layout(hull_id).room_sizes[slot_index]
		return roundi(UNPRICED_VALUES[kind] * size.x * size.y / ECONOMY.room_reference_area)

	return UNPRICED_VALUES.get(kind, 0)


# --- Condition and repairs (ShipLoadout.conditions)


func get_condition(kind: ModuleCatalog.Kind, slot_index: int) -> float:
	return loadout.get_condition(kind, slot_index)


# The fitted modules the mechanic can repair: rooms, hardpoints, soft points, the computer.
const REPAIRED_KINDS: Array[int] = [ModuleCatalog.Kind.ROOM, ModuleCatalog.Kind.HARDPOINT, ModuleCatalog.Kind.SOFT_POINT, ModuleCatalog.Kind.COMPUTER]


# Bringing one fitted module back to full condition: the missing share of its value, times
# ECONOMY.module_repair_ratio.
func get_slot_repair_cost(kind: ModuleCatalog.Kind, slot_index: int) -> int:
	return _get_ship_slot_repair_cost(loadout, kind, slot_index)


# Same, for any of the player's ships.
func _get_ship_slot_repair_cost(ship: ShipLoadout, kind: ModuleCatalog.Kind, slot_index: int) -> int:
	var type: int = _get_ship_slots(ship, kind)[slot_index]

	if type == ShipLoadout.EMPTY:
		return 0

	var missing := 1.0 - ship.get_condition(kind, slot_index)
	return ceili(get_module_value(kind, type, slot_index, ship.hull_id) * missing * ECONOMY.module_repair_ratio) if missing > 0.001 else 0


func get_module_repair_cost() -> int:
	var total := 0

	for kind in REPAIRED_KINDS:
		for i in get_slots(kind).size():
			total += get_slot_repair_cost(kind, i)

	return total


func repair_modules() -> bool:
	var cost := get_module_repair_cost()

	if cost <= 0 or not can_afford(cost):
		return false

	Feedback.log_event("repaired", "Modules, %d cr" % cost)
	charge(cost)

	for kind in REPAIRED_KINDS:
		for i in get_slots(kind).size():
			loadout.set_condition(kind, i, 1.0)

	save_game()
	loadout_changed.emit()
	return true


# After a run: a module never comes back worse than it left (impacts don't wear modules any more),
# but a weld shop may have repaired it (ShipHardpoints, ShipSoftPoints).
func keep_better_condition(kind: ModuleCatalog.Kind, slot_index: int, ratio: float) -> void:
	if ratio > get_condition(kind, slot_index):
		loadout.set_condition(kind, slot_index, ratio)


# --- Room equipment: what a room is made of, counted in units (one per wreck cell, ROOM_CELL_AREA).
# A room of type T in a slot needs as many units of T equipment as the slot has cells
# (get_room_units). Taking a room out puts its units back in storage; fitting one takes them, and
# buys whatever is missing at get_room_unit_price. Salvaged rooms come home as equipment.
# Units of one type share one condition: an average, weighted by units.


func get_room_units(slot_index: int, hull_id: StringName = &"") -> int:
	var sizes: Array = get_hull_layout(hull_id).room_sizes

	if slot_index < 0 or slot_index >= sizes.size():
		return 0

	var size: Vector2 = sizes[slot_index]
	return maxi(roundi(size.x * size.y / ROOM_CELL_AREA), 1)


func get_room_unit_price(type: int) -> float:
	var price: float = ECONOMY.room_prices.get(type, 0)

	if price <= 0.0:
		price = UNPRICED_VALUES[ModuleCatalog.Kind.ROOM]

	return price * ROOM_CELL_AREA / ECONOMY.room_reference_area


func get_equipment_units(type: int) -> int:
	return int(room_equipment.get(type, {}).get("units", 0))


func get_equipment_condition(type: int) -> float:
	return float(room_equipment.get(type, {}).get("condition", 1.0))


func get_equipment_sell_price(type: int) -> int:
	return roundi(get_equipment_units(type) * get_room_unit_price(type) * ECONOMY.sell_back_rate * get_equipment_condition(type))


func add_equipment(type: int, units: int, condition: float) -> void:
	if units <= 0:
		return

	var have := get_equipment_units(type)
	var mixed := (have * get_equipment_condition(type) + units * clampf(condition, 0.0, 1.0)) / (have + units)
	room_equipment[type] = { "units": have + units, "condition": mixed }


# Takes up to `units` out of storage. Returns how many it took.
func _take_equipment(type: int, units: int) -> int:
	var have := get_equipment_units(type)
	var taken := mini(have, units)

	if taken <= 0:
		return 0

	if taken >= have:
		room_equipment.erase(type)
	else:
		room_equipment[type].units = have - taken

	return taken


func sell_equipment(type: int) -> void:
	var price := get_equipment_sell_price(type)

	if get_equipment_units(type) <= 0:
		return

	room_equipment.erase(type)
	earn(price)
	save_game()
	loadout_changed.emit()


func get_fitted_value() -> int:
	var total := 0

	for kind in ModuleCatalog.Kind.values():
		var slots := get_slots(kind)

		for i in slots.size():
			if slots[i] != ShipLoadout.EMPTY:
				total += get_module_price(kind, slots[i], i)

	return total


func get_spare_count(kind: ModuleCatalog.Kind, type: int) -> int:
	return spares.get(_spare_key(kind, type), []).size()


# Each spare's condition, best first.
func get_spare_conditions(kind: ModuleCatalog.Kind, type: int) -> Array:
	return spares.get(_spare_key(kind, type), [])


# What fit() would cost (negative: the player gets money back).
# Rooms: the units of equipment the slot needs (get_room_units), from storage first, the rest bought.
# The old room's units go back to storage.
# Thruster sets: the new one is bought for this slot, the old one is sold back.
# Other modules: taken from the spares (the best one) if there's one and use_spare, else bought.
# The old one goes to the spares.
func get_fit_cost(kind: ModuleCatalog.Kind, slot_index: int, type: int, use_spare: bool = true) -> int:
	var current: int = get_slots(kind)[slot_index]

	if current == type:
		return 0

	if kind == ModuleCatalog.Kind.ROOM:
		if type == ShipLoadout.EMPTY:
			return 0

		var missing := maxi(get_room_units(slot_index) - get_equipment_units(type), 0)
		return ceili(missing * get_room_unit_price(type))

	if ModuleCatalog.is_sold_back(kind):
		var cost := get_module_price(kind, type, slot_index) if type != ShipLoadout.EMPTY else 0

		if current != ShipLoadout.EMPTY:
			cost -= get_module_sell_price(kind, current, slot_index)

		return cost

	if type == ShipLoadout.EMPTY or use_spare and get_spare_count(kind, type) > 0:
		return 0

	return get_module_price(kind, type)


# The ballast's mass on a soft point mount: what the mechanic chose, or the default until then.
func get_ballast_mass(slot_index: int) -> float:
	return float(loadout.ballast_masses.get(slot_index, BallastPod.DEFAULT_MASS))


# Sets the mass of the ballast already fitted on a mount. Saved right away.
func set_ballast_mass(slot_index: int, ballast_mass: float) -> void:
	loadout.ballast_masses[slot_index] = ballast_mass
	save_game()
	loadout_changed.emit()


# Puts `type` in the slot (ShipLoadout.EMPTY clears it). Returns false if the player can't pay.
# `ballast_mass`: the weight of a ballast pod put on the mount (negative: the mount's current weight, or the default).
# `use_spare`: false buys a new one even with a spare in storage.
func fit(kind: ModuleCatalog.Kind, slot_index: int, type: int, ballast_mass: float = -1.0, use_spare: bool = true) -> bool:
	var slots := get_slots(kind)
	var current: int = slots[slot_index]

	if current == type:
		return true

	if type == ShipLoadout.EMPTY and ModuleCatalog.is_always_fitted(kind): # A ship always has a computer, a grinder and thrusters
		return false

	if is_slot_fixed(kind, slot_index) or not can_fit_in_slot(kind, slot_index, type):
		return false

	var cost := get_fit_cost(kind, slot_index, type, use_spare)

	if cost > 0 and not can_afford(cost):
		return false

	var removed_name := ModuleCatalog.get_type_name(kind, current) if current != ShipLoadout.EMPTY else "empty"
	var fitted_name := ModuleCatalog.get_type_name(kind, type) if type != ShipLoadout.EMPTY else "empty"
	Feedback.log_event("fitted", "%s slot %d: %s -> %s, %d cr" % [ModuleCatalog.Kind.keys()[kind], slot_index + 1, removed_name, fitted_name, cost])

	if cost > 0:
		charge(cost)
	elif cost < 0:
		earn(-cost)

	var old_condition := get_condition(kind, slot_index)
	var new_condition := 1.0

	if kind == ModuleCatalog.Kind.ROOM:
		var units := get_room_units(slot_index)

		if current != ShipLoadout.EMPTY:
			add_equipment(current, units, old_condition)

		if type != ShipLoadout.EMPTY:
			var stored_condition := get_equipment_condition(type)
			var taken := _take_equipment(type, units)
			new_condition = (taken * stored_condition + (units - taken)) / units # Bought units are new
	elif not ModuleCatalog.is_sold_back(kind):
		if current != ShipLoadout.EMPTY:
			_add_spare(kind, current, old_condition)

		if type != ShipLoadout.EMPTY and use_spare and get_spare_count(kind, type) > 0:
			new_condition = _take_spare(kind, type)

	slots[slot_index] = type
	loadout.set_condition(kind, slot_index, new_condition)

	if type != ShipLoadout.EMPTY:
		acquired[_spare_key(kind, type)] = true

	if kind == ModuleCatalog.Kind.SOFT_POINT and type == SoftPoint.Type.BALLAST:
		loadout.ballast_masses[slot_index] = ballast_mass if ballast_mass > 0.0 else get_ballast_mass(slot_index)
	elif kind == ModuleCatalog.Kind.SOFT_POINT:
		loadout.ballast_masses.erase(slot_index)

	save_game()
	loadout_changed.emit()
	return true


# Sells the spare at `index` (get_spare_conditions order).
func sell_spare(kind: ModuleCatalog.Kind, type: int, index: int = 0) -> void:
	var list: Array = spares.get(_spare_key(kind, type), [])

	if index < 0 or index >= list.size():
		return

	var condition: float = list[index]
	Feedback.log_event("sold", "Spare %s (%d%%)" % [ModuleCatalog.get_type_name(kind, type), roundi(condition * 100.0)])
	_remove_spare_at(kind, type, index)
	earn(get_module_sell_price(kind, type, 0, condition))
	save_game()
	loadout_changed.emit()


func _spare_key(kind: ModuleCatalog.Kind, type: int) -> String:
	return "%d:%d" % [kind, type]


# False for modules that no longer exist (the capacitor pack, the generators): saves can still have them.
# False for thrusters too: they belong to their hull and never go to the spares. And for rooms:
# they're room_equipment.
func _is_known_spare(key: String) -> bool:
	var parts := key.split(":")

	if parts.size() != 2 or not ModuleCatalog.Kind.values().has(int(parts[0])):
		return false

	if ModuleCatalog.is_thruster_kind(int(parts[0]) as ModuleCatalog.Kind) or int(parts[0]) == ModuleCatalog.Kind.ROOM:
		return false

	return ModuleCatalog.get_types(int(parts[0]) as ModuleCatalog.Kind).has(int(parts[1]))


# One more spare in storage, in this condition. The list stays sorted, best first.
func _add_spare(kind: ModuleCatalog.Kind, type: int, condition: float = 1.0) -> void:
	var key := _spare_key(kind, type)
	var list: Array = spares.get(key, [])
	list.append(clampf(condition, 0.0, 1.0))
	list.sort_custom(func(a: float, b: float) -> bool: return a > b)
	spares[key] = list


# Takes the best spare out. Returns its condition (1 if there was none).
func _take_spare(kind: ModuleCatalog.Kind, type: int) -> float:
	var list: Array = spares.get(_spare_key(kind, type), [])

	if list.is_empty():
		return 1.0

	var condition: float = list[0]
	_remove_spare_at(kind, type, 0)
	return condition


func _remove_spare_at(kind: ModuleCatalog.Kind, type: int, index: int) -> void:
	var key := _spare_key(kind, type)
	var list: Array = spares.get(key, [])

	if index < 0 or index >= list.size():
		return

	list.remove_at(index)

	if list.is_empty():
		spares.erase(key)
	else:
		spares[key] = list


# The grinder's triage (ship menu): CellMaterials.Id the grinder throws out. Saved right away.
func set_discarded_materials(materials: Array[int]) -> void:
	loadout.discarded.assign(materials)
	save_game()


# The ship menu's "Keep whole modules" (Grinder.keeps_whole_modules). Saved right away.
func set_keeps_whole_modules(is_on: bool) -> void:
	loadout.keeps_whole_modules = is_on
	save_game()


# A module's settings from the ship menu (see ShipLoadout.module_settings). Saved right away.
func set_module_settings(key: String, settings: Dictionary) -> void:
	loadout.module_settings[key] = settings.duplicate(true)
	save_game()


# --- Shipyard


# A new ship of this hull. `with_fit`: the modules its scene comes with; otherwise only its rooms
# (the shipyard sells hulls with their rooms, the rest is for the mechanic).
func make_ship(hull_id: StringName, with_fit: bool) -> ShipLoadout:
	var hull := ECONOMY.get_hull(hull_id)
	var ship := ShipLoadout.from_hull_scene(hull.id, hull.get_scene())

	if not with_fit:
		ship.hardpoints.fill(ShipLoadout.EMPTY)
		ship.soft_points.fill(ShipLoadout.EMPTY)
		_fit_fixed_modules(ship, get_hull_layout(hull_id)) # Built-in modules come with the hull

	return ship


func buy_hull(hull_id: StringName) -> bool:
	var hull := ECONOMY.get_hull(hull_id)

	if hull == null or not can_afford(hull.price):
		return false

	Feedback.log_event("bought_ship", "%s, %d cr" % [hull.display_name, hull.price])
	charge(hull.price)
	ships.append(make_ship(hull_id, false))
	_note_ship(ships[ships.size() - 1])
	save_game()
	loadout_changed.emit()
	return true


# Makes another ship the one the player flies. `move_modules`: the hardpoints and soft points of
# the current ship go to the new one, slot by slot in order; what doesn't fit goes to the spares.
# Rooms stay with their hull (they're the size of its slots).
func switch_ship(index: int, move_modules: bool) -> void:
	if index == active_ship or index < 0 or index >= ships.size():
		return

	var old_ship := loadout
	active_ship = index
	Feedback.log_event("switched_ship", "%s, modules moved: %s" % [get_hull().display_name, move_modules])

	if move_modules:
		var old_layout := get_hull_layout(old_ship.hull_id)
		_move_modules(old_ship, loadout, ModuleCatalog.Kind.HARDPOINT, old_layout.fixed_hardpoints)
		_move_modules(old_ship, loadout, ModuleCatalog.Kind.SOFT_POINT, old_layout.fixed_soft_points)

	save_game()
	loadout_changed.emit()


# Built-in modules (from_fixed) stay with their hull. Each module keeps its condition.
func _move_modules(from_ship: ShipLoadout, to_ship: ShipLoadout, kind: ModuleCatalog.Kind, from_fixed: Array[bool]) -> void:
	var from: Array[int] = from_ship.hardpoints if kind == ModuleCatalog.Kind.HARDPOINT else from_ship.soft_points
	var to: Array[int] = to_ship.hardpoints if kind == ModuleCatalog.Kind.HARDPOINT else to_ship.soft_points

	for i in from.size():
		if from[i] == ShipLoadout.EMPTY or i < from_fixed.size() and from_fixed[i]:
			continue

		var condition := from_ship.get_condition(kind, i)
		var free := to.find(ShipLoadout.EMPTY)

		if free >= 0:
			to[free] = from[i]
			to_ship.set_condition(kind, free, condition)
		else:
			_add_spare(kind, from[i], condition)

		from[i] = ShipLoadout.EMPTY
		from_ship.set_condition(kind, i, 1.0)


# What the shipyard pays for one of the player's ships, in parts (credits):
# - hull: hull_sell_back_rate of the hull's price;
# - modules: the sell-back price, as new, of each module the hull isn't delivered with (rooms that
#   replaced the delivered ones, hardpoints, soft points, better computers, grinders, thrusters).
#   What comes with the hull is in its price;
# - repairs: what the mechanic would charge to repair the hull, the cutters and every module.
# Worn modules count as new under "modules": their wear is in "repairs", charged once.
func get_ship_sell_breakdown(index: int) -> Dictionary:
	var ship := ships[index]
	var hull_value := roundi(ECONOMY.get_hull(ship.hull_id).price * ECONOMY.hull_sell_back_rate)
	return { "hull": hull_value, "modules": _get_added_modules_value(ship), "repairs": _get_ship_repair_cost(ship) }


# Never below zero: a wrecked ship sells for nothing, it doesn't cost money to get rid of.
func get_ship_sell_price(index: int) -> int:
	var parts := get_ship_sell_breakdown(index)
	return maxi(int(parts.hull) + int(parts.modules) - int(parts.repairs), 0)


# Why a ship can't be sold, for the shipyard. Empty: it can. The one the player flies can't (so
# there's always one left): they switch ships first.
func get_ship_sale_refusal(index: int) -> String:
	if index < 0 or index >= ships.size():
		return "no such ship"

	if is_run_active:
		return "not during a run"

	if index == active_ship:
		return "you're flying it"

	return ""


# Returns false if the ship can't be sold. Its modules go with it.
func sell_ship(index: int) -> bool:
	if not get_ship_sale_refusal(index).is_empty():
		return false

	var price := get_ship_sell_price(index)
	var hull_name := ECONOMY.get_hull(ships[index].hull_id).display_name
	ships.remove_at(index)

	if index < active_ship:
		active_ship -= 1

	Feedback.log_event("sold_ship", "%s, %d cr" % [hull_name, price])
	earn(price)
	save_game()
	loadout_changed.emit()
	return true


func _get_added_modules_value(ship: ShipLoadout) -> int:
	var delivered := _get_delivered_ship(ship.hull_id)
	var total := 0

	for kind: ModuleCatalog.Kind in ModuleCatalog.Kind.values():
		var slots := _get_ship_slots(ship, kind)
		var stock := _get_ship_slots(delivered, kind)

		for i in slots.size():
			var type: int = slots[i]

			if type == ShipLoadout.EMPTY or i < stock.size() and stock[i] == type:
				continue

			total += get_module_value(kind, type, i, ship.hull_id)

	return roundi(total * ECONOMY.sell_back_rate)


# The hull, its cutters and every fitted module, brought back to full condition.
func _get_ship_repair_cost(ship: ShipLoadout) -> int:
	var total := _get_hull_repair_cost(ship)

	for kind in REPAIRED_KINDS:
		for i in _get_ship_slots(ship, kind).size():
			total += _get_ship_slot_repair_cost(ship, kind, i)

	return total


# The hull as the shipyard delivers it (make_ship without the fit). Built once per hull.
func _get_delivered_ship(hull_id: StringName) -> ShipLoadout:
	if not _delivered_ships.has(hull_id):
		_delivered_ships[hull_id] = make_ship(hull_id, false)

	return _delivered_ships[hull_id]


# --- Runs


# The next run's belt: drawn from its seed, so the undock map and the field agree.
func get_next_run_seed() -> int:
	return ECONOMY.run_seed_base + run_count + 1


func get_next_route() -> BeltRoute:
	var seed_value := get_next_run_seed()

	if _route == null or _route_seed != seed_value:
		_route = BeltRoute.create(ECONOMY.belt, seed_value)
		_route_seed = seed_value

	return _route


# What leaving costs, all in.
func get_undock_cost(drop: DropQuote, plan_index: int, refit: bool) -> int:
	var cost := drop.fee + get_premium(plan_index) + get_newsletter_bill()

	if refit:
		cost += get_refit_cost()

	return cost


# The station never strands anyone: a player who can't pay for a short drop, with nothing left to
# sell, gets one for free (drops up to free_drop_max_fee), uninsured.
func is_broke() -> bool:
	return credits < ECONOMY.free_drop_max_fee and storage.is_empty() and gems.is_empty() and salvaged.is_empty() and chart_committed.is_empty()


func is_free_drop(drop: DropQuote, plan_index: int) -> bool:
	return is_broke() and plan_index == 0 and drop.fee <= ECONOMY.free_drop_max_fee


# Pays and loads the field. Returns false if the player can't pay (the scene doesn't change).
func start_run(drop: DropQuote, plan_index: int, refit: bool) -> bool:
	var cost := get_undock_cost(drop, plan_index, refit)

	if is_free_drop(drop, plan_index):
		cost = get_refit_cost() if refit and can_afford(get_refit_cost()) else 0
		refit = cost > 0
	elif not can_afford(cost):
		return false

	var pays_newsletter := not is_free_drop(drop, plan_index) and newsletter.tier > 0

	# The game as it is now, before any fee: on disk, and in memory for cancel_run().
	save_game()
	_pre_undock_save = JSON.parse_string(JSON.stringify(_make_save_data())) # Same types as read back from disk
	_pending_field_erasures.clear()
	charge(cost)
	debt += get_interest()

	if refit:
		fuel_missing = 0.0
		ammo_missing = 0
		loadout.beacons_missing = 0
		loadout.canisters_missing = 0
		loadout.drones_missing = 0

	is_run_active = true
	run_seed = get_next_run_seed()
	run_drop = drop
	run_beacon = drop.beacon
	run_insurance_index = plan_index
	run_fees = cost
	run_count += 1
	Feedback.log_event("run_start", "Run %d, %s, %s. Fees %d cr" % [run_count, get_hull().display_name, get_run_place_text(), cost])

	if pays_newsletter:
		newsletter.paid_run = run_count # The issue read on the way back

	guild.begin_run()
	factories.begin_run()
	_load_field()
	return true


# The field scene with the active ship's hull and cockpit in it.
func _load_field() -> void:
	var field: Node = load(FIELD_SCENE).instantiate()
	FieldShip.swap(field, get_hull().get_scene())
	Cockpit.swap_in(field, get_hull().brand)
	get_tree().change_scene_to_node(field)


# --- Shakedown run


# The first run of a new game, taught step by step (TutorialDirector, ShakedownLesson): a kitted
# Meridian Commuter, a free and fully insured drop in a fixed field next to the starter cluster,
# a free pickup that comes in close.
# The game as it was just before (the Bucket alone) is on disk and in _pre_undock_save: quitting
# the run (cancel_run) or the game goes back to it, and counts as skipping the lesson.
# At docking a creditor takes the Commuter back and the player keeps the haul (end_run_docked).
func start_shakedown() -> void:
	save_game()
	_pre_undock_save = JSON.parse_string(JSON.stringify(_make_save_data()))
	_pending_field_erasures.clear()
	ships.append(make_shakedown_ship())
	active_ship = ships.size() - 1
	is_shakedown = true
	shakedown_facts = {}
	tutorial_seen["hull.%s" % SHAKEDOWN_HULL] = true # The lesson says what the brand bends
	is_run_active = true
	run_seed = SHAKEDOWN_RUN_SEED
	run_drop = DropQuote.new()
	run_drop.point = SHAKEDOWN_DROP_KM
	run_drop.depth = SHAKEDOWN_DROP_KM.x
	run_beacon = null
	run_insurance_index = ECONOMY.insurance_plans.size() - 1
	run_fees = 0
	run_count += 1
	Feedback.log_event("run_start", "Run %d, shakedown in the %s" % [run_count, get_hull().display_name])
	guild.begin_run()
	factories.begin_run()
	_load_field()


# The Commuter as the shakedown flies it: drill on LMB, laser on RMB, demolition charges on mount 1,
# a rock bolter on mount 3 (ShakedownLesson's keys follow this).
func make_shakedown_ship() -> ShipLoadout:
	var ship := make_ship(SHAKEDOWN_HULL, false)
	var hardpoint_types: Array[int] = [HardpointWeapon.Type.DRILL, HardpointWeapon.Type.LASER]
	var soft_point_types: Array[int] = [SoftPoint.Type.CHARGE_RACK, ShipLoadout.EMPTY, SoftPoint.Type.ROCK_BOLTER, ShipLoadout.EMPTY]

	for i in mini(ship.hardpoints.size(), hardpoint_types.size()):
		ship.hardpoints[i] = hardpoint_types[i]

	for i in mini(ship.soft_points.size(), soft_point_types.size()):
		ship.soft_points[i] = soft_point_types[i]

	return ship


# The shakedown ship was wrecked: the Union brings a fresh one to the drop point. Same field, full
# tanks, empty hold. What the player already did stays done (shakedown_facts).
func restart_shakedown() -> void:
	ships[active_ship] = make_shakedown_ship()
	Feedback.log_event("shakedown_respawn", "Wrecked in the shakedown, back at the drop point")
	_load_field()


# The creditor's visit at the end of the shakedown: the Commuter goes, the Bucket stays.
func _repossess_shakedown_ship() -> void:
	var hull_name := get_hull().display_name
	ships.remove_at(active_ship)

	if ships.is_empty():
		ships.append(make_ship(ECONOMY.starting_hull, true))

	active_ship = 0
	last_report.repossessed = hull_name
	tutorial_seen[SHAKEDOWN_LESSON] = true
	Feedback.log_event("shakedown_done", "%s repossessed" % hull_name)


# For the run report.
func get_run_place_text() -> String:
	if not is_run_active or run_drop == null:
		return "Test run"

	if is_shakedown:
		return "Shakedown run, Union test field"

	if run_drop.beacon != null:
		return "Beacon %s, %d km into the belt" % [run_drop.beacon.name, roundi(run_drop.depth)]

	return "Drop at %d km into the belt" % roundi(run_drop.depth)


# The player left the field before docking (the pause menu's quit buttons): nothing of the run is
# kept. The game goes back to the moment before undocking: credits (fees, refit, interest, the
# pickup calls), the ship's condition, contracts, beacons, factories, as they were. Cargo, beacons
# placed and contract progress are lost. The save on disk is already that moment (see the header):
# saving again only records the time played. The caller changes the scene.
func cancel_run() -> void:
	if not is_run_active:
		return

	Feedback.log_event("run_cancelled", "Run %d, quit from the field" % run_count)
	var kept_play_time := play_time
	var was_shakedown := is_shakedown
	is_shakedown = false
	shakedown_facts = {}
	is_run_active = false
	run_drop = null
	run_beacon = null
	run_fees = 0
	last_report = {}
	_pending_field_erasures.clear()

	if not _pre_undock_save.is_empty() and not _apply_save_data(_pre_undock_save):
		push_warning("GameState: couldn't restore the game from before the undock")

	_pre_undock_save = {}
	play_time = kept_play_time

	if was_shakedown:
		tutorial_seen[SHAKEDOWN_LESSON] = true # Quitting the shakedown skips it
	else:
		run_abandoned = true

	save_game()
	credits_changed.emit()
	storage_changed.emit()
	loadout_changed.emit()
	guild_changed.emit()
	office_changed.emit()
	factories_changed.emit()


# The ship docked with the mothership. `ore` maps CellMaterials.Id to units (cargo and unsmelted
# chunks alike: smelting only compacts ore). `stones`: the gems from the specimen rooms
# (x = gem id, y = gem cells), for the station's locker. `modules`: wreck sections kept whole,
# for the salvage locker (salvaged).
func end_run_docked(ore: Dictionary[int, float], stones: Array[Vector2i], fuel_left_missing: float, ammo_left_missing: int, beacons_left_missing: int, hull_left: float, pickup_fees: int, modules: Array[Dictionary] = []) -> void:
	Feedback.log_event("run_docked", "Run %d, %.0f u of ore, hull %d%%, pickup fees %d cr" % [run_count, ore.values().reduce(func(sum: float, units: float) -> float: return sum + units, 0.0), roundi(hull_left * 100.0), pickup_fees])
	var delivered := ore.duplicate()
	var contracts := guild.settle_run(ore, true, get_guild_rank()) # Deliveries take their ore out of `ore`
	_log_contracts(contracts)

	for ore_id in delivered:
		delivered[ore_id] -= ore.get(ore_id, 0.0)
		record_sale(ore_id, delivered[ore_id])

	if contracts.total > 0:
		earn(contracts.total)

	for ore_id in ore:
		if ore[ore_id] > DUST:
			storage[ore_id] = get_stored(ore_id) + ore[ore_id]

	for stone in stones:
		if stone.x >= 0 and stone.y > 0:
			gems.append(stone)

	_receive_salvaged_modules(modules)

	fuel_missing = fuel_left_missing
	ammo_missing = ammo_left_missing
	loadout.beacons_missing = beacons_left_missing
	hull_ratio = _apply_insured_repairs(hull_left)
	last_report = {
		"outcome": "docked",
		"field": get_run_place_text(),
		"ore": ore,
		"stones": stones,
		"modules": modules,
		"fees": run_fees + pickup_fees,
		"hull": hull_left,
		"hull_after": hull_ratio,
		"repair_floor": loadout.repair_floor,
		"delivered": delivered,
		"contracts": contracts,
	}
	_add_factories_to_report()

	if is_shakedown:
		_repossess_shakedown_ship()

	_finish_run()


# Wreck modules brought home (specimen rooms, nets, the rock bolter), as WreckSalvage.extract_modules
# describes them. A whole module goes to the spares (rooms: to the room equipment, for as many
# units as its slot had cells); a whole thruster goes to the salvage locker. A module with cells
# missing can't be used: it's taken apart for its parts on the spot, whatever ship brought it, and
# the parts go to the station's storage. Each entry gets "went": where it went, for the run report.
func _receive_salvaged_modules(modules: Array[Dictionary]) -> void:
	for module in modules:
		var kind := int(module.get("kind", -1))
		var type := int(module.get("type", -1))
		var condition := float(module.get("condition", 1.0))
		var is_whole := bool(module.get("complete", false))

		if is_whole and kind == ModuleCatalog.Kind.ROOM and Room.Type.values().has(type):
			add_equipment(type, int(module.get("units", 0)), condition)
			module.went = "equipment"
		elif is_whole and kind >= 0 and not ModuleCatalog.is_thruster_kind(kind) and ModuleCatalog.get_types(kind).has(type):
			_add_spare(kind, type, condition)
			module.went = "spares"
		elif is_locker_whole(module):
			salvaged.append(module.duplicate(true))
			module.went = "locker"
		else:
			_add_parts_to_storage(module.get("parts", {}))
			module.went = "parts"


# Adds parts (CellMaterials.Id -> units) to the station's storage. No save, no signal: for callers
# that do both themselves (docking, loading).
func _add_parts_to_storage(parts: Dictionary) -> void:
	for id in parts:
		if float(parts[id]) > DUST:
			storage[int(id)] = get_stored(int(id)) + float(parts[id])


# The tanks ran dry and the player called the recovery tug (RunLink): the ship comes home, but
# everything aboard stays with the salvage crew. The fee was charged with the call. Field
# contracts that need no cargo (surveys, claims) still count.
func end_run_recovered(fuel_left_missing: float, ammo_left_missing: int, beacons_left_missing: int, hull_left: float, pickup_fees: int) -> void:
	Feedback.log_event("run_recovered", "Run %d, tanks dry, cargo lost, hull %d%%, pickup fees %d cr" % [run_count, roundi(hull_left * 100.0), pickup_fees])
	var no_ore: Dictionary[int, float] = {}
	var contracts := guild.settle_run(no_ore, true, get_guild_rank())
	_log_contracts(contracts)

	if contracts.total > 0:
		earn(contracts.total)

	fuel_missing = fuel_left_missing
	ammo_missing = ammo_left_missing
	loadout.beacons_missing = beacons_left_missing
	hull_ratio = _apply_insured_repairs(hull_left)
	last_report = {
		"outcome": "recovered",
		"field": get_run_place_text(),
		"fees": run_fees + pickup_fees,
		"hull": hull_left,
		"hull_after": hull_ratio,
		"repair_floor": loadout.repair_floor,
		"contracts": contracts,
	}
	_add_factories_to_report()

	if is_shakedown:
		_repossess_shakedown_ship()

	_finish_run()


# The ship was destroyed. Cargo is lost. Until the shipyard exists, the Union hands out a
# replacement Bucket, so the only cost is what was in the hold and the insurance outcome.
func end_run_lost(pickup_fees: int) -> void:
	if is_shakedown: # RunLink respawns instead: see restart_shakedown()
		restart_shakedown()
		return

	Feedback.log_event("run_lost", "Run %d, ship destroyed" % run_count)
	var payout := 0

	if is_run_active:
		var plan := ECONOMY.insurance_plans[run_insurance_index]
		payout = roundi(get_insured_value(plan) * plan.payout_ratio)
		earn(payout)

	# The ship is gone, with its modules. If it was the last one, the Union lends a Bucket with its
	# basic fit, so the player can keep working.
	var no_ore: Dictionary[int, float] = {}
	var contracts := guild.settle_run(no_ore, false, get_guild_rank()) # Field progress is lost with the ship
	_log_contracts(contracts)
	var lost_hull := get_hull().display_name
	ships.remove_at(active_ship)
	active_ship = 0
	var is_replaced := ships.is_empty()

	if is_replaced:
		ships.append(make_ship(ECONOMY.starting_hull, true))

	last_report = {
		"outcome": "lost",
		"ship": lost_hull,
		"replaced": is_replaced,
		"field": get_run_place_text(),
		"fees": run_fees + pickup_fees,
		"payout": payout,
		"contracts": contracts,
	}
	_add_factories_to_report()
	_finish_run()


# What the factories made and what they ran out of during the run. They ran whatever happened
# to the ship.
func _add_factories_to_report() -> void:
	if not factories.list.is_empty():
		last_report.factories = factories.run_log.duplicate(true)


func _finish_run() -> void:
	is_run_active = false
	is_shakedown = false
	shakedown_facts = {}
	run_beacon = null
	run_fees = 0
	_pre_undock_save = {}

	for world_seed in _pending_field_erasures:
		if not is_field_marked(world_seed):
			FieldChanges.erase(world_seed)

	_pending_field_erasures.clear()
	var levels_before := market.levels.duplicate()
	_advance_market()
	newsletter.score(levels_before, market.levels) # Feeds the newsletter's track record (office)

	if newsletter.tier > 0 and newsletter.paid_run == run_count:
		newsletter.write_issue(market, run_count, newsletter.tier)

	prospecting.refresh(run_count)
	save_game()
	storage_changed.emit()
	get_tree().change_scene_to_file(HUB_SCENE)


# --- Beacons


func get_default_beacon_name() -> String:
	return "Spot %d" % (beacon_count + 1)


func is_beacon_limit_reached() -> bool:
	return beacons.size() >= MAX_BEACONS


# A beacon just dropped in the field. Saved with the game when the run ends.
func add_beacon(record: BeaconRecord) -> void:
	beacon_count += 1
	record.id = beacon_count

	if record.name.strip_edges().is_empty():
		record.name = "Spot %d" % record.id

	beacons.append(record)
	Feedback.log_event("beacon_placed", record.name)


# Switched off (replaced, scrapped) or picked back up. A field no beacon points at is forgotten.
# During a run, only once the run ends (a cancelled run brings the beacon back, so its field must
# still be there), and the field the player is in is left to BeaconKeeper.save_field().
func remove_beacon(record: BeaconRecord) -> void:
	Feedback.log_event("beacon_removed", record.name)
	beacons.erase(record)
	var world_seed := record.world_seed

	if not is_field_marked(world_seed):
		if not is_run_active:
			FieldChanges.erase(world_seed)
		elif world_seed != run_field_seed and not _pending_field_erasures.has(world_seed):
			_pending_field_erasures.append(world_seed)

	save_game() # Not during a run


func rename_beacon(record: BeaconRecord, new_name: String) -> void:
	new_name = new_name.strip_edges()

	if new_name.is_empty():
		return

	record.name = new_name

	if not is_run_active:
		save_game()


func is_field_marked(world_seed: int) -> bool:
	return beacons.any(func(record: BeaconRecord) -> bool: return record.world_seed == world_seed)


func get_beacons_in_field(world_seed: int) -> Array[BeaconRecord]:
	return beacons.filter(func(record: BeaconRecord) -> bool: return record.world_seed == world_seed)


# --- Office: credit


# 10,000 cr plus what the player's ships would sell for, modules included.
func get_credit_limit() -> int:
	return ECONOMY.credit_base_limit + get_fleet_resale_value()


func get_fleet_resale_value() -> int:
	var total := 0.0

	for ship in ships:
		total += ECONOMY.get_hull(ship.hull_id).price + _get_modules_value(ship)

	return roundi(total * ECONOMY.sell_back_rate)


# What can still be borrowed. Over the limit (a ship was lost or sold), nothing.
func get_available_credit() -> int:
	return maxi(get_credit_limit() - debt, 0)


# What the next undock adds to the debt.
func get_interest() -> int:
	return ceili(debt * ECONOMY.credit_interest)


func borrow(amount: int) -> bool:
	if amount <= 0 or amount > get_available_credit():
		return false

	debt += amount
	Feedback.log_event("borrowed", "%d cr, debt now %d cr" % [amount, debt])
	earn(amount)
	save_game()
	office_changed.emit()
	return true


# Pays back what the wallet allows, up to the debt. Returns the amount paid.
func repay(amount: int) -> int:
	amount = mini(amount, mini(debt, credits))

	if amount <= 0:
		return 0

	debt -= amount
	Feedback.log_event("repaid", "%d cr, debt now %d cr" % [amount, debt])
	charge(amount)
	save_game()
	office_changed.emit()
	return amount


func _get_modules_value(ship: ShipLoadout) -> int:
	var total := 0
	var room_sizes: Array[Vector2] = get_hull_layout(ship.hull_id).room_sizes

	for i in ship.rooms.size():
		if ship.rooms[i] != ShipLoadout.EMPTY and i < room_sizes.size():
			total += roundi(ECONOMY.room_prices.get(ship.rooms[i], 0) * room_sizes[i].x * room_sizes[i].y / ECONOMY.room_reference_area * ship.get_condition(ModuleCatalog.Kind.ROOM, i))

	for i in ship.hardpoints.size():
		if ship.hardpoints[i] != ShipLoadout.EMPTY:
			total += roundi(ECONOMY.hardpoint_prices.get(ship.hardpoints[i], 0) * ship.get_condition(ModuleCatalog.Kind.HARDPOINT, i))

	for i in ship.soft_points.size():
		if ship.soft_points[i] != ShipLoadout.EMPTY:
			total += roundi(ECONOMY.soft_point_prices.get(ship.soft_points[i], 0) * ship.get_condition(ModuleCatalog.Kind.SOFT_POINT, i))

	for type in ship.computers:
		total += roundi(ECONOMY.computer_prices.get(type, 0) * ship.get_condition(ModuleCatalog.Kind.COMPUTER, 0))

	for type in ship.grinders:
		total += ECONOMY.grinder_prices.get(type, 0)

	total += get_thruster_price(ModuleCatalog.Kind.MAIN_THRUSTER, ship.main_thrusters[0], ship.hull_id)
	total += get_thruster_price(ModuleCatalog.Kind.RCS_THRUSTER, ship.rcs_thrusters[0], ship.hull_id)
	return total


# --- Office: newsletter


func has_newsletter_issue() -> bool:
	return newsletter.has_issue(run_count)


# What the next undock pays for the newsletter.
func get_newsletter_bill() -> int:
	return Newsletter.get_price(newsletter.tier)


# Subscribing (or moving up a tier) pays for the issue at hand, written at once. Moving down or
# cancelling takes effect at the next undock: the issue at hand stays readable.
func set_newsletter_tier(tier: int) -> bool:
	if tier == newsletter.tier:
		return true

	var is_upgrade := tier > newsletter.tier or not has_newsletter_issue()

	if tier > 0 and is_upgrade:
		var price := Newsletter.get_price(tier)

		if not can_afford(price):
			return false

		charge(price)
		newsletter.paid_run = run_count
		newsletter.write_issue(market, run_count, tier)

	newsletter.tier = tier
	Feedback.log_event("newsletter", "Tier %d" % tier)
	save_game()
	office_changed.emit()
	return true


# --- Office: cartography


func get_chart_upgrade_ores(level: int) -> Dictionary:
	return ECONOMY.chart_ores[level] if level < ECONOMY.chart_ores.size() else {}


func can_buy_chart(level: int) -> bool:
	if level != chart_level + 1 or level >= ECONOMY.chart_prices.size():
		return false

	if not can_afford(ECONOMY.chart_prices[level]):
		return false

	var ores := get_chart_upgrade_ores(level)

	for ore_id in ores:
		if get_chart_committed(ore_id) + get_stored(ore_id) < ores[ore_id]:
			return false

	return true


# Pays the credits and takes the ore: what was committed first, then the rest from storage.
func buy_chart(level: int) -> bool:
	if not can_buy_chart(level):
		return false

	var ores := get_chart_upgrade_ores(level)

	for ore_id in ores:
		var from_storage := maxf(0.0, ores[ore_id] - get_chart_committed(ore_id))
		chart_committed.erase(ore_id)

		if from_storage > 0.0:
			storage[ore_id] = get_stored(ore_id) - from_storage

			if storage[ore_id] <= DUST:
				storage.erase(ore_id)

	_return_chart_commitments() # Anything left over (none, normally) goes back to the bay
	chart_level = level
	Feedback.log_event("bought_chart", "Level %d, %d cr" % [level, ECONOMY.chart_prices[level]])
	charge(ECONOMY.chart_prices[level])
	save_game()
	storage_changed.emit()
	office_changed.emit()
	return true


# --- Office: ore committed to the next chart upgrade. Out of storage, so the exchange won't sell
# it, and it shows as progress on the upgrade. It can be taken back at any time.


func get_chart_committed(ore_id: int) -> float:
	return chart_committed.get(ore_id, 0.0)


# How much of this ore the next upgrade still needs, committed ore counted.
func get_chart_ore_missing(ore_id: int) -> float:
	var needed: float = get_chart_upgrade_ores(chart_level + 1).get(ore_id, 0)
	return maxf(0.0, needed - get_chart_committed(ore_id))


# Moves as much of the ore as the next upgrade still needs from storage. Returns the units moved.
func commit_chart_ore(ore_id: int) -> float:
	var units := minf(get_chart_ore_missing(ore_id), get_stored(ore_id))

	if units <= DUST:
		return 0.0

	storage[ore_id] = get_stored(ore_id) - units

	if storage[ore_id] <= DUST:
		storage.erase(ore_id)

	chart_committed[ore_id] = get_chart_committed(ore_id) + units
	save_game()
	storage_changed.emit()
	office_changed.emit()
	return units


# Puts the committed ore back in storage, where it can be sold.
func release_chart_ore(ore_id: int) -> void:
	var units := get_chart_committed(ore_id)

	if units <= 0.0:
		return

	chart_committed.erase(ore_id)
	storage[ore_id] = get_stored(ore_id) + units
	save_game()
	storage_changed.emit()
	office_changed.emit()


func _return_chart_commitments() -> void:
	for ore_id in chart_committed:
		storage[ore_id] = get_stored(ore_id) + chart_committed[ore_id]

	chart_committed.clear()


# --- Office: prospectors' tips


func buy_lead(lead: ProspectorLead) -> bool:
	if not prospecting.offers.has(lead) or not can_afford(lead.price):
		return false

	prospecting.buy(lead, run_count)
	Feedback.log_event("bought_tip", "%s, %d cr" % [lead.get_title(), lead.price])
	charge(lead.price)
	save_game()
	office_changed.emit()
	return true


# A wreck's data core was read during the run (DataCore): a free lead to another wreck, near this
# run's depth. `source`: the read wreck's hull name. Null if no wreck can be put there. Saved with
# the rest at the end of the run.
func add_core_lead(source: String) -> ProspectorLead:
	var depth := run_drop.depth if run_drop != null else 20.0
	var lead := prospecting.add_core_lead(source, depth, run_count)

	if lead != null:
		Feedback.log_event("core_read", "%s core: lead to a %s, %d km" % [source, lead.get_wreck_name(), roundi(lead.get_depth())])
		office_changed.emit()

	return lead


# Runs left for a bought tip, counting the next one.
func get_lead_runs_left(lead: ProspectorLead) -> int:
	return lead.expires_after_run - run_count


# --- Mining guild


func accept_contract(offer_index: int) -> bool:
	if not guild.accept(offer_index):
		return false

	Feedback.log_event("contract_accepted", guild.active.back().get_title() if not guild.active.is_empty() else "")

	save_game()
	guild_changed.emit()
	return true


func drop_contract(contract: Contract) -> void:
	Feedback.log_event("contract_dropped", contract.get_title())
	guild.drop(contract)
	save_game()
	guild_changed.emit()


# Hands ore from the station's storage to a delivery. Pays at once if that completes it.
func hand_in_from_storage(contract: Contract) -> void:
	var taken := guild.hand_in(contract, get_stored(contract.ore_id))

	if taken <= 0.0:
		return

	storage[contract.ore_id] = get_stored(contract.ore_id) - taken
	record_sale(contract.ore_id, taken)
	var reward := guild.complete_now(contract)
	Feedback.log_event("contract_hand_in", "%s: %.0f u from storage, reward %d cr" % [contract.get_title(), taken, reward])

	if reward > 0:
		earn(reward)

	save_game()
	storage_changed.emit()
	guild_changed.emit()


# The guild's rank goes up on its own with completed contracts. It sets the size of the offers.
func get_guild_rank() -> int:
	var rank := 1

	for i in range(2, ECONOMY.rank_contracts.size()):
		if guild.completed_count >= ECONOMY.rank_contracts[i]:
			rank = i

	return rank


# { rank, contracts } for the next rank, or {} at the top.
func get_next_rank() -> Dictionary:
	var rank := get_guild_rank() + 1

	if rank >= ECONOMY.rank_contracts.size():
		return {}

	return { "rank": rank, "contracts": ECONOMY.rank_contracts[rank] }


# --- Field notes (OreTraits): unlocked by selling an ore, at the exchange or to the guild


# Counts `amount` units of an ore (gem cells for a gem) toward its notes. Notes it unlocks are
# queued in new_notes for the hub to announce.
func record_sale(ore_id: int, amount: float) -> void:
	if amount <= DUST or not CellMaterials.TRADED.has(ore_id): # Products have no field notes
		return

	var before := OreTraits.count_unlocked(ore_id, get_sold(ore_id))
	sold[ore_id] = get_sold(ore_id) + amount
	var after := OreTraits.count_unlocked(ore_id, sold[ore_id])

	if after == before:
		return

	for index in range(before, after):
		new_notes.append(Vector2i(ore_id, index))

	field_notes_unlocked.emit()


func get_sold(ore_id: int) -> float:
	return sold.get(ore_id, 0.0)


func take_new_notes() -> Array[Vector2i]:
	var notes := new_notes.duplicate()
	new_notes.clear()
	return notes


# --- Factories


func can_lease_factory() -> bool:
	return get_guild_rank() >= ECONOMY.factory_rank and factories.can_lease_more() and can_afford(factories.get_next_lease_price())


func lease_factory() -> bool:
	if not can_lease_factory():
		return false

	Feedback.log_event("factory_leased", "%d cr" % factories.get_next_lease_price())
	charge(factories.get_next_lease_price())
	factories.lease()
	save_game()
	factories_changed.emit()
	return true


func can_change_factory_recipe(factory: Factory, recipe_id: StringName) -> bool:
	var recipe := Factories.get_recipe(recipe_id)

	if recipe == null or factory.recipe_id == recipe_id or get_guild_rank() < recipe.guild_rank:
		return false

	return can_afford(factories.get_change_fee(factory))


func change_factory_recipe(factory: Factory, recipe_id: StringName) -> bool:
	if not can_change_factory_recipe(factory, recipe_id):
		return false

	Feedback.log_event("factory_recipe", "%s -> %s, %d cr" % [factory.recipe_id, recipe_id, factories.get_change_fee(factory)])
	charge(factories.get_change_fee(factory))
	factories.change_recipe(factory, recipe_id, storage)
	save_game()
	storage_changed.emit()
	factories_changed.emit()
	return true


func set_keeps_rock(on: bool) -> void:
	factories.keeps_rock = on
	save_game()
	factories_changed.emit()


# --- Saving


# JSON keys are strings: the parts' material ids go through _ids_to_strings.
func _module_to_save(module: Dictionary) -> Dictionary:
	var parts: Dictionary[int, float] = {}

	for id in module.get("parts", {}):
		parts[int(id)] = float(module.parts[id])

	return { "name": module.get("name", ""), "hull": module.get("hull", ""), "kind": int(module.get("kind", -1)), "type": int(module.get("type", -1)), "condition": float(module.get("condition", 1.0)), "complete": bool(module.get("complete", false)), "value": float(module.get("value", 0.0)), "parts": _ids_to_strings(parts) }


# Does nothing during a run: the save on disk stays the one from before the undock (see the header).
func save_game() -> void:
	if berth < 0 or is_run_active:
		return

	var data := _make_save_data()
	DirAccess.make_dir_recursive_absolute(_save_path.get_base_dir())

	if FileAccess.file_exists(_save_path): # The save before this one, in case this one breaks
		DirAccess.copy_absolute(ProjectSettings.globalize_path(_save_path), ProjectSettings.globalize_path(_save_path + BACKUP_SUFFIX))

	var file := FileAccess.open(_save_path, FileAccess.WRITE)

	if file == null:
		push_warning("GameState: can't write %s" % _save_path)
		return

	file.store_string(JSON.stringify(data, "\t"))


func _make_save_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"name": save_name,
		"play_time": play_time,
		"saved_at": Time.get_unix_time_from_system(),
		"credits": credits,
		"storage": _ids_to_strings(storage),
		"gems": gems.map(func(stone: Vector2i) -> Array: return [stone.x, stone.y]),
		"salvaged": salvaged.map(func(module: Dictionary) -> Dictionary: return _module_to_save(module)),
		"market": market.to_dict(),
		"run_count": run_count,
		"ships": ships.map(func(ship: ShipLoadout) -> Dictionary: return ship.to_dict()),
		"active_ship": active_ship,
		"spares": spares,
		"room_equipment": _keys_to_strings_any(room_equipment),
		"guild": guild.to_dict(),
		"beacons": beacons.map(func(record: BeaconRecord) -> Dictionary: return record.to_dict()),
		"beacon_count": beacon_count,
		"debt": debt,
		"chart_level": chart_level,
		"chart_committed": _ids_to_strings(chart_committed),
		"newsletter": newsletter.to_dict(),
		"prospecting": prospecting.to_dict(),
		"sold": _ids_to_strings(sold),
		"factories": factories.to_dict(),
		"encounter_runs": encounter_runs,
		"tutorial": tutorial_seen.keys(),
		"acquired": acquired.keys(),
	}


# Contracts paid and run out at the end of a run, for the feedback event trail.
func _log_contracts(contracts: Dictionary) -> void:
	for paid: Dictionary in contracts.paid:
		Feedback.log_event("contract_done", "%s, %d cr" % [paid.title, paid.reward])

	for title: String in contracts.expired:
		Feedback.log_event("contract_expired", title)


# An ore's or a gem's name, for the feedback event trail.
func _material_name(id: int) -> String:
	var material := CellMaterials.get_material(id)
	return material.display_name if material != null else str(id)


# The game as it would be saved now, for feedback reports (Feedback).
func get_save_data() -> Dictionary:
	return _make_save_data()


func get_save_path() -> String:
	return _save_path


# Reads a save file into the game. Returns false if it isn't a usable save.
func load_game(path: String = _save_path) -> bool:
	return _apply_save_data(_read_save(path))


# Save data (as read from a save file) into the game. Returns false if it isn't usable.
func _apply_save_data(data: Dictionary) -> bool:
	if data.is_empty() or data.get("version", 0) != SAVE_VERSION:
		return false

	save_name = clean_save_name(str(data.get("name", "")), berth)
	play_time = maxf(float(data.get("play_time", 0.0)), 0.0)
	credits = int(data.credits)
	storage = _strings_to_ids(data.storage)
	gems.clear()

	for stone in data.get("gems", []):
		gems.append(Vector2i(int(stone[0]), int(stone[1])))

	salvaged.clear()

	for module: Dictionary in data.get("salvaged", []):
		var entry := { "name": str(module.get("name", "Wreck section")), "hull": str(module.get("hull", "")), "kind": int(module.get("kind", -1)), "type": int(module.get("type", -1)), "condition": float(module.get("condition", 1.0)), "complete": bool(module.get("complete", false)), "value": float(module.get("value", 0.0)), "parts": _strings_to_ids(module.get("parts", {})) }

		if is_locker_whole(entry):
			salvaged.append(entry)
		else: # A save from before broken modules were taken apart at docking
			_add_parts_to_storage(entry.parts)

	if data.has("market"):
		market = Market.from_dict(data.market)

		if not Dictionary(data.market.get("history", {})).has(str(CellMaterials.PRODUCTS[0])):
			save_game.call_deferred() # Keep the made-up past of the factory goods, or it changes at every launch
	else:
		market = Market.create() # Saves from before the market moved on its own
		market.pressure = _strings_to_ids(data.get("price_factors", {}))
		save_game.call_deferred() # Keep the made-up past, or it changes at every launch
	run_count = int(data.run_count)
	ships.clear()

	for ship_data in data.ships:
		ships.append(ShipLoadout.from_dict(ship_data))

	if ships.is_empty():
		return false

	active_ship = clampi(int(data.active_ship), 0, ships.size() - 1)
	spares.clear()

	for key in data.spares:
		if not _is_known_spare(key):
			continue

		var saved: Variant = data.spares[key]
		var list: Array = []

		if saved is Array: # A condition per spare
			for value in saved:
				list.append(clampf(float(value), 0.0, 1.0))
		else: # Saves from before conditions: a count, all as new
			for _i in int(saved):
				list.append(1.0)

		list.sort_custom(func(a: float, b: float) -> bool: return a > b)

		if not list.is_empty():
			spares[key] = list

	room_equipment.clear()

	for key in data.get("room_equipment", {}):
		var entry: Dictionary = data.room_equipment[key]

		if Room.Type.values().has(int(key)) and int(entry.get("units", 0)) > 0:
			room_equipment[int(key)] = { "units": int(entry.units), "condition": clampf(float(entry.get("condition", 1.0)), 0.0, 1.0) }

	for ship in ships:
		if ECONOMY.get_hull(ship.hull_id) == null:
			return false

	if _fit_ships_to_hulls():
		save_game.call_deferred() # Keep the spares that came off removed slots

	if _retire_hardpoint_prows():
		save_game.call_deferred()

	acquired.clear()

	for key in data.get("acquired", []):
		acquired[str(key)] = true

	_note_owned() # Saves from before kept no record: what the player owns now counts

	if data.has("guild"):
		guild = Guild.from_dict(data.guild)
	else:
		guild = Guild.new()
		guild.refresh_offers(get_guild_rank())

	beacons.clear()

	for record_data in data.get("beacons", []):
		beacons.append(BeaconRecord.from_dict(record_data))

	beacon_count = int(data.get("beacon_count", beacons.size()))
	debt = int(data.get("debt", 0))
	chart_level = clampi(int(data.get("chart_level", 0)), 0, ECONOMY.chart_prices.size() - 1)
	chart_committed = _strings_to_ids(data.get("chart_committed", {}))
	newsletter = Newsletter.from_dict(data.get("newsletter", {}))
	sold = _strings_to_ids(data.get("sold", {}))
	new_notes.clear()
	factories = Factories.from_dict(data.get("factories", {}))
	encounter_runs.clear()

	for kind in data.get("encounter_runs", {}):
		encounter_runs[StringName(kind)] = maxi(0, int(data.encounter_runs[kind]))

	if data.has("prospecting"):
		prospecting = Prospecting.from_dict(data.prospecting)
	else:
		prospecting = Prospecting.create()
		prospecting.refresh(run_count)

	tutorial_seen.clear()

	if data.has("tutorial"):
		for id in data.tutorial:
			tutorial_seen[str(id)] = true
	else:
		# Saves from before the tutorial: the player knows the basics. Later tips still show.
		for id: String in [SHAKEDOWN_LESSON, HubGuide.MARKET_ID, HubGuide.UNDOCK_ID]:
			tutorial_seen[id] = true

	return true


# --- Demo
# The demo's end: once the player has owned every hull the demo sells and every module the mechanic
# sells in it (ballast pods aside: they're only weight), the station thanks them for playing
# (DemoCompletePanel, shown once by the hub). "Owned once" is what counts: selling something back
# later doesn't take it off the list. Nothing of this shows in the full game.


func is_demo_complete() -> bool:
	return Edition.is_demo() and get_demo_missing().is_empty()


# What the player has never owned yet, as names. For the check above and for debugging.
func get_demo_missing() -> Array[String]:
	var missing: Array[String] = []

	for hull in Edition.get_hulls(ECONOMY):
		if not acquired.has("hull:%s" % hull.id):
			missing.append(hull.display_name)

	for kind: ModuleCatalog.Kind in ModuleCatalog.Kind.values():
		for type: int in ModuleCatalog.get_types(kind):
			if kind == ModuleCatalog.Kind.SOFT_POINT and type == SoftPoint.Type.BALLAST:
				continue

			if is_for_sale(kind, type) and not acquired.has(_spare_key(kind, type)):
				missing.append(ModuleCatalog.get_type_name(kind, type))

	return missing


# Everything owned right now: the ships and what's fitted on them, the spares, the room equipment.
func _note_owned() -> void:
	for ship in ships:
		_note_ship(ship)

	for key in spares:
		acquired[key] = true

	for type in room_equipment:
		acquired[_spare_key(ModuleCatalog.Kind.ROOM, type)] = true


func _note_ship(ship: ShipLoadout) -> void:
	acquired["hull:%s" % ship.hull_id] = true

	for kind: ModuleCatalog.Kind in ModuleCatalog.Kind.values():
		for type in _get_ship_slots(ship, kind):
			if type != ShipLoadout.EMPTY:
				acquired[_spare_key(kind, type)] = true


# --- Tutorial
# Ids in tutorial_seen: "lesson.shakedown" (the first run), "tip.<event>" (FieldTips), "hull.<id>"
# (a hull's first sortie), "hub.<area>" (the station's cards, HubGuide). Each shows once per save.


func has_seen(id: String) -> bool:
	return tutorial_seen.has(id)


# Saved with the game at the next save (none during a run).
func mark_seen(id: String) -> void:
	tutorial_seen[id] = true


# Tips, hull lines and station cards: shown once, and only with tips on (Settings, Accessibility).
func should_tip(id: String) -> bool:
	return Settings.tips and not has_seen(id)


# The deflector prow was a hardpoint; it's a soft point now. Prows fitted on hardpoints come off
# and go to the spares as soft point prows, in the same condition, and so do hardpoint prow spares.
# True if anything changed.
func _retire_hardpoint_prows() -> bool:
	var old_kind := ModuleCatalog.Kind.HARDPOINT
	var old_type := HardpointWeapon.Type.DEFLECTOR_PROW
	var new_kind := ModuleCatalog.Kind.SOFT_POINT
	var new_type := SoftPoint.Type.DEFLECTOR_PROW
	var has_changed := false

	for ship in ships:
		for i in ship.hardpoints.size():
			if ship.hardpoints[i] != old_type:
				continue

			_add_spare(new_kind, new_type, ship.get_condition(old_kind, i))
			ship.hardpoints[i] = ShipLoadout.EMPTY
			ship.set_condition(old_kind, i, 1.0)
			has_changed = true

	var old_key := _spare_key(old_kind, old_type)

	for condition in spares.get(old_key, []):
		_add_spare(new_kind, new_type, condition)
		has_changed = true

	spares.erase(old_key)
	return has_changed


# A hull scene may have gained or lost slots since the save was written (the Commuter went from four
# hardpoints to two). Each saved ship is fitted to its hull's slots as they are now: missing slots
# are added empty, extra ones are removed and their modules go to the spares. Rooms on removed slots
# are dropped: a room takes the size of its slot. True if any ship changed.
func _fit_ships_to_hulls() -> bool:
	var changed := false

	for ship in ships:
		var layout := get_hull_layout(ship.hull_id)
		var counts := [layout.room_sizes.size(), layout.hardpoint_count, layout.soft_point_count]
		var before := [ship.rooms.size(), ship.hardpoints.size(), ship.soft_points.size()]

		if before != counts:
			ship.rooms = _fit_slots(ship.rooms, counts[0], ModuleCatalog.Kind.ROOM, layout.starting_rooms)
			ship.hardpoints = _fit_slots(ship.hardpoints, counts[1], ModuleCatalog.Kind.HARDPOINT, layout.starting_hardpoints)
			ship.soft_points = _fit_slots(ship.soft_points, counts[2], ModuleCatalog.Kind.SOFT_POINT, layout.starting_soft_points)
			changed = true

		if _fit_fixed_modules(ship, layout):
			changed = true

	return changed


# A module built into the hull is always the one the hull scene comes with, even if the save says
# otherwise (the Harvester's smelter became a flash smelter). Rooms, hardpoints and soft points.
func _fit_fixed_modules(ship: ShipLoadout, layout: Dictionary) -> bool:
	var changed := _fit_fixed_slots(ship.rooms, layout.fixed_rooms, layout.starting_rooms)

	if _fit_fixed_slots(ship.hardpoints, layout.fixed_hardpoints, layout.starting_hardpoints):
		changed = true

	if _fit_fixed_slots(ship.soft_points, layout.fixed_soft_points, layout.starting_soft_points):
		changed = true

	return changed


func _fit_fixed_slots(slots: Array[int], fixed: Array[bool], starting: Array[int]) -> bool:
	var changed := false

	for i in mini(slots.size(), fixed.size()):
		if not fixed[i] or i >= starting.size():
			continue

		if slots[i] != starting[i]:
			slots[i] = starting[i]
			changed = true

	return changed


# A slot the hull gained since the save (the Bucket's room split in two) gets what the hull comes
# with there. A slot it lost sends its module to the spares (rooms are lost).
func _fit_slots(slots: Array[int], count: int, kind: ModuleCatalog.Kind, starting: Array[int]) -> Array[int]:
	var fitted: Array[int] = []

	for i in maxi(slots.size(), count):
		var type: int = ShipLoadout.EMPTY

		if i < slots.size():
			type = slots[i]
		elif i < starting.size():
			type = starting[i]

		if i < count:
			fitted.append(type)
		elif type != ShipLoadout.EMPTY and kind != ModuleCatalog.Kind.ROOM:
			_add_spare(kind, type, 1.0)

	return fitted


# --- Berths


func get_berth_folder(index: int) -> String:
	return "%s/berth_%d" % [_saves_folder, index + 1]


func _get_berth_save_path(index: int) -> String:
	return "%s/%s" % [get_berth_folder(index), SAVE_FILE]


func _use_berth(index: int) -> void:
	berth = index
	_save_path = _get_berth_save_path(index) if index >= 0 else ""
	FieldChanges.folder = "%s/fields" % get_berth_folder(index) if index >= 0 else ""


func has_berth_save(index: int) -> bool:
	return FileAccess.file_exists(_get_berth_save_path(index))


# What the berth screen shows of a save, without loading it. Empty if the berth is free.
# "readable": false for a save this version can't load (an older one, or a broken file).
func get_berth_info(index: int) -> Dictionary:
	var path := _get_berth_save_path(index)

	if not FileAccess.file_exists(path):
		return {}

	var data := _read_save(path)
	var info := { "readable": false, "name": "", "saved_at": float(FileAccess.get_modified_time(path)) }

	if data.is_empty() or data.get("version", 0) != SAVE_VERSION or Array(data.get("ships", [])).is_empty():
		return info

	var saved_ships: Array = data.ships
	var active := clampi(int(data.get("active_ship", 0)), 0, saved_ships.size() - 1)
	var ship := ShipLoadout.from_dict(saved_ships[active])

	if ECONOMY.get_hull(ship.hull_id) == null:
		return info

	info.readable = true
	info.name = clean_save_name(str(data.get("name", "")), index) # Saves from before berths have no name
	info.saved_at = float(data.get("saved_at", info.saved_at))
	info.play_time = float(data.get("play_time", 0.0))
	info.credits = int(data.get("credits", 0))
	info.run_count = int(data.get("run_count", 0))
	info.ship = ship
	info.ship_count = saved_ships.size()
	return info


# The readable save written last, or -1.
func get_latest_berth() -> int:
	var latest := -1
	var latest_time := -1.0

	for i in BERTH_COUNT:
		var info := get_berth_info(i)

		if info.get("readable", false) and info.saved_at > latest_time:
			latest = i
			latest_time = info.saved_at

	return latest


# Loads a berth's save, or the one before it if the save is broken. False if neither loads.
func load_berth(index: int) -> bool:
	Feedback.log_event("load", "Berth %d" % [index + 1])
	_use_berth(index)
	last_report = {}
	is_run_active = false

	if load_game():
		return true

	if load_game(_save_path + BACKUP_SUFFIX):
		save_game()
		return true

	_use_berth(-1)
	return false


# A new game in a berth: whatever was there is erased first.
func start_berth(index: int, new_name: String) -> void:
	_erase_berth_files(index)
	_use_berth(index)
	save_name = clean_save_name(new_name, index)
	play_time = 0.0
	last_report = {}
	Feedback.log_event("new_game", "Berth %d" % [index + 1])
	new_game() # Saves


func delete_berth(index: int) -> void:
	_erase_berth_files(index)

	if index == berth:
		_use_berth(-1)


func rename_berth(index: int, new_name: String) -> void:
	var cleaned := clean_save_name(new_name, index)

	if index == berth:
		save_name = cleaned
		save_game()
		return

	var path := _get_berth_save_path(index)
	var data := _read_save(path)

	if data.is_empty():
		return

	data.name = cleaned
	var file := FileAccess.open(path, FileAccess.WRITE)

	if file != null:
		file.store_string(JSON.stringify(data, "\t"))


func clean_save_name(new_name: String, index: int) -> String:
	var cleaned := new_name.strip_edges().left(MAX_SAVE_NAME_LENGTH)
	return cleaned if not cleaned.is_empty() else get_default_save_name(index)


func get_default_save_name(index: int) -> String:
	return "Berth %d" % (index + 1)


func _erase_berth_files(index: int) -> void:
	var folder := get_berth_folder(index)
	var fields := folder + "/fields"

	if DirAccess.dir_exists_absolute(fields):
		for file_name in DirAccess.get_files_at(fields):
			DirAccess.remove_absolute("%s/%s" % [fields, file_name])

	if DirAccess.dir_exists_absolute(folder):
		for file_name in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute("%s/%s" % [folder, file_name])


func _read_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}

	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}


# The save from before berths becomes berth 1, with its fields (the full game's only: the demo
# never had fields of its own).
func _move_old_save() -> void:
	var old_path := OLD_DEMO_SAVE_PATH if Edition.is_demo() else OLD_SAVE_PATH

	if not FileAccess.file_exists(old_path) or has_berth_save(0):
		return

	var folder := get_berth_folder(0)
	DirAccess.make_dir_recursive_absolute(folder)
	DirAccess.rename_absolute(old_path, _get_berth_save_path(0))

	if not Edition.is_demo() and DirAccess.dir_exists_absolute(OLD_FIELDS_FOLDER):
		DirAccess.rename_absolute(OLD_FIELDS_FOLDER, folder + "/fields")


# Play time counts in the game's scenes, not on the main menu.
func _is_in_game() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path != TITLE_SCENE


# JSON keys are strings: any int key goes out as a string.
func _keys_to_strings_any(source: Dictionary) -> Dictionary:
	var out := {}

	for key in source:
		out[str(key)] = source[key]

	return out


# JSON keys are strings: ore ids go out as "4" and come back as 4.
func _ids_to_strings(source: Dictionary[int, float]) -> Dictionary:
	var out := {}

	for key in source:
		out[str(key)] = source[key]

	return out


func _strings_to_ids(source: Dictionary) -> Dictionary[int, float]:
	var out: Dictionary[int, float] = {}

	for key in source:
		out[int(key)] = float(source[key])

	return out

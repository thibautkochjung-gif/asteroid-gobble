extends Node

# Everything that outlives a scene: money, ore stored at the station, market prices, the ship's
# loadout and spare modules, the run in progress and the ship's condition between runs.
# Autoload "GameState".
#
# Flow: the hub (Hub/hub.tscn) calls start_run(), which pays the fees and loads the field
# (main.tscn). There, RunLink reports back with end_run_docked() or end_run_lost(), which bring the
# player back to the hub with a run report.
# Saved to user://save.json each time the player gets back to the station and after each purchase.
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

signal credits_changed
signal storage_changed
signal prices_changed
signal loadout_changed
signal guild_changed
signal office_changed
signal field_notes_unlocked # New notes were added to new_notes

enum Kind { ROOM, HARDPOINT, SOFT_POINT, COMPUTER, MAIN_THRUSTER, RCS_THRUSTER }

const ECONOMY: EconomyConfig = preload("res://Economy/economy.tres")
const SAVE_PATH: String = "user://save.json"
const SAVE_VERSION: int = 5 # 3: ore bins and grinder triage. 4: several ships. 5: gyro room, trim computer no longer sold. Older saves start a new game
const HUB_SCENE: String = "res://Hub/hub.tscn"
const FIELD_SCENE: String = "res://main.tscn"
const DUST: float = 0.001 # Units below this count as none
const MAX_BEACONS: int = 5

var credits: int = 0
var storage: Dictionary[int, float] = {} # CellMaterials.Id -> units at the station
var gems: Array[Vector2i] = [] # The station's specimen locker: x = gem id (CellMaterials.GEMS), y = the stone's gem cells
var market := Market.create() # Prices and their history. Saved under "market"
var run_count: int = 0

# The player's ships, and the one they fly. Modules taken off go to `spares`, shared by all ships
# (rooms don't: they're sold back, see fit()).
var ships: Array[ShipLoadout] = []
var active_ship: int = 0
var spares: Dictionary[String, int] = {} # "kind:type" (see _spare_key) -> count
var guild := Guild.new() # Contracts. Saved under "guild"; saves without it get a fresh board
var beacons: Array[BeaconRecord] = [] # Active beacons, oldest first
var beacon_count: int = 0 # Beacons ever kept: gives ids and default names ("Spot 7")
var debt: int = 0 # Owed on the credit line
var chart_level: int = 0 # Cartography upgrades bought (0 to ECONOMY.chart_prices.size() - 1)
var newsletter := Newsletter.new()
var prospecting := Prospecting.create()
var sold: Dictionary[int, float] = {} # CellMaterials.Id -> units ever sold or delivered (gem cells for gems). Unlocks the field notes (OreTraits)
var new_notes: Array[Vector2i] = [] # Notes unlocked and not shown yet: x = ore id, y = note index. Not saved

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

# Shown once by the hub when the player arrives, then cleared. Not saved.
var last_report: Dictionary = {}

var _hull_layouts: Dictionary[StringName, Dictionary] = {}
var _route: BeltRoute # The next run's, cached: see get_next_route()
var _route_seed: int = 0


func _ready() -> void:
	if not load_game():
		_back_up_save()
		new_game()


func new_game() -> void:
	credits = ECONOMY.starting_credits
	storage.clear()
	gems.clear()
	market = Market.create()
	run_count = 0
	ships = [make_ship(ECONOMY.starting_hull, true)]
	active_ship = 0
	spares.clear()
	guild = Guild.new()
	guild.refresh_offers(get_guild_rank())
	beacons.clear()
	beacon_count = 0
	debt = 0
	chart_level = 0
	newsletter = Newsletter.new()
	sold.clear()
	new_notes.clear()
	prospecting = Prospecting.create()
	prospecting.refresh(run_count)
	FieldChanges.erase_all()
	is_run_active = false
	save_game()
	credits_changed.emit()
	storage_changed.emit()
	prices_changed.emit()
	loadout_changed.emit()
	office_changed.emit()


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

	if storage[ore_id] <= DUST:
		storage.erase(ore_id)

	earn(revenue)
	save_game()
	storage_changed.emit()
	prices_changed.emit()
	return revenue


func sell_all() -> int:
	var total := 0

	for ore_id in storage.keys():
		total += sell(ore_id, storage[ore_id])

	for gem_id in CellMaterials.GEMS:
		total += sell_gems(gem_id)

	return total


# --- Gems: sold one stone at a time, whole (Market.get_gem_quote)


func get_gem_quote(gem_id: int, cells: int) -> int:
	return market.get_gem_quote(gem_id, cells).revenue


func count_gems(gem_id: int) -> int:
	return gems.filter(func(stone: Vector2i) -> bool: return stone.x == gem_id).size()


# What every stone of this gem in the locker is worth at today's price. Selling them all pays a bit
# less: each sale nudges the price down for the next one.
func get_gems_quote(gem_id: int) -> int:
	var total := 0

	for stone in _get_stones_biggest_first(gem_id):
		total += get_gem_quote(stone.x, stone.y)

	return total


# Sells every stone of this gem, biggest first. Returns the credits.
func sell_gems(gem_id: int) -> int:
	var stones := _get_stones_biggest_first(gem_id)

	if stones.is_empty():
		return 0

	var total := 0

	for stone in stones:
		total += market.sell_gem(stone.x, stone.y)
		gems.erase(stone)
		record_sale(stone.x, stone.y)

	earn(total)
	save_game()
	storage_changed.emit()
	prices_changed.emit()
	return total


func _get_stones_biggest_first(gem_id: int) -> Array[Vector2i]:
	var stones: Array[Vector2i] = []
	stones.assign(gems.filter(func(stone: Vector2i) -> bool: return stone.x == gem_id))
	stones.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y)
	return stones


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
func get_repair_cost() -> int:
	var paid_to := minf(loadout.repair_floor, 1.0)
	return ceili(get_hull().price * maxf(paid_to - hull_ratio, 0.0) * ECONOMY.repair_cost_ratio)


func needs_repair() -> bool:
	return hull_ratio < ECONOMY.repair_reminder_threshold


# Returns false if the player can't pay.
func repair_hull() -> bool:
	var cost := get_repair_cost()

	if hull_ratio >= 1.0 or not can_afford(cost):
		return false

	# Hull first: charge() emits credits_changed, and the screens refresh on it
	hull_ratio = 1.0
	loadout.repair_floor = 1.0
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

		_hull_layouts[hull_id] = {
			"room_sizes": sizes,
			"fixed_rooms": fixed,
			"room_openings": openings,
			"starting_rooms": starting_rooms,
			"hardpoint_count": hardpoint_count,
			"soft_point_count": soft_point_count,
			"fixed_hardpoints": _get_fixed_flags(hardpoints.fixed_slots, hardpoint_count),
			"fixed_soft_points": _get_fixed_flags(soft_points.fixed_slots, soft_point_count),
			"starting_hardpoints": starting_hardpoints,
			"starting_soft_points": starting_soft_points,
			"built_in_fuel": (ship.get_node("Rooms") as ShipRooms).built_in_fuel_capacity,
			"main_thrust": _sum_stock_thrust(ship, true),
			"rcs_thrust": _sum_stock_thrust(ship, false),
		}
		ship.free()

	return _hull_layouts[hull_id]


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


# Main engines and RCS sets are bought for one hull and sold back when swapped, as rooms are:
# their price comes from the hull's own stock set.
static func is_thruster_kind(kind: Kind) -> bool:
	return kind == Kind.MAIN_THRUSTER or kind == Kind.RCS_THRUSTER


# Kinds whose old module is sold back when replaced, instead of going to the spares.
static func is_sold_back(kind: Kind) -> bool:
	return kind == Kind.ROOM or is_thruster_kind(kind)


# A thruster set's price on a hull: its stock thrust × credits per thrust × the model's ratio.
func get_thruster_price(kind: Kind, type: int, hull_id: StringName = &"") -> int:
	var layout := get_hull_layout(hull_id)
	var is_main := kind == Kind.MAIN_THRUSTER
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
func is_slot_fixed(kind: Kind, slot_index: int) -> bool:
	if kind == Kind.COMPUTER:
		return get_hull().integrated_computer

	var fixed := _get_fixed_list(get_hull_layout(), kind)
	return slot_index < fixed.size() and fixed[slot_index]


static func _get_fixed_list(layout: Dictionary, kind: Kind) -> Array[bool]:
	match kind:
		Kind.ROOM:
			return layout.fixed_rooms
		Kind.HARDPOINT:
			return layout.fixed_hardpoints
		Kind.SOFT_POINT:
			return layout.fixed_soft_points

	return []


func get_slots(kind: Kind) -> Array[int]:
	match kind:
		Kind.ROOM:
			return loadout.rooms
		Kind.HARDPOINT:
			return loadout.hardpoints
		Kind.COMPUTER:
			return loadout.computers
		Kind.MAIN_THRUSTER:
			return loadout.main_thrusters
		Kind.RCS_THRUSTER:
			return loadout.rcs_thrusters

	return loadout.soft_points


# Room prices scale with the slot's area. slot_index is only used for rooms.
func get_module_price(kind: Kind, type: int, slot_index: int = 0) -> int:
	match kind:
		Kind.ROOM:
			var size: Vector2 = get_hull_layout().room_sizes[slot_index]
			return roundi(ECONOMY.room_prices.get(type, 0) * size.x * size.y / ECONOMY.room_reference_area)
		Kind.HARDPOINT:
			return ECONOMY.hardpoint_prices.get(type, 0)
		Kind.COMPUTER:
			return ECONOMY.computer_prices.get(type, 0)
		Kind.MAIN_THRUSTER, Kind.RCS_THRUSTER:
			return get_thruster_price(kind, type)

	return ECONOMY.soft_point_prices.get(type, 0)


# False for a room with a hatch (Room.NEEDS_OPENING) in a slot that isn't on the hull's edge.
func can_fit_in_slot(kind: Kind, slot_index: int, type: int) -> bool:
	if kind != Kind.ROOM or type == ShipLoadout.EMPTY or not Room.needs_opening(type):
		return true

	return get_hull_layout().room_openings[slot_index]


# False for modules the mechanic doesn't sell: a computer with no price only comes built into a hull.
func is_for_sale(kind: Kind, type: int) -> bool:
	if NATIVE_ONLY.get(kind, []).has(type):
		return false

	if kind == Kind.COMPUTER:
		return ECONOMY.computer_prices.has(type)

	return true


# Modules are always in perfect condition for now (part damage isn't kept between runs), so this is
# the full sell-back rate. It will drop with wear once parts keep their damage.
func get_module_sell_price(kind: Kind, type: int, slot_index: int = 0) -> int:
	return roundi(get_module_price(kind, type, slot_index) * ECONOMY.sell_back_rate)


func get_fitted_value() -> int:
	var total := 0

	for kind in Kind.values():
		var slots := get_slots(kind)

		for i in slots.size():
			if slots[i] != ShipLoadout.EMPTY:
				total += get_module_price(kind, slots[i], i)

	return total


func get_spare_count(kind: Kind, type: int) -> int:
	return spares.get(_spare_key(kind, type), 0)


# What fit() would cost (negative: the player gets money back).
# Rooms and thruster sets: the new one is bought for this slot, the old one is sold back.
# Other modules: taken from the spares if there's one, else bought. The old one goes to the spares.
func get_fit_cost(kind: Kind, slot_index: int, type: int) -> int:
	var current: int = get_slots(kind)[slot_index]

	if current == type:
		return 0

	if is_sold_back(kind):
		var cost := get_module_price(kind, type, slot_index) if type != ShipLoadout.EMPTY else 0

		if current != ShipLoadout.EMPTY:
			cost -= get_module_sell_price(kind, current, slot_index)

		return cost

	if type == ShipLoadout.EMPTY or get_spare_count(kind, type) > 0:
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
func fit(kind: Kind, slot_index: int, type: int, ballast_mass: float = -1.0) -> bool:
	var slots := get_slots(kind)
	var current: int = slots[slot_index]

	if current == type:
		return true

	if type == ShipLoadout.EMPTY and (kind == Kind.COMPUTER or is_thruster_kind(kind)): # A ship always has a computer and thrusters
		return false

	if is_slot_fixed(kind, slot_index) or not can_fit_in_slot(kind, slot_index, type):
		return false

	var cost := get_fit_cost(kind, slot_index, type)

	if cost > 0 and not can_afford(cost):
		return false

	if cost > 0:
		charge(cost)
	elif cost < 0:
		earn(-cost)

	if not is_sold_back(kind):
		if current != ShipLoadout.EMPTY:
			_add_spare(kind, current, 1)

		if type != ShipLoadout.EMPTY and get_spare_count(kind, type) > 0:
			_add_spare(kind, type, -1)

	slots[slot_index] = type

	if kind == Kind.SOFT_POINT and type == SoftPoint.Type.BALLAST:
		loadout.ballast_masses[slot_index] = ballast_mass if ballast_mass > 0.0 else get_ballast_mass(slot_index)
	elif kind == Kind.SOFT_POINT:
		loadout.ballast_masses.erase(slot_index)

	save_game()
	loadout_changed.emit()
	return true


func sell_spare(kind: Kind, type: int) -> void:
	if get_spare_count(kind, type) <= 0:
		return

	_add_spare(kind, type, -1)
	earn(get_module_sell_price(kind, type))
	save_game()
	loadout_changed.emit()


# Modules that only exist built into a hull: the mechanic never sells them.
const NATIVE_ONLY := {
	Kind.HARDPOINT: [HardpointWeapon.Type.DISCOMBOBULATOR, HardpointWeapon.Type.RAM_DOORS],
	Kind.SOFT_POINT: [SoftPoint.Type.MAGNETIC_PICKER],
}

# How the mechanic's lists group each kind's types. Saves store the type numbers, so moving a type
# between groups or renaming a group is safe. A type left out of every group shows under "Other".
const TYPE_GROUPS := {
	Kind.ROOM: [
		["Smelting", [Room.Type.SMELTER, Room.Type.FLASH_SMELTER, Room.Type.RECLAIM_SMELTER]],
		["Storage", [Room.Type.ORE_BIN, Room.Type.INGOT_HOLD, Room.Type.FUEL_TANK, Room.Type.AMMO]],
		["Transfer", [Room.Type.CACHE_CHUTE, Room.Type.MULE_BAY]],
		["Workshop", [Room.Type.FAB_SHOP, Room.Type.REPAIR, Room.Type.ICE_STILL]],
		["Survey", [Room.Type.SOUNDING, Room.Type.SPECIMEN]],
		["Navigation", [Room.Type.GYRO]],
	],
	Kind.HARDPOINT: [
		["Mining", [HardpointWeapon.Type.LASER, HardpointWeapon.Type.DRILL, HardpointWeapon.Type.GRABBER, HardpointWeapon.Type.HYDRAULIC_SPLITTER]],
		["Scanning", [HardpointWeapon.Type.SCANNER, HardpointWeapon.Type.PRECISION_SCANNER]],
		["Tractor beams", [HardpointWeapon.Type.TRACTOR_BEAM, HardpointWeapon.Type.HEAVY_TRACTOR_BEAM, HardpointWeapon.Type.SMART_TRACTOR_BEAM]],
		["Combat", [HardpointWeapon.Type.PROJECTILE_LAUNCHER, HardpointWeapon.Type.PLASMA_GUN, HardpointWeapon.Type.NET_LAUNCHER, HardpointWeapon.Type.BREACHING_LANCE, HardpointWeapon.Type.DEFLECTOR_PROW]],
	],
	Kind.SOFT_POINT: [
		["Cargo", [SoftPoint.Type.INGOT_CANISTER, SoftPoint.Type.ORE_CANISTER, SoftPoint.Type.CACHE_BUOY]],
		["Supplies", [SoftPoint.Type.DROP_TANK, SoftPoint.Type.AMMO_BOX, SoftPoint.Type.FLARE_RACK]],
		["Survey", [SoftPoint.Type.PROBE_RACK, SoftPoint.Type.BEACON_RACK]],
		["Tools", [SoftPoint.Type.ROCK_BOLTER, SoftPoint.Type.HARPOON, SoftPoint.Type.CHARGE_RACK, SoftPoint.Type.MAGNETIC_CLAMP]],
		["Ballast", [SoftPoint.Type.BALLAST]],
	],
	Kind.COMPUTER: [
		["Flight computer", [ComputerModule.Type.BASIC, ComputerModule.Type.TRIM, ComputerModule.Type.TRAJECTORY]],
	],
	Kind.MAIN_THRUSTER: [
		["Standard", [ThrusterModel.Type.STOCK, ThrusterModel.Type.ECON, ThrusterModel.Type.HAMMER, ThrusterModel.Type.BREACHER, ThrusterModel.Type.ARIA]],
		["Special", [ThrusterModel.Type.ION, ThrusterModel.Type.VECTOR, ThrusterModel.Type.BRAKEMAN]],
	],
	Kind.RCS_THRUSTER: [
		["Standard", [ThrusterModel.Type.STOCK, ThrusterModel.Type.ECON, ThrusterModel.Type.HAMMER, ThrusterModel.Type.BREACHER, ThrusterModel.Type.ARIA]],
		["Special", [ThrusterModel.Type.PLATED, ThrusterModel.Type.KETTLE]],
	],
}


# The groups of a kind, as [name, types] pairs, in display order.
static func get_type_groups(kind: Kind) -> Array:
	var all_types := get_types(kind)
	var groups := []
	var placed := []

	for group in TYPE_GROUPS.get(kind, []):
		var types := []

		for type in group[1]:
			if all_types.has(type):
				types.append(type)
				placed.append(type)

		groups.append([group[0], types])

	var rest := []

	for type in all_types:
		if not placed.has(type):
			rest.append(type)

	if not rest.is_empty():
		groups.append(["Other", rest])

	return groups


static func get_type_name(kind: Kind, type: int) -> String:
	match kind:
		Kind.ROOM:
			return Room.TYPE_NAMES.get(type, "?")
		Kind.HARDPOINT:
			return HardpointWeapon.TYPE_NAMES.get(type, "?")
		Kind.COMPUTER:
			return ComputerModule.load_type(type).display_name
		Kind.MAIN_THRUSTER, Kind.RCS_THRUSTER:
			return ThrusterModel.load_type(type).display_name

	return SoftPoint.TYPE_NAMES.get(type, "?")


# Every type of that kind, by number. Not always 0 to n - 1: a removed type leaves a gap (SoftPoint.Type).
static func get_types(kind: Kind) -> Array:
	match kind:
		Kind.ROOM:
			return Room.Type.values()
		Kind.HARDPOINT:
			return HardpointWeapon.Type.values()
		Kind.COMPUTER:
			return ComputerModule.Type.values()
		Kind.MAIN_THRUSTER:
			return ThrusterModel.get_types_for(true)
		Kind.RCS_THRUSTER:
			return ThrusterModel.get_types_for(false)

	return SoftPoint.Type.values()


func _spare_key(kind: Kind, type: int) -> String:
	return "%d:%d" % [kind, type]


# False for modules that no longer exist (the capacitor pack, the generators): saves can still have them.
func _is_known_spare(key: String) -> bool:
	var parts := key.split(":")

	if parts.size() != 2 or not Kind.values().has(int(parts[0])):
		return false

	return get_types(int(parts[0]) as Kind).has(int(parts[1]))


func _add_spare(kind: Kind, type: int, amount: int) -> void:
	var key := _spare_key(kind, type)
	spares[key] = spares.get(key, 0) + amount

	if spares[key] <= 0:
		spares.erase(key)


# The grinder's triage (ship menu): CellMaterials.Id the grinder throws out. Saved right away.
func set_discarded_materials(materials: Array[int]) -> void:
	loadout.discarded.assign(materials)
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

	charge(hull.price)
	ships.append(make_ship(hull_id, false))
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

	if move_modules:
		var old_layout := get_hull_layout(old_ship.hull_id)
		_move_modules(old_ship.hardpoints, loadout.hardpoints, Kind.HARDPOINT, old_layout.fixed_hardpoints)
		_move_modules(old_ship.soft_points, loadout.soft_points, Kind.SOFT_POINT, old_layout.fixed_soft_points)

	save_game()
	loadout_changed.emit()


# Built-in modules (from_fixed) stay with their hull.
func _move_modules(from: Array[int], to: Array[int], kind: Kind, from_fixed: Array[bool]) -> void:
	for i in from.size():
		if from[i] == ShipLoadout.EMPTY or i < from_fixed.size() and from_fixed[i]:
			continue

		var free := to.find(ShipLoadout.EMPTY)

		if free >= 0:
			to[free] = from[i]
		else:
			_add_spare(kind, from[i], 1)

		from[i] = ShipLoadout.EMPTY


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
	return credits < ECONOMY.free_drop_max_fee and storage.is_empty() and gems.is_empty()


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

	if pays_newsletter:
		newsletter.paid_run = run_count # The issue read on the way back

	guild.begin_run()
	save_game()
	var field: Node = load(FIELD_SCENE).instantiate()
	FieldShip.swap(field, get_hull().get_scene())
	Cockpit.swap_in(field, get_hull().brand)
	get_tree().change_scene_to_node(field)
	return true


# For the run report.
func get_run_place_text() -> String:
	if not is_run_active or run_drop == null:
		return "Test run"

	if run_drop.beacon != null:
		return "Beacon %s, %d km into the belt" % [run_drop.beacon.name, roundi(run_drop.depth)]

	return "Drop at %d km into the belt" % roundi(run_drop.depth)


# The ship docked with the mothership. `ore` maps CellMaterials.Id to units (cargo and unsmelted
# chunks alike: smelting only compacts ore). `stones`: the gems from the specimen rooms
# (x = gem id, y = gem cells), for the station's locker. `abandoned`: the player quit the run from
# the pause menu (RunLink.abandon()), leaving the cargo behind.
func end_run_docked(ore: Dictionary[int, float], stones: Array[Vector2i], fuel_left_missing: float, ammo_left_missing: int, beacons_left_missing: int, hull_left: float, pickup_fees: int, abandoned: bool = false) -> void:
	var delivered := ore.duplicate()
	var contracts := guild.settle_run(ore, true, get_guild_rank()) # Deliveries take their ore out of `ore`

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

	fuel_missing = fuel_left_missing
	ammo_missing = ammo_left_missing
	loadout.beacons_missing = beacons_left_missing
	hull_ratio = _apply_insured_repairs(hull_left)
	last_report = {
		"outcome": "docked",
		"abandoned": abandoned,
		"field": get_run_place_text(),
		"ore": ore,
		"stones": stones,
		"fees": run_fees + pickup_fees,
		"hull": hull_left,
		"hull_after": hull_ratio,
		"repair_floor": loadout.repair_floor,
		"delivered": delivered,
		"contracts": contracts,
	}
	_finish_run()


# The ship was destroyed. Cargo is lost. Until the shipyard exists, the Union hands out a
# replacement Bucket, so the only cost is what was in the hold and the insurance outcome.
func end_run_lost(pickup_fees: int) -> void:
	var payout := 0

	if is_run_active:
		var plan := ECONOMY.insurance_plans[run_insurance_index]
		payout = roundi(get_insured_value(plan) * plan.payout_ratio)
		earn(payout)

	# The ship is gone, with its modules. If it was the last one, the Union lends a Bucket with its
	# basic fit, so the player can keep working.
	var no_ore: Dictionary[int, float] = {}
	var contracts := guild.settle_run(no_ore, false, get_guild_rank()) # Field progress is lost with the ship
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
	_finish_run()


func _finish_run() -> void:
	is_run_active = false
	run_beacon = null
	run_fees = 0
	var levels_before := market.levels.duplicate()
	_advance_market()
	var calls := newsletter.score(levels_before, market.levels)

	if not calls.is_empty():
		last_report.newsletter = calls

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


# Switched off (replaced, scrapped) or picked back up. A field no beacon points at is forgotten,
# unless the player is in it: then the run's end decides (BeaconKeeper.save_field()).
func remove_beacon(record: BeaconRecord) -> void:
	beacons.erase(record)

	if not is_field_marked(record.world_seed) and not (is_run_active and record.world_seed == run_field_seed):
		FieldChanges.erase(record.world_seed)

	if not is_run_active:
		save_game()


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


# 30,000 cr plus what the player's ships would sell for, modules included.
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
	charge(amount)
	save_game()
	office_changed.emit()
	return amount


func _get_modules_value(ship: ShipLoadout) -> int:
	var total := 0
	var room_sizes: Array[Vector2] = get_hull_layout(ship.hull_id).room_sizes

	for i in ship.rooms.size():
		if ship.rooms[i] != ShipLoadout.EMPTY and i < room_sizes.size():
			total += roundi(ECONOMY.room_prices.get(ship.rooms[i], 0) * room_sizes[i].x * room_sizes[i].y / ECONOMY.room_reference_area)

	for type in ship.hardpoints:
		if type != ShipLoadout.EMPTY:
			total += ECONOMY.hardpoint_prices.get(type, 0)

	for type in ship.soft_points:
		if type != ShipLoadout.EMPTY:
			total += ECONOMY.soft_point_prices.get(type, 0)

	for type in ship.computers:
		total += ECONOMY.computer_prices.get(type, 0)

	total += get_thruster_price(Kind.MAIN_THRUSTER, ship.main_thrusters[0], ship.hull_id)
	total += get_thruster_price(Kind.RCS_THRUSTER, ship.rcs_thrusters[0], ship.hull_id)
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
		if get_stored(ore_id) < ores[ore_id]:
			return false

	return true


# Pays the credits and takes the ore from the station's storage.
func buy_chart(level: int) -> bool:
	if not can_buy_chart(level):
		return false

	var ores := get_chart_upgrade_ores(level)

	for ore_id in ores:
		storage[ore_id] = get_stored(ore_id) - ores[ore_id]

		if storage[ore_id] <= DUST:
			storage.erase(ore_id)

	chart_level = level
	charge(ECONOMY.chart_prices[level])
	save_game()
	storage_changed.emit()
	office_changed.emit()
	return true


# --- Office: prospectors' tips


func buy_lead(lead: ProspectorLead) -> bool:
	if not prospecting.offers.has(lead) or not can_afford(lead.price):
		return false

	prospecting.buy(lead, run_count)
	charge(lead.price)
	save_game()
	office_changed.emit()
	return true


# Runs left for a bought tip, counting the next one.
func get_lead_runs_left(lead: ProspectorLead) -> int:
	return lead.expires_after_run - run_count


# --- Mining guild


func accept_contract(offer_index: int) -> bool:
	if not guild.accept(offer_index):
		return false

	save_game()
	guild_changed.emit()
	return true


func drop_contract(contract: Contract) -> void:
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
	if amount <= DUST:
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


# --- Saving


func save_game() -> void:
	var data := {
		"version": SAVE_VERSION,
		"credits": credits,
		"storage": _ids_to_strings(storage),
		"gems": gems.map(func(stone: Vector2i) -> Array: return [stone.x, stone.y]),
		"market": market.to_dict(),
		"run_count": run_count,
		"ships": ships.map(func(ship: ShipLoadout) -> Dictionary: return ship.to_dict()),
		"active_ship": active_ship,
		"spares": spares,
		"guild": guild.to_dict(),
		"beacons": beacons.map(func(record: BeaconRecord) -> Dictionary: return record.to_dict()),
		"beacon_count": beacon_count,
		"debt": debt,
		"chart_level": chart_level,
		"newsletter": newsletter.to_dict(),
		"prospecting": prospecting.to_dict(),
		"sold": _ids_to_strings(sold),
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)

	if file == null:
		push_warning("GameState: can't write %s" % SAVE_PATH)
		return

	file.store_string(JSON.stringify(data, "\t"))


# Returns false if there's no usable save.
func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false

	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))

	if not data is Dictionary:
		return false

	if data.get("version", 0) != SAVE_VERSION:
		return false

	credits = int(data.credits)
	storage = _strings_to_ids(data.storage)
	gems.clear()

	for stone in data.get("gems", []):
		gems.append(Vector2i(int(stone[0]), int(stone[1])))
	if data.has("market"):
		market = Market.from_dict(data.market)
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
		if _is_known_spare(key):
			spares[key] = int(data.spares[key])

	for ship in ships:
		if ECONOMY.get_hull(ship.hull_id) == null:
			return false

	if _fit_ships_to_hulls():
		save_game.call_deferred() # Keep the spares that came off removed slots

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
	newsletter = Newsletter.from_dict(data.get("newsletter", {}))
	sold = _strings_to_ids(data.get("sold", {}))
	new_notes.clear()

	if data.has("prospecting"):
		prospecting = Prospecting.from_dict(data.prospecting)
	else:
		prospecting = Prospecting.create()
		prospecting.refresh(run_count)

	return true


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
			ship.rooms = _fit_slots(ship.rooms, counts[0], Kind.ROOM, layout.starting_rooms)
			ship.hardpoints = _fit_slots(ship.hardpoints, counts[1], Kind.HARDPOINT, layout.starting_hardpoints)
			ship.soft_points = _fit_slots(ship.soft_points, counts[2], Kind.SOFT_POINT, layout.starting_soft_points)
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
func _fit_slots(slots: Array[int], count: int, kind: Kind, starting: Array[int]) -> Array[int]:
	var fitted: Array[int] = []

	for i in maxi(slots.size(), count):
		var type: int = ShipLoadout.EMPTY

		if i < slots.size():
			type = slots[i]
		elif i < starting.size():
			type = starting[i]

		if i < count:
			fitted.append(type)
		elif type != ShipLoadout.EMPTY and kind != Kind.ROOM:
			_add_spare(kind, type, 1)

	return fitted


# A save that can't be loaded is kept aside (save.json.bak) before a new game writes over it.
func _back_up_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(SAVE_PATH), ProjectSettings.globalize_path(SAVE_PATH + ".bak"))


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

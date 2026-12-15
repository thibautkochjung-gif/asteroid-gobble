class_name EconomyConfig
extends Resource

# Every number of the economy, in one place. The first draft comes from the "Economy balance" sheet
# on the Drive (01 Game design): keep the two in step when tuning.
# Ore base prices are the materials' own `value` (Asteroids/Materials/*.tres), so the scanner's
# estimates and the market agree.

@export var starting_credits: int = 1500

@export_group("Market")
## Units of an ore the market absorbs before its price has dropped by price_drop_per_depth.
## Keys are CellMaterials.Id values: 2 water ice, 3 iron, 4 cobalt, 5 gold, 6 platinum; factory products
## 9 sintered block, 10 steel plate, 11 cobalt alloy, 12 platinum catalyst.
@export var market_depth: Dictionary[int, float] = {}
@export_range(0.0, 1.0) var price_drop_per_depth: float = 0.5 # Selling one full depth takes this share off the base price
@export_range(0.0, 1.0) var price_floor: float = 0.4 # Selling never pushes a price below this share of what the market pays
@export_range(0.0, 1.0) var price_recovery_per_run: float = 0.35 # Share of the sales pressure undone after each run
## How much each ore's market moves on its own after a run (standard deviation of the log step).
## Rare ores are jumpier. Ores missing here use 0.06.
@export var market_volatility: Dictionary[int, float] = { 2: 0.04, 3: 0.05, 4: 0.07, 5: 0.09, 6: 0.12 }
@export_range(0.0, 1.0) var market_reversion: float = 0.2 # Share of the gap to the base level closed each run, outside swings
@export var market_level_limits: Vector2 = Vector2(0.3, 3.0) # The market level never leaves this range
@export_range(0.0, 1.0) var swing_chance_per_run: float = 0.1 # Chance per ore and per run that a surge or slump starts
@export var surge_targets: Vector2 = Vector2(1.25, 2.2) # Level a surge heads for: mild (x) to wild (y). Mild is more common
@export var slump_targets: Vector2 = Vector2(0.8, 0.45) # Same for slumps
@export var swing_pull: Vector2 = Vector2(0.15, 0.4) # Share of the gap to the target closed per run, on average
@export var swing_runs: Vector2i = Vector2i(2, 7) # How many runs a swing lasts. Hidden from the player
@export_range(0.0, 1.0) var rumour_chance: float = 0.6 # Chance that a swing starts with a rumour at the exchange

@export_group("Services")
@export var fuel_price: float = 2.0 # Credits per fuel unit
@export var ammo_price: float = 3.0 # Credits per round
@export var beacon_price: float = 60.0 # Credits per beacon, bought at undock like fuel
@export var drone_price: float = 450.0 # Credits per mule (mule bay), bought at undock like beacons
@export var cutter_repair_price: float = 9000.0 # Credits to rebuild one fully worn cutter drone (the Lyre's). Charged with the hull repair, never covered by insurance
@export var canister_price: float = 120.0 # Credits per cache chute canister, bought at undock like beacons
@export var pickup_fee_multiplier: float = 1.5 # Pickup call fee = the run's drop fee × this
@export_range(0.0, 1.0) var repair_cost_ratio: float = 0.3 # Repairing a fully broken hull costs this share of its value
@export_range(0.0, 1.0) var repair_reminder_threshold: float = 0.7 # The undock screen warns below this hull ratio

@export_group("Ship")
@export var hulls: Array[HullDefinition] = []
@export var starting_hull: StringName = &"bucket"
@export_range(0.0, 1.0) var hull_sell_back_rate: float = 0.9 # Share of a hull's price the shipyard pays back (GameState.get_ship_sell_breakdown)

@export_group("Modules")
## Module prices, keyed by type (Room.Type, HardpointWeapon.Type, SoftPoint.Type values; computers
## by their model's Type).
## A room's price is for a slot of room_reference_area and scales with the slot's area: rooms take
## the size of their slot.
@export var room_prices: Dictionary[int, int] = {}
@export var room_reference_area: float = 3840.0 # px². The Bucket's middle slot (64x60)
@export var hardpoint_prices: Dictionary[int, int] = {}
@export var soft_point_prices: Dictionary[int, int] = {}
@export var grinder_prices: Dictionary[int, int] = {} # GrinderModel.Type values. Every hull comes with a basic drum
@export var computer_prices: Dictionary[int, int] = {} # ComputerModule.Type values. A model left out isn't sold: it only comes built into a hull (the trim computer, Meridian ships)
## A set of thrusters is priced from the hull's stock set: credits per unit of its total stock
## thrust, times the model's price_ratio (ThrusterModel). Bigger engines cost more to replace.
@export var main_thruster_price_per_thrust: float = 0.7
@export var rcs_thruster_price_per_thrust: float = 0.6
@export_range(0.0, 1.0) var sell_back_rate: float = 0.8 # Share of the price paid back for a module in perfect condition
## Disassembly at the mechanic: a module gives ores and salvage parts worth this share of what the
## module itself is worth (GameState.get_disassembly_yield).
@export_range(0.0, 1.0) var disassembly_share: float = 0.6
## Repairing a worn module at the mechanic: the missing share of its value, times this.
@export_range(0.0, 2.0) var module_repair_ratio: float = 0.6

@export_group("Guild")
# Contract rewards were halved in dec. 2026: field contracts stack with mining in the same run, so at
# the old numbers two of them paid more than a full Bucket of ore.

## Completed contracts needed for each guild rank, indexed by rank (0 and 1 unused: rank I from the
## start). The rank sets how big the offers are (the "tier" below).
@export var rank_contracts: Array[int] = [0, 0, 6, 16] # Was [0, 0, 3, 8] until dec. 2026: tier III came by the 4th run
@export var delivery_value_per_tier: float = 600.0 # Market value of the ore a delivery asks for, at tier I (grows as tier^1.3)
@export var sample_premium: float = 2.0 # Core sample: the seen ore cells asked for × their base price × this…
@export var sample_base_reward: float = 100.0 # … plus this × tier
@export var delivery_premium: float = 1.25 # A delivery pays its ore's base value × this
@export var rush_premium: float = 1.6
@export var water_delivery_multiplier: float = 1.5 # Water ice deliveries (normal and rush) pay this many times more: ice is cheap and mostly for fuel
@export_range(0.1, 1.0) var rush_amount_ratio: float = 0.6 # Rush deliveries ask for less
@export var max_delivery_units: float = 160.0 # Several Bucket runs: its ore bin is only the front half of its room
@export var speed_trial_base: float = 200.0 # m/s. Target = base + per_tier × tier, plus 0-50
@export var speed_trial_per_tier: float = 100.0
@export var speed_trial_reward_per_ms: float = 1.0 # × target × tier
@export_range(0.0, 1.0) var speed_trial_min_cargo: float = 0.5 # Speed only counts while the fullest store is at least this full
@export_range(0.0, 1.0) var giant_survey_share: float = 0.4 # Surveys that ask for giants. The others ask for cells of an ore
@export var survey_reward_per_giant: float = 450.0 # × giants × tier
@export var survey_value_per_tier: float = 1200.0 # Ore survey: market value of the cells to scan, at tier I (grows as tier^1.3)
@export var max_survey_cells: float = 300.0
@export var survey_premium: float = 0.3 # An ore survey pays its cells' base value × this
@export var tow_reward_per_cell: float = 1.5 # Plus tow_base_reward × tier
@export var tow_base_reward: float = 100.0
@export var claim_reward_per_beacon: float = 180.0 # × tier

@export_group("Factories")
## Station factories (Factories): leased at the fabrication deck, they turn what the player brings
## back into products, but only while the player is out in the belt. Numbers from the "Factories" and
## "Recipes" tabs of the Economy balance sheet.
@export var factory_rank: int = 2 # Guild rank needed to lease the first factory
@export var first_factory_price: int = 15000
@export var factory_price_multiplier: float = 1.6 # Each factory costs this many times the one before
@export var max_factories: int = 6
@export_range(0.0, 1.0) var recipe_switch_fee_ratio: float = 0.2 # Changing recipe costs this share of the first factory's price
@export var factory_retool_time: float = 300.0 # s of time in the belt with no output after a recipe change
@export var staff_wage_per_hour: float = 150.0 # Credits per staff member per hour in the belt, paid at each cycle's start
@export var factory_recipes: Array[FactoryRecipe] = [
	preload("res://Economy/Factories/Recipes/sintered_block.tres"),
	preload("res://Economy/Factories/Recipes/steel_plate.tres"),
	preload("res://Economy/Factories/Recipes/cobalt_alloy.tres"),
	preload("res://Economy/Factories/Recipes/platinum_catalyst.tres"),
	preload("res://Economy/Factories/Recipes/plasma_catalyst.tres"), # Wreck salvage in, see WreckSalvage
	preload("res://Economy/Factories/Recipes/avionics_kit.tres"),
	preload("res://Economy/Factories/Recipes/refit_drive.tres"),
]

@export_group("Drops")
## The belt the mothership drops players in. Each run draws a new one from its seed (BeltRoute).
@export var belt: BeltSettings = preload("res://Asteroids/Belt/belt.tres")
## Line fare: what the mothership charges to carry you to a depth, before the transfer. A flat
## drop_fare_top down to drop_fare_flat_share of the belt's reference depth (the old 100 km edge),
## then it grows with the square of the depth past that point, up to drop_fare_reference there.
## Deeper, it keeps the same slope and bends up to drop_fare_bottom at the belt's far edge.
@export var drop_fare_top: float = 40.0
@export var drop_fare_reference: float = 2000.0 # Was drop_fare_bottom when the belt ended at 100 km
@export var drop_fare_bottom: float = 20000.0
@export_range(0.0, 1.0) var drop_fare_flat_share: float = 0.15 # Was 0.5 until dec. 2026: the fee starts rising at 30 % of that depth
@export var transfer_per_km: float = 0.08 # Drop fee = line fare × (1 + this × km between the route and the drop point)
@export var free_drop_max_fee: int = 300 # Broke and nothing to sell: drops up to this fee are free (uninsured)
@export var run_seed_base: int = 7919 # Run seeds are this + the run number: a new belt every run

@export_group("Run options")
@export var insurance_plans: Array[InsurancePlan] = []

@export_group("Office")
@export var credit_base_limit: int = 10000 # Credit limit = this + the resale value of the player's ships
@export_range(0.0, 1.0) var credit_interest: float = 0.05 # Added to the debt at each undock
## The Belt Ledger, by tier (0 = not subscribed): price of an issue, and the chance each call is right.
@export var newsletter_prices: Array[int] = [0, 300, 1100, 3200]
@export var newsletter_accuracy: Array[float] = [0.0, 0.6, 0.75, 0.9]
## Cartography upgrades, by chart level (0 = the chart the office comes with): credits, and ore taken
## from the station's storage (CellMaterials.Id -> units).
@export var chart_prices: Array[int] = [0, 2000, 6000, 13300]
@export var chart_ores: Array[Dictionary] = [{}, { 3: 20, 4: 7 }, { 4: 20, 5: 3 }, { 5: 10, 6: 3 }]
@export var lead_lifetime_runs: int = 3 # A bought prospector's tip can be used for this many runs


func get_market_depth(ore_id: int) -> float:
	return market_depth.get(ore_id, 400.0)


func get_market_volatility(ore_id: int) -> float:
	return market_volatility.get(ore_id, 0.06)


func get_hull(id: StringName) -> HullDefinition:
	for hull in hulls:
		if hull.id == id:
			return hull

	return null

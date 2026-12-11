class_name CellMaterials
extends RefCounted

# Every material an asteroid cell can be made of. Cells store an Id (an int): dictionaries of ints
# stay light, and the values live in one place, the .tres files next to this script.
#
# Rock makes up most of every asteroid: about half tough, half soft.
# Ores, loosely based on real asteroid classes:
# - Water ice: C-type (carbonaceous) asteroids, the most common kind. Cheap: it's there for the
#   modules that make fuel, not to make money. It isn't rolled like the other ores: about a quarter
#   of all asteroids hold small veins of it, on top of their ore if they have some, the same
#   everywhere in the belt (AsteroidBlueprint._place_ice_veins).
# - Iron: M-type (metallic) asteroids. Very hard, low value per unit.
# - Cobalt: S-type (stony) asteroids, mixed into their metal grains.
# - Gold: S-type and M-type asteroids. Soft for a metal.
# - Platinum: the platinum-group metals (platinum, iridium, rhodium) of M-type asteroids.
#   The rarest and the most valuable.
# Gems (is_gem): stones buried deep inside some rocks, more often and bigger deeper in the belt
# (AsteroidBlueprint._place_gems). Not ore: never smelted, never ground, sold whole from a specimen
# room, worth more the bigger they are (get_gem_value).
# - Tanzanite: blue-violet zoisite. The common gem, worth less than ruby.
# - Ruby: red corundum. Very hard, rare, very valuable. Only deep in the belt.
# Products (PRODUCTS): not found in asteroids. Station factories make them from what the player brings
# back (Factories); they're stored and sold like ore. Their .tres files sit with the recipes.
# Gases (GASES, in Gas/): pockets of gas sealed inside some rocks (AsteroidBlueprint._place_gas_pockets),
# bigger deeper in the belt. One pocket cell holds Asteroid.GAS_PER_CELL units. Never ground or smelted:
# a gas straw or a siphon drains a pocket into a gas bladder room, and an opened pocket vents into
# space, where the hangar can scoop it (GasField, HangarGas). Sold by the unit at the exchange.
# - Methane: the common one. Cheap.
# - Helium-3: fusion fuel. Worth a lot more, commoner deeper.
# - Vitriol: an acid fume, only deep in the belt. Eats at the hull of a ship sitting in it, and pays well.
# - Mixed gas: never in a pocket. What a gas bladder holds once a second kind of gas got pumped into it
#   (GasBladderRoom). Low grade, cheaper than methane.
# Salvage (SALVAGE, in Salvage/): the parts of a wreck (WreckSalvage), by the part they come from.
# They count as ore everywhere (bins, smelters, the exchange). Smelted, they come back "for parts":
# a few metals, worth less than the part (get_parts_yield). Hull plating is the wreck's frame:
# like rock, it only gives traces of its wreck's ore_type (iron).

enum Id { SOFT_ROCK, TOUGH_ROCK, WATER_ICE, IRON, COBALT, GOLD, PLATINUM, TANZANITE, RUBY, SINTERED_BLOCK, STEEL_PLATE, COBALT_ALLOY, PLATINUM_CATALYST, HULL_PLATE, ELECTRONICS, PLASMA_CELL, CAPACITOR_BANK, NAV_CORE, COMMS_ARRAY, FLIGHT_COMPUTER, DRIVE_MOTOR, TURBOPUMP, INJECTOR, ACTUATOR, SERVO_WINCH, MAG_COIL, REFIT_DRIVE, AVIONICS_KIT, METHANE, HELIUM_3, VITRIOL, MIXED_GAS } # New ids go at the end: cells and saves store them as numbers

# Ids below this are what asteroid cells can be made of. The rest are factory products.
const CELL_COUNT: int = Id.RUBY + 1
const ROCKS: Array[int] = [Id.SOFT_ROCK, Id.TOUGH_ROCK]

const ORES: Array[int] = [Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM]
# The ores an asteroid's ore_type is rolled from: one of them per asteroid. Water ice is apart.
const VALUABLE_ORES: Array[int] = [Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM]
const GEMS: Array[int] = [Id.TANZANITE, Id.RUBY]
# What the exchange trades: ores by the unit, gems by the stone.
const TRADED: Array[int] = [Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM, Id.TANZANITE, Id.RUBY]
const PRODUCTS: Array[int] = [Id.SINTERED_BLOCK, Id.STEEL_PLATE, Id.COBALT_ALLOY, Id.PLATINUM_CATALYST, Id.REFIT_DRIVE, Id.AVIONICS_KIT]
const GASES: Array[int] = [Id.METHANE, Id.HELIUM_3, Id.VITRIOL]
const SALVAGE: Array[int] = [Id.ELECTRONICS, Id.PLASMA_CELL, Id.CAPACITOR_BANK, Id.NAV_CORE, Id.COMMS_ARRAY, Id.FLIGHT_COMPUTER, Id.DRIVE_MOTOR, Id.TURBOPUMP, Id.INJECTOR, Id.ACTUATOR, Id.SERVO_WINCH, Id.MAG_COIL]
# Everything a cell in space can be made of: rocks, ores, gems, then wreck plating and salvage.
const CELL_IDS: Array[int] = [Id.SOFT_ROCK, Id.TOUGH_ROCK, Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM, Id.TANZANITE, Id.RUBY, Id.HULL_PLATE, Id.ELECTRONICS, Id.PLASMA_CELL, Id.CAPACITOR_BANK, Id.NAV_CORE, Id.COMMS_ARRAY, Id.FLIGHT_COMPUTER, Id.DRIVE_MOTOR, Id.TURBOPUMP, Id.INJECTOR, Id.ACTUATOR, Id.SERVO_WINCH, Id.MAG_COIL]
# Smelted salvage is worth this share of the part, in metals. More than the same parts ground
# (WreckSalvage.GRIND_KEEP), less than the parts kept whole.
const PARTS_SMELT_SHARE: float = 0.55
# Everything the exchange lists and prices: TRADED, then the factory products.
const EXCHANGE: Array[int] = [Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM, Id.TANZANITE, Id.RUBY, Id.SINTERED_BLOCK, Id.STEEL_PLATE, Id.COBALT_ALLOY, Id.PLATINUM_CATALYST, Id.REFIT_DRIVE, Id.AVIONICS_KIT, Id.METHANE, Id.HELIUM_3, Id.VITRIOL, Id.MIXED_GAS, Id.ELECTRONICS, Id.PLASMA_CELL, Id.CAPACITOR_BANK, Id.NAV_CORE, Id.COMMS_ARRAY, Id.FLIGHT_COMPUTER, Id.DRIVE_MOTOR, Id.TURBOPUMP, Id.INJECTOR, Id.ACTUATOR, Id.SERVO_WINCH, Id.MAG_COIL]

# Same order as the Id enum.
const ALL := [
	preload("res://Asteroids/Materials/soft_rock.tres"),
	preload("res://Asteroids/Materials/tough_rock.tres"),
	preload("res://Asteroids/Materials/water_ice.tres"),
	preload("res://Asteroids/Materials/iron.tres"),
	preload("res://Asteroids/Materials/cobalt.tres"),
	preload("res://Asteroids/Materials/gold.tres"),
	preload("res://Asteroids/Materials/platinum.tres"),
	preload("res://Asteroids/Materials/tanzanite.tres"),
	preload("res://Asteroids/Materials/ruby.tres"),
	preload("res://Economy/Factories/Products/sintered_block.tres"),
	preload("res://Economy/Factories/Products/steel_plate.tres"),
	preload("res://Economy/Factories/Products/cobalt_alloy.tres"),
	preload("res://Economy/Factories/Products/platinum_catalyst.tres"),
	preload("res://Asteroids/Materials/Salvage/hull_plate.tres"),
	preload("res://Asteroids/Materials/Salvage/electronics.tres"),
	preload("res://Asteroids/Materials/Salvage/plasma_cell.tres"),
	preload("res://Asteroids/Materials/Salvage/capacitor_bank.tres"),
	preload("res://Asteroids/Materials/Salvage/nav_core.tres"),
	preload("res://Asteroids/Materials/Salvage/comms_array.tres"),
	preload("res://Asteroids/Materials/Salvage/flight_computer.tres"),
	preload("res://Asteroids/Materials/Salvage/drive_motor.tres"),
	preload("res://Asteroids/Materials/Salvage/turbopump.tres"),
	preload("res://Asteroids/Materials/Salvage/injector.tres"),
	preload("res://Asteroids/Materials/Salvage/actuator.tres"),
	preload("res://Asteroids/Materials/Salvage/servo_winch.tres"),
	preload("res://Asteroids/Materials/Salvage/mag_coil.tres"),
	preload("res://Economy/Factories/Products/refit_drive.tres"),
	preload("res://Economy/Factories/Products/avionics_kit.tres"),
	preload("res://Asteroids/Materials/Gas/methane.tres"),
	preload("res://Asteroids/Materials/Gas/helium_3.tres"),
	preload("res://Asteroids/Materials/Gas/vitriol.tres"),
	preload("res://Asteroids/Materials/Gas/mixed_gas.tres"),
]

# What buried ore looks like until it has been seen.
const HIDDEN_ORE_LOOK: Id = Id.TOUGH_ROCK


static func get_material(id: int) -> CellMaterial:
	return ALL[id]


static func is_ore(id: int) -> bool:
	return get_material(id).is_ore


static func is_valuable_ore(id: int) -> bool:
	return VALUABLE_ORES.has(id)


static func is_gem(id: int) -> bool:
	return get_material(id).is_gem


static func is_product(id: int) -> bool:
	return PRODUCTS.has(id)


static func is_salvage(id: int) -> bool:
	return get_material(id).is_salvage


# One unit of salvage, smelted "for parts": CellMaterials.Id of a metal -> units of it.
# Worth PARTS_SMELT_SHARE of the part at base prices, split by the material's parts_metals.
static func get_parts_yield(id: int) -> Dictionary[int, float]:
	var cell_material := get_material(id)
	var metals: Dictionary[int, float] = {}
	var total_share := 0.0

	for metal in cell_material.parts_metals:
		total_share += cell_material.parts_metals[metal]

	if total_share <= 0.0:
		return metals

	for metal in cell_material.parts_metals:
		var credits := cell_material.value * PARTS_SMELT_SHARE * cell_material.parts_metals[metal] / total_share
		metals[metal] = credits / get_material(metal).value

	return metals


static func is_gas(id: int) -> bool:
	return get_material(id).is_gas


static func is_rock(id: int) -> bool:
	return ROCKS.has(id)


# Ore, gems and gas look like tough rock while buried: the player only sees them once revealed.
static func is_hidden_when_buried(id: int) -> bool:
	var cell_material := get_material(id)
	return cell_material.is_ore or cell_material.is_gem or cell_material.is_gas


# Ore and gems show once they're within the visible band of open space. Gas doesn't: a pocket shows
# only to a scanner or a probe (or once it's open, and then it's gone).
static func shows_in_band(id: int) -> bool:
	var cell_material := get_material(id)
	return cell_material.is_ore or cell_material.is_gem


# What a stone of `cells` gem cells is worth at base price: value per cell, doubled every
# gem_doubling_cells cells past the first. A stone twice as big is worth far more than two.
# A star stone (OreTraits.is_star) is worth STAR_FACTOR more on top.
static func get_gem_size_factor(id: int, cells: int) -> float:
	return pow(2.0, (cells - 1) / get_material(id).gem_doubling_cells) * OreTraits.get_star_factor(id, cells)


# "Ruby", or "Star ruby" for a star stone.
static func get_gem_name(id: int, cells: int) -> String:
	var gem_name := get_material(id).display_name
	return "Star " + gem_name.to_lower() if OreTraits.is_star(id, cells) else gem_name


static func get_gem_value(id: int, cells: int) -> float:
	return get_material(id).value * cells * get_gem_size_factor(id, cells)


# What the player sees: ore that hasn't been seen yet looks like tough rock.
static func get_display_id(id: int, is_revealed: bool) -> int:
	if is_revealed or not is_hidden_when_buried(id):
		return id

	return HIDDEN_ORE_LOOK


# A valuable ore, weighted by spawn_weight: common ores come up more often. Belt fields weigh ores
# by depth instead (BeltSettings.get_ore_weights). Pass a seeded rng for a repeatable pick.
static func pick_ore_type(rng: RandomNumberGenerator = null) -> int:
	return pick_ore_from(VALUABLE_ORES, rng)


# One of these ores, weighted by spawn_weight.
static func pick_ore_from(ores: Array[int], rng: RandomNumberGenerator = null) -> int:
	var weights := PackedFloat32Array()

	for id in ores:
		weights.append(get_material(id).spawn_weight)

	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()

	return ores[rng.rand_weighted(weights)]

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

enum Id { SOFT_ROCK, TOUGH_ROCK, WATER_ICE, IRON, COBALT, GOLD, PLATINUM, TANZANITE, RUBY, SINTERED_BLOCK, STEEL_PLATE, COBALT_ALLOY, PLATINUM_CATALYST } # New ids go at the end: cells and saves store them as numbers

# Ids below this are what asteroid cells can be made of. The rest are factory products.
const CELL_COUNT: int = Id.RUBY + 1
const ROCKS: Array[int] = [Id.SOFT_ROCK, Id.TOUGH_ROCK]

const ORES: Array[int] = [Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM]
# The ores an asteroid's ore_type is rolled from: one of them per asteroid. Water ice is apart.
const VALUABLE_ORES: Array[int] = [Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM]
const GEMS: Array[int] = [Id.TANZANITE, Id.RUBY]
# What the exchange trades: ores by the unit, gems by the stone.
const TRADED: Array[int] = [Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM, Id.TANZANITE, Id.RUBY]
const PRODUCTS: Array[int] = [Id.SINTERED_BLOCK, Id.STEEL_PLATE, Id.COBALT_ALLOY, Id.PLATINUM_CATALYST]
# Everything the exchange lists and prices: TRADED, then the factory products.
const EXCHANGE: Array[int] = [Id.WATER_ICE, Id.IRON, Id.COBALT, Id.GOLD, Id.PLATINUM, Id.TANZANITE, Id.RUBY, Id.SINTERED_BLOCK, Id.STEEL_PLATE, Id.COBALT_ALLOY, Id.PLATINUM_CATALYST]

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
	return id >= CELL_COUNT


static func is_rock(id: int) -> bool:
	return ROCKS.has(id)


# Ore and gems look like tough rock while buried: the player only sees them once revealed.
static func is_hidden_when_buried(id: int) -> bool:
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

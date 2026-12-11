class_name OreTraits
extends RefCounted

# What a seasoned miner can learn about each ore and gem, and use to find it. The same data drives
# the field (AsteroidSectorPlanner, AsteroidBlueprint) and the field notes in the captain's office
# (OfficePanel), so a note always says what the generator does.
#
# - Size: some ores are more common in small rocks, others in big ones. Gems: rubies in giants.
# - Depth in the rock: some ore veins start near the surface, others in the hidden core.
# - Partner (affinity): an ore cluster that rolls one ore of a pair often gets the other too.
#   Pairs are a cheap ore and a dear one. Gems have a host ore instead: a rock carrying it holds
#   that gem more often.
# - Place in the cluster: the dear ore of a pair sits toward the middle, the cheap one at the edge.
# - Seam: the rock a vein grows into. Splitters crack along soft rock, so they open soft-rock veins.
# - Spall: the small rocks around a giant carry a few visible flecks of the giant's ore.
#
# Gem quirks, on top of size, host ore and seam:
# - Twins (tanzanite): a rock with one stone often holds a second, smaller one a few cells away.
# - Dust tell (tanzanite): the drill's dust is tinged with the gem's colour anywhere on a rock that
#   holds one (Drill._get_dust_color).
# - Dark host (ruby): a rock holding one has much more tough rock than usual (AsteroidBlueprint).
# - Star (ruby): a stone of STAR_CELLS or more sells for STAR_FACTOR more (CellMaterials.get_gem_size_factor).
# - Glow (ruby): a cut within GLOW_RANGE cells of a buried stone lights it up, a faint red pulse
#   through the rock (Asteroid._light_glowing_gems, asteroid.gdshader).
#
# A note unlocks once `at` units of that ore have been sold (gem cells for gems), at the exchange
# or through a guild delivery (GameState.record_sale). Rocks are known from the start (ROCK_NOTES).

enum Size { ANY, SMALL, BIG }
enum Depth { ANY, SURFACE, CORE }
enum Place { NONE, EDGE, MIDDLE }

const BIG_RADIUS: float = 24.0 # Cells. From here a rock is "big" (about 200 px across)
const GIANT_RADIUS: float = 64.0 # Cells. From here a rock is a giant (about 500 px across)
const SIZE_FAVOURED: float = 1.6 # An ore's weight in rocks of the size it likes
const SIZE_DISFAVOURED: float = 0.3 # ... and in the others
const PLACE_STRONG: float = 2.5 # Weight of a MIDDLE ore at the centre of a cluster, of an EDGE ore at its rim
const PLACE_WEAK: float = 0.3 # ... and at the other end
const PARTNER_CHANCE: float = 0.85 # A cluster with one ore of a pair gets the other (if the depth allows it)
const SEAM_PULL: float = 0.85 # Chance a growing vein takes its next cell from its own rock, when it can
const ICE_SMALL_FACTOR: float = 1.25 # Ice chance × this in small rocks...
const ICE_BIG_FACTOR: float = 0.4 # ... and × this in big ones
const SPALL_CHANCE: float = 0.7 # Share of a giant's small neighbours that carry flecks of its ore
const SPALL_MAX_RADIUS: float = 12.0 # Cells. Only rocks up to this size carry flecks
const HOST_GEM_FACTOR: float = 2.0 # Gem chance × this in a rock carrying the gem's host ore
const GIANT_RUBY_FACTOR: float = 3.0 # Ruby share × this in a giant...
const SMALL_RUBY_FACTOR: float = 0.2 # ... and × this in smaller rocks
const TWIN_CHANCE: float = 0.6 # Share of the stones of a twinning gem that come with a twin
const TWIN_SIZE_SHARE: float = 0.5 # The twin's size × the first stone's
const TWIN_MIN_DISTANCE: float = 5.0 # Cells between the two stones' first cells
const TWIN_MAX_DISTANCE: float = 12.0
const DUST_TINT: float = 0.45 # How far the drill's dust and smoke move toward the gem's colour
const GLOW_RANGE: float = 15.0 # Cells. A cut this close to a buried glowing gem lights it up
const STAR_CELLS: int = 12 # A star gem this big or bigger is a star stone...
const STAR_FACTOR: float = 1.5 # ... and sells for this much more
const DARK_HOST_TOUGH_RATIO: float = 0.75 # Share of tough rock in a rock holding a dark-host gem (most rocks: 0.5)

const SOFT := CellMaterials.Id.SOFT_ROCK
const TOUGH := CellMaterials.Id.TOUGH_ROCK

const DATA := {
	CellMaterials.Id.WATER_ICE: {
		"size": Size.SMALL, "depth": Depth.ANY, "partner": -1, "place": Place.NONE, "seam": SOFT, "spall": true,
		"notes": [
			{ "kind": "SIZE", "at": 300, "title": "Small rocks", "text": "Ice is more common in rocks under about 200 px across. Big rocks hold it less often." },
			{ "kind": "SEAMS", "at": 1000, "title": "Soft rock", "text": "Ice veins follow soft rock. A splitter crack tends to open them." },
			{ "kind": "SPALL", "at": 2500, "title": "Flecks in the gravel", "text": "Ice flecks in the small rocks around a giant mean the giant has ice inside." },
		],
	},
	CellMaterials.Id.IRON: {
		"size": Size.ANY, "depth": Depth.SURFACE, "partner": CellMaterials.Id.PLATINUM, "place": Place.EDGE, "seam": TOUGH, "spall": false,
		"notes": [
			{ "kind": "DEPTH", "at": 150, "title": "Near the surface", "text": "Iron turns up in rocks of every size, and its veins start near the surface, where you can see them." },
			{ "kind": "AFFINITY", "at": 400, "title": "Points to platinum", "text": "Ore clusters with iron sometimes hold platinum too, where the belt is deep enough for it. Look in the middle.", "link": CellMaterials.Id.PLATINUM },
			{ "kind": "POSITION", "at": 1000, "title": "Edge of the cluster", "text": "Iron rocks sit toward the outside of a cluster. Head for the middle." },
			{ "kind": "SEAMS", "at": 2000, "title": "Tough rock", "text": "Iron veins run through tough rock. A splitter crack goes around them, so drill." },
		],
	},
	CellMaterials.Id.COBALT: {
		"size": Size.SMALL, "depth": Depth.ANY, "partner": CellMaterials.Id.GOLD, "place": Place.EDGE, "seam": SOFT, "spall": false,
		"notes": [
			{ "kind": "SIZE", "at": 100, "title": "Small rocks", "text": "Cobalt is more common in rocks under about 200 px across, small enough to load whole." },
			{ "kind": "AFFINITY", "at": 300, "title": "Points to gold", "text": "Ore clusters with cobalt sometimes hold gold too. Look in the middle.", "link": CellMaterials.Id.GOLD },
			{ "kind": "POSITION", "at": 700, "title": "Edge of the cluster", "text": "Cobalt rocks sit toward the outside of a cluster. Head for the middle." },
			{ "kind": "SEAMS", "at": 1500, "title": "Soft rock", "text": "Cobalt veins follow soft rock. Split the rock and the crack often runs through the vein." },
		],
	},
	CellMaterials.Id.GOLD: {
		"size": Size.BIG, "depth": Depth.CORE, "partner": CellMaterials.Id.COBALT, "place": Place.MIDDLE, "seam": SOFT, "spall": true,
		"notes": [
			{ "kind": "SIZE", "at": 20, "title": "Core of big rocks", "text": "Gold prefers rocks over about 200 px across, and starts deep, below the layers you can see. Scan or cut in." },
			{ "kind": "AFFINITY", "at": 50, "title": "Found with cobalt", "text": "Ore clusters with gold often hold cobalt too, and cobalt is the one you find first.", "link": CellMaterials.Id.COBALT },
			{ "kind": "POSITION", "at": 100, "title": "Middle of the cluster", "text": "Gold rocks sit toward the middle of a cluster, with the cobalt around them." },
			{ "kind": "SEAMS", "at": 180, "title": "Soft rock", "text": "Gold veins follow soft rock. A splitter crack often runs right through them." },
			{ "kind": "SPALL", "at": 300, "title": "Flecks in the gravel", "text": "Gold flecks in the small rocks around a giant mean gold in the giant." },
		],
	},
	CellMaterials.Id.PLATINUM: {
		"size": Size.BIG, "depth": Depth.CORE, "partner": CellMaterials.Id.IRON, "place": Place.MIDDLE, "seam": -1, "spall": true,
		"notes": [
			{ "kind": "SIZE", "at": 20, "title": "Core of big rocks", "text": "Platinum prefers rocks over about 200 px across, and starts deep, below the layers you can see. In a small rock it's a lucky find." },
			{ "kind": "AFFINITY", "at": 50, "title": "Found with iron", "text": "Ore clusters with platinum nearly always hold iron too, and iron is the one you see first.", "link": CellMaterials.Id.IRON },
			{ "kind": "POSITION", "at": 100, "title": "Middle of the cluster", "text": "Platinum rocks sit toward the middle of a cluster, with the iron around them." },
			{ "kind": "SPALL", "at": 200, "title": "Flecks in the gravel", "text": "Bright flecks in the small rocks around a giant mean platinum in the giant." },
		],
	},
	CellMaterials.Id.TANZANITE: {
		"size": Size.ANY, "depth": Depth.ANY, "partner": CellMaterials.Id.COBALT, "place": Place.NONE, "seam": SOFT, "spall": false,
		"twins": true, "dust_tell": true,
		"notes": [
			{ "kind": "PRICE", "at": 0, "title": "Bigger is better", "text": "A tanzanite sells by the stone, and the price per cell doubles about every 8 cells. Bring stones home whole, in a specimen room, a net or bolted to the hull. The grinder turns them into grit worth a fraction of that." },
			{ "kind": "SIZE", "at": 30, "title": "Away from giants", "text": "Tanzanite is found in rocks of most sizes. Deep in the belt, a stone in a giant is more likely a ruby." },
			{ "kind": "TWINS", "at": 60, "title": "Twin stones", "text": "A rock with one tanzanite often has a second, smaller stone a few cells away. Found one? Keep cutting around it." },
			{ "kind": "AFFINITY", "at": 80, "title": "Near cobalt", "text": "Rocks that carry cobalt hold tanzanite more often.", "link": CellMaterials.Id.COBALT },
			{ "kind": "DUST", "at": 120, "title": "Blue dust", "text": "Drill a rock that holds a tanzanite and the dust comes out tinged blue, wherever you bite. One bite tells you if it's worth digging." },
			{ "kind": "SEAMS", "at": 180, "title": "Soft rock", "text": "Tanzanite grows into soft rock, which is quicker to cut away." },
		],
	},
	CellMaterials.Id.RUBY: {
		"size": Size.BIG, "depth": Depth.ANY, "partner": CellMaterials.Id.PLATINUM, "place": Place.NONE, "seam": TOUGH, "spall": false,
		"glow": true, "star": true, "dark_host": true,
		"notes": [
			{ "kind": "PRICE", "at": 0, "title": "Bigger is better", "text": "A ruby sells by the stone, and the price per cell doubles about every 6 cells. Bring stones home whole, in a specimen room, a net or bolted to the hull. The grinder turns them into grit worth a fraction of that." },
			{ "kind": "SIZE", "at": 15, "title": "Giants", "text": "Rubies are far more likely in rocks over about 500 px across. Smaller rocks rarely have one." },
			{ "kind": "DARK ROCK", "at": 25, "title": "Dark rocks", "text": "A rock with a ruby inside has far more basalt than usual. A dark giant is worth a cut." },
			{ "kind": "SEAMS", "at": 40, "title": "Tough rock", "text": "A ruby grows into tough rock. Cut wide around it." },
			{ "kind": "STAR", "at": 60, "title": "Star rubies", "text": "A ruby of 12 cells or more is a star ruby, and sells for half as much again. Keep it in one piece." },
			{ "kind": "AFFINITY", "at": 90, "title": "Near platinum", "text": "Rocks that carry platinum hold rubies more often.", "link": CellMaterials.Id.PLATINUM },
			{ "kind": "GLOW", "at": 120, "title": "Red glow", "text": "Cut within about 15 cells of a buried ruby and it glows faintly red through the rock. Follow the glow." },
		],
	},
}


# Known from the start: the rock every asteroid is made of. Same shape as an ore's notes.
const ROCK_NOTES := {
	SOFT: [
		{ "kind": "TOUGHNESS", "at": 0, "title": "Soft rock", "text": "Hardness 1: the yardstick for everything else. The drill bites through it fastest, a laser shot goes deepest and the plasma gun burns it away in a blink." },
		{ "kind": "BREAKS", "at": 0, "title": "Where a rock gives way", "text": "Drill chunks grow along regolith, and splitter cracks run through it. Patches of basalt tend to stay stuck to the rock." },
		{ "kind": "VALUE", "at": 0, "title": "Traces", "text": "Kept rock smelts down to traces of its asteroid's ore, about a tenth of an ore cell. The rest is slag." },
	],
	TOUGH: [
		{ "kind": "TOUGHNESS", "at": 0, "title": "Tough rock", "text": "Hardness 3. The drill takes three times as long per bite as in regolith, and a laser shot stops a third as deep." },
		{ "kind": "BREAKS", "at": 0, "title": "Holds together", "text": "Cracks and drill chunks go around basalt. Cut a big patch of it and expect it to come off whole." },
		{ "kind": "HIDDEN ORE", "at": 0, "title": "What it hides", "text": "Anything buried deeper than the layers you can see looks like basalt until a cut or a scanner reveals it." },
	],
}


static func get_traits(id: int) -> Dictionary:
	return DATA.get(id, {})


static func get_notes(id: int) -> Array:
	if ROCK_NOTES.has(id):
		return ROCK_NOTES[id]

	return get_traits(id).get("notes", [])


# The materials the field notes list, by group, in order.
static func get_note_groups() -> Array[Dictionary]:
	var ores: Array[int] = []

	for id in CellMaterials.TRADED:
		if not CellMaterials.is_gem(id):
			ores.append(id)

	var rocks: Array[int] = [SOFT, TOUGH]
	var gems: Array[int] = CellMaterials.GEMS.duplicate()
	return [{ "name": "Rocks", "ids": rocks }, { "name": "Ores", "ids": ores }, { "name": "Gems", "ids": gems }]


# One line on how hard a material is to cut, from its hardness. Known from the start, like the rocks.
static func describe_hardness(id: int) -> String:
	var hardness := CellMaterials.get_material(id).hardness

	if is_equal_approx(hardness, 1.0):
		return "Hardness 1, as soft as it gets"

	var figure := str(roundi(hardness)) if is_equal_approx(hardness, roundf(hardness)) else String.num(hardness, 1)
	return "Hardness %s: drill and plasma take %s× as long as in regolith" % [figure, figure]


# Rocks: their notes are open from the start, nothing to sell.
static func is_always_known(id: int) -> bool:
	return ROCK_NOTES.has(id)


static func has_twins(id: int) -> bool:
	return get_traits(id).get("twins", false)


static func has_dust_tell(id: int) -> bool:
	return get_traits(id).get("dust_tell", false)


static func glows(id: int) -> bool:
	return get_traits(id).get("glow", false)


static func darkens_host(id: int) -> bool:
	return get_traits(id).get("dark_host", false)


static func is_star(id: int, cells: int) -> bool:
	return get_traits(id).get("star", false) and cells >= STAR_CELLS


# A stone's price × this: STAR_FACTOR for a star stone, 1 otherwise.
static func get_star_factor(id: int, cells: int) -> float:
	return STAR_FACTOR if is_star(id, cells) else 1.0


static func get_partner(id: int) -> int:
	return get_traits(id).get("partner", -1)


# The rock a vein of this ore or gem grows into. -1: any.
static func get_seam(id: int) -> int:
	return get_traits(id).get("seam", -1)


static func get_depth(id: int) -> Depth:
	return get_traits(id).get("depth", Depth.ANY)


static func has_spall(id: int) -> bool:
	return get_traits(id).get("spall", false)


# How many notes `sold` units (gem cells for gems) unlock.
static func count_unlocked(id: int, sold: float) -> int:
	if is_always_known(id):
		return get_notes(id).size()

	var count := 0

	for note in get_notes(id):
		if sold >= note.at:
			count += 1

	return count


# An ore's weight × this, for a rock of `radius` cells at `cluster_t` from the centre of its cluster
# (0 centre, 1 rim; < 0 for a lone rock).
static func get_weight_factor(id: int, radius: float, cluster_t: float) -> float:
	var factor := 1.0
	var size: Size = get_traits(id).get("size", Size.ANY)

	if size == Size.SMALL:
		factor *= SIZE_FAVOURED if radius < BIG_RADIUS else SIZE_DISFAVOURED
	elif size == Size.BIG:
		factor *= SIZE_FAVOURED if radius >= BIG_RADIUS else SIZE_DISFAVOURED

	if cluster_t >= 0.0:
		var place: Place = get_traits(id).get("place", Place.NONE)
		var t := clampf(cluster_t, 0.0, 1.0)

		if place == Place.MIDDLE:
			factor *= lerpf(PLACE_STRONG, PLACE_WEAK, t)
		elif place == Place.EDGE:
			factor *= lerpf(PLACE_WEAK, PLACE_STRONG, t)

	return factor


# Ice is rolled by the blueprint, from the rock's own seed. Small rocks hold it more often. Most
# rocks are small, so the share of rocks with ice over the whole belt stays close to base_chance.
static func get_ice_chance(base_chance: float, radius: float) -> float:
	return minf(base_chance * (ICE_SMALL_FACTOR if radius < BIG_RADIUS else ICE_BIG_FACTOR), 1.0)

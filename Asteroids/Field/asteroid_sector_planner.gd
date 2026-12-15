class_name AsteroidSectorPlanner
extends RefCounted

# Works out which asteroids a sector holds, as data (Spec), from the world seed and the sector's
# coordinates only: the same sector always gets the same rocks, whatever was loaded before.
# No nodes: the radar will be able to read sectors from here later.
# One planner per thread (it owns its noise). Planning a sector takes a few ms.
#
# Each sector rolls its own formations and lone rocks (its "origin" content). A formation centred
# in a sector can spill into the next one, so planning a sector looks at the 5 x 5 sectors around
# it. Two rocks must never overlap, even across a sector border: a rock is dropped when it
# overlaps a rock with a higher priority (the bigger one) among all the planned rocks, dropped or
# not. Both sectors on each side of a border see the same rocks, so they make the same choice.
#
# Ores follow their traits (OreTraits): pairs share clusters, the dear ore of a pair sits toward the
# middle of its cluster, some ores like small rocks and others big ones, and a giant's small
# neighbours carry flecks of its ore (spall).
#
# Where the field sits in the belt changes what it holds (BeltSettings, read through `belt`):
# deeper means more and bigger rocks, more of them ore-bearing, richer in ore and in rarer ores;
# richer areas roll more ore clusters and more lone ore-bearing rocks. Each ore also has regions of
# the belt where it dominates the mix (BeltSettings "Ore regions"): every ore pick reads the mix at
# the rock's own position. Without a belt (null), the profile's values apply as they are.

const PEBBLE_MAX_RADIUS: float = 8.0 # Cells. Rocks this small or smaller may carry a speck of ore (_roll_pebble_ore)
const PEBBLE_SHALLOW_CHANCE: float = 0.3 # Of those, the share with a speck at the station's lane...
const PEBBLE_DEEP_CHANCE: float = 0.08 # ...and at the belt's far edge
const REACH_SECTORS: int = 2 # Sectors looked at on each side. Holds as long as a formation reaches less than one sector
const PLACEMENT_TRIES: int = 8 # Spots tried for a formation's rock before it settles on one that overlaps
const MAX_VALUABLE_CHANCE: float = 0.95 # Deep and rich: some rocks still hold no ore
const FORCED_MAIN_SHARE: float = 0.85 # Forced ores (a tip): share of the ore-bearing rocks that hold the first one
# A giant's heart (_add_heart): always worth more than the area usually gives.
const HEART_DEPTH_BONUS_KM: float = 80.0 # Its ore, gem and gas are drawn from what the belt holds this much deeper
const HEART_ORE_CHANCE: float = 0.6
const HEART_GEM_CHANCE: float = 0.25 # The rest: gas
const NO_BELT_HEART_SIZE: float = 2.0 # Fields without a belt (tests): gem and gas hearts × this

var profile: AsteroidFieldProfile
var world_seed: int = 1
var cell_size: float = 4.0 # Asteroid cell size, px
var pinned: Array[PinnedFormation] = [] # Formations placed by hand (the starter cluster)
var clear_center := Vector2.ZERO # No rock within clear_radius of this point (the drop-off spot)
var clear_radius: float = 0.0
var belt: BeltSampler # Depth and richness around the drop point. Null: no belt effects

var _density: FastNoiseLite


# A rock to make. The field turns it into an AsteroidBlueprint, then an Asteroid.
class Spec:
	var id: int # Same rock, same id, every time the sector loads
	var position := Vector2.ZERO
	var rotation: float = 0.0
	var radius_in_cells: float = 1.0
	var bound: float = 0.0 # px, outer radius used for spacing
	var generation_seed: int = 1
	var ore_type: int = CellMaterials.Id.IRON
	var ore_ratio: float = 0.0
	var linear_velocity := Vector2.ZERO
	var angular_velocity: float = 0.0
	var gem_chance: float = 0.0 # From the depth. The roll itself is the blueprint's (AsteroidBlueprint._place_gems)
	var ice_chance: float = AsteroidBlueprint.ICE_CHANCE # Lower deeper, so ice per sector stays the same (BeltSettings.get_ice_factor)
	var gem_size_scale: float = 1.0
	var ruby_share: float = 0.0
	var gas_chance: float = 0.0 # The roll is the blueprint's (AsteroidBlueprint._place_gas_pockets)
	var gas_size_scale: float = 1.0
	var helium_share: float = 0.0
	var vitriol_share: float = 0.0
	var fleck_type: int = -1 # Spall: flecks of a giant's ore on this small neighbour. -1: none
	var pebble_ore_cells: int = 0 # A small rock's few cells of ore_type (_roll_pebble_ore). 0: none
	var heart_kind: int = AsteroidBlueprint.Heart.NONE # Giants only: the find at the centre (_add_heart)
	var heart_material: int = -1
	var heart_size_scale: float = 1.0

	# Bigger rocks win. Same size: the id decides, so every sector agrees.
	func outranks(other: Spec) -> bool:
		return bound > other.bound or bound == other.bound and id > other.id


class PinnedFormation:
	var formation: AsteroidFormation
	var center := Vector2.ZERO
	var formation_seed: int = 1
	var ores: Array[int] = [] # Forced ores (a prospector's tip). Empty: the formation picks its own
	var key_id: int = -1 # Keeps the rock ids stable whatever other pins there are. -1: the pin's index


func _init(field_profile: AsteroidFieldProfile, seed_value: int, rock_cell_size: float) -> void:
	profile = field_profile
	world_seed = seed_value
	cell_size = rock_cell_size
	_density = profile.make_density_noise(world_seed)


func get_density(point: Vector2) -> float:
	return profile.get_density(_density, point)


func get_sector(point: Vector2) -> Vector2i:
	return Vector2i((point / profile.sector_size).floor())


func get_sector_rect(sector: Vector2i) -> Rect2:
	return Rect2(Vector2(sector) * profile.sector_size, Vector2.ONE * profile.sector_size)


# Every rock whose centre lies in this sector.
func plan_sector(sector: Vector2i) -> Array[Spec]:
	var nearby: Array[Spec] = []

	for x in range(-REACH_SECTORS, REACH_SECTORS + 1):
		for y in range(-REACH_SECTORS, REACH_SECTORS + 1):
			nearby.append_array(_plan_origin(sector + Vector2i(x, y)))

	for i in pinned.size():
		var pin := pinned[i]
		var pin_sector := get_sector(pin.center)

		if absi(pin_sector.x - sector.x) <= REACH_SECTORS and absi(pin_sector.y - sector.y) <= REACH_SECTORS:
			nearby.append_array(plan_pin(i))

	var rect := get_sector_rect(sector)
	var neighbours: Array[Spec] = []
	var kept: Array[Spec] = []

	# Only rocks around this sector can overlap one of its rocks.
	var around := rect.grow(profile.sector_size * 0.5)

	for spec in nearby:
		if around.has_point(spec.position):
			neighbours.append(spec)

	for spec in neighbours:
		if not rect.has_point(spec.position):
			continue

		if clear_radius > 0.0 and spec.position.distance_to(clear_center) < clear_radius + spec.bound:
			continue

		if not _is_crowded_out(spec, neighbours):
			kept.append(spec)

	return kept


# The rocks pinned formation `index` puts in the field, before plan_sector() weeds out the ones
# crowded out by others. With a core (a giant), the core comes first.
func plan_pin(index: int) -> Array[Spec]:
	var pin := pinned[index]
	var key := Vector3i(-2000000, pin.key_id, 0) if pin.key_id >= 0 else Vector3i(-1000000, index, 0)
	return _spawn_formation(pin.formation, pin.center, pin.formation_seed, key, pin.ores)


func _is_crowded_out(spec: Spec, others: Array[Spec]) -> bool:
	for other in others:
		if other == spec or not other.outranks(spec):
			continue

		var reach := spec.bound + other.bound + profile.rock_gap

		if spec.position.distance_squared_to(other.position) < reach * reach:
			return true

	return false


# The formations and lone rocks rolled by this sector. They can reach into the next sectors.
func _plan_origin(sector: Vector2i) -> Array[Spec]:
	var specs: Array[Spec] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(sector.x, sector.y, world_seed))

	var rect := get_sector_rect(sector)
	var density := get_density(rect.get_center())
	var depth := get_depth(rect.get_center())
	var crowding := belt.settings.get_density_factor(depth) if belt != null else 1.0
	var size_factor := belt.settings.get_size_factor(depth) if belt != null else 1.0
	var richness_factor := get_richness_factor(rect.get_center())

	var formation_count := _roll_count(rng, profile.formations_per_sector * crowding)

	for i in formation_count:
		var center := rect.position + Vector2(rng.randf(), rng.randf()) * profile.sector_size
		var formation := _pick_formation(rng, richness_factor)
		var formation_seed := rng.randi()

		# Kept with a chance equal to the density where it sits: formations thin out toward the
		# empty swathes smoothly, not at the sectors' edges.
		if formation == null or rng.randf() >= get_density(center):
			continue

		specs.append_array(_spawn_formation(formation, center, formation_seed, Vector3i(sector.x, sector.y, i)))

	var lone_expected := profile.lone_rocks_per_sector * density + profile.lone_rocks_in_empty_space * (1.0 - density)
	var lone_count := _roll_count(rng, lone_expected * crowding)
	var no_ores: Array[int] = []

	for j in lone_count:
		var position := rect.position + Vector2(rng.randf(), rng.randf()) * profile.sector_size
		var radius := _roll_size(rng, profile.min_lone_radius, profile.max_lone_radius * size_factor, profile.lone_size_skew)
		var drift := Vector2.from_angle(rng.randf() * TAU) * rng.randf() * profile.drift_jitter
		var id := hash(Vector4i(sector.x, sector.y, -1, j))
		specs.append(_make_spec(rng, position, radius, id, null, no_ores, drift))

	return specs


# forced_ores: the formation's ores, decided beforehand (a prospector's tip). Empty: picked here.
func _spawn_formation(formation: AsteroidFormation, center: Vector2, formation_seed: int, key: Vector3i, forced_ores: Array[int] = []) -> Array[Spec]:
	var specs: Array[Spec] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = formation_seed

	var area_radius := rng.randf_range(formation.min_area_radius, formation.max_area_radius)
	var stretch := sqrt(rng.randf_range(1.0, maxf(formation.max_area_stretch, 1.0)))
	var axis := rng.randf() * TAU
	var drift := Vector2.from_angle(rng.randf() * TAU) * rng.randf() * formation.max_drift
	var is_forced := not forced_ores.is_empty()
	var ores := forced_ores.duplicate() if is_forced else _pick_ores(formation, rng, get_depth(center), center)
	var size_factor := belt.settings.get_size_factor(get_depth(center)) if belt != null else 1.0
	var inner := 0.0
	var fleck := -1

	if formation.has_core():
		var core_radius := rng.randf_range(formation.min_core_radius, formation.max_core_radius)
		var core := _make_spec(rng, center, core_radius, hash(Vector4i(key.x, key.y, key.z, -1)), formation, ores, drift, is_forced, 0.0)
		_add_heart(core, is_forced)
		specs.append(core)
		inner = core.bound
		fleck = _get_spall(core)

	var count := rng.randi_range(formation.min_count, formation.max_count)

	for j in count:
		var radius := _roll_size(rng, formation.min_rock_radius, formation.max_rock_radius * size_factor, formation.size_skew)
		var bound := _get_bound(radius)
		var position := center
		var distance := 0.0

		# A few spots are tried, so rocks of the same formation don't land on each other.
		# Overlaps with other formations are settled later, in plan_sector().
		for attempt in PLACEMENT_TRIES:
			# Uniform over the disc at concentration 1, bunched toward the middle above.
			distance = inner + (area_radius - inner) * pow(rng.randf(), 0.5 * formation.concentration)
			var offset := Vector2.from_angle(rng.randf() * TAU) * distance
			position = center + Vector2(offset.x * stretch, offset.y / stretch).rotated(axis)

			if not _overlaps_any(position, bound, specs):
				break

		var id := hash(Vector4i(key.x, key.y, key.z, j))
		var spec := _make_spec(rng, position, radius, id, formation, ores, drift, is_forced, distance / area_radius)

		# Rolled on the rock's own seed, so it moves no other roll.
		if fleck >= 0 and radius <= OreTraits.SPALL_MAX_RADIUS:
			var spall_roll := RandomNumberGenerator.new()
			spall_roll.seed = hash([spec.generation_seed, "spall_roll"])

			if spall_roll.randf() < OreTraits.SPALL_CHANCE:
				spec.fleck_type = fleck

		specs.append(spec)

	return specs


# What a giant's small neighbours show flecks of: its ore if it holds some and that ore spalls, else
# its ice if it has some. -1: nothing.
func _get_spall(core: Spec) -> int:
	var holds_ore := core.ore_ratio > 0.0 or core.heart_kind == AsteroidBlueprint.Heart.ORE

	if holds_ore and OreTraits.has_spall(core.ore_type):
		return core.ore_type

	var ice := CellMaterials.Id.WATER_ICE

	if OreTraits.has_spall(ice) and AsteroidBlueprint.rolls_ice(core.generation_seed, core.radius_in_cells, core.ice_chance):
		return ice

	return -1


# A giant always holds something worth more than the area usually gives, at its centre: a big lump of
# ore (most often), a big stone or a big gas pocket, drawn from the belt HEART_DEPTH_BONUS_KM deeper.
# An ore heart becomes the giant's ore_type (one ore per rock): its clusters and the traces in its rock
# follow it. A tip's giant (is_forced) keeps the tip's ore.
# Rolled on the rock's own seed, so it moves no other roll in the sector.
func _add_heart(core: Spec, is_forced: bool) -> void:
	var heart_rng := RandomNumberGenerator.new()
	heart_rng.seed = hash([core.generation_seed, "heart"])
	var depth := get_depth(core.position)
	var deeper := depth + HEART_DEPTH_BONUS_KM
	var roll := heart_rng.randf()

	if not Edition.has_feature(Edition.Feature.GAS):
		roll *= HEART_ORE_CHANCE + HEART_GEM_CHANCE # No gas in this edition: ore and gems share the whole roll

	if roll < HEART_ORE_CHANCE:
		core.heart_kind = AsteroidBlueprint.Heart.ORE

		if not is_forced:
			core.ore_type = _pick_heart_ore(heart_rng, depth, deeper, core.position)

		core.heart_material = core.ore_type
	elif roll < HEART_ORE_CHANCE + HEART_GEM_CHANCE:
		core.heart_kind = AsteroidBlueprint.Heart.GEM
		var ruby_share := belt.settings.get_ruby_share(deeper) if belt != null else 0.0
		ruby_share = minf(ruby_share * OreTraits.GIANT_RUBY_FACTOR, 1.0)
		core.heart_material = CellMaterials.Id.RUBY if heart_rng.randf() < ruby_share else CellMaterials.Id.TANZANITE
		core.heart_size_scale = belt.settings.get_gem_size_factor(deeper) if belt != null else NO_BELT_HEART_SIZE
	else:
		core.heart_kind = AsteroidBlueprint.Heart.GAS
		var vitriol_share := belt.settings.get_vitriol_share(deeper) if belt != null else 0.0
		core.heart_material = CellMaterials.Id.VITRIOL if heart_rng.randf() < vitriol_share else CellMaterials.Id.HELIUM_3 # Never methane: too cheap
		core.heart_size_scale = belt.settings.get_gas_size_factor(deeper) if belt != null else NO_BELT_HEART_SIZE


# A valuable ore worth more than an average ore-bearing rock at `depth`, weighted by the mix at
# `deeper` (and the ores' regions at `point`). When none of those can be found there, the dearest ore that can.
func _pick_heart_ore(rng: RandomNumberGenerator, depth: float, deeper: float, point: Vector2) -> int:
	var usual := _get_usual_ore_value(depth, point)
	var dearer: Array[int] = []

	for ore in CellMaterials.VALUABLE_ORES:
		if CellMaterials.get_material(ore).value > usual:
			dearer.append(ore)

	var picked := _pick_ore(rng, dearer, deeper, point)

	if picked >= 0:
		return picked

	var best := -1
	var weights := _get_weights(deeper, point)

	for ore in CellMaterials.VALUABLE_ORES:
		if weights[CellMaterials.ORES.find(ore)] <= 0.0:
			continue

		if best < 0 or CellMaterials.get_material(ore).value > CellMaterials.get_material(best).value:
			best = ore

	return best if best >= 0 else CellMaterials.Id.PLATINUM


# The value of one ore cell at this depth and place, averaged over the ore mix found there.
func _get_usual_ore_value(depth: float, point: Vector2) -> float:
	var total := 0.0
	var value := 0.0
	var weights := _get_weights(depth, point)

	for ore in CellMaterials.VALUABLE_ORES:
		var weight := weights[CellMaterials.ORES.find(ore)]
		total += weight
		value += weight * CellMaterials.get_material(ore).value

	return value / total if total > 0.0 else 0.0


func _overlaps_any(position: Vector2, bound: float, specs: Array[Spec]) -> bool:
	for other in specs:
		var reach := bound + other.bound + profile.rock_gap

		if position.distance_squared_to(other.position) < reach * reach:
			return true

	return false


func _get_bound(radius: float) -> float:
	return maxf(radius * profile.bound_factor, 1.5) * cell_size


# formation: null for a lone rock. ores: the formation's shared ores, empty if it has none.
# is_forced: the ores were decided beforehand (a tip): the first one is the main ore, whatever the depth.
# cluster_t: how far from the formation's centre the rock is, 0 centre to 1 rim. -1 for a lone rock.
func _make_spec(rng: RandomNumberGenerator, position: Vector2, radius: float, id: int, formation: AsteroidFormation, ores: Array[int], drift: Vector2, is_forced: bool = false, cluster_t: float = -1.0) -> Spec:
	var spec := Spec.new()
	spec.id = id
	spec.position = position
	spec.rotation = rng.randf() * TAU
	spec.radius_in_cells = radius
	spec.bound = _get_bound(radius)
	spec.generation_seed = rng.randi() | 1 # Never 0: 0 means "random" to an Asteroid

	var valuable: bool
	var depth := get_depth(position)
	var valuable_factor := belt.settings.get_valuable_factor(depth) if belt != null else 1.0
	var ratio_factor := belt.settings.get_ore_ratio_factor(depth) if belt != null else 1.0

	if ores.is_empty():
		spec.ore_type = _pick_ore(rng, CellMaterials.VALUABLE_ORES, depth, position, radius)
		var chance := profile.lone_valuable_chance * valuable_factor * get_richness_factor(position)
		valuable = rng.randf() < minf(chance, MAX_VALUABLE_CHANCE)

		if valuable:
			spec.ore_ratio = rng.randf_range(profile.lone_min_ore_ratio, profile.lone_max_ore_ratio) * ratio_factor
	elif is_forced:
		var is_main := ores.size() == 1 or rng.randf() < FORCED_MAIN_SHARE
		spec.ore_type = ores[0] if is_main else ores[1 + rng.randi() % (ores.size() - 1)]
		valuable = rng.randf() < minf(formation.valuable_chance * valuable_factor, MAX_VALUABLE_CHANCE)

		if valuable:
			spec.ore_ratio = rng.randf_range(formation.min_ore_ratio, formation.max_ore_ratio) * ratio_factor
	else:
		spec.ore_type = _pick_ore(rng, ores, depth, position, radius, cluster_t)

		# The formation's ores were picked at its centre: a rock a bit shallower may find none of them.
		if spec.ore_type < 0:
			spec.ore_type = _pick_ore(rng, CellMaterials.VALUABLE_ORES, depth, position, radius)

		valuable = rng.randf() < minf(formation.valuable_chance * valuable_factor, MAX_VALUABLE_CHANCE)

		if valuable:
			spec.ore_ratio = rng.randf_range(formation.min_ore_ratio, formation.max_ore_ratio) * ratio_factor

	if not valuable:
		spec.pebble_ore_cells = _roll_pebble_ore(spec, depth)

	# Ice: odds only, like the gems. The roll is the blueprint's (AsteroidBlueprint._place_ice_veins).
	if belt != null:
		spec.ice_chance = AsteroidBlueprint.ICE_CHANCE * belt.settings.get_ice_factor(depth)

	# Gems: no roll here (it would shift every roll after it), only the odds for the blueprint.
	if belt != null:
		spec.gem_chance = belt.settings.get_gem_chance(depth)
		spec.gem_size_scale = belt.settings.get_gem_size_factor(depth)
		spec.ruby_share = belt.settings.get_ruby_share(depth)
	else:
		spec.gem_chance = profile.gem_chance

	# Gas: odds only, the roll is the blueprint's, on a generator of its own.
	if belt != null:
		spec.gas_chance = belt.settings.gas_chance if Edition.has_feature(Edition.Feature.GAS) else 0.0
		spec.gas_size_scale = belt.settings.get_gas_size_factor(depth)
		spec.helium_share = belt.settings.get_helium_share(depth)
		spec.vitriol_share = belt.settings.get_vitriol_share(depth)
	else:
		spec.gas_chance = profile.gas_chance if Edition.has_feature(Edition.Feature.GAS) else 0.0
		spec.gas_size_scale = profile.gas_size_scale
		spec.helium_share = profile.helium_share
		spec.vitriol_share = profile.vitriol_share

	# Gem traits: a rock carrying a gem's host ore holds that gem more often, and rubies grow in giants.
	if spec.ore_ratio > 0.0:
		for gem in CellMaterials.GEMS:
			if OreTraits.get_partner(gem) != spec.ore_type:
				continue

			spec.gem_chance = minf(spec.gem_chance * OreTraits.HOST_GEM_FACTOR, 1.0)

			if gem == CellMaterials.Id.RUBY:
				spec.ruby_share = minf(spec.ruby_share * OreTraits.HOST_GEM_FACTOR, 1.0)
			else:
				spec.ruby_share /= OreTraits.HOST_GEM_FACTOR

	var ruby_size_factor := OreTraits.GIANT_RUBY_FACTOR if radius >= OreTraits.GIANT_RADIUS else OreTraits.SMALL_RUBY_FACTOR
	spec.ruby_share = minf(spec.ruby_share * ruby_size_factor, 1.0)

	# A gem tip: its rocks hold that gem, far more often than the depth would give.
	if formation != null and formation.forced_gem >= 0:
		spec.gem_chance = formation.forced_gem_chance
		spec.ruby_share = 1.0 if formation.forced_gem == CellMaterials.Id.RUBY else 0.0

	var jitter := Vector2.from_angle(rng.randf() * TAU) * rng.randf() * profile.drift_jitter
	spec.linear_velocity = drift + jitter

	var spin_sign := 1.0 if rng.randf() < 0.5 else -1.0
	var spin := spin_sign * rng.randf_range(0.3, 1.0) * profile.max_spin / sqrt(maxf(radius, 1.0))

	# Whether it spins at all: rolled on the rock's own seed, so adding this roll didn't move
	# anything else in the sector.
	var spin_roll := RandomNumberGenerator.new()
	spin_roll.seed = hash(spec.generation_seed)
	spec.angular_velocity = spin if spin_roll.randf() < profile.spinning_chance else 0.0
	return spec


# Small rocks often carry a speck of ore: 1 to 3 cells of their ore type, on the surface where
# it shows. More often near the station's lane than deep in the belt. Rolled on the rock's own
# seed, so it moves no other roll in the sector. Only for rocks without real ore.
func _roll_pebble_ore(spec: Spec, depth: float) -> int:
	if spec.radius_in_cells > PEBBLE_MAX_RADIUS:
		return 0

	var depth_ratio := belt.settings.get_depth_ratio(depth) if belt != null else 0.0
	var pebble_rng := RandomNumberGenerator.new()
	pebble_rng.seed = hash([spec.generation_seed, "pebble ore"])

	if pebble_rng.randf() >= lerpf(PEBBLE_SHALLOW_CHANCE, PEBBLE_DEEP_CHANCE, depth_ratio):
		return 0

	return pebble_rng.randi_range(1, 3)


# The formation's shared ores: distinct, the common ones (at this depth and place) more likely. Empty
# if it has none. Fewer than asked when too few ores can be found here.
func _pick_ores(formation: AsteroidFormation, rng: RandomNumberGenerator, depth: float, center: Vector2) -> Array[int]:
	var picked: Array[int] = []

	if not formation.has_shared_ores():
		return picked

	var left: Array[int] = CellMaterials.VALUABLE_ORES.duplicate()
	var count := mini(rng.randi_range(formation.min_ore_types, formation.max_ore_types), left.size())

	for i in count:
		var ore := _pick_ore(rng, left, depth, center)

		# Affinity: the second ore is often the first one's partner, when it can be found at this depth.
		if i == 1:
			var partner := OreTraits.get_partner(picked[0])

			if left.has(partner) and _get_weights(depth, center)[CellMaterials.ORES.find(partner)] > 0.0 and rng.randf() < OreTraits.PARTNER_CHANCE:
				ore = partner

		if ore < 0:
			break

		picked.append(ore)
		left.erase(ore)

	return picked


# One of these ores, weighted for this depth and the ores' regions at `point` (the materials' spawn
# weights without a belt), and for the rock's size and place in its cluster (OreTraits) when given.
# -1 if none of them can be found here.
func _pick_ore(rng: RandomNumberGenerator, ores: Array[int], depth: float, point: Vector2, radius: float = -1.0, cluster_t: float = -1.0) -> int:
	var base := _get_weights(depth, point)
	var weights := PackedFloat32Array()
	var total := 0.0

	for ore in ores:
		var weight := base[CellMaterials.ORES.find(ore)]

		if radius >= 0.0:
			weight *= OreTraits.get_weight_factor(ore, radius, cluster_t)

		weights.append(weight)
		total += weight

	if total <= 0.0:
		rng.randf() # Same number of rolls either way
		return -1

	return ores[rng.rand_weighted(weights)]


# How often each ore comes up at this depth and point of the field, before its traits, in
# CellMaterials.ORES order. Without a belt: the materials' spawn weights.
func _get_weights(depth: float, point: Vector2) -> PackedFloat32Array:
	if belt != null:
		return belt.get_ore_weights(depth, point)

	var weights := PackedFloat32Array()

	for ore in CellMaterials.ORES:
		weights.append(CellMaterials.get_material(ore).spawn_weight)

	return weights


# The depth (km) of a point of the field. 0 without a belt.
func get_depth(point: Vector2) -> float:
	return belt.get_depth(point) if belt != null else 0.0


# Ore clusters and lone ore-bearing rocks × this, from the richness of the belt there.
func get_richness_factor(point: Vector2) -> float:
	return belt.settings.get_richness_factor(belt.get_richness(point)) if belt != null else 1.0


# Formations with shared ores (ore clusters) come up more often where the belt is rich.
func _pick_formation(rng: RandomNumberGenerator, richness_factor: float) -> AsteroidFormation:
	var weights := PackedFloat32Array()

	for formation in profile.formations:
		weights.append(formation.weight * richness_factor if formation.has_shared_ores() else formation.weight)

	if weights.is_empty():
		rng.randf() # Same number of rolls either way
		return null

	return profile.formations[rng.rand_weighted(weights)]


# A whole number whose average is `expected`.
static func _roll_count(rng: RandomNumberGenerator, expected: float) -> int:
	var whole := floori(expected)
	return whole + (1 if rng.randf() < expected - whole else 0)


# From low to high on a log scale, small sizes more likely as skew grows.
static func _roll_size(rng: RandomNumberGenerator, low: float, high: float, skew: float) -> float:
	low = maxf(low, 1.0)
	return low * pow(maxf(high, low) / low, pow(rng.randf(), skew))

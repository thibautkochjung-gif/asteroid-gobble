class_name AsteroidBlueprint
extends RefCounted

# Everything a new asteroid is made of, as plain data: its cells, its ore, its band, its painted
# look and its collision rectangles. Built away from the scene tree, so build() can run on a
# WorkerThreadPool thread: it only touches its own dictionaries, noise and images.
# The Asteroid takes it in _ready() and only has to make the textures and the collision shapes.
#
# Everything random comes from generation_seed: the same blueprint always gives the same rock.
# A giant (radius 150 cells, ~72 000 cells) takes a few seconds to build in GDScript, mostly
# painting the look. That is why the AsteroidField builds blueprints on worker threads.

enum Heart { NONE, ORE, GEM, GAS } # What a giant holds at its centre, whatever its other rolls gave

const ICE_CHANCE: float = 0.1 # Was 0.25 until dec. 2026: ice is 40 % as frequent, in bigger veins
const ICE_HEAVY_SHARE: float = 0.2 # Of the rocks with ice: this share is mostly ice
const ICE_HEAVY_MAX_RADIUS: float = 40.0 # Cells. Bigger rocks are never mostly ice (and growing that much ice would be slow)
const GAS_MIN_DEPTH: int = 3 # Layers of rock kept over a gas pocket at least: none starts out leaking
const GAS_CELLS_PER_EXTRA_POCKET: float = 900.0 # A rock gets one more pocket per this many cells, at most
const HEART_ORE_SHARE: float = 0.012 # An ore heart takes this share of the rock's cells, within the bounds below
const HEART_MIN_ORE_CELLS: int = 150
const HEART_MAX_ORE_CELLS: int = 900
const HEART_LUMP_SPACING: float = 32.0 # Cells between the starts of a split ore heart's lumps (heart_ore_lumps)
const HEART_GAS_FACTOR: float = 2.0 # A gas heart is this many times an ordinary pocket of the same size scale (was 4 with pockets half as big: hearts kept their size)

# Inputs: set them before build(). The defaults match Asteroid's exports.
var generation_seed: int = 0
var radius_in_cells: float = 24.0
var shape_roughness: float = 0.35
var min_elongation: float = 1.0
var max_elongation: float = 1.35
var tough_ratio: float = 0.5
var rock_noise_frequency: float = 0.08
var visible_depth: int = 5
var ore_type: int = CellMaterials.Id.IRON
var ore_ratio: float = 0.0 # Share of the cells that are ore. 0 = no ore cells, only traces in the rock
var min_ore_clusters: int = 2
var max_ore_clusters: int = 4
# Rocks bigger than a medium one get more ore clusters and a bigger ore share. Up to that size,
# nothing changes. size factor = radius_in_cells / ore_reference_radius.
var ore_reference_radius: float = 24.0 # Cells. A medium rock
var ore_cluster_growth: float = 0.75 # Cluster count × size factor ^ this. Giant (×6): ~4× the clusters
var ore_share_growth: float = 0.3 # Ore share × size factor ^ this. Giant: ~1.7× the share
var max_ore_share: float = 0.25 # Ceiling on the share, whatever the size
# Water ice: rolled apart from the ore, the same way for every rock in the belt, valuable or not.
# A rock can hold both its ore and ice: ice is the one exception to "one ore per rock".
var ice_chance: float = ICE_CHANCE # Share of asteroids that hold ice, before the size bias (OreTraits.get_ice_chance)
var min_ice_ratio: float = 0.03 # Share of the cells that are ice, when there is ice
var max_ice_ratio: float = 0.08
var min_ice_vein: int = 12 # Cells. A few big veins (was 3 to 10 until dec. 2026)
var max_ice_vein: int = 35
var min_heavy_ice_ratio: float = 0.6 # A mostly-ice rock (ICE_HEAVY_SHARE)
var max_heavy_ice_ratio: float = 0.85
var min_heavy_ice_vein: int = 60
var max_heavy_ice_vein: int = 220
var gem_chance: float = 0.0 # Chance this rock holds a gem. Set by the field from the depth (BeltSettings)
var gem_size_scale: float = 1.0 # Gem sizes × this. Deeper: bigger stones
var ruby_share: float = 0.0 # Share of the gems that are rubies. The rest are tanzanites
var gas_chance: float = 0.0 # Chance this rock holds gas pockets. Set by the field (BeltSettings.gas_chance)
var gas_size_scale: float = 1.0 # Pocket sizes × this. Deeper: bigger pockets
var helium_share: float = 0.0 # Share of the gassy rocks that hold helium-3
var vitriol_share: float = 0.0 # Share that hold vitriol. The rest hold methane
var min_gas_cells: int = 10 # Doubled in dec. 2026, when pockets became 3x rarer
var max_gas_cells: int = 24
var fleck_type: int = -1 # Spall: a few visible cells of this ore on the surface, from a giant nearby. -1: none
var pebble_ore_cells: int = 0 # A small rock's speck of ore_type: this many cells, together, on the surface. 0: none
# Giants only (AsteroidSectorPlanner._add_heart): a big find buried at the centre. An ore heart is
# made of ore_type: the planner sets both.
var heart_kind: int = Heart.NONE
var heart_material: int = -1 # CellMaterials.Id of the heart
var heart_size_scale: float = 1.0 # Gem and gas hearts: sizes × this
var heart_ore_cells: int = 0 # Ore hearts: this many cells instead of the usual share (HEART_ORE_SHARE). 0: the usual. The dev menu's promo giant only
var heart_ore_lumps: int = 1 # Ore hearts: split into this many lumps, apart (_place_heart_lumps). The dev menu's promo giant only
var min_gem_cells: int = 3
var max_gem_cells: int = 8
var craters_per_100_cells: float = 0.0
var min_crater_radius: float = 2.5
var max_crater_radius: float = 6.0
var crater_floor_shade: float = 0.86
var crater_rim_shade: float = 0.62

# Outputs: filled by build().
var cells: Dictionary[Vector2i, int] = {}
var look_seed: int = 0
var revealed_ore: Dictionary[Vector2i, bool] = {}
var band: Dictionary[Vector2i, bool] = {}
var look: AsteroidLook # Painted, without GPU resources: the Asteroid makes those on the main thread
var rects: Array[Rect2i] = []

var _rng := RandomNumberGenerator.new()


func build() -> void:
	_rng.seed = generation_seed
	look_seed = _rng.randi()
	_generate_shape()

	if cells.is_empty():
		cells[Vector2i.ZERO] = CellMaterials.Id.SOFT_ROCK # A pebble too small for the disc test

	# A rock holding a dark-host gem (ruby) has more tough rock: a tell the player can read from afar.
	# Only moves the threshold of the rock noise: no roll of _rng changes.
	var has_dark_gem := OreTraits.darkens_host(roll_gem(generation_seed, gem_chance, ruby_share))

	if heart_kind == Heart.GEM and OreTraits.darkens_host(heart_material):
		has_dark_gem = true

	if radius_in_cells > visible_depth and has_dark_gem:
		tough_ratio = maxf(tough_ratio, OreTraits.DARK_HOST_TOUGH_RATIO)

	_assign_rock()
	band = find_band(cells, visible_depth) # The shape alone decides it: known before any ore goes in

	if ore_ratio > 0.0:
		_place_ore_clusters()
	elif pebble_ore_cells > 0:
		_place_pebble_ore()

	_place_ice_veins()
	_place_flecks()
	_place_gems()
	_place_gas_pockets()
	_place_heart()

	for cell in band:
		if CellMaterials.shows_in_band(cells[cell]):
			revealed_ore[cell] = true

	look = AsteroidLook.new(cells.keys(), look_seed)
	look.paint_all(cells, revealed_ore, _make_craters(), crater_floor_shade, crater_rim_shade)
	look.fill_cells(cells, band)
	rects = Asteroid.merge_cells(cells.keys())


# The cells within `depth` layers of open space. Layer 1 is the surface (cells with an empty
# side), layer 2 the cells touching layer 1, and so on. Static: chunks use it in Asteroid too.
static func find_band(materials: Dictionary[Vector2i, int], depth: int) -> Dictionary[Vector2i, bool]:
	var found: Dictionary[Vector2i, bool] = {}
	var layer_cells: Array[Vector2i] = []

	for cell in materials:
		for offset in Asteroid.NEIGHBOURS:
			if not materials.has(cell + offset):
				found[cell] = true
				layer_cells.append(cell)
				break

	var layer := 1

	while layer < depth and not layer_cells.is_empty():
		var next_layer: Array[Vector2i] = []

		for cell in layer_cells:
			for offset in Asteroid.NEIGHBOURS:
				var neighbour := cell + offset

				if materials.has(neighbour) and not found.has(neighbour):
					found[neighbour] = true
					next_layer.append(neighbour)

		layer_cells = next_layer
		layer += 1

	return found


# A lumpy disc, stretched along a random axis: small asteroids are rarely round.
# The stretch keeps the area about the same: longer one way, thinner the other.
func _generate_shape() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = _rng.randi()

	var stretch := sqrt(_rng.randf_range(min_elongation, max_elongation))
	var axis := _rng.randf() * TAU
	var reach := ceili(radius_in_cells * stretch * (1.0 + shape_roughness))

	for x in range(-reach, reach):
		for y in range(-reach, reach):
			var center := Vector2(x, y) + Vector2(0.5, 0.5)
			var along_axis := center.rotated(-axis)
			var unstretched := Vector2(along_axis.x / stretch, along_axis.y * stretch)
			var edge_direction := unstretched.normalized()
			var wobble := noise.get_noise_2d(edge_direction.x * 100.0, edge_direction.y * 100.0)
			var limit := radius_in_cells * (1.0 + wobble * shape_roughness)

			if unstretched.length() <= limit:
				cells[Vector2i(x, y)] = CellMaterials.Id.SOFT_ROCK


# Tough or soft, from a noise field: patches and seams rather than salt and pepper.
# The cut-off is the noise value that splits the cells at tough_ratio, so the share is exact
# whatever the noise looks like on this asteroid.
func _assign_rock() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = _rng.randi()
	noise.frequency = rock_noise_frequency

	var values := PackedFloat32Array()

	for cell in cells:
		values.append(noise.get_noise_2dv(Vector2(cell)))

	var tough_count := roundi(values.size() * tough_ratio)

	if tough_count == 0:
		return

	var sorted := values.duplicate()
	sorted.sort()
	var cut_off := sorted[sorted.size() - tough_count]
	var i := 0

	for cell in cells:
		if values[i] >= cut_off:
			cells[cell] = CellMaterials.Id.TOUGH_ROCK

		i += 1


# Clusters of the asteroid's ore. Big rocks get more clusters, each bigger, and a bigger share of
# ore overall (see ore_cluster_growth).
# Each cluster grows from a random cell in random directions: a compact, irregular lump. Where it
# starts and which rock it grows into follow the ore's traits (OreTraits): some start near the
# surface, others in the hidden core; most follow soft or tough rock.
# Clusters can overlap; overlapping ones merge into a bigger vein.
func _place_ore_clusters() -> void:
	var all_cells: Array[Vector2i] = []
	all_cells.assign(cells.keys())
	var seam := OreTraits.get_seam(ore_type)
	var starts := _pick_rock(_pick_depth(all_cells, OreTraits.get_depth(ore_type)), seam)

	# Same rolls as before for small and medium rocks: they come out exactly as they used to.
	var size_factor := maxf(radius_in_cells / ore_reference_radius, 1.0)
	var share := minf(ore_ratio * pow(size_factor, ore_share_growth), max_ore_share)
	var ore_target := maxi(roundi(cells.size() * share), 1) # A rock that holds ore holds at least one cell
	var cluster_count := roundi(_rng.randi_range(min_ore_clusters, max_ore_clusters) * pow(size_factor, ore_cluster_growth))
	var placed := 0

	for i in cluster_count:
		var clusters_left := cluster_count - i
		var size := ceili(float(ore_target - placed) / clusters_left * _rng.randf_range(0.5, 1.5))

		if clusters_left == 1:
			size = ore_target - placed

		var start := starts[_rng.randi_range(0, starts.size() - 1)]

		for cell in _grow(start, size, _rng, seam):
			if cells[cell] != ore_type:
				cells[cell] = ore_type
				placed += 1


# Water ice veins, anywhere in the rock but never over the ore. Rolled on a generator of their own,
# seeded from generation_seed: adding ice changed nothing else (shape, rock, ore and craters come
# out as before). The field lowers ice_chance deeper in the belt, where rocks are more numerous and
# bigger, so there's as much ice per sector at every depth (BeltSettings.get_ice_factor).
# A share of the icy rocks (ICE_HEAVY_SHARE, small and medium ones only) are mostly ice.
func _place_ice_veins() -> void:
	var ice_rng := RandomNumberGenerator.new()
	ice_rng.seed = hash([generation_seed, "water_ice"])

	if ice_rng.randf() >= OreTraits.get_ice_chance(ice_chance, radius_in_cells):
		return

	var is_heavy := ice_rng.randf() < ICE_HEAVY_SHARE and radius_in_cells <= ICE_HEAVY_MAX_RADIUS
	var ratio := ice_rng.randf_range(min_heavy_ice_ratio, max_heavy_ice_ratio) if is_heavy else ice_rng.randf_range(min_ice_ratio, max_ice_ratio)
	var min_vein := min_heavy_ice_vein if is_heavy else min_ice_vein
	var max_vein := max_heavy_ice_vein if is_heavy else max_ice_vein
	var all_cells: Array[Vector2i] = []
	all_cells.assign(cells.keys())
	var seam := OreTraits.get_seam(CellMaterials.Id.WATER_ICE)
	var starts := _pick_rock(all_cells, seam)
	var ice_target := maxi(roundi(cells.size() * ratio), 1)
	var placed := 0
	var veins_left := ice_target # A vein can land on ore only and place nothing: this caps the tries

	while placed < ice_target and veins_left > 0:
		var size := mini(ice_rng.randi_range(min_vein, max_vein), ice_target - placed)
		var start := starts[ice_rng.randi_range(0, starts.size() - 1)]
		veins_left -= 1

		for cell in _grow(start, size, ice_rng, seam):
			if not CellMaterials.is_ore(cells[cell]):
				cells[cell] = CellMaterials.Id.WATER_ICE
				placed += 1


# One gem, buried below the visible band: found by cutting into the rock, by a probe or a scanner.
# Rolled on a generator of its own, like the ice: adding gems changed nothing else in any rock.
# Rocks too small to have cells under the band get none. Call after the band is known.
func _place_gems() -> void:
	if gem_chance <= 0.0:
		return

	var gem_rng := RandomNumberGenerator.new()
	gem_rng.seed = get_gem_seed(generation_seed)

	if gem_rng.randf() >= gem_chance:
		return

	var deep: Array[Vector2i] = []

	for cell in cells:
		if not band.has(cell):
			deep.append(cell)

	if deep.is_empty():
		return

	deep.sort() # Dictionary order isn't something to count on for a repeatable pick
	var gem := CellMaterials.Id.RUBY if gem_rng.randf() < ruby_share else CellMaterials.Id.TANZANITE
	var size := maxi(1, roundi(gem_rng.randi_range(min_gem_cells, max_gem_cells) * gem_size_scale))
	var seam := OreTraits.get_seam(gem)
	var starts := _pick_rock(deep, seam)
	var start := starts[gem_rng.randi_range(0, starts.size() - 1)]
	var stone := _grow(start, size, gem_rng, seam)

	for cell in stone:
		cells[cell] = gem

	if OreTraits.has_twins(gem) and gem_rng.randf() < OreTraits.TWIN_CHANCE:
		_place_twin(gem, stone, start, size, deep, gem_rng, seam)


# Gas pockets: one gas per rock, one to a few pockets, sealed under GAS_MIN_DEPTH layers of rock.
# Pockets only take rock cells, never ore or gems, and never touch each other: each one drains or
# vents on its own. Rolled on a generator of its own, like the gems: the other rolls don't move.
func _place_gas_pockets() -> void:
	if gas_chance <= 0.0:
		return

	var gas_rng := RandomNumberGenerator.new()
	gas_rng.seed = hash([generation_seed, "gas"])

	if gas_rng.randf() >= gas_chance:
		return

	var shallow := find_band(cells, GAS_MIN_DEPTH)
	var deep: Array[Vector2i] = []

	for cell in cells:
		if not shallow.has(cell) and CellMaterials.is_rock(cells[cell]):
			deep.append(cell)

	if deep.is_empty():
		return

	deep.sort() # Dictionary order isn't something to count on for a repeatable pick
	var gas := CellMaterials.Id.METHANE
	var roll := gas_rng.randf()

	if roll < vitriol_share:
		gas = CellMaterials.Id.VITRIOL
	elif roll < vitriol_share + helium_share:
		gas = CellMaterials.Id.HELIUM_3

	var pocket_count := 1 + mini(floori(deep.size() / GAS_CELLS_PER_EXTRA_POCKET * gas_rng.randf()), 3)
	var deep_set: Dictionary[Vector2i, bool] = {}
	var taken: Dictionary[Vector2i, int] = {} # Gas cell -> its pocket

	for cell in deep:
		deep_set[cell] = true

	for pocket in pocket_count:
		var start := deep[gas_rng.randi_range(0, deep.size() - 1)]

		if not _is_free_for_pocket(start, pocket, taken, deep_set):
			continue

		var size := maxi(2, roundi(gas_rng.randi_range(min_gas_cells, max_gas_cells) * gas_size_scale))

		for cell in _grow(start, size, gas_rng):
			if _is_free_for_pocket(cell, pocket, taken, deep_set):
				cells[cell] = gas
				taken[cell] = pocket


# A giant's heart: a big lump of ore, a big stone or a big gas pocket, grown from the middle of the
# hidden core. Rolled on a generator of its own, like the gems: the other rolls don't move.
# It never takes gem or gas cells, so the stones and pockets already there stay whole.
func _place_heart() -> void:
	if heart_kind == Heart.NONE or heart_material < 0:
		return

	var allowed: Dictionary[Vector2i, bool] = {}
	var center := Vector2.ZERO

	for cell in cells:
		center += Vector2(cell)

		if not band.has(cell) and _can_hold_heart(cell):
			allowed[cell] = true

	if allowed.is_empty():
		return

	center /= cells.size()
	var start := Vector2i.ZERO
	var best_distance := INF

	for cell in allowed:
		var distance := Vector2(cell).distance_squared_to(center)

		if distance < best_distance:
			best_distance = distance
			start = cell

	var heart_rng := RandomNumberGenerator.new()
	heart_rng.seed = hash([generation_seed, "heart"])
	var seam := -1
	var size: int

	match heart_kind:
		Heart.ORE:
			size = clampi(roundi(cells.size() * HEART_ORE_SHARE), HEART_MIN_ORE_CELLS, HEART_MAX_ORE_CELLS)

			if heart_ore_cells > 0:
				size = heart_ore_cells
			seam = OreTraits.get_seam(heart_material)
		Heart.GEM:
			size = maxi(1, roundi(heart_rng.randi_range(min_gem_cells, max_gem_cells) * heart_size_scale))
			seam = OreTraits.get_seam(heart_material)
		_:
			size = maxi(2, roundi(heart_rng.randi_range(min_gas_cells, max_gas_cells) * heart_size_scale * HEART_GAS_FACTOR))

	if heart_kind == Heart.ORE and heart_ore_lumps > 1:
		_place_heart_lumps(start, size, allowed, heart_rng, seam)
		return

	for cell in _grow(start, size, heart_rng, seam, allowed):
		cells[cell] = heart_material


# An ore heart split into heart_ore_lumps lumps sharing `total` cells. The first grows from the
# middle; each next one HEART_LUMP_SPACING cells from it, at a random angle. A rock cell always
# stays between two lumps: each is a find of its own. Only called with heart_ore_lumps > 1, so
# field giants (one lump) roll exactly as before.
func _place_heart_lumps(first_start: Vector2i, total: int, allowed: Dictionary[Vector2i, bool], rng: RandomNumberGenerator, seam: int) -> void:
	var start := first_start
	var placed := 0

	for i in heart_ore_lumps:
		var size := total - placed if i == heart_ore_lumps - 1 else floori(float(total) / heart_ore_lumps)

		for cell in _grow(start, size, rng, seam, allowed):
			cells[cell] = heart_material
			placed += 1

			for offset in [Vector2i.ZERO] + Asteroid.NEIGHBOURS: # The lump and a one-cell gap around it
				allowed.erase(cell + offset)

		if i == heart_ore_lumps - 1 or allowed.is_empty():
			return

		var aim := Vector2(first_start) + Vector2.from_angle(rng.randf() * TAU) * HEART_LUMP_SPACING
		var best_distance := INF

		for cell in allowed:
			var distance := Vector2(cell).distance_squared_to(aim)

			if distance < best_distance:
				best_distance = distance
				start = cell


# True if a heart cell can go here: never over a gem or gas. A gas heart also keeps a rock cell
# between it and the other pockets (diagonals included): each one drains or vents on its own.
# Called before any heart cell is set, so the heart's own cells never count as other pockets.
func _can_hold_heart(cell: Vector2i) -> bool:
	var id: int = cells[cell]

	if CellMaterials.is_gem(id) or CellMaterials.is_gas(id):
		return false

	if heart_kind != Heart.GAS:
		return true

	for y in range(-1, 2):
		for x in range(-1, 2):
			var around: int = cells.get(cell + Vector2i(x, y), CellMaterials.Id.SOFT_ROCK)

			if CellMaterials.is_gas(around):
				return false

	return true


# True if this cell can join the pocket: deep rock, and no other pocket's cell around it (diagonals
# included). Keeps a rock cell between two pockets, so each one drains or vents on its own.
func _is_free_for_pocket(cell: Vector2i, pocket: int, taken: Dictionary[Vector2i, int], deep_set: Dictionary[Vector2i, bool]) -> bool:
	if not deep_set.has(cell) or taken.has(cell):
		return false

	for y in range(-1, 2):
		for x in range(-1, 2):
			if taken.get(cell + Vector2i(x, y), pocket) != pocket:
				return false

	return true


# A second, smaller stone of the same gem a few cells away, never touching the first: two stones,
# sold apart (Asteroid.get_gem_stones).
func _place_twin(gem: int, stone: Array[Vector2i], start: Vector2i, size: int, deep: Array[Vector2i], gem_rng: RandomNumberGenerator, seam: int) -> void:
	var around: Dictionary[Vector2i, bool] = {}

	for cell in stone:
		around[cell] = true

		for offset in Asteroid.NEIGHBOURS:
			around[cell + offset] = true

	var starts: Array[Vector2i] = []

	for cell in deep:
		var distance := Vector2(cell - start).length()

		if distance >= OreTraits.TWIN_MIN_DISTANCE and distance <= OreTraits.TWIN_MAX_DISTANCE and not around.has(cell):
			starts.append(cell)

	if starts.is_empty():
		return

	var twin_start := starts[gem_rng.randi_range(0, starts.size() - 1)]
	var twin_size := maxi(1, roundi(size * OreTraits.TWIN_SIZE_SHARE))

	for cell in _grow(twin_start, twin_size, gem_rng, seam):
		if not around.has(cell):
			cells[cell] = gem


# A small rock's speck of ore: pebble_ore_cells cells grown together from a surface cell, so it
# shows. Rolled on a generator of its own, like the ice: nothing else about the rock changes.
func _place_pebble_ore() -> void:
	var surface: Array[Vector2i] = []
	surface.assign(band.keys())

	if surface.is_empty():
		surface.assign(cells.keys())

	surface.sort()
	var pebble_rng := RandomNumberGenerator.new()
	pebble_rng.seed = hash([generation_seed, "pebble ore"])
	var start := surface[pebble_rng.randi_range(0, surface.size() - 1)]

	for cell in _grow(start, mini(pebble_ore_cells, cells.size()), pebble_rng):
		cells[cell] = ore_type


# Spall: a few single cells of a nearby giant's ore, on the surface where they show. Rolled on a
# generator of its own, like the ice. Never over ore or ice.
func _place_flecks() -> void:
	if fleck_type < 0:
		return

	var fleck_rng := RandomNumberGenerator.new()
	fleck_rng.seed = hash([generation_seed, "spall"])
	var surface: Array[Vector2i] = []

	for cell in band:
		if not CellMaterials.is_ore(cells[cell]):
			surface.append(cell)

	if surface.is_empty():
		return

	surface.sort()
	var count := clampi(roundi(cells.size() / 60.0), 1, 4)

	for i in count:
		var cell := surface[fleck_rng.randi_range(0, surface.size() - 1)]
		cells[cell] = fleck_type


# The cells of `from` at the wanted depth in the rock: the visible band (SURFACE) or under it (CORE).
# All of them when there are none, or for ANY.
func _pick_depth(from: Array[Vector2i], depth: OreTraits.Depth) -> Array[Vector2i]:
	if depth == OreTraits.Depth.ANY:
		return from

	var wants_band := depth == OreTraits.Depth.SURFACE
	var picked: Array[Vector2i] = []

	for cell in from:
		if band.has(cell) == wants_band:
			picked.append(cell)

	return picked if not picked.is_empty() else from


# The cells of `from` made of `rock`. All of them when there are none, or when rock is -1.
func _pick_rock(from: Array[Vector2i], rock: int) -> Array[Vector2i]:
	if rock < 0:
		return from

	var picked: Array[Vector2i] = []

	for cell in from:
		if cells[cell] == rock:
			picked.append(cell)

	return picked if not picked.is_empty() else from


# The seed of a rock's gem roll. The sounding room makes the same first roll to know if a rock it
# hasn't built holds a gem (rolls_gem).
static func get_gem_seed(rock_seed: int) -> int:
	return hash([rock_seed, "gem"])


# Whether a rock of this seed and size holds ice: the same roll as _place_ice_veins. The planner uses
# it to give a giant's neighbours their flecks (spall).
static func rolls_ice(rock_seed: int, radius: float, base_chance: float) -> bool:
	var ice_rng := RandomNumberGenerator.new()
	ice_rng.seed = hash([rock_seed, "water_ice"])
	return ice_rng.randf() < OreTraits.get_ice_chance(base_chance, radius)


# Which gem a rock of this seed holds, from the same first two rolls as _place_gems: -1 for none.
# Rocks too small to have cells under the band end up with none, whatever this says.
static func roll_gem(rock_seed: int, chance: float, ruby_chance: float) -> int:
	if chance <= 0.0:
		return -1

	var gem_rng := RandomNumberGenerator.new()
	gem_rng.seed = get_gem_seed(rock_seed)

	if gem_rng.randf() >= chance:
		return -1

	return CellMaterials.Id.RUBY if gem_rng.randf() < ruby_chance else CellMaterials.Id.TANZANITE


static func rolls_gem(rock_seed: int, chance: float) -> bool:
	if chance <= 0.0:
		return false

	var gem_rng := RandomNumberGenerator.new()
	gem_rng.seed = get_gem_seed(rock_seed)
	return gem_rng.randf() < chance


# Up to `count` cells connected to `start` by a side, grown in random directions. With a `seam`
# rock, the growth mostly follows that rock (OreTraits.SEAM_PULL): the vein runs along its seams.
# With `allowed`, the growth stays within those cells (start included: pick it among them).
func _grow(start: Vector2i, count: int, rng: RandomNumberGenerator, seam: int = -1, allowed: Dictionary[Vector2i, bool] = {}) -> Array[Vector2i]:
	var part: Array[Vector2i] = []
	var taken: Dictionary[Vector2i, bool] = { start: true }
	var frontier: Array[Vector2i] = [start]
	var along: Array[Vector2i] = [] # Frontier cells of the seam rock

	while part.size() < count and not (frontier.is_empty() and along.is_empty()):
		var cell: Vector2i

		if not along.is_empty() and (frontier.is_empty() or rng.randf() < OreTraits.SEAM_PULL):
			cell = along.pop_at(rng.randi_range(0, along.size() - 1))
		else:
			cell = frontier.pop_at(rng.randi_range(0, frontier.size() - 1))

		part.append(cell)

		for offset in Asteroid.NEIGHBOURS:
			var neighbour := cell + offset

			if not cells.has(neighbour) or taken.has(neighbour):
				continue

			if allowed.is_empty() or allowed.has(neighbour):
				taken[neighbour] = true

				if seam >= 0 and cells[neighbour] == seam:
					along.append(neighbour)
				else:
					frontier.append(neighbour)

	return part


# Craters in texels: x, y = centre, z = radius. Placed anywhere; only the core shows them.
func _make_craters() -> Array[Vector3]:
	var craters: Array[Vector3] = []
	var count := roundi(cells.size() * craters_per_100_cells / 100.0)

	if count == 0:
		return craters

	var all_cells := cells.keys()

	for i in count:
		var cell: Vector2i = all_cells[_rng.randi_range(0, all_cells.size() - 1)]
		var center := (Vector2(cell) + Vector2(_rng.randf(), _rng.randf())) * AsteroidLook.TEXELS_PER_CELL
		craters.append(Vector3(center.x, center.y, _rng.randf_range(min_crater_radius, max_crater_radius)))

	return craters

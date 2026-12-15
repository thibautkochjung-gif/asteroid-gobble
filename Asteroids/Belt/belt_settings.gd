class_name BeltSettings
extends Resource

# The whole belt, at the scale of the undock map (km). Each run draws a new belt from its run seed:
# the mothership's route (BeltRoute) and a slow "richness" noise. What a sector holds then depends
# on where it sits in the belt (BeltSampler): deeper rocks are bigger, more numerous, more often
# ore-bearing and carry rarer ores; richer areas hold more ore clusters. On top of the depth's ore mix,
# each valuable ore has regions of the belt where it dominates (a slow noise per ore, see "Ore regions").
# The undock map shows an estimate of the same thing (get_value_estimate), blurred by the survey.
#
# Belt space: x = depth (0 at the station's lane), y = across the belt. 1 km = 1,000 px in the field
# (1 px = 1 m), and the field's axes are the belt's: +x in the field is deeper.

const PX_PER_KM: float = 1000.0

@export var depth_km: float = 300.0 # The far edge of the belt (and of the map). Was 100 (nov. 2026)
## The old far edge. Every depth curve below runs from depth 0 to here exactly as it did when the
## belt ended here, then goes on to its "bottom" value at depth_km.
@export var reference_depth_km: float = 100.0
@export var width_km: float = 76.0 # Across the belt, centred on 0

@export_group("Richness")
@export var richness_frequency: float = 0.06 # Per km. Lower = bigger rich and poor areas
@export var richness_octaves: int = 2
@export var richness_contrast: float = 1.8 # Pushes the noise toward clearly rich or clearly poor
@export var poor_factor: float = 0.3 # Ore clusters and lone ore-bearing rocks × this where richness is 0
@export var rich_factor: float = 2.2 # … and × this where it is 1

@export_group("Depth")
## Multipliers: ×1 at depth 0, the "reference" value at reference_depth_km, the "bottom" value at
## depth_km. Linear in between.
@export var density_at_reference: float = 1.6 # Formations and lone rocks per sector
@export var density_at_bottom: float = 2.2
@export var size_at_reference: float = 1.4 # Largest rock radius (cores of giants excepted)
@export var size_at_bottom: float = 1.7
@export var valuable_at_reference: float = 2.0 # Share of rocks that hold ore
@export var valuable_at_bottom: float = 3.5
@export var ore_ratio_at_reference: float = 1.5 # Ore share inside ore-bearing rocks
@export var ore_ratio_at_bottom: float = 2.5

@export_group("Ore scarcity")
## Applied everywhere in the belt, on top of the depth factors (and of the formations' own odds).
@export var valuable_scale: float = 1.0 / 3.0 # Chance a rock holds ore
@export var ore_ratio_scale: float = 0.25 # Ore share of an ore-bearing rock: same number of deposits, each this much smaller

@export_group("Ores")
## Ore weights at depth 0, reference_depth_km and depth_km, keyed by CellMaterials.Id. Linear in
## between. Valuable ores only: water ice (2) doesn't depend on depth, and any weight given to it is ignored.
@export var ore_weights_top: Dictionary[int, float] = { 3: 30.0, 4: 15.0, 5: 2.0, 6: 0.0 }
@export var ore_weights_reference: Dictionary[int, float] = { 3: 25.0, 4: 25.0, 5: 10.0, 6: 5.0 }
@export var ore_weights_bottom: Dictionary[int, float] = { 3: 12.0, 4: 22.0, 5: 18.0, 6: 12.0 }
## No ore of this kind above this depth (km). Its weight ramps up from there to ore_weights_reference.
@export var ore_min_depth: Dictionary[int, float] = { 6: 33.0 }

@export_group("Ore regions")
## Each valuable ore gets a slow noise of its own, drawn from the run seed: its weight (above) is
## × region_floor outside its regions and × region_peak inside them. The regions only change the
## mix of ores, not how much ore an area holds (that's the richness). Regions of two ores can
## overlap, and some areas belong to no ore (the depth's mix as it is).
@export var region_frequency: float = 0.05 # Per km. Lower = bigger regions
@export var region_contrast: float = 2.4 # Pushes the noise toward clearly in or clearly out
@export var region_floor: float = 0.15
@export var region_peak: float = 4.0

@export_group("Gems")
## Chance a rock holds a gem, at depth 0, reference_depth_km and depth_km. Linear in between.
## Gems are buried below the visible band, so rocks too small for that never hold one.
@export var gem_chance_top: float = 0.0033 # Was 0.01 (gems made 3x rarer, nov. 2026)
@export var gem_chance_reference: float = 0.05 # Was 0.15
@export var gem_chance_bottom: float = 0.1
## Gem sizes × this at reference_depth_km and depth_km (×1 at depth 0).
@export var gem_size_at_reference: float = 3.5
@export var gem_size_at_bottom: float = 5.0
## Share of the gems that are rubies: none above ruby_min_depth (km), then up to the reference
## value at reference_depth_km and the bottom value at depth_km.
@export var ruby_min_depth: float = 30.0
@export var ruby_share_reference: float = 0.45
@export var ruby_share_bottom: float = 0.6

@export_group("Water ice")
## Each rock's ice odds × this at reference_depth_km and depth_km (×1 at depth 0). Deeper sectors hold
## more rocks, and bigger ones: these bring the ice per sector back to what it is by the station, so
## water is as common at every depth. Measured with _tools/ice_depth_check.tscn (dec. 2026): rerun it
## after changing the density or size curves.
@export var ice_at_reference: float = 0.66
@export var ice_at_bottom: float = 0.62

@export_group("Gas")
## Share of rocks holding gas pockets, the same everywhere. Rocks too small to seal a pocket deep
## enough never hold one (AsteroidBlueprint._place_gas_pockets).
@export_range(0.0, 1.0) var gas_chance: float = 0.027
## Pocket sizes × this at reference_depth_km and depth_km (×1 at depth 0).
@export var gas_size_at_reference: float = 2.0
@export var gas_size_at_bottom: float = 3.0
## Share of the pockets that hold helium-3 at depth 0, reference_depth_km and depth_km. The rest is
## methane, or vitriol past vitriol_min_depth.
@export var helium_share_top: float = 0.15
@export var helium_share_reference: float = 0.3
@export var helium_share_bottom: float = 0.4
## Vitriol: none above this depth (km), the deeper half of the belt. Then up to vitriol_share_bottom at depth_km.
@export var vitriol_min_depth: float = 150.0
@export var vitriol_share_bottom: float = 0.35

@export_group("Mothership route")
@export var turnaround_depth: Vector2 = Vector2(240.0, 285.0) # km, deepest point of the route. Was 80-95
@export var crossing_ratio: Vector2 = Vector2(0.38, 0.55) # Where the legs cross, as a share of the turnaround depth
@export var loop_half_width: Vector2 = Vector2(12.0, 20.0) # km, half the loop's width. Was 9-15
@export var lane_spread: Vector2 = Vector2(3.0, 9.0) # km between the legs near the station
@export var wiggle: float = 6.0 # km of random bend on each control point. Was 3
@export var route_steps: int = 32 # Points per stretch of curve. Was 16

@export_group("Survey")
## What the map shows at each survey level (crew will raise it). x: error in km (the bands are
## shifted by up to this much), y: blur in km, z: number of contour bands.
@export var survey_levels: Array[Vector3] = [Vector3(8.0, 9.0, 7.0), Vector3(3.0, 4.0, 10.0), Vector3(0.0, 2.5, 12.0)] # Bands were 5, 8, 10 and the last blur 1.5 km, for a 100 km belt


# One per thread: noise objects aren't shared between threads.
func make_richness_noise(run_seed: int) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = run_seed
	noise.frequency = richness_frequency
	noise.fractal_octaves = richness_octaves
	return noise


# One per ore, in CellMaterials.ORES order: null for water ice (no regions). One set per thread.
func make_region_noises(run_seed: int) -> Array[FastNoiseLite]:
	var noises: Array[FastNoiseLite] = []

	for ore in CellMaterials.ORES:
		if not CellMaterials.is_valuable_ore(ore):
			noises.append(null)
			continue

		var noise := FastNoiseLite.new()
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		noise.seed = hash([run_seed, "ore region", ore])
		noise.frequency = region_frequency
		noise.fractal_octaves = 1
		noises.append(noise)

	return noises


# region_floor outside the ore's regions, region_peak inside, smooth in between.
func get_region_factor(noise: FastNoiseLite, km: Vector2) -> float:
	var t := clampf(0.5 + noise.get_noise_2dv(km) * region_contrast, 0.0, 1.0)
	return lerpf(region_floor, region_peak, smoothstep(0.0, 1.0, t))


# 0 (poor) to 1 (rich), at a point of the belt in km.
func get_richness(noise: FastNoiseLite, km: Vector2) -> float:
	return clampf(0.5 + noise.get_noise_2dv(km) * richness_contrast, 0.0, 1.0)


func get_richness_factor(richness: float) -> float:
	return lerpf(poor_factor, rich_factor, richness)


# 0 at the station's lane, 1 at the far edge.
func get_depth_ratio(depth: float) -> float:
	return clampf(depth / depth_km, 0.0, 1.0)


# A depth curve in two straight stretches: `top` at `start` (km), `middle` at reference_depth_km,
# `bottom` at depth_km. Flat before `start` and past the far edge.
func get_depth_curve(depth: float, top: float, middle: float, bottom: float, start: float = 0.0) -> float:
	if depth <= reference_depth_km:
		return lerpf(top, middle, clampf(inverse_lerp(start, reference_depth_km, depth), 0.0, 1.0))

	return lerpf(middle, bottom, clampf(inverse_lerp(reference_depth_km, depth_km, depth), 0.0, 1.0))


func get_density_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, density_at_reference, density_at_bottom)


func get_size_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, size_at_reference, size_at_bottom)


func get_valuable_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, valuable_at_reference, valuable_at_bottom) * valuable_scale


func get_ore_ratio_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, ore_ratio_at_reference, ore_ratio_at_bottom) * ore_ratio_scale


func get_ice_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, ice_at_reference, ice_at_bottom)


func get_gem_chance(depth: float) -> float:
	return get_depth_curve(depth, gem_chance_top, gem_chance_reference, gem_chance_bottom)


func get_gem_size_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, gem_size_at_reference, gem_size_at_bottom)


func get_ruby_share(depth: float) -> float:
	if depth < ruby_min_depth:
		return 0.0

	return get_depth_curve(depth, 0.0, ruby_share_reference, ruby_share_bottom, ruby_min_depth)


func get_gas_size_factor(depth: float) -> float:
	return get_depth_curve(depth, 1.0, gas_size_at_reference, gas_size_at_bottom)


func get_helium_share(depth: float) -> float:
	return get_depth_curve(depth, helium_share_top, helium_share_reference, helium_share_bottom)


func get_vitriol_share(depth: float) -> float:
	if depth < vitriol_min_depth:
		return 0.0

	return lerpf(0.0, vitriol_share_bottom, clampf(inverse_lerp(vitriol_min_depth, depth_km, depth), 0.0, 1.0))


# Weight of each ore at this depth, in CellMaterials.ORES order. Always 0 for water ice.
func get_ore_weights(depth: float) -> PackedFloat32Array:
	var weights := PackedFloat32Array()

	for ore in CellMaterials.ORES:
		if not CellMaterials.is_valuable_ore(ore):
			weights.append(0.0)
			continue

		var top: float = ore_weights_top.get(ore, 0.0)
		var middle: float = ore_weights_reference.get(ore, 0.0)
		var bottom: float = ore_weights_bottom.get(ore, 0.0)
		var start: float = ore_min_depth.get(ore, 0.0)

		if depth < start:
			weights.append(0.0)
		else:
			weights.append(get_depth_curve(depth, top, middle, bottom, start))

	return weights


# get_ore_weights() at a point of the belt (km), with each ore's regions. noises: make_region_noises().
func get_ore_weights_at(depth: float, km: Vector2, noises: Array[FastNoiseLite]) -> PackedFloat32Array:
	var weights := get_ore_weights(depth)

	for i in weights.size():
		if noises[i] != null and weights[i] > 0.0:
			weights[i] *= get_region_factor(noises[i], km)

	return weights


# Credits of ore an area should hold, relative to other areas: what the undock map draws. weights:
# the ore mix there (get_ore_weights_at). Follows the same factors as the field (BeltSampler,
# AsteroidSectorPlanner).
func get_value_estimate(weights: PackedFloat32Array, depth: float, richness: float) -> float:
	return get_mix_value(weights) * get_depth_amount(depth) * get_richness_factor(richness)


# The value of one ore cell, averaged over this ore mix.
func get_mix_value(weights: PackedFloat32Array) -> float:
	var total := 0.0
	var value := 0.0

	for i in CellMaterials.ORES.size():
		total += weights[i]
		value += weights[i] * CellMaterials.get_material(CellMaterials.ORES[i]).value

	return value / total if total > 0.0 else 0.0


# One ore's share of this ore mix, 0 to 1.
func get_ore_share(weights: PackedFloat32Array, ore: int) -> float:
	var total := 0.0

	for weight in weights:
		total += weight

	return weights[CellMaterials.ORES.find(ore)] / total if total > 0.0 else 0.0


# How much ore an area at this depth holds (cells, any ore), before its richness: ore-bearing share,
# ore ratio, density.
func get_depth_amount(depth: float) -> float:
	return get_valuable_factor(depth) * get_ore_ratio_factor(depth) * get_density_factor(depth)

extends Node

# Run this scene (F6): water ice should be as common at every depth of the belt. Deeper sectors hold
# more rocks, and bigger ones, so AsteroidSectorPlanner lowers each rock's ice odds there
# (BeltSettings.get_ice_factor). Prints the expected ice cells per sector at each depth, and how far
# each is from the average. Close it when done.

const PROFILE: AsteroidFieldProfile = preload("res://Asteroids/Field/belt_default.tres")
const BELT: BeltSettings = preload("res://Asteroids/Belt/belt.tres")
const DEPTHS: Array[float] = [5.0, 50.0, 100.0, 150.0, 200.0, 250.0, 295.0]
const RUN_SEEDS: Array[int] = [11, 77, 4242, 9001]
const SECTORS: int = 4 # Per side, around the drop point
const TOLERANCE: float = 0.15 # Each depth within this share of the average


func _ready() -> void:
	await get_tree().create_timer(1.0).timeout # Lets the log capture attach first
	var plan := AsteroidBlueprint.new()
	var per_depth: Array[float] = []
	var raw: Array[float] = []

	for depth in DEPTHS:
		var measured := _measure(plan, depth)
		per_depth.append(measured.x)
		raw.append(measured.y)
		print("ice_depth_check: %d km: %.0f ice cells per sector (%.0f without the depth factor)" % [depth, measured.x, measured.y])

	var average := 0.0

	for value in per_depth:
		average += value

	average /= per_depth.size()
	var failures := 0

	for i in DEPTHS.size():
		var gap := per_depth[i] / average - 1.0

		if absf(gap) > TOLERANCE:
			failures += 1
			print("ice_depth_check: %d km is %+.0f %% off the average" % [DEPTHS[i], gap * 100.0])

	print("ice_depth_check: done, %d depth(s) off by more than %d %%" % [failures, roundi(TOLERANCE * 100.0)])


# Expected ice cells per sector at this depth, over a few runs. x: with the spec's odds, y: with the
# base odds (what it would be with no depth factor).
func _measure(plan: AsteroidBlueprint, depth: float) -> Vector2:
	var total := Vector2.ZERO
	var sectors := 0

	for run_seed in RUN_SEEDS:
		var planner := AsteroidSectorPlanner.new(PROFILE, run_seed, 4.0)
		planner.belt = BeltSampler.new(BELT, run_seed, Vector2(depth, 0.0))

		for x in SECTORS:
			for y in SECTORS:
				for spec in planner.plan_sector(Vector2i(x - SECTORS / 2, y - SECTORS / 2)):
					total.x += _expected_ice(plan, spec, _get_chance(spec))
					total.y += _expected_ice(plan, spec, AsteroidBlueprint.ICE_CHANCE)

				sectors += 1

	return total / sectors


# Same odds and ratios as AsteroidBlueprint._place_ice_veins, on a round rock.
func _expected_ice(plan: AsteroidBlueprint, spec: AsteroidSectorPlanner.Spec, base_chance: float) -> float:
	var radius := spec.radius_in_cells
	var chance := OreTraits.get_ice_chance(base_chance, radius)
	var heavy := AsteroidBlueprint.ICE_HEAVY_SHARE if radius <= AsteroidBlueprint.ICE_HEAVY_MAX_RADIUS else 0.0
	var light_ratio := (plan.min_ice_ratio + plan.max_ice_ratio) * 0.5
	var heavy_ratio := (plan.min_heavy_ice_ratio + plan.max_heavy_ice_ratio) * 0.5
	var ratio := heavy * heavy_ratio + (1.0 - heavy) * light_ratio
	return chance * ratio * PI * radius * radius


func _get_chance(spec: AsteroidSectorPlanner.Spec) -> float:
	return spec.ice_chance

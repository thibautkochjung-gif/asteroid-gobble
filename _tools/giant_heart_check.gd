extends Node

# Run this scene (F6): checks that giants always get their heart (AsteroidSectorPlanner._add_heart,
# AsteroidBlueprint._place_heart) and prints what it found. Takes about a minute; close it when done.

const PROFILE: AsteroidFieldProfile = preload("res://Asteroids/Field/belt_default.tres")
const BELT: BeltSettings = preload("res://Asteroids/Belt/belt.tres")
const GIANT_MIN_RADIUS: float = 70.0

var _failures: int = 0


func _ready() -> void:
	await get_tree().create_timer(1.0).timeout # Lets the log capture attach first
	_check_plans()
	_check_ore_heart()
	_check_gem_heart()
	_check_gas_heart()
	print("giant_heart_check: done, %d failure(s)" % _failures)


func _check_plans() -> void:
	var formations := 0
	var giants := 0
	var kinds: Dictionary[int, int] = {}
	var ores: Dictionary[int, int] = {}
	var dearer := 0

	for drop_depth in [20.0, 120.0, 260.0]:
		var planner := AsteroidSectorPlanner.new(PROFILE, 4242, 4.0)
		planner.belt = BeltSampler.new(BELT, 77, Vector2(drop_depth, 0.0))

		print("giant_heart_check: planning at %d km" % drop_depth)

		for x in range(-2, 2):
			for y in range(-2, 2):
				for spec in planner.plan_sector(Vector2i(x, y)):
					if spec.radius_in_cells < GIANT_MIN_RADIUS:
						continue

					giants += 1
					kinds[spec.heart_kind] = kinds.get(spec.heart_kind, 0) + 1
					_expect(spec.heart_kind != AsteroidBlueprint.Heart.NONE, "a giant without a heart")
					_expect(spec.heart_material >= 0, "a heart without a material")

					if spec.heart_kind == AsteroidBlueprint.Heart.ORE:
						_expect(spec.ore_type == spec.heart_material, "ore heart is not the giant's ore_type")
						ores[spec.ore_type] = ores.get(spec.ore_type, 0) + 1

						if CellMaterials.get_material(spec.ore_type).value > planner._get_usual_ore_value(planner.get_depth(spec.position)):
							dearer += 1

					if spec.heart_kind == AsteroidBlueprint.Heart.GAS:
						_expect(spec.heart_material != CellMaterials.Id.METHANE, "methane gas heart")

	_expect(giants > 0, "no giant planned")
	print("giant_heart_check: %d giants over 48 sectors, kinds %s (1 ore, 2 gem, 3 gas), ores %s, ore hearts dearer than the area: %d" % [giants, str(kinds), str(ores), dearer])


func _check_ore_heart() -> void:
	var plan := _make_giant(AsteroidBlueprint.Heart.ORE, CellMaterials.Id.GOLD, 1.0)
	var heart := _heart_cells(plan)
	_expect(heart.size() >= AsteroidBlueprint.HEART_MIN_ORE_CELLS, "ore heart too small: %d" % heart.size())

	for cell in heart:
		if plan.revealed_ore.has(cell):
			_expect(false, "ore heart visible from outside")
			break

	print("giant_heart_check: ore heart %d cells of %d, %d group(s)" % [heart.size(), plan.cells.size(), _count_groups(heart)])


func _check_gem_heart() -> void:
	var plan := _make_giant(AsteroidBlueprint.Heart.GEM, CellMaterials.Id.RUBY, 3.0)
	var heart := _heart_cells(plan)
	_expect(heart.size() >= 9, "gem heart too small: %d" % heart.size())
	_expect(_count_groups(heart) == 1, "gem heart is not one stone")
	print("giant_heart_check: gem heart %d cells" % heart.size())


func _check_gas_heart() -> void:
	var plan := _make_giant(AsteroidBlueprint.Heart.GAS, CellMaterials.Id.HELIUM_3, 2.0)
	var heart := _heart_cells(plan)
	_expect(heart.size() >= 40, "gas heart too small: %d" % heart.size())
	_expect(_count_groups(heart) == 1, "gas heart is not one pocket")
	var shallow := AsteroidBlueprint.find_band(plan.cells, AsteroidBlueprint.GAS_MIN_DEPTH)

	for cell in heart:
		if shallow.has(cell):
			_expect(false, "gas heart too close to the surface")
			break

	print("giant_heart_check: gas heart %d cells" % heart.size())


func _make_giant(kind: int, material: int, size_scale: float) -> AsteroidBlueprint:
	var plan := AsteroidBlueprint.new()
	plan.generation_seed = 9001
	plan.radius_in_cells = GIANT_MIN_RADIUS
	plan.heart_kind = kind
	plan.heart_material = material
	plan.heart_size_scale = size_scale

	if kind == AsteroidBlueprint.Heart.ORE:
		plan.ore_type = material

	plan.build()
	return plan


func _heart_cells(plan: AsteroidBlueprint) -> Array[Vector2i]:
	var found: Array[Vector2i] = []

	for cell in plan.cells:
		if plan.cells[cell] == plan.heart_material:
			found.append(cell)

	return found


# Groups of cells touching by a side.
func _count_groups(cell_list: Array[Vector2i]) -> int:
	var left: Dictionary[Vector2i, bool] = {}

	for cell in cell_list:
		left[cell] = true

	var groups := 0

	while not left.is_empty():
		groups += 1
		var first: Vector2i = left.keys()[0]
		var frontier: Array[Vector2i] = [first]
		left.erase(first)

		while not frontier.is_empty():
			var cell: Vector2i = frontier.pop_back()

			for offset in Asteroid.NEIGHBOURS:
				if left.has(cell + offset):
					left.erase(cell + offset)
					frontier.append(cell + offset)

	return groups


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("giant_heart_check FAILED: " + message)

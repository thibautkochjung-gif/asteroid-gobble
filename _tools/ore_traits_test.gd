extends Node

# Checks the ore traits (OreTraits) in the generator, without playing. Run this scene on its own
# ("Run Specific Scene"). It prints figures to the output and quits. It reads the save but writes
# nothing.
#
# - Affinity: how often an ore cluster holding one ore of a pair holds the other.
# - Place: how far from the centre of their cluster each ore's rocks sit (0 centre, 1 rim).
# - Size: each ore's share of small and big rocks.
# - Spall: how many small neighbours of giants carry flecks.
# - Depth and seams in the rock: where blueprint ore ends up (visible band or core, next to soft
#   or tough rock).
# - Notes: a sale unlocks the right notes.

const PROFILE: AsteroidFieldProfile = preload("res://Asteroids/Field/belt_default.tres")
const RUNS: int = 1500


func _ready() -> void:
	var planner := AsteroidSectorPlanner.new(PROFILE, 12345, 4.0)
	_check_clusters(planner)
	_check_sizes(planner)
	_check_spall(planner)
	_check_blueprints()
	_check_notes()
	get_tree().quit()


func _find(formation_name: String) -> AsteroidFormation:
	for formation in PROFILE.formations:
		if formation.name.to_lower().contains(formation_name):
			return formation

	return null


func _name(id: int) -> String:
	return CellMaterials.get_material(id).display_name


func _check_clusters(planner: AsteroidSectorPlanner) -> void:
	var cluster := _find("ore")

	if cluster == null:
		print("No ore cluster formation found")
		return

	var with: Dictionary[int, int] = {}
	var with_partner: Dictionary[int, int] = {}
	var place_sum: Dictionary[int, float] = {}
	var place_count: Dictionary[int, int] = {}

	for i in RUNS:
		var specs := planner._spawn_formation(cluster, Vector2.ZERO, i * 7919 + 1, Vector3i(i, 0, 0))
		var ores: Dictionary[int, bool] = {}
		var far := 1.0

		for spec in specs:
			far = maxf(far, spec.position.length())

		for spec in specs:
			if spec.ore_ratio <= 0.0:
				continue

			ores[spec.ore_type] = true
			place_sum[spec.ore_type] = place_sum.get(spec.ore_type, 0.0) + spec.position.length() / far
			place_count[spec.ore_type] = place_count.get(spec.ore_type, 0) + 1

		for ore in ores:
			with[ore] = with.get(ore, 0) + 1

			if ores.has(OreTraits.get_partner(ore)):
				with_partner[ore] = with_partner.get(ore, 0) + 1

	print("--- Ore clusters (%d)" % RUNS)

	for ore in CellMaterials.VALUABLE_ORES:
		var share: float = float(with_partner.get(ore, 0)) / maxi(with.get(ore, 0), 1)
		var place: float = place_sum.get(ore, 0.0) / maxi(place_count.get(ore, 0), 1)
		print("%s: in %d clusters, partner %s there %d%% · mean distance from centre %.2f" % [_name(ore), with.get(ore, 0), _name(OreTraits.get_partner(ore)), roundi(share * 100.0), place])


func _check_sizes(planner: AsteroidSectorPlanner) -> void:
	var small: Dictionary[int, int] = {}
	var big: Dictionary[int, int] = {}
	var small_total := 0
	var big_total := 0

	for x in 30:
		for y in 30:
			for spec in planner._plan_origin(Vector2i(x, y)):
				if spec.ore_ratio <= 0.0:
					continue

				if spec.radius_in_cells >= OreTraits.BIG_RADIUS:
					big[spec.ore_type] = big.get(spec.ore_type, 0) + 1
					big_total += 1
				else:
					small[spec.ore_type] = small.get(spec.ore_type, 0) + 1
					small_total += 1

	print("--- Ore-bearing rocks by size (%d small, %d big)" % [small_total, big_total])

	for ore in CellMaterials.VALUABLE_ORES:
		print("%s: %d%% of small rocks, %d%% of big rocks" % [_name(ore), roundi(100.0 * small.get(ore, 0) / maxi(small_total, 1)), roundi(100.0 * big.get(ore, 0) / maxi(big_total, 1))])


func _check_spall(planner: AsteroidSectorPlanner) -> void:
	var giant := _find("giant")

	if giant == null:
		print("No giant formation found")
		return

	var giants_with_spall := 0
	var flecked := 0
	var small := 0
	var right := 0

	for i in RUNS:
		var specs := planner._spawn_formation(giant, Vector2.ZERO, i * 104729 + 3, Vector3i(i, 1, 0))
		var core: AsteroidSectorPlanner.Spec = specs[0]
		var fleck := planner._get_spall(core)

		if fleck >= 0:
			giants_with_spall += 1

		for j in range(1, specs.size()):
			var spec := specs[j]

			if spec.radius_in_cells <= OreTraits.SPALL_MAX_RADIUS:
				small += 1

			if spec.fleck_type >= 0:
				flecked += 1

				if spec.fleck_type == fleck:
					right += 1

	print("--- Spall (%d giants)" % RUNS)
	print("Giants whose neighbours spall: %d%% · small neighbours with flecks: %d of %d (%d match the giant)" % [roundi(100.0 * giants_with_spall / RUNS), flecked, small, right])


func _check_blueprints() -> void:
	print("--- Ore in the rock (radius 30, 40 rocks each)")

	for ore in CellMaterials.VALUABLE_ORES:
		var in_band := 0
		var total := 0
		var soft := 0
		var tough := 0

		for i in 40:
			var plan := AsteroidBlueprint.new()
			plan.generation_seed = 1000 + i
			plan.radius_in_cells = 30.0
			plan.ore_type = ore
			plan.ore_ratio = 0.06
			plan.build()

			# The same rock without ore: what each ore cell was before the ore went in.
			var bare := AsteroidBlueprint.new()
			bare.generation_seed = plan.generation_seed
			bare.radius_in_cells = plan.radius_in_cells
			bare.build()

			for cell in plan.cells:
				if plan.cells[cell] != ore:
					continue

				total += 1

				if plan.band.has(cell):
					in_band += 1

				var under: int = bare.cells.get(cell, -1)

				if under == CellMaterials.Id.SOFT_ROCK:
					soft += 1
				elif under == CellMaterials.Id.TOUGH_ROCK:
					tough += 1

		print("%s: %d%% of its cells in the visible band · %d%% grew into soft rock" % [_name(ore), roundi(100.0 * in_band / maxi(total, 1)), roundi(100.0 * soft / maxi(soft + tough, 1))])

	var flecked := AsteroidBlueprint.new()
	flecked.generation_seed = 77
	flecked.radius_in_cells = 8.0
	flecked.fleck_type = CellMaterials.Id.GOLD
	flecked.build()
	var shown := 0

	for cell in flecked.cells:
		if flecked.cells[cell] == CellMaterials.Id.GOLD and flecked.revealed_ore.has(cell):
			shown += 1

	print("Small rock with gold flecks: %d visible gold cells" % shown)


func _check_notes() -> void:
	var kept_sold := GameState.sold.duplicate()
	var kept_new := GameState.new_notes.duplicate()
	GameState.sold.clear()
	GameState.new_notes.clear()
	GameState.record_sale(CellMaterials.Id.PLATINUM, 25.0)
	GameState.record_sale(CellMaterials.Id.PLATINUM, 30.0)
	GameState.record_sale(CellMaterials.Id.RUBY, 16.0)
	print("--- Notes")
	print("Platinum 55 sold: %d notes open · queued %s" % [OreTraits.count_unlocked(CellMaterials.Id.PLATINUM, GameState.get_sold(CellMaterials.Id.PLATINUM)), GameState.new_notes])
	GameState.sold = kept_sold
	GameState.new_notes = kept_new

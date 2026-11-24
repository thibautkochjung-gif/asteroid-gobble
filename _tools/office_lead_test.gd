extends Node

# Checks the office's pieces that can't be seen from the hub: a real prospector's tip puts its
# rocks in the field (AsteroidSectorPlanner pins), and the market plays the plan the newsletter read.
# Run this scene (F6); results go to the output. Doesn't touch the save.


func _ready() -> void:
	var profile: AsteroidFieldProfile = load("res://Asteroids/Field/belt_default.tres")
	var belt: BeltSettings = load("res://Asteroids/Belt/belt.tres")
	var drop_km := Vector2(50.0, 0.0)

	for size in ProspectorLead.Size.values():
		var lead := ProspectorLead.new()
		lead.id = 900 + size
		lead.size = size
		lead.ores.assign([CellMaterials.Id.GOLD, CellMaterials.Id.COBALT])
		lead.km = drop_km + Vector2(0.5, 0.3)
		var planner := AsteroidSectorPlanner.new(profile, 1234, 4.0)
		planner.belt = BeltSampler.new(belt, 7, drop_km)
		var pin := AsteroidSectorPlanner.PinnedFormation.new()
		pin.formation = lead.make_formation()
		pin.center = (lead.km - drop_km) * BeltSettings.PX_PER_KM
		pin.formation_seed = 42
		pin.ores = lead.ores.duplicate()
		pin.key_id = lead.id
		planner.pinned = [pin]
		var without := AsteroidSectorPlanner.new(profile, 1234, 4.0)
		without.belt = BeltSampler.new(belt, 7, drop_km)
		var sector := planner.get_sector(pin.center)
		var with_specs := planner.plan_sector(sector)
		var base_specs := without.plan_sector(sector)
		var ore_rocks := {}

		for spec in with_specs:
			if spec.ore_ratio > 0.0 and spec.position.distance_to(pin.center) < 1300.0:
				ore_rocks[spec.ore_type] = ore_rocks.get(spec.ore_type, 0) + 1

		print("lead size %d: %d rocks in sector (%d without the tip), ore rocks near the spot by ore id: %s" % [size, with_specs.size(), base_specs.size(), ore_rocks])

	var market := Market.create()
	market.plan_next(1)
	var planned := {}

	for ore_id in CellMaterials.ORES:
		planned[ore_id] = market.get_planned_level(ore_id)

	var before := market.levels.duplicate()
	market.advance_run(1)
	var same := true

	for ore_id in CellMaterials.ORES:
		same = same and is_equal_approx(market.levels[ore_id], planned[ore_id])

	print("market plays the plan: %s; levels before %s after %s" % [same, before, market.levels])

	var newsletter := Newsletter.new()
	newsletter.write_issue(market, 1, 3)
	print("insider issue: %s" % newsletter.issue)
	get_tree().quit()

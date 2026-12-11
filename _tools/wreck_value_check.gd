extends Node

# Dev tool: builds WRECKS_PER_HULL wrecks of every hull with a baked template and prints what
# their salvage is worth on average (intact parts at base price, plating left out), next to the
# hull's shop price. Used to price wreck tips (Prospecting). Run this scene (F6). Doesn't touch the save.

const WRECKS_PER_HULL: int = 40


func _ready() -> void:
	var rolls := RandomNumberGenerator.new()
	rolls.seed = 2026

	for hull in GameState.ECONOMY.hulls:
		if WreckTemplate.load_for(hull.id) == null:
			continue

		var total := 0.0

		for i in WRECKS_PER_HULL:
			var picked := rolls.rand_weighted(PackedFloat32Array(WreckSalvage.CONDITION_WEIGHTS))
			var made := WreckSalvage.create(hull.id, rolls.randi(), picked, 1.0)
			var cells: Dictionary = made.cells

			for cell in cells:
				var material_id: int = cells[cell]

				if CellMaterials.is_salvage(material_id):
					total += CellMaterials.get_material(material_id).value

		var average := total / WRECKS_PER_HULL
		print("WRECK %s: salvage %d cr on average, hull price %d, ratio %.2f" % [hull.id, roundi(average), hull.price, average / hull.price])

	get_tree().quit()

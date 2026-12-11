extends Node

# Dev tool: prints what prospectors' tips cost (Prospecting._get_price) at a few depths, for each
# kind of tip, at "Good" confidence. Run this scene (F6). Doesn't touch the save.

const DEPTHS: Array[float] = [20.0, 50.0, 100.0, 150.0, 200.0, 290.0]


func _ready() -> void:
	var prospecting := Prospecting.new()
	prospecting.prospectors.append({ "name": "Test", "reliability": 0.8, "history": [true, true, true, true, false] })

	for depth in DEPTHS:
		var row := "PRICE %d km (fare %d):" % [depth, roundi(DropQuote.get_fare(depth))]

		for ore in [CellMaterials.Id.GOLD, CellMaterials.Id.PLATINUM]:
			for size in ProspectorLead.Size.values():
				var lead := _make(depth)
				lead.ores.assign([ore])
				lead.size = size
				row += " %s%d %d |" % [CellMaterials.get_material(ore).display_name.left(4), size, prospecting._get_price(lead)]

		for gem in CellMaterials.GEMS:
			for size in [ProspectorLead.Size.BIG_ROCKS, ProspectorLead.Size.GIANT]:
				var lead := _make(depth)
				lead.gem = gem
				lead.size = size
				lead.big_rock_count = 3
				row += " %s%d %d |" % [CellMaterials.get_material(gem).display_name.left(4), size, prospecting._get_price(lead)]

		for hull in [&"commuter", &"harvester", &"lyre"]:
			var lead := _make(depth)
			lead.wreck_hull = hull
			row += " %s %d |" % [hull, prospecting._get_price(lead)]

		print(row)

	get_tree().quit()


func _make(depth: float) -> ProspectorLead:
	var lead := ProspectorLead.new()
	lead.km = Vector2(depth, 0.0)
	lead.big_rock_count = 3
	return lead

extends Node

# Shows the "new field note" notice at the top of the station, then the field notes tab, to look
# at them without selling anything. Run this scene on its own ("Run Specific Scene").
# Nothing is saved: the sales are faked in memory only.

const HUB_SCENE: String = "res://Hub/hub.tscn"


func _ready() -> void:
	GameState.sold[CellMaterials.Id.PLATINUM] = maxf(GameState.get_sold(CellMaterials.Id.PLATINUM), 64.0)
	GameState.sold[CellMaterials.Id.IRON] = maxf(GameState.get_sold(CellMaterials.Id.IRON), 820.0)
	var hub: Node = load(HUB_SCENE).instantiate()
	add_child(hub)
	await get_tree().create_timer(0.5).timeout
	GameState.record_sale(CellMaterials.Id.GOLD, 25.0)
	await get_tree().create_timer(9.0).timeout
	hub.call(&"_open_notes", CellMaterials.Id.PLATINUM)

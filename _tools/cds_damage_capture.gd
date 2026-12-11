extends Node

# Dev tool: flies the Collier with the CDS cockpit, wears the hull and a few parts, and saves
# cds_damage_capture.png, to check the damage control block. Then quits. Changes nothing in the save.

const HULL_PATH: String = "res://Ship/Hulls/collier.tscn"


func _ready() -> void:
	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load(HULL_PATH))
	Cockpit.swap_in(field, &"cds")
	add_child(field)
	get_window().size = Vector2i(1600, 900)

	for _i in 240:
		await get_tree().process_frame

	var cockpit := Cockpit._find_cockpit(field)
	var damage := cockpit.ship_damage
	damage.hull = damage.max_hull * 0.43
	damage.hull_changed.emit()
	var wear := [0.15, 0.48, 0.71, 0.9, 0.95, 0.6, 0.33, 0.8, 0.55, 0.66, 0.77, 0.88]
	var parts := damage.get_parts()

	for i in mini(parts.size(), wear.size()):
		ShipDamage.get_health(parts[i]).set_condition(wear[i])

	for _i in 30:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/cds_damage_capture.png")
	get_tree().quit()

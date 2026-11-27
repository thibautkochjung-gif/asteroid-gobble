extends Node

# Dev tool: flies the CDS Bulwark in the field, opens the ship menu (CdsSkin) and saves
# cds_menu_<tab>.png, then quits. Run this scene on its own. Changes nothing in the save.

const HULL_PATH: String = "res://Ship/Hulls/bulwark.tscn"
const TABS: Dictionary[int, String] = { 0: "contracts", 1: "modules", 2: "hold", 3: "ship", 6: "map" }


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load(HULL_PATH))
	Cockpit.swap_in(field, &"cds")
	add_child(field)

	get_window().size = Vector2i(1600, 900)

	for _i in 240:
		await get_tree().process_frame

	var menu: ShipMenu = field.get_node("ShipMenu")

	menu._open()

	for tab: int in TABS:
		menu.show_tab(tab)

		for _i in 6:
			await get_tree().process_frame

		await _save(TABS[tab])

	menu._close()

	get_tree().quit()


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png("res://_tools/cds_menu_%s.png" % shot_name)

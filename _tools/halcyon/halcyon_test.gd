extends Node

# Dev tool: flies the Halcyon Lyre with its real cockpit and menu (brand halcyon), parks it near a
# rock with ore, then saves captures/halcyon_cockpit.png and captures/halcyon_menu_<tab>.png.
# Run this scene on its own. Changes nothing in the save.

const HULL_PATH: String = "res://Ship/Hulls/lyre.tscn"
const OUT: String = "res://_tools/halcyon/captures/"
const TABS: Dictionary[int, String] = { 1: "modules", 2: "hold", 3: "ship" }


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_window().size = Vector2i(1920, 1080)

	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load(HULL_PATH))
	Cockpit.swap_in(field, &"halcyon")
	add_child(field)

	for _i in 200:
		await get_tree().process_frame

	var cockpit := Cockpit._find_cockpit(field)
	_park_near_ore(cockpit.ship)

	for _i in 60:
		await get_tree().process_frame

	await _save("halcyon_cockpit")

	var menu: ShipMenu = field.get_node("ShipMenu")
	menu._open()

	for tab: int in TABS:
		menu.show_tab(tab)

		for _i in 8:
			await get_tree().process_frame

		await _save("halcyon_menu_%s" % TABS[tab])

	menu._close()
	get_tree().quit()


# Next to the richest rock nearby, drifting slowly.
func _park_near_ore(ship: RigidBody2D) -> void:
	var best: Asteroid = null
	var best_score := 0.0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or not rock.has_ore_cells():
			continue

		var distance := ship.global_position.distance_to(rock.global_position)

		if distance < 900.0 or distance > 6000.0 or rock.get_bound_radius() > 260.0:
			continue

		var score := rock.get_ore_cell_count() * CellMaterials.get_material(rock.ore_type).value / (1.0 + distance / 3000.0)

		if score > best_score:
			best = rock
			best_score = score

	if best == null:
		return

	ship.global_position = best.global_position + Vector2(-best.get_bound_radius() - 260.0, 160.0)
	ship.linear_velocity = Vector2(14.0, -22.0)
	ship.angular_velocity = 0.12
	ship.rotation = -PI / 2.0 + 0.5


func _save(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(OUT + shot_name + ".png")

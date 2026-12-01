extends Node

# Dev tool: flies the Halcyon Lyre in the real field for a few seconds (main.tscn with the hull
# swapped in), holds drone mode, cuts the nearest rock, saves captures/lyre_field_*.png and quits.
# Checks that the hull fits the field's systems (cockpit, ship menu, mothership, run link).

const OUT: String = "res://_tools/captures/"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_window().size = Vector2i(1600, 900)
	var field: Node = load(GameState.FIELD_SCENE).instantiate()
	FieldShip.swap(field, load("res://Ship/Hulls/lyre.tscn"))
	add_child(field)

	for _i in 120:
		await get_tree().physics_frame

	var ship := field.get_node("Player") as RigidBody2D
	var rig := ship.get_node("CutterRig") as CutterRig
	var rock: Asteroid = null

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var candidate := node as Asteroid

		if candidate != null and candidate.get_bound_radius() > 60.0 and candidate.get_bound_radius() < 200.0:
			if rock == null or ship.global_position.distance_to(candidate.global_position) < ship.global_position.distance_to(rock.global_position):
				rock = candidate

	print("LyreFieldCheck: nearest rock at %.0f px, radius %.0f" % [ship.global_position.distance_to(rock.global_position), rock.get_bound_radius()])
	ship.global_position = rock.get_global_center() + Vector2(-rock.get_bound_radius() - 260.0, 0.0)
	ship.linear_velocity = rock.linear_velocity
	ship.rotation = 0.0
	await _save("lyre_field_start")

	var center := rock.get_global_center()
	Input.action_press(&"drone_mode")
	var ordered := rig.order(rig.plan_straight_cut(center + Vector2(0, -20), center + Vector2(10, 20)), "nothing")
	print("LyreFieldCheck: cut ordered: %s" % ordered)

	for _i in 240:
		await get_tree().physics_frame

	await _save("lyre_field_cutting")
	Input.action_release(&"drone_mode")

	for _i in 600:
		await get_tree().physics_frame

	await _save("lyre_field_after")
	print("LyreFieldCheck: pair states %s, wear %s" % [str(rig.pairs.map(func(p: CutterRig.Pair) -> int: return p.state)), str(rig.get_wears())])
	get_tree().quit()


func _save(file_name: String) -> void:
	for _i in 4:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + file_name + ".png")

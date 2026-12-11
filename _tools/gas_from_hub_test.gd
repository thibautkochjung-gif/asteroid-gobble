extends Node

# Dev tool: the player's flow, scripted. Hub first, then main.tscn with the CDS Collier as an undock
# does (change_scene_to_node, without touching the save). The dev menu's methane rock 450 px ahead,
# its gas cells revealed as by the precision scanner, then a full laser shot at the pocket.
# It also asks for the GasField in the very frame of the scene change, the case that used to leave a
# lost field (never in the tree) that swallowed every vent after it: GasField.get_for() must warn
# once and make a new one, and the cloud must show. Prints the pocket and the GasField frame by
# frame and saves gas_from_hub_test.png. The driver sits on the root, so it outlives both scene changes.

const HUB_SCENE: String = "res://Hub/hub.tscn"
const MAIN_SCENE: String = "res://main.tscn"
const HULL_SCENE: String = "res://Ship/Hulls/collier.tscn"
const DEV_MENU: String = "res://_dev/dev_menu.gd"


func _ready() -> void:
	var driver := Driver.new()
	get_tree().root.add_child.call_deferred(driver)


class Driver:
	extends Node


	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_tree().change_scene_to_file(HUB_SCENE)
		await get_tree().create_timer(3.0).timeout
		var main: Node = load(MAIN_SCENE).instantiate()
		FieldShip.swap(main, load(HULL_SCENE))
		(main.get_node("Player/Hardpoints") as ShipHardpoints).starting_layout = [HardpointWeapon.Type.LASER, HardpointWeapon.Type.PRECISION_SCANNER]
		(main.get_node("RunLink") as RunLink).use_loadout_in_test_runs = false
		get_tree().change_scene_to_node(main)
		GasField.get_for(self) # Same frame as the scene change: the field's parent (the hub) is about to go
		await get_tree().create_timer(6.0).timeout

		while get_tree().paused:
			await get_tree().process_frame

		var ship := main.get_node("Player") as RigidBody2D
		ship.freeze = true
		load(DEV_MENU)._spawn_gas_rock(ship, CellMaterials.Id.METHANE)
		await get_tree().physics_frame
		await get_tree().physics_frame

		var rock: Asteroid = null

		for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
			var candidate := node as Asteroid

			if candidate != null and candidate.has_gas_cells():
				rock = candidate

		var pockets := rock.get_gas_pockets()
		print("gas_from_hub_test: rock=%s parent=%s pockets=%d gas cells=%d" % [rock, rock.get_parent(), pockets.size(), rock._gas_count])
		var all_gas: Array[Vector2i] = []

		for pocket in pockets:
			for cell: Vector2i in pocket:
				all_gas.append(cell)

		rock.reveal_ore_cells(all_gas)
		var target := rock.get_cell_global_position(pockets[0][pockets[0].size() / 2])
		var laser: Laser = ship.find_children("*", "Laser", true, false)[0]
		laser.global_rotation = (target - laser.muzzle.global_position).angle()
		await get_tree().physics_frame
		laser.global_rotation = (target - laser.muzzle.global_position).angle()
		laser._start_charging()
		laser.charge_time = 10.0
		laser._fire()
		print("gas_from_hub_test: fired, gas cells left=%d" % rock._gas_count if is_instance_valid(rock) else "rock gone")

		for i in 150:
			await get_tree().process_frame

			if i % 30 == 0:
				_report("frame %d" % i, rock)

		get_viewport().get_texture().get_image().save_png("res://_tools/gas_from_hub_test.png")
		get_tree().quit()


	func _report(when: String, rock: Asteroid) -> void:
		var gas_left := rock._gas_count if is_instance_valid(rock) else -1
		var known: WeakRef = GasField._fields.get(get_viewport().get_instance_id())
		var field := known.get_ref() as GasField if known != null else null

		if field == null:
			print("gas_from_hub_test %s: gas cells=%d, no gas field" % [when, gas_left])
			return

		print("gas_from_hub_test %s: gas cells=%d field in tree=%s processing=%s paused=%s puffs=%d vents=%d" % [when, gas_left, field.is_inside_tree(), field.can_process(), get_tree().paused, field.puffs.size(), field._vents.size()])

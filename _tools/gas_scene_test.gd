extends Node

# Dev tool: starts main.tscn the way a run does (change_scene_to_node), with a laser on the ship.
# Puts a rock with a methane pocket in front of the laser, fires a full charge through it, and saves
# gas_scene_test_*.png along the way, printing what the GasField holds.

const MAIN_SCENE: String = "res://main.tscn"
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")


func _ready() -> void:
	var main: Node = load(MAIN_SCENE).instantiate()
	(main.get_node("RunLink") as RunLink).use_loadout_in_test_runs = false
	(main.get_node("Player/Hardpoints") as ShipHardpoints).starting_layout = [HardpointWeapon.Type.LASER, HardpointWeapon.Type.DRILL]
	var probe := Probe.new()
	probe.ship = main.get_node("Player") as Node2D
	main.add_child(probe)
	get_tree().change_scene_to_node.call_deferred(main)


class Probe:
	extends Node

	var ship: Node2D


	func _ready() -> void:
		await get_tree().create_timer(4.0).timeout
		var laser: Laser = null

		for node in ship.find_children("*", "Laser", true, false):
			laser = node
			break

		print("gas_scene_test: laser=%s" % laser)
		var rock: Asteroid = ROCK_SCENE.instantiate()
		var cells := DemoDirector.make_cells(Vector2i(14, 14), CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK)

		for x in range(4, 10):
			for y in range(5, 9):
				cells[Vector2i(x, y)] = CellMaterials.Id.METHANE

		rock.cells = cells
		get_tree().current_scene.add_child(rock)
		rock.global_position += laser.muzzle.global_position + laser.get_forward() * 140.0 - rock.get_global_center()

		for _i in 5:
			await get_tree().physics_frame

		laser._start_charging()
		laser.charge_time = 10.0
		laser._fire()
		_report("shot")

		for t: float in [0.3, 1.5, 4.0]:
			await get_tree().create_timer(t if t < 1.0 else 1.2 if t < 2.0 else 2.5).timeout
			_report("t=%.1f" % t)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://_tools/gas_scene_test_%d.png" % roundi(t * 10.0))

		get_tree().quit()


	func _report(when: String) -> void:
		var field := GasField.get_for(self)
		var units := 0.0
		var biggest := 0.0

		for puff in field.puffs:
			units += puff.units
			biggest = maxf(biggest, puff.units)

		print("gas_scene_test %s: field in tree=%s puffs=%d vents=%d units in puffs=%.2f biggest puff=%.3f" % [when, field.is_inside_tree(), field.puffs.size(), field._vents.size(), units, biggest])

		for vent_node in field._vents:
			print("   vent units_left=%.2f rate=%.3f" % [vent_node.units_left, vent_node.rate])

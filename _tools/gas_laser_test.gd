extends Node2D

# Dev tool: a rock with a methane pocket in the middle, far from the world origin (where the cloud
# used to be culled, see GasField._flush). Cuts a line of cells into it the way the
# laser does (remove_cell, one by one), until the pocket opens. Prints what the GasField holds and
# where, saves gas_laser_test.png, then quits.

const FAR := Vector2(60000.0, -40000.0) # Far from the world origin, like a real drop
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")

var _camera: Camera2D


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.make_current()
	_camera.position = FAR

	var rock: Asteroid = ROCK_SCENE.instantiate()
	var cells := DemoDirector.make_cells(Vector2i(20, 20), CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK)

	for x in range(8, 12):
		for y in range(8, 12):
			cells[Vector2i(x, y)] = CellMaterials.Id.METHANE

	rock.cells = cells
	add_child(rock)
	rock.global_position += FAR - rock.get_global_center()

	for _i in 10:
		await get_tree().physics_frame

	for x in range(0, 8):
		var cell := Vector2i(x, 9)

		if rock.cells.has(cell):
			rock.remove_cell(cell)

		await get_tree().physics_frame

	for i in 120:
		await get_tree().physics_frame

		if i % 30 == 0:
			var field := GasField.get_for(self)
			print("gas_laser_test: frame %d  vents=%d  puffs=%d  field in tree=%s  parent=%s  visible=%s" % [i, field._vents.size(), field.puffs.size(), field.is_inside_tree(), field.get_parent(), field.is_visible_in_tree()])

			if not field.puffs.is_empty():
				var puff: GasField.Puff = field.puffs.back()
				print("  last puff at %s  r=%.1f  units=%.3f  gas=%d  color=%s" % [puff.position, puff.radius, puff.units, puff.gas, CellMaterials.get_material(puff.gas).gas_color])

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/gas_laser_test.png")
	get_tree().quit()

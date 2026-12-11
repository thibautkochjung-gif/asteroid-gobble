extends Node2D

# Dev tool: lays out one wreck per hull in each condition, saves a picture to
# _tools/captures/wrecks.png, then the same with every salvage cell revealed (wrecks_xray.png),
# and quits. For checking WreckSalvage's generation by eye.

const HULLS: Array[StringName] = [&"bucket", &"keg", &"harrier", &"sparrowhawk", &"crab", &"commuter", &"bulwark", &"lyre", &"harvester", &"collier"]
const COLUMN_WIDTH: float = 760.0
const ROW_HEIGHT: float = 330.0
const VIEW_SIZE := Vector2i(1920, 1080)


func _ready() -> void:
	get_window().size = VIEW_SIZE
	for group in ceili(HULLS.size() / 3.0):
		var hulls := HULLS.slice(group * 3, group * 3 + 3)
		await _capture(hulls, false, "wrecks_%d" % group)
		await _capture(hulls, true, "wrecks_%d_xray" % group)

	get_tree().quit()


func _capture(hulls: Array[StringName], xray: bool, file_name: String) -> void:
	for child in get_children():
		child.queue_free()

	await get_tree().process_frame
	var columns := WreckSalvage.Condition.size()

	for row in hulls.size():
		for column in columns:
			var made := WreckSalvage.create(hulls[row], 1000 + row * 7 + column, column, 1.2)

			if made.is_empty():
				continue

			var salvage: WreckSalvage = made.salvage
			var rock := salvage.make_body(made.cells)
			rock.freeze = true

			if xray:
				rock.visible_depth = 999

			rock.position = Vector2(column * COLUMN_WIDTH, row * ROW_HEIGHT)
			add_child(rock)

			if salvage.condition == WreckSalvage.Condition.LIT:
				salvage.add_lights(rock)

			var label := Label.new()
			label.text = "%s · %s · %d salvage cells" % [salvage.get_hull_name(), salvage.get_condition_name(), WreckSalvage.count_salvage(rock)]
			label.position = rock.position + Vector2(-200, -150)
			label.add_theme_font_size_override(&"font_size", 22)
			add_child(label)

	var camera := Camera2D.new()
	var extent := Vector2(columns * COLUMN_WIDTH, hulls.size() * ROW_HEIGHT)
	camera.position = extent * 0.5 - Vector2(COLUMN_WIDTH, ROW_HEIGHT) * 0.5
	camera.zoom = Vector2.ONE * minf(VIEW_SIZE.x / extent.x, VIEW_SIZE.y / extent.y)
	add_child(camera)
	camera.make_current()

	for _i in 6:
		await RenderingServer.frame_post_draw

	DirAccess.make_dir_recursive_absolute("res://_tools/captures")
	get_viewport().get_texture().get_image().save_png("res://_tools/captures/%s.png" % file_name)

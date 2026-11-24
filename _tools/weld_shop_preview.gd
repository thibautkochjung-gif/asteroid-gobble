extends Node2D

# Dev tool: draws the weld shop at every slot size the hulls use, working, saves
# _tools/weld_shop_preview.png and quits. Run this scene on its own.

const SIZES: Array[Vector2] = [Vector2(24, 20), Vector2(28, 22), Vector2(26, 26), Vector2(40, 36), Vector2(40, 44), Vector2(36, 72), Vector2(60, 72), Vector2(64, 60), Vector2(68, 62), Vector2(28, 104)]
const ZOOM: float = 3.0
const ROW_WIDTH: float = 380.0


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.05, 0.07))
	var x := 20.0
	var y := 20.0
	var row_height := 0.0

	for room_size in SIZES:
		if x + room_size.x > ROW_WIDTH:
			x = 20.0
			y += row_height + 10.0
			row_height = 0.0

		var room := preload("res://Ship/Modules/repair_room.tscn").instantiate() as RepairRoom
		room.size = room_size
		room.is_working = true
		room.position = Vector2(x + room_size.x * 0.5, y + room_size.y * 0.5)
		add_child(room)
		room.set_process(false) # No ship around: just the drawing
		x += room_size.x + 10.0
		row_height = maxf(row_height, room_size.y)

	scale = Vector2.ONE * ZOOM

	for _i in 5:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/weld_shop_preview.png")
	get_tree().quit()

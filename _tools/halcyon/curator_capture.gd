extends Node

# Dev tool: renders Curator hull directions on one sheet, with the real Bucket beside each for
# scale, then quits. Round 1 (captures/curator_board.png): A-D. Round 2
# (captures/curator_folio_board.png): the Folio and its two new heads. Changes nothing in the game. Run this
# scene on its own.

const OUT: String = "res://_tools/halcyon/captures/"
const MOCKUP := preload("res://_tools/halcyon/curator_hull_mockup.gd")
const BUCKET: PackedScene = preload("res://Ship/Hulls/bucket.tscn")
const VARIANTS: Array[int] = [3, 4, 5] # Round 2: the Folio as it was, then its two new heads
const LABELS: Array[String] = ["D · Folio (round 1)", "D1 · Head", "D2 · Clasp"]
const CENTERS: Array[Vector2] = [Vector2(0, -10), Vector2(-10, -12), Vector2(-10, -12)] # Middle of each drawing
const CELL: Vector2 = Vector2(560, 300) # World units per direction


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	get_window().size = Vector2i(1600, 900)
	await get_tree().process_frame
	var view := get_viewport().get_visible_rect().size
	var zoom := minf(view.x / (CELL.x * 2.0), view.y / (CELL.y * 2.0))
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))

	var stage := Node2D.new()
	add_child(stage)
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * zoom
	camera.position = CELL
	stage.add_child(camera)
	camera.make_current()

	var layer := CanvasLayer.new()
	add_child(layer)

	for i in LABELS.size():
		var cell := Vector2(i % 2, i / 2) * CELL
		var hull: Node2D = MOCKUP.new()
		hull.set("variant", VARIANTS[i])
		hull.position = cell + Vector2(CELL.x * 0.37, CELL.y * 0.52) - CENTERS[i]
		stage.add_child(hull)

		var bucket := BUCKET.instantiate() as RigidBody2D
		bucket.freeze = true
		bucket.get_node("Camera2D").free()
		bucket.position = cell + Vector2(CELL.x * 0.87, CELL.y * 0.82)
		stage.add_child(bucket)

		var label := Label.new()
		label.text = LABELS[i]
		label.add_theme_font_size_override(&"font_size", 20)
		label.add_theme_color_override(&"font_color", Color("e3cf9f"))
		label.position = (cell - CELL) * zoom + view * 0.5 + Vector2(18, 12)
		layer.add_child(label)

	var scale_note := Label.new()
	scale_note.text = "Bucket for scale"
	scale_note.add_theme_font_size_override(&"font_size", 16)
	scale_note.add_theme_color_override(&"font_color", Color(0.6, 0.6, 0.65))
	scale_note.position = Vector2(view.x - 330, 14)
	layer.add_child(scale_note)

	for _i in 12:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "curator_folio_board.png")
	get_tree().quit()

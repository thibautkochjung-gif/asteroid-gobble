extends Node2D

# Dev tool: draws one hull on its own, as the game draws it, saves _tools/hull_preview.png and quits.
# Run this scene on its own ("Run Specific Scene"). Pick the hull in the inspector.

@export_file("*.tscn") var hull_path: String = "res://Ship/Hulls/harrier.tscn"
@export var zoom: float = 4.0
@export var background: Color = Color(0.05, 0.067, 0.09)


func _ready() -> void:
	RenderingServer.set_default_clear_color(background)

	var ship := (load(hull_path) as PackedScene).instantiate() as RigidBody2D
	ship.freeze = true
	add_child(ship)

	var ship_camera := ship.get_node_or_null(^"Camera2D") as Camera2D

	if ship_camera != null:
		ship_camera.enabled = false

	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * zoom
	add_child(camera)
	camera.make_current()

	for _i in 30:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw

	var image := get_viewport().get_texture().get_image()
	image.save_png("res://_tools/hull_preview.png")
	get_tree().quit()

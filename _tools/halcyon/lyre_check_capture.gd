extends Node

# Dev tool: renders the Lyre scene as it is, twice: plain, and with its collision shapes outlined
# (and the hold in green), then quits. Writes captures/lyre_check.png. Run this scene on its own.

const OUT: String = "res://_tools/halcyon/captures/lyre_check.png"
const LYRE := preload("res://Ship/Hulls/lyre.tscn")
const SPACING: float = 470.0

var _outlined: RigidBody2D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	var camera := Camera2D.new()
	camera.zoom = Vector2.ONE * 0.95
	camera.position = Vector2(SPACING * 0.5, 0.0)
	add_child(camera)
	camera.make_current()

	for i in 2:
		var ship := LYRE.instantiate() as RigidBody2D
		ship.freeze = true
		ship.remove_child(ship.get_node("Camera2D"))
		ship.position = Vector2(SPACING * i, 0.0)

		for thruster in ship.get_node("Thrusters").get_children():
			for fx in thruster.get_children():
				if fx is CanvasItem:
					fx.visible = false

		add_child(ship)

		if i == 1:
			_outlined = ship

	var lines := Node2D.new()
	lines.z_index = 100
	lines.draw.connect(_draw_shapes.bind(lines))
	add_child(lines)

	for _i in 20:
		await get_tree().process_frame

	lines.queue_redraw()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT))
	get_tree().quit()


func _draw_shapes(canvas: Node2D) -> void:
	for child in _outlined.get_children():
		var collision := child as CollisionShape2D

		if collision == null:
			continue

		var points := PackedVector2Array()
		var convex := collision.shape as ConvexPolygonShape2D

		if convex != null:
			points = convex.points
		else:
			var rect := collision.shape.get_rect()
			points = PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])

		var global := _outlined.global_transform * collision.transform * points
		global.append(global[0])
		canvas.draw_polyline(global, Color(1.0, 0.3, 0.3, 0.9), 1.0)

	var hold: Rect2 = (_outlined.get_node("Hangar") as Hangar).get_hold_rect()
	canvas.draw_rect(Rect2(_outlined.to_global(hold.position), hold.size), Color(0.3, 1.0, 0.4, 0.9), false, 1.0)

class_name CdsVignette
extends Control

# The dark red-black edge of the CDS cockpit, like looking down a gunner's sight. Under the HUD.
# Static: redrawn only when the screen changes size.

@export var edge_color: Color = CdsPalette.EDGE # At the very edge, fading inward
@export var edge_depth: float = 230.0 # px
@export var steps: int = 16


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


# Nested frames, each a little stronger toward the edge.
func _draw() -> void:
	var band := edge_depth / steps

	for i in steps:
		var strength := pow(1.0 - float(i) / steps, 2.2)
		var rect := Rect2(Vector2.ONE * band * (i + 0.5), size - Vector2.ONE * band * (2 * i + 1))
		draw_rect(rect, Color(edge_color, edge_color.a * strength), false, band)

class_name KestrelGlass
extends Control

# The canopy glass of the Kestrel cockpit, around the projected HUD (KestrelCanopy).
# - GLASS, under the HUD: a faint cold tint creeping in from the edges and the dark disc behind
#   the radar. No glare: a bright streak across the view looked wrong.
# - SCANLINES, over everything: the projector's fine horizontal lines.
# Static: redrawn only when the screen changes size.

enum Layer { GLASS, SCANLINES }

@export var layer: Layer = Layer.GLASS
@export var edge_color: Color = Color(0.47, 0.78, 0.86, 0.1) # At the very edge, fading inward
@export var edge_depth: float = 110.0 # px
@export var scanline_color: Color = Color(0.0, 0.0, 0.0, 0.12)
@export var scanline_spacing: float = 3.0
@export var radar_disc_color: Color = Color(0.008, 0.047, 0.055, 0.55)

var radar_center := Vector2.ZERO # Set by KestrelCockpit
var radar_radius: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


func _draw() -> void:
	if layer == Layer.SCANLINES:
		_draw_scanlines()
		return

	_draw_edges()

	if radar_radius > 0.0:
		draw_circle(radar_center, radar_radius, radar_disc_color)


# Nested frames, each a little stronger toward the edge.
func _draw_edges() -> void:
	var steps := 12
	var band := edge_depth / steps

	for i in steps:
		var strength := pow(1.0 - float(i) / steps, 2.0)
		var rect := Rect2(Vector2.ONE * band * (i + 0.5), size - Vector2.ONE * band * (2 * i + 1))
		draw_rect(rect, Color(edge_color, edge_color.a * strength), false, band)


func _draw_scanlines() -> void:
	var y := 0.0

	while y < size.y:
		draw_line(Vector2(0.0, y), Vector2(size.x, y), scanline_color, 1.0)
		y += scanline_spacing

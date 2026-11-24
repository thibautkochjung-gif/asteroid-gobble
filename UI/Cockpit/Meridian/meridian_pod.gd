@tool
class_name MeridianPod
extends Control

# One of the Meridian cockpit's panels: slate, its corners facing the view cut at 45° like the
# hull's chamfers, edged with the pale lip and the navy pinstripe of the paint job.
# The sides lying on the screen's edge (closed_*) get no lip: the panel carries on past the edge,
# off screen, so it looks bolted to the frame rather than floating.

@export_group("Cut corners")
@export var cut_top_left: float = 0.0:
	set(value):
		cut_top_left = value
		queue_redraw()
@export var cut_top_right: float = 0.0:
	set(value):
		cut_top_right = value
		queue_redraw()
@export var cut_bottom_right: float = 0.0:
	set(value):
		cut_bottom_right = value
		queue_redraw()
@export var cut_bottom_left: float = 0.0:
	set(value):
		cut_bottom_left = value
		queue_redraw()

@export_group("Sides on the screen edge")
@export var closed_left: bool = false:
	set(value):
		closed_left = value
		queue_redraw()
@export var closed_top: bool = false:
	set(value):
		closed_top = value
		queue_redraw()
@export var closed_right: bool = false:
	set(value):
		closed_right = value
		queue_redraw()
@export var closed_bottom: bool = false:
	set(value):
		closed_bottom = value
		queue_redraw()

@export_group("Paint")
@export var body_color: Color = MeridianPalette.BODY:
	set(value):
		body_color = value
		queue_redraw()
@export var lip_width: float = 3.0
@export var stripe_width: float = 2.0
@export var shadow_size: float = 8.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var reach := lip_width + stripe_width + shadow_size + 2.0
	var rect := Rect2(Vector2.ZERO, size).grow_individual(
		reach if closed_left else 0.0,
		reach if closed_top else 0.0,
		reach if closed_right else 0.0,
		reach if closed_bottom else 0.0)
	var outline := _get_outline(rect)

	# A soft shadow: a few grown copies, fainter as they spread
	for i in 4:
		var grown := Geometry2D.offset_polygon(outline, shadow_size * (i + 1) / 4.0, Geometry2D.JOIN_MITER)

		if not grown.is_empty():
			draw_colored_polygon(grown[0], Color(0.0, 0.0, 0.0, 0.09))

	draw_colored_polygon(outline, MeridianPalette.BAND)
	_draw_inset(outline, lip_width, MeridianPalette.NAVY)
	_draw_inset(outline, lip_width + stripe_width, body_color)


func _draw_inset(outline: PackedVector2Array, inset: float, color: Color) -> void:
	var shrunk := Geometry2D.offset_polygon(outline, -inset, Geometry2D.JOIN_MITER)

	if not shrunk.is_empty():
		draw_colored_polygon(shrunk[0], color)


# The rect with its cut corners, clockwise from the top left.
func _get_outline(rect: Rect2) -> PackedVector2Array:
	var points := PackedVector2Array()
	var top_left := rect.position
	var top_right := Vector2(rect.end.x, rect.position.y)
	var bottom_right := rect.end
	var bottom_left := Vector2(rect.position.x, rect.end.y)

	_add_corner(points, top_left, Vector2(0.0, 1.0), Vector2(1.0, 0.0), cut_top_left)
	_add_corner(points, top_right, Vector2(-1.0, 0.0), Vector2(0.0, 1.0), cut_top_right)
	_add_corner(points, bottom_right, Vector2(0.0, -1.0), Vector2(-1.0, 0.0), cut_bottom_right)
	_add_corner(points, bottom_left, Vector2(1.0, 0.0), Vector2(0.0, -1.0), cut_bottom_left)
	return points


# A corner is one point, or two when it's cut: one on the side coming in, one on the side going out.
func _add_corner(points: PackedVector2Array, corner: Vector2, from_side: Vector2, to_side: Vector2, cut: float) -> void:
	if cut <= 0.0:
		points.append(corner)
		return

	points.append(corner + from_side * cut)
	points.append(corner + to_side * cut)

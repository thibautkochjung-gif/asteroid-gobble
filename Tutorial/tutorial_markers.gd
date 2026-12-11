class_name TutorialMarkers
extends Control

# Pulsing corner brackets around what a lesson points at: a rock, or the player's slot on the
# pickup train. Drawn in screen space, over the world.
# The director sets the target each frame (point_at_rock, point_at, clear).
# Everything stays inside the view no cockpit panel covers (Cockpit.get_free_view_rect), under the
# objective strip (TutorialStrip.trim_view): a target behind a panel gets the edge arrow, and the
# brackets of a big rock are cut to the free view.

const ARM: float = 12.0 # px, each corner's arms
const WIDTH: float = 2.0 # px
const MARGIN: float = 10.0 # px between the target and the brackets
const PULSE_SPEED: float = 4.0 # rad/s
const PULSE_SIZE: float = 6.0 # px the brackets breathe in and out
const EDGE_MARGIN: float = 28.0 # px between the edge arrow and the free view's edge

var cockpit: Cockpit # Optional, set before add_child(). Without it, markers use the whole screen

var color: Color = CockpitPalette.YELLOW_LIT

var _rock: Asteroid
var _point := Vector2.ZERO # Global
var _radius: float = 0.0 # px, world
var _has_point: bool = false
var _time: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func point_at_rock(rock: Asteroid) -> void:
	_rock = rock
	_has_point = false


func point_at(global_point: Vector2, radius: float) -> void:
	_rock = null
	_point = global_point
	_radius = radius
	_has_point = true


func clear() -> void:
	_rock = null
	_has_point = false


func _draw() -> void:
	var center := Vector2.ZERO
	var radius := 0.0

	if is_instance_valid(_rock) and not _rock.cells.is_empty():
		center = _rock.get_global_center()
		radius = _rock.get_bound_radius()
	elif _has_point:
		center = _point
		radius = _radius
	else:
		return

	var to_screen := get_viewport().get_canvas_transform()
	var screen_center := to_screen * center
	var half := radius * to_screen.get_scale().x + MARGIN + sin(_time * PULSE_SPEED) * PULSE_SIZE * 0.5
	var view := _get_view()

	# Off screen or behind a panel: an arrow at the edge of the free view, pointing to it.
	if not view.grow(-EDGE_MARGIN).has_point(screen_center):
		_draw_edge_arrow(view, screen_center)
		return

	var box := Rect2(screen_center - Vector2(half, half), Vector2(half, half) * 2.0).intersection(view)
	var corners := [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]

	for corner: Vector2 in corners:
		var out_x := -1.0 if corner.x > screen_center.x else 1.0
		var out_y := -1.0 if corner.y > screen_center.y else 1.0
		draw_line(corner, corner + Vector2(ARM * out_x, 0.0), color, WIDTH)
		draw_line(corner, corner + Vector2(0.0, ARM * out_y), color, WIDTH)


# The part of the screen markers may use: the cockpit's free view, under the objective strip.
func _get_view() -> Rect2:
	var view := cockpit.get_free_view_rect() if is_instance_valid(cockpit) else get_viewport_rect()
	return TutorialStrip.trim_view(view, get_tree())


func _draw_edge_arrow(view: Rect2, screen_target: Vector2) -> void:
	var inner := view.grow(-EDGE_MARGIN)
	var middle := inner.get_center()
	var direction := (screen_target - middle).normalized()
	var reach := INF

	if not is_zero_approx(direction.x):
		reach = minf(reach, absf((inner.size.x * 0.5) / direction.x))

	if not is_zero_approx(direction.y):
		reach = minf(reach, absf((inner.size.y * 0.5) / direction.y))

	var tip := middle + direction * reach
	var side := direction.orthogonal() * 9.0
	var back := tip - direction * 16.0
	draw_colored_polygon(PackedVector2Array([tip, back + side, back - side]), color)

@tool
class_name MeridianBar
extends Control

# A rounded level bar (fuel, cargo). Eases toward its value instead of jumping, and wobbles a
# little when the cockpit is shaken (jitter, like Garrow's needles).

const REDRAW_STEP: float = 0.002

@export_range(0.0, 1.0) var value: float = 0.5
@export var color: Color = MeridianPalette.SKY:
	set(new_color):
		if color == new_color:
			return

		color = new_color
		queue_redraw()
@export var track_color: Color = MeridianPalette.TRACK
@export var response: float = 6.0 # Higher = snappier
@export_range(0.0, 1.0) var jitter: float = 0.0 # Set by the cockpit after a hit
@export var max_jitter: float = 0.08

var _shown: float = 0.5
var _drawn: float = -1.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shown = value


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		_shown = value
	else:
		var target := clampf(value + randf_range(-1.0, 1.0) * jitter * max_jitter, 0.0, 1.0)
		_shown = lerpf(_shown, target, 1.0 - exp(-response * delta))

	if absf(_shown - _drawn) > REDRAW_STEP:
		_drawn = _shown
		queue_redraw()


func _draw() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = track_color
	box.set_corner_radius_all(roundi(size.y / 2.0))
	draw_style_box(box, Rect2(Vector2.ZERO, size))

	if _shown <= 0.001:
		return

	box.bg_color = color
	var width := maxf(size.x * _shown, size.y) # Never thinner than round
	draw_style_box(box, Rect2(Vector2.ZERO, Vector2(width, size.y)))

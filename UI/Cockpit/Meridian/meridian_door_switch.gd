@tool
class_name MeridianDoorSwitch
extends Control

# The hangar door switch: a slide switch whose knob follows the doors (Hangar.open_amount), left
# when shut, right when open. The track turns sky blue as the doors open, and blinks red when
# they're jammed.

const BLINKS_PER_SECOND: float = 2.5

@export_range(0.0, 1.0) var open_amount: float = 0.0:
	set(value):
		if open_amount == value:
			return

		open_amount = value
		queue_redraw()
@export var is_jammed: bool = false:
	set(value):
		if is_jammed == value:
			return

		is_jammed = value
		queue_redraw()

var _blink_time: float = 0.0
var _was_blink_on: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if not is_jammed:
		return

	_blink_time += delta
	var is_on := fmod(_blink_time * BLINKS_PER_SECOND, 1.0) < 0.5

	if is_on != _was_blink_on:
		_was_blink_on = is_on
		queue_redraw()


func _draw() -> void:
	var radius := size.y / 2.0
	var track := StyleBoxFlat.new()
	track.bg_color = MeridianPalette.DEEP.lerp(MeridianPalette.SKY, open_amount * 0.55)

	if is_jammed and _was_blink_on:
		track.bg_color = MeridianPalette.BAD.darkened(0.3)

	track.set_corner_radius_all(roundi(radius))
	draw_style_box(track, Rect2(Vector2.ZERO, size))

	var knob_x := lerpf(radius, size.x - radius, open_amount)
	draw_circle(Vector2(knob_x, radius + 1.0), radius - 2.0, MeridianPalette.SHADOW)
	draw_circle(Vector2(knob_x, radius), radius - 2.0, MeridianPalette.BAND)

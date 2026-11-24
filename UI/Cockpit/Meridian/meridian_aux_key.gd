@tool
class_name MeridianAuxKey
extends Control

# One soft point mount in the Meridian cockpit: its key in a small cap, a status light and the
# module's name. Display only: MeridianCockpit sets everything.
# The cap turns pale while the module is engaged (a deployed bolter, a winch reeling out...).
# Modules that can be jettisoned get a thin frame, the Meridian version of a switch guard.

enum State { EMPTY, READY, ENGAGED, BROKEN }

const RADIUS: int = 8
const BLINKS_PER_SECOND: float = 2.5
const MIN_READABLE_SIZE: int = 9

@export var state: State = State.READY:
	set(value):
		if state == value:
			return

		state = value
		queue_redraw()
@export var key_text: String = "1":
	set(value):
		if key_text == value:
			return

		key_text = value
		queue_redraw()
@export var title: String = "Module":
	set(value):
		if title == value:
			return

		title = value
		queue_redraw()
@export var has_guard: bool = false:
	set(value):
		if has_guard == value:
			return

		has_guard = value
		queue_redraw()
@export var font: Font
@export var key_font: Font
@export var font_size: int = 10
@export var key_size: int = 10

var _blink_time: float = 0.0
var _was_blink_on: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if state != State.BROKEN:
		return

	_blink_time += delta

	if _is_blink_on() != _was_blink_on:
		_was_blink_on = _is_blink_on()
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var box := StyleBoxFlat.new()
	box.bg_color = MeridianPalette.DEEP
	box.set_corner_radius_all(RADIUS)

	if has_guard and state != State.EMPTY:
		box.border_color = Color(MeridianPalette.SKY, 0.35)
		box.set_border_width_all(1)

	draw_style_box(box, rect)

	var used_font := font if font != null else get_theme_default_font()
	var used_key_font := key_font if key_font != null else get_theme_default_font()
	var cap_size := minf(size.y - 10.0, 18.0)
	var cap := Rect2(6.0, (size.y - cap_size) / 2.0, cap_size, cap_size)
	var is_engaged := state == State.ENGAGED
	var cap_box := StyleBoxFlat.new()
	cap_box.bg_color = MeridianPalette.BAND if is_engaged else MeridianPalette.RAISED
	cap_box.set_corner_radius_all(4)
	draw_style_box(cap_box, cap)
	var cap_ink := MeridianPalette.INK if is_engaged else MeridianPalette.DIM
	HudText.draw_centered(self, used_key_font, key_text, cap.grow(-1.0), key_size, cap_ink)

	var light := Vector2(size.x - 10.0, size.y / 2.0)
	var light_color := _get_light_color()

	if light_color.a > 0.0:
		if state == State.ENGAGED or state == State.BROKEN:
			draw_circle(light, 7.0, Color(light_color, 0.15))

		draw_circle(light, 3.0, light_color)

	var text_color := MeridianPalette.TEXT if is_engaged else MeridianPalette.DIM

	if state == State.EMPTY:
		text_color = MeridianPalette.DIMMER
	elif state == State.BROKEN:
		text_color = MeridianPalette.BAD

	var text_rect := Rect2(cap.end.x + 6.0, 0.0, light.x - 8.0 - cap.end.x - 6.0, size.y)
	var shown := _shorten(used_font, text_rect.size.x)
	var fitted := HudText.fit_size(used_font, shown, text_rect.size.x, font_size)
	var baseline := (size.y + used_font.get_ascent(fitted) - used_font.get_descent(fitted)) / 2.0
	draw_string(used_font, Vector2(text_rect.position.x, baseline), shown, HORIZONTAL_ALIGNMENT_LEFT, text_rect.size.x, fitted, text_color)


# A name too long to read at MIN_READABLE_SIZE keeps only its first word ("Harpoon winch" becomes
# "Harpoon"): the blueprint next door has the full names.
func _shorten(used_font: Font, width: float) -> String:
	if used_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, MIN_READABLE_SIZE).x <= width:
		return title

	return title.get_slice(" ", 0)


func _get_light_color() -> Color:
	match state:
		State.READY:
			return MeridianPalette.SKY
		State.ENGAGED:
			return MeridianPalette.GREEN
		State.BROKEN:
			return MeridianPalette.BAD if _is_blink_on() else MeridianPalette.OFF

	return Color.TRANSPARENT


func _is_blink_on() -> bool:
	return fmod(_blink_time * BLINKS_PER_SECOND, 1.0) < 0.5

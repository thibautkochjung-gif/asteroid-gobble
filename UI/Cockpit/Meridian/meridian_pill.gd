@tool
class_name MeridianPill
extends Control

# A rounded indicator with a word in it: the warnings (Impact, Cargo, Low fuel) and the status
# lights (Grind, Smelt...). Dark when there's nothing to say, so a lit pill always means something.
# Display only: MeridianCockpit sets the state.

enum State { OFF, ON, INFO, CAUTION, ALARM }

const BLINKS_PER_SECOND: float = 2.0

@export var state: State = State.OFF:
	set(value):
		if state == value:
			return

		state = value
		queue_redraw()
@export var text: String = "Warning":
	set(value):
		if text == value:
			return

		text = value
		queue_redraw()
@export var font: Font
@export var font_size: int = 11
@export var glows: bool = true # The warnings glow when lit; the small status pills don't

var _blink_time: float = 0.0
var _was_blink_on: bool = false # Redraw only when the blink flips, not every frame


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	if state != State.ALARM:
		return

	_blink_time += delta

	if _is_blink_on() != _was_blink_on:
		_was_blink_on = _is_blink_on()
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var face := MeridianPalette.OFF
	var ink := MeridianPalette.DIMMER
	var is_lit := state != State.OFF and (state != State.ALARM or _is_blink_on())

	if is_lit:
		ink = MeridianPalette.INK

		match state:
			State.ON:
				face = MeridianPalette.GREEN
			State.INFO:
				face = MeridianPalette.SKY
			State.CAUTION:
				face = MeridianPalette.WARN
			State.ALARM:
				face = MeridianPalette.BAD

		if glows:
			_draw_capsule(rect.grow(6.0), Color(face, 0.08))
			_draw_capsule(rect.grow(3.0), Color(face, 0.14))

	_draw_capsule(rect, face)
	var used_font := font if font != null else get_theme_default_font()
	HudText.draw_centered(self, used_font, text, rect.grow_individual(-size.y * 0.4, 0.0, -size.y * 0.4, 0.0), font_size, ink)


func _draw_capsule(rect: Rect2, color: Color) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(roundi(rect.size.y / 2.0))
	box.anti_aliasing = true
	draw_style_box(box, rect)


func _is_blink_on() -> bool:
	return fmod(_blink_time * BLINKS_PER_SECOND, 1.0) < 0.6

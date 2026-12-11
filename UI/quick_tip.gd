class_name QuickTip
extends Node

# A tooltip that opens almost at once, for the few controls whose text the player needs while
# deciding (the undock panel's insurance plans). Godot's own tooltip waits
# gui/timers/tooltip_delay_sec, which each viewport reads once when it's made: it can't be
# shortened for one control.
# Add it as a child of the control it explains (attach()), then set its text. The box follows the
# mouse, uses the theme's TooltipPanel and TooltipLabel like Godot's tooltips, takes the scale the
# control is drawn at (the hub's stage) and stays inside the view.
# The box is top_level, so the containers around the control neither lay it out nor clip it.

const DELAY: float = 0.08 # s of hovering before it opens
const MOUSE_OFFSET := Vector2(14.0, 18.0) # From the pointer, in the control's own px
const MAX_WIDTH: float = 420.0 # Longer lines wrap
const SCREEN_MARGIN: float = 8.0

var text: String = "":
	set = set_text

var _target: Control
var _box: PanelContainer
var _label: Label
var _wait: float = 0.0 # s left before the box opens


# The usual way in: a QuickTip on `target`, saying `tip`.
static func attach(target: Control, tip: String = "") -> QuickTip:
	var quick_tip := QuickTip.new()
	quick_tip.text = tip
	target.add_child(quick_tip)
	return quick_tip


func _ready() -> void:
	_target = get_parent() as Control
	assert(_target != null, "QuickTip: its parent must be a Control")

	if _target.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		_target.mouse_filter = Control.MOUSE_FILTER_PASS # Or it never hears the mouse

	_target.mouse_entered.connect(_on_mouse_entered)
	_target.mouse_exited.connect(_close)
	_target.visibility_changed.connect(_close)
	set_process(false)


func _exit_tree() -> void:
	_close()


func set_text(value: String) -> void:
	text = value

	if text.is_empty():
		_close()
	elif _label != null:
		_label.text = text
		_fit_width()


func _process(delta: float) -> void:
	if _box == null:
		_wait -= delta

		if _wait <= 0.0:
			_open()

		return

	_place()


func _on_mouse_entered() -> void:
	if text.is_empty():
		return

	_wait = DELAY
	set_process(true)


func _open() -> void:
	_box = PanelContainer.new()
	_box.top_level = true
	_box.z_as_relative = false
	_box.z_index = 100
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.theme_type_variation = &"TooltipPanel"

	_label = Label.new()
	_label.theme_type_variation = &"TooltipLabel"
	_label.text = text
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fit_width() # Before it's laid out: a wrapping label with no width would be one word per line
	_box.add_child(_label)
	_target.add_child(_box) # Under the control, so it gets the control's theme
	_place()


# As wide as its longest line, up to MAX_WIDTH. Measured with the control's theme, which the label
# will have once it's in the tree.
func _fit_width() -> void:
	var font := _target.get_theme_font(&"font", &"TooltipLabel")
	var font_size := _target.get_theme_font_size(&"font_size", &"TooltipLabel")
	var width := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	_label.custom_minimum_size.x = minf(ceilf(width) + 1.0, MAX_WIDTH)


# Below and right of the pointer; flipped to the other side when it would leave the view.
func _place() -> void:
	var stage_scale := _target.get_global_transform().get_scale()
	_box.scale = stage_scale
	_box.reset_size() # Shrinks back to its text when the text changes
	var shown := _box.size * stage_scale
	var view := _target.get_viewport_rect()
	var mouse := _target.get_global_mouse_position()
	var at := mouse + MOUSE_OFFSET * stage_scale

	if at.x + shown.x > view.end.x - SCREEN_MARGIN:
		at.x = mouse.x - MOUSE_OFFSET.x * stage_scale.x - shown.x

	if at.y + shown.y > view.end.y - SCREEN_MARGIN:
		at.y = mouse.y - MOUSE_OFFSET.y * stage_scale.y - shown.y

	at.x = clampf(at.x, view.position.x + SCREEN_MARGIN, maxf(view.end.x - SCREEN_MARGIN - shown.x, view.position.x + SCREEN_MARGIN))
	at.y = clampf(at.y, view.position.y + SCREEN_MARGIN, maxf(view.end.y - SCREEN_MARGIN - shown.y, view.position.y + SCREEN_MARGIN))
	_box.global_position = at


func _close() -> void:
	set_process(false)

	if _box != null:
		_box.queue_free()
		_box = null
		_label = null

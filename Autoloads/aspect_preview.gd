extends CanvasLayer

# Debug builds only: F7 cycles the game through common screen shapes, to check the UI on screens
# other than the one you develop on. The game is letterboxed to the chosen shape inside the window
# (black bars), so what's between the bars is exactly what a player with that screen sees.
# Only the shape matters, not the size: with the "canvas_items" stretch mode, a 4K screen shows the
# same layout as a 1080p one, just sharper.

const PRESETS: Array[Dictionary] = [
	{ "name": "", "size": Vector2i.ZERO }, # The window's own shape: the normal game
	{ "name": "16:9  (1920x1080, 2560x1440, 4K)", "size": Vector2i(1152, 648) },
	{ "name": "16:10  (1920x1200, Steam Deck, MacBook)", "size": Vector2i(1152, 720) },
	{ "name": "4:3", "size": Vector2i(1152, 864) },
	{ "name": "21:9  ultrawide (3440x1440)", "size": Vector2i(1548, 648) },
	{ "name": "32:9  super ultrawide", "size": Vector2i(2304, 648) },
]

var _index: int = 0
var _base_size: Vector2i
var _label: Label


func _ready() -> void:
	if not OS.is_debug_build():
		queue_free()
		return

	layer = 128 # Over everything
	process_mode = Node.PROCESS_MODE_ALWAYS # Works in the pause and ship menus too
	_base_size = get_tree().root.content_scale_size

	_label = Label.new()
	_label.add_theme_font_size_override(&"font_size", 13)
	_label.add_theme_color_override(&"font_color", Color(1.0, 0.4, 0.8))
	_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_label.add_theme_constant_override(&"outline_size", 4)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.visible = false
	add_child(_label)
	_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE) # Top centre: the corners hold the HUD
	_label.offset_top = 4.0


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey

	if key == null or not key.pressed or key.echo or key.keycode != KEY_F7:
		return

	_index = (_index + 1) % PRESETS.size()
	_apply()
	get_viewport().set_input_as_handled()


func _apply() -> void:
	var root := get_tree().root
	var preset := PRESETS[_index]
	var preset_size: Vector2i = preset.size

	if preset_size == Vector2i.ZERO:
		root.content_scale_size = _base_size
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	else:
		root.content_scale_size = preset_size
		root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP

	_label.text = "ASPECT PREVIEW  %s  (F7: next)" % preset.name
	_label.visible = preset_size != Vector2i.ZERO

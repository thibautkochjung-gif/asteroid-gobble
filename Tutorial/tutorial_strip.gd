class_name TutorialStrip
extends Control

# The objective strip: one line from dispatch at the top of the free view, with the keys as caps.
# A callsign over it, an optional hint line under it, and a tick when the step is done.
# The director fills it (show_line, show_hint, tick, clear); the cockpit gives it its colours
# (Cockpit.get_contracts_style) and its place (Cockpit.get_free_view_rect).
# Text placeholders: {action} becomes a key cap with the action's binding (Cockpit.get_key_text).
# Laid out at the cockpit's design size, then scaled like the cockpit.

const WIDTH: float = 560.0 # Design px
const TOP_GAP: float = 12.0 # Design px under the top of the free view
const FADE_TIME: float = 0.2 # s
const TEXT_SIZE: int = 17
const CALLSIGN_SIZE: int = 11
const HINT_SIZE: int = 14
const PLACEHOLDER := "\\{([a-z_0-9]+)\\}"
const GROUP: StringName = &"objective_strip"
const VIEW_GAP: float = 8.0 # px kept free between the strip and the markers under it

var cockpit: Cockpit # Set before add_child()

var _panel: PanelContainer
var _box: StyleBoxFlat
var _callsign: Label
var _text: RichTextLabel
var _hint: RichTextLabel
var _style: Dictionary = {}
var _raw_text: String = ""
var _is_done: bool = false
var _tween: Tween
var _target_alpha: float = 0.0 # Where the fade is heading
var _placeholder := RegEx.create_from_string(PLACEHOLDER)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group(GROUP)
	modulate.a = 0.0
	_style = cockpit.get_contracts_style() if cockpit != null else {}
	_build()
	Settings.keybinds_changed.connect(_refresh_keys)


func _process(_delta: float) -> void:
	_place()


func show_line(callsign: String, text: String, hint: String = "") -> void:
	_raw_text = text
	_is_done = false
	_callsign.text = callsign
	_text.text = format(text)
	show_hint(hint, false)
	_fade_to(1.0)


func show_hint(hint: String, is_shown: bool = true) -> void:
	_hint.text = format(hint)
	_hint.visible = is_shown and not hint.is_empty()


func tick() -> void:
	_is_done = true
	_text.text = format(_raw_text) + "  [color=#%s]✓[/color]" % _get_color(&"done", Color.GREEN).to_html(false)
	_hint.visible = false


func clear() -> void:
	_fade_to(0.0)


func is_showing() -> bool:
	return _target_alpha > 0.0


# `view` (screen px) with its top moved under the strip while the strip shows, so screen markers
# (TutorialMarkers, MapMarkers) never sit behind it. No strip, or hidden: `view` as it is.
static func trim_view(view: Rect2, tree: SceneTree) -> Rect2:
	var strip := tree.get_first_node_in_group(GROUP) as TutorialStrip

	if strip == null or not strip.is_showing():
		return view

	var bottom := strip._panel.get_global_rect().end.y + VIEW_GAP

	if bottom <= view.position.y or bottom >= view.end.y:
		return view

	return Rect2(view.position.x, bottom, view.size.x, view.end.y - bottom)


# Text with its {action} placeholders turned into key caps.
func format(text: String) -> String:
	var result := text.replace("[", "[lb]")
	var cap_color := _get_color(&"strip", CockpitPalette.YELLOW)
	var ink := _get_color(&"background", CockpitPalette.INK_DARK)
	ink.a = 1.0

	for found in _placeholder.search_all(text):
		var action := StringName(found.get_string(1))

		if not InputMap.has_action(action):
			continue

		var cap := "[bgcolor=#%s][color=#%s] %s [/color][/bgcolor]" % [cap_color.to_html(false), ink.to_html(false), Cockpit.get_key_text(action)]
		result = result.replace(found.get_string(), cap)

	return result


func _build() -> void:
	custom_minimum_size = Vector2(WIDTH, 0.0)
	size = Vector2(WIDTH, 0.0)

	_box = StyleBoxFlat.new()
	_box.bg_color = _get_color(&"background", Color(0.0, 0.0, 0.0, 0.7))
	_box.border_color = _get_color(&"strip", CockpitPalette.YELLOW)
	_box.border_width_left = 4
	_box.content_margin_left = 14.0
	_box.content_margin_right = 12.0
	_box.content_margin_top = 6.0
	_box.content_margin_bottom = 8.0

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override(&"panel", _box)
	_panel.custom_minimum_size = Vector2(WIDTH, 0.0)
	add_child(_panel)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 2)
	_panel.add_child(column)

	_callsign = Label.new()
	_callsign.add_theme_font_size_override(&"font_size", CALLSIGN_SIZE)
	_callsign.add_theme_color_override(&"font_color", _get_color(&"title_color", CockpitPalette.YELLOW_LIT))
	column.add_child(_callsign)

	_text = _make_text(TEXT_SIZE, _get_color(&"text", CockpitPalette.CREAM))
	column.add_child(_text)
	_hint = _make_text(HINT_SIZE, _get_color(&"text", CockpitPalette.CREAM).darkened(0.25))
	_hint.visible = false
	column.add_child(_hint)

	var font: Font = _style.get("font", null)

	if font != null:
		_callsign.add_theme_font_override(&"font", font)
		_text.add_theme_font_override(&"normal_font", font)
		_hint.add_theme_font_override(&"normal_font", font)


func _make_text(font_size: int, color: Color) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.bbcode_enabled = true
	label.fit_content = true
	label.scroll_active = false
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override(&"normal_font_size", font_size)
	label.add_theme_color_override(&"default_color", color)
	return label


# Centred at the top of the band no cockpit panel covers, at the cockpit's scale.
func _place() -> void:
	var view := get_viewport_rect()
	var factor := Vector2.ONE

	if is_instance_valid(cockpit):
		view = cockpit.get_free_view_rect()
		factor = cockpit.scale

	scale = factor
	var shown_width := WIDTH * factor.x
	position = Vector2(view.get_center().x - shown_width * 0.5, view.position.y + TOP_GAP * factor.y).round()


func _refresh_keys() -> void:
	if _raw_text.is_empty():
		return

	if _is_done:
		tick()
	else:
		_text.text = format(_raw_text)


func _fade_to(alpha: float) -> void:
	if _tween != null:
		_tween.kill()

	_tween = create_tween()
	_tween.tween_property(self, ^"modulate:a", alpha, FADE_TIME)
	_target_alpha = alpha


func _get_color(key: StringName, fallback: Color) -> Color:
	var value: Variant = _style.get(key, fallback)
	return value if value is Color else fallback

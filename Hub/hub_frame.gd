class_name HubFrame
extends PanelContainer

# The window chrome of the station's look (HubStyle, "Ring Terminal"): a glass plate outlined in
# green with bracketed corners, a small caption saying where it is, a title, a close button if the
# window has one, a rule, then `content`. Every station-style window is built on it: the station's
# screens (HubPanel) and the pause menu.
# Titles are written in capitals, as on the station map, and shown in title case.

signal close_requested

const MARGIN: int = 22 # px
const CORNER_LENGTH: float = 14.0 # px, each arm of a corner bracket
const CORNER_WIDTH: float = 3.0 # px

var title_bar: HBoxContainer # Caption and title, then the close button. A window can add to its end
var content: VBoxContainer

var _title_label: Label
var _place_label: Label


# `place`: where this is, in a small caption over the title ("" for none).
func _init(title: String = "", place: String = "", has_close: bool = true) -> void:
	theme = HubStyle.get_theme()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR # Text: Nearest drops rows of glyph pixels (see Hub._ready). Pixel-art previews set Nearest back
	var style := HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 0)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 18
	add_theme_stylebox_override(&"panel", style)

	var margin := MarginContainer.new()

	for side in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, MARGIN)

	add_child(margin)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override(&"separation", 14)
	margin.add_child(inner)

	title_bar = HBoxContainer.new()
	title_bar.add_theme_constant_override(&"separation", 14)
	inner.add_child(title_bar)

	var names := VBoxContainer.new()
	names.add_theme_constant_override(&"separation", 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_bar.add_child(names)

	_place_label = HubStyle.caption("", Color(HubStyle.LINE, 0.75))
	names.add_child(_place_label)
	set_place(place)

	_title_label = HubStyle.strong("", HubStyle.TITLE_SIZE)
	names.add_child(_title_label)
	set_title(title)

	if has_close:
		var close := HubStyle.icon_button(HubIcon.Glyph.CLOSE, "Close (Esc)")
		close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		close.pressed.connect(close_requested.emit)
		title_bar.add_child(close)

	inner.add_child(HubStyle.rule())

	content = VBoxContainer.new()
	content.add_theme_constant_override(&"separation", 10)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_child(content)

	add_child(Corners.new()) # Last, so it's drawn over the rest


func set_title(title: String) -> void:
	_title_label.text = title_case(title)


func set_place(place: String) -> void:
	_place_label.text = place.to_upper()
	_place_label.visible = not place.is_empty()


# "COMMODITIES EXCHANGE" -> "Commodities Exchange", "CAPTAIN'S OFFICE" -> "Captain's Office".
static func title_case(text: String) -> String:
	var words := text.to_lower().split(" ")

	for i in words.size():
		if not words[i].is_empty():
			words[i] = words[i].left(1).to_upper() + words[i].substr(1)

	return " ".join(words)


# The green brackets on the window's four corners.
class Corners extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)


	func _draw() -> void:
		var length := HubFrame.CORNER_LENGTH
		var width := HubFrame.CORNER_WIDTH
		var color := HubStyle.LINE
		var far := size - Vector2(width, width)
		var corners := [Vector2.ZERO, Vector2(far.x, 0.0), Vector2(0.0, far.y), far]
		var inward := [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]

		for i in corners.size():
			var at: Vector2 = corners[i]
			var toward: Vector2 = inward[i]
			var start_x := at.x if toward.x > 0.0 else at.x + width - length
			var start_y := at.y if toward.y > 0.0 else at.y + width - length
			draw_rect(Rect2(start_x, at.y, length, width), color)
			draw_rect(Rect2(at.x, start_y, width, length), color)

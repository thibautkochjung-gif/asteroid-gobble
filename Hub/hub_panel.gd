class_name HubPanel
extends PanelContainer

# Base for the station's screens: a glass plate outlined in green with bracketed corners, a small
# caption saying where on the station it is, a title, a close button and a body.
# Subclasses fill `body` in _build() and update it in refresh().

signal closed

const PANEL_WIDTH: float = 440.0
const CHROME_HEIGHT: float = 120.0 # px outside the body: caption, title, rule, margins. Tune on screen.
const MARGIN: int = 22 # px
const CORNER_LENGTH: float = 14.0 # px, each arm of a corner bracket
const CORNER_WIDTH: float = 3.0 # px

var body: VBoxContainer
var max_body_height: float = 0.0 # px. Past this the body scrolls instead of the panel growing (0: no limit)
# False for a panel with scroll boxes of its own (the mechanic): a scroll box inside another is
# awkward to use. Such a panel must be laid out to fit; if it doesn't, the hub shrinks it (UiFit).
var scrolls_body: bool = true

var _title_label: Label
var _place_label: Label
var _scroll: ScrollContainer


# `title` in capitals, as on the station map: it's shown in title case. `place`: where on the
# station this is, in a small caption over the title ("" for none).
func _init(title: String, place: String = "") -> void:
	theme = HubStyle.get_theme()
	var style := HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 0)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 18
	add_theme_stylebox_override(&"panel", style)
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	size = Vector2(PANEL_WIDTH, 0)

	var margin := MarginContainer.new()

	for side in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, MARGIN)

	add_child(margin)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override(&"separation", 14)
	margin.add_child(inner)

	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 14)
	inner.add_child(header)

	var names := VBoxContainer.new()
	names.add_theme_constant_override(&"separation", 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(names)

	_place_label = HubStyle.caption("", Color(HubStyle.LINE, 0.75))
	names.add_child(_place_label)
	set_place(place)

	_title_label = HubStyle.strong("", 28)
	names.add_child(_title_label)
	set_title(title)

	var close := HubStyle.icon_button(HubIcon.Glyph.CLOSE, "Close (Esc)")
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(close_panel)
	header.add_child(close)

	inner.add_child(HubStyle.rule())

	_scroll = HubStyle.scroll()
	inner.add_child(_scroll)

	body = VBoxContainer.new()
	body.add_theme_constant_override(&"separation", 10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(body)
	body.minimum_size_changed.connect(_fit_scroll)

	add_child(Corners.new()) # Last, so it's drawn over the rest


func _ready() -> void:
	_build()
	refresh()


func set_title(title: String) -> void:
	_title_label.text = _title_case(title)


func set_place(place: String) -> void:
	_place_label.text = place.to_upper()
	_place_label.visible = not place.is_empty()


# Called by the hub before the panel is placed. Taller content scrolls past this height.
func set_max_body_height(height: float) -> void:
	max_body_height = height
	_fit_scroll()


# The scroll box is as tall as its content, up to max_body_height (unless the body never scrolls).
func _fit_scroll() -> void:
	var wanted := body.get_combined_minimum_size().y
	var is_capped := scrolls_body and max_body_height > 0.0
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if scrolls_body else ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.y = minf(wanted, max_body_height) if is_capped else wanted


func close_panel() -> void:
	closed.emit()
	queue_free()


func _build() -> void:
	pass


func refresh() -> void:
	pass


# A row at the bottom of a panel: a rule, then a line of text on the left and the panel's main
# button on the right. Returns the text, so the panel can update it.
func add_footer(main_button: Button) -> Label:
	body.add_child(HubStyle.rule())
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 16)
	body.add_child(line)
	var text := HubStyle.label("", 15, HubStyle.MUTED)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(text)
	main_button.custom_minimum_size.x = maxf(main_button.custom_minimum_size.x, 220.0)
	line.add_child(main_button)
	return text


# "COMMODITIES EXCHANGE" -> "Commodities Exchange", "CAPTAIN'S OFFICE" -> "Captain's Office".
static func _title_case(text: String) -> String:
	var words := text.to_lower().split(" ")

	for i in words.size():
		if not words[i].is_empty():
			words[i] = words[i].left(1).to_upper() + words[i].substr(1)

	return " ".join(words)


# The green brackets on the panel's four corners.
class Corners extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		resized.connect(queue_redraw)


	func _draw() -> void:
		var length := HubPanel.CORNER_LENGTH
		var width := HubPanel.CORNER_WIDTH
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

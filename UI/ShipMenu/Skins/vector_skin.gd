class_name VectorSkin
extends MenuSkin

# "Vector": an old vector display. Black, cyan lines, corner brackets, segmented bars, one hot colour
# for warnings. Kestrel's menu.

const HEADING_FONT_PATH := "res://UI/Fonts/tektur_medium.ttf"
const BODY_FONT_PATH := "res://UI/Fonts/ibm_plex_mono_regular.ttf"
const BOLD_FONT_PATH := "res://UI/Fonts/ibm_plex_mono_bold.ttf"

const BODY_SIZE: int = 14
const SMALL_SIZE: int = 13
const HEADING_SIZE: int = 14
const TITLE_SIZE: int = 22

const FRAME := Color("1f6f7c")
const BACKGROUND := Color(0.008, 0.035, 0.03, 0.97)
const SEGMENT: float = 7.0 # Bars are drawn in blocks
const SEGMENT_GAP: float = 3.0
const BRACKET: float = 9.0 # Card corners


func _init() -> void:
	accent = Color("46e6ff")
	text = Color("c8f6ff")
	dim = Color("6fb3c0")
	line = Color("1c5560")
	track = Color("06191c")
	warn = Color("ffb347")
	bad = Color("ff5c7a")
	on_accent = Color("021012")
	stripe_color = line
	stripe_height = 1.0
	title_text = "SHIPNET//"
	prompt_title_text = "BEACON//"
	uppercase = true
	chip_marks = ["[x] ", "[ ] "]


# --- Drawing


func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var outline := Rect2(Vector2.ZERO, gauge.size)
	gauge.draw_rect(outline, track)
	gauge.draw_rect(outline, line, false, 1.0)

	var inner := outline.grow(-2.0)
	var filled := inner.size.x * ratio
	var x := 0.0

	while x < filled:
		var width := minf(SEGMENT, filled - x)
		gauge.draw_rect(Rect2(inner.position + Vector2(x, 0.0), Vector2(width, inner.size.y)), color)
		x += SEGMENT + SEGMENT_GAP


func draw_card(card: Control) -> void:
	var corners := [Vector2.ZERO, Vector2(card.size.x, 0.0), Vector2(0.0, card.size.y), card.size]

	for corner: Vector2 in corners:
		var x_dir := 1.0 if corner.x == 0.0 else -1.0
		var y_dir := 1.0 if corner.y == 0.0 else -1.0
		var points := PackedVector2Array([corner + Vector2(0.0, BRACKET * y_dir), corner, corner + Vector2(BRACKET * x_dir, 0.0)])
		card.draw_polyline(points, accent, 2.0)


func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, Color(accent, 0.05))
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, accent, 1.5)


func draw_part(control: Control, at: Vector2, color: Color) -> void:
	var mark := Rect2(at - Vector2.ONE * 4.0, Vector2.ONE * 8.0)
	control.draw_rect(mark, Color(color, 0.3))
	control.draw_rect(mark, color, false, 1.5)


func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(on_accent)
	image.fill_rect(Rect2i(1, 1, 10, 10), color)


# --- Theme


func _build_theme() -> Theme:
	var theme := Theme.new()
	var body: Font = UiFonts.sturdy(load(BODY_FONT_PATH))
	var bold: Font = load(BOLD_FONT_PATH)
	var heading: Font = load(HEADING_FONT_PATH)
	theme.default_font = body
	theme.default_font_size = BODY_SIZE

	theme.set_color(&"font_color", &"Label", text)
	_add_label(theme, &"MenuHeading", heading, HEADING_SIZE, dim)
	_add_label(theme, &"MenuTitle", heading, TITLE_SIZE, accent)
	_add_label(theme, &"MenuSmall", body, SMALL_SIZE, dim)
	_add_label(theme, &"MenuValue", bold, BODY_SIZE, text)
	_add_label(theme, &"MenuKey", bold, SMALL_SIZE, text)
	theme.set_stylebox(&"normal", &"MenuKey", _box(Color.TRANSPARENT, dim, 1, 5.0, 0.0))
	_add_label(theme, &"MenuTag", bold, 11, dim)
	theme.set_stylebox(&"normal", &"MenuTag", _box(Color.TRANSPARENT, line, 1, 6.0, 1.0))

	# The band is part of the dark screen here: same labels as the rest.
	_add_label(theme, &"MenuBandTitle", heading, TITLE_SIZE, accent)
	_add_label(theme, &"MenuBandSmall", body, SMALL_SIZE, dim)
	_add_label(theme, &"MenuBandValue", bold, BODY_SIZE, text)
	_add_label(theme, &"MenuBandKey", bold, SMALL_SIZE, text)
	theme.set_stylebox(&"normal", &"MenuBandKey", _box(Color.TRANSPARENT, dim, 1, 5.0, 0.0))

	# Buttons: thin outline, cyan on hover.
	_set_button_boxes(theme, &"Button", _box(Color.TRANSPARENT, line), _box(Color(accent, 0.08), accent), _box(Color(accent, 0.18), accent))
	theme.set_stylebox(&"disabled", &"Button", _box(Color.TRANSPARENT, Color(line, 0.5)))
	_set_button_colors(theme, &"Button", text, accent)

	# Tabs: underlined when picked.
	theme.set_type_variation(&"MenuTab", &"Button")
	var tab_normal := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 12.0, 6.0)
	tab_normal.border_width_bottom = 2
	var tab_hover := tab_normal.duplicate() as StyleBoxFlat
	tab_hover.border_color = line
	var tab_on := tab_normal.duplicate() as StyleBoxFlat
	tab_on.bg_color = Color(accent, 0.08)
	tab_on.border_color = accent
	_set_button_boxes(theme, &"MenuTab", tab_normal, tab_hover, tab_on)
	_set_button_colors(theme, &"MenuTab", dim, accent)
	theme.set_font(&"font", &"MenuTab", heading)
	theme.set_font_size(&"font_size", &"MenuTab", 15)

	# List items (module list): a bar on the left when picked.
	theme.set_type_variation(&"MenuListItem", &"Button")
	var item_normal := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 10.0, 6.0)
	item_normal.border_width_left = 3
	item_normal.border_color = line
	var item_hover := item_normal.duplicate() as StyleBoxFlat
	item_hover.bg_color = Color(accent, 0.05)
	var item_on := item_normal.duplicate() as StyleBoxFlat
	item_on.bg_color = Color(accent, 0.1)
	item_on.border_color = accent
	_set_button_boxes(theme, &"MenuListItem", item_normal, item_hover, item_on)
	_set_button_colors(theme, &"MenuListItem", text, accent)
	theme.set_constant(&"h_separation", &"MenuListItem", 10)

	# Chips (material filters): dim when off, cyan when on.
	theme.set_type_variation(&"MenuChip", &"Button")
	_set_button_boxes(theme, &"MenuChip", _box(Color.TRANSPARENT, line, 1, 10.0, 6.0), _box(Color(accent, 0.05), dim, 1, 10.0, 6.0), _box(Color(accent, 0.12), accent, 1, 10.0, 6.0))
	_set_button_colors(theme, &"MenuChip", dim, accent)
	theme.set_color(&"font_hover_color", &"MenuChip", text)
	theme.set_constant(&"h_separation", &"MenuChip", 8)

	# Danger (dump): red outline.
	theme.set_type_variation(&"MenuDanger", &"Button")
	_set_button_boxes(theme, &"MenuDanger", _box(Color.TRANSPARENT, Color(bad, 0.5), 1, 8.0, 2.0), _box(Color(bad, 0.1), bad, 1, 8.0, 2.0), _box(Color(bad, 0.25), bad, 1, 8.0, 2.0))
	_set_button_colors(theme, &"MenuDanger", bad, bad)
	theme.set_font(&"font", &"MenuDanger", bold)
	theme.set_font_size(&"font_size", &"MenuDanger", SMALL_SIZE)

	# The big call button.
	theme.set_type_variation(&"MenuBig", &"Button")
	_set_button_boxes(theme, &"MenuBig", _box(Color(accent, 0.08), accent, 2, 16.0, 12.0), _box(Color(accent, 0.2), accent, 2, 16.0, 12.0), _box(Color(accent, 0.35), accent, 2, 16.0, 12.0))
	theme.set_stylebox(&"disabled", &"MenuBig", _box(Color.TRANSPARENT, line, 2, 16.0, 12.0))
	_set_button_colors(theme, &"MenuBig", accent, text)
	theme.set_font(&"font", &"MenuBig", heading)
	theme.set_font_size(&"font_size", &"MenuBig", 20)

	# Info icons: a small ring with an "i".
	theme.set_type_variation(&"MenuInfo", &"Button")
	var ring := _box(Color.TRANSPARENT, dim, 1, 0.0, 0.0)
	ring.set_corner_radius_all(9)
	var ring_hover := ring.duplicate() as StyleBoxFlat
	ring_hover.border_color = accent
	_set_button_boxes(theme, &"MenuInfo", ring, ring_hover, ring_hover)
	_set_button_colors(theme, &"MenuInfo", dim, accent)
	theme.set_font(&"font", &"MenuInfo", bold)
	theme.set_font_size(&"font_size", &"MenuInfo", 11)

	# Panels: cards are outlines; the frame is the dark screen, the band, body and footer only space it.
	theme.set_stylebox(&"panel", &"PanelContainer", _box(Color.TRANSPARENT, line, 1, 14.0, 12.0))
	theme.set_type_variation(&"MenuFrame", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFrame", _box(BACKGROUND, FRAME, 1, 22.0, 16.0))
	theme.set_type_variation(&"MenuWindow", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuWindow", _box(BACKGROUND, FRAME, 1, 22.0, 16.0))
	theme.set_type_variation(&"MenuBand", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuBand", _empty(0.0, 0.0, 0.0, 0.0))
	theme.set_type_variation(&"MenuBody", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuBody", _empty(0.0, 12.0, 0.0, 0.0))
	theme.set_type_variation(&"MenuFooter", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFooter", _empty(0.0, 12.0, 0.0, 0.0))
	theme.set_type_variation(&"MenuTooltip", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuTooltip", _box(on_accent, accent, 1, 10.0, 7.0))

	var separator := StyleBoxLine.new()
	separator.color = line
	theme.set_stylebox(&"separator", &"HSeparator", separator)

	theme.set_stylebox(&"normal", &"LineEdit", _box(track, line, 1, 8.0, 4.0))
	theme.set_stylebox(&"focus", &"LineEdit", _box(track, accent, 1, 8.0, 4.0))
	theme.set_color(&"font_color", &"LineEdit", text)
	theme.set_color(&"caret_color", &"LineEdit", accent)
	theme.set_color(&"selection_color", &"LineEdit", Color(accent, 0.3))

	# Thin scroll bars.
	var scroll_track := _box(track, Color.TRANSPARENT, 0, 3.0, 0.0)
	var grabber := _box(Color(accent, 0.4), Color.TRANSPARENT, 0, 3.0, 0.0)
	var grabber_on := _box(accent, Color.TRANSPARENT, 0, 3.0, 0.0)
	theme.set_stylebox(&"scroll", &"VScrollBar", scroll_track)
	theme.set_stylebox(&"grabber", &"VScrollBar", grabber)
	theme.set_stylebox(&"grabber_highlight", &"VScrollBar", grabber_on)
	theme.set_stylebox(&"grabber_pressed", &"VScrollBar", grabber_on)
	return theme

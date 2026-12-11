class_name CdsSkin
extends MenuSkin

# "Surplus": CDS (Ceres Defence Surplus) gear as it came out of the depot. Olive drab panels, bone
# stencil text, a red stripe under the band and red for alarms. Picked tabs are bone plates with dark
# text, bars are chunky blocks, cards carry a stencil notch on their top left corner.

const HEADING_FONT_PATH := "res://UI/Fonts/tektur_medium.ttf"
const BODY_FONT_PATH := "res://UI/Fonts/ibm_plex_mono_regular.ttf"
const BOLD_FONT_PATH := "res://UI/Fonts/ibm_plex_mono_bold.ttf"

const BODY_SIZE: int = 14
const SMALL_SIZE: int = 13
const HEADING_SIZE: int = 14
const TITLE_SIZE: int = 22

const BACKGROUND := Color(0.17, 0.185, 0.135, 0.98) # Olive drab
const FRAME := Color("12140e")
const FRAME_WIDTH: int = 3
const BAND := Color(0.12, 0.13, 0.095) # Darker olive behind the header and the tabs
const CARD := Color(0.13, 0.142, 0.104)
const BUTTON := Color(0.22, 0.24, 0.18)
const SIDE_MARGIN: float = 22.0 # The band runs edge to edge, so the margins live in the band, body and footer
const SEGMENT: float = 10.0 # Bars are drawn in blocks
const SEGMENT_GAP: float = 2.0
const NOTCH: float = 14.0 # Card corner mark
const NOTCH_WIDTH: float = 3.0


func _init() -> void:
	accent = Color("d8d0b0") # Bone
	text = Color("e6dfc6")
	dim = Color("9a9878")
	line = Color("5c6248")
	track = Color("1f2218")
	warn = Color("ffb020")
	bad = Color("ff3a2a")
	on_accent = Color("22251a")
	stripe_color = bad
	stripe_height = 2.0
	title_text = "CERES DEFENCE SURPLUS"
	prompt_title_text = "BEACON //"
	uppercase = true
	chip_marks = ["[x] ", "[ ] "]


# --- Drawing


func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var outline := Rect2(Vector2.ZERO, gauge.size)
	gauge.draw_rect(outline, track)

	var inner := outline.grow(-1.0)
	var filled := inner.size.x * ratio
	var x := 0.0

	while x < filled:
		var width := minf(SEGMENT, filled - x)
		gauge.draw_rect(Rect2(inner.position + Vector2(x, 0.0), Vector2(width, inner.size.y)), color)
		x += SEGMENT + SEGMENT_GAP


func draw_card(card: Control) -> void:
	card.draw_rect(Rect2(Vector2.ZERO, Vector2(NOTCH, NOTCH_WIDTH)), accent)
	card.draw_rect(Rect2(Vector2.ZERO, Vector2(NOTCH_WIDTH, NOTCH)), accent)


func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, Color(text, 0.07))
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, text, 1.5)


func draw_part(control: Control, at: Vector2, color: Color) -> void:
	control.draw_rect(Rect2(at - Vector2.ONE * 4.0, Vector2.ONE * 8.0), color)


func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(Color.BLACK)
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

	# The band is a darker strip of the same panel: same colours as the body.
	_add_label(theme, &"MenuBandTitle", heading, TITLE_SIZE, text)
	_add_label(theme, &"MenuBandSmall", body, SMALL_SIZE, dim)
	_add_label(theme, &"MenuBandValue", bold, BODY_SIZE, text)
	_add_label(theme, &"MenuBandKey", bold, SMALL_SIZE, text)
	theme.set_stylebox(&"normal", &"MenuBandKey", _box(Color.TRANSPARENT, dim, 1, 5.0, 0.0))

	# Buttons: raised olive plates, bone outline on hover.
	_set_button_boxes(theme, &"Button", _box(BUTTON, line, 2), _box(Color(accent, 0.1), accent, 2), _box(Color(accent, 0.22), accent, 2))
	theme.set_stylebox(&"disabled", &"Button", _box(Color.TRANSPARENT, Color(line, 0.5), 2))
	_set_button_colors(theme, &"Button", text, text)

	# Tabs: a bone plate with dark stencil when picked.
	theme.set_type_variation(&"MenuTab", &"Button")
	var tab_normal := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 12.0, 6.0)
	var tab_hover := _box(Color(accent, 0.08), Color.TRANSPARENT, 0, 12.0, 6.0)
	var tab_on := _box(accent, accent, 0, 12.0, 6.0)
	_set_button_boxes(theme, &"MenuTab", tab_normal, tab_hover, tab_on)
	_set_button_colors(theme, &"MenuTab", dim, text, on_accent)
	theme.set_font(&"font", &"MenuTab", heading)
	theme.set_font_size(&"font_size", &"MenuTab", 15)

	# List items (module list): a bar on the left, bone when picked.
	theme.set_type_variation(&"MenuListItem", &"Button")
	var item_normal := _box(CARD, Color.TRANSPARENT, 0, 10.0, 6.0)
	item_normal.border_width_left = 3
	item_normal.border_color = line
	var item_hover := item_normal.duplicate() as StyleBoxFlat
	item_hover.bg_color = Color(accent, 0.06)
	var item_on := item_normal.duplicate() as StyleBoxFlat
	item_on.bg_color = Color(accent, 0.14)
	item_on.border_color = accent
	_set_button_boxes(theme, &"MenuListItem", item_normal, item_hover, item_on)
	_set_button_colors(theme, &"MenuListItem", text, accent, text)
	theme.set_constant(&"h_separation", &"MenuListItem", 10)

	# Chips (material filters): dim when off, bone outline when on.
	theme.set_type_variation(&"MenuChip", &"Button")
	_set_button_boxes(theme, &"MenuChip", _box(Color.TRANSPARENT, line, 1, 10.0, 6.0), _box(Color(accent, 0.06), dim, 1, 10.0, 6.0), _box(Color(accent, 0.14), accent, 1, 10.0, 6.0))
	_set_button_colors(theme, &"MenuChip", dim, text, text)
	theme.set_constant(&"h_separation", &"MenuChip", 8)

	# Danger (dump): red outline.
	theme.set_type_variation(&"MenuDanger", &"Button")
	_set_button_boxes(theme, &"MenuDanger", _box(Color.TRANSPARENT, Color(bad, 0.5), 1, 8.0, 2.0), _box(Color(bad, 0.12), bad, 1, 8.0, 2.0), _box(Color(bad, 0.28), bad, 1, 8.0, 2.0))
	_set_button_colors(theme, &"MenuDanger", bad, bad)
	theme.set_font(&"font", &"MenuDanger", bold)
	theme.set_font_size(&"font_size", &"MenuDanger", SMALL_SIZE)

	# The big call button.
	theme.set_type_variation(&"MenuBig", &"Button")
	_set_button_boxes(theme, &"MenuBig", _box(Color(accent, 0.1), accent, 2, 16.0, 12.0), _box(Color(accent, 0.25), accent, 2, 16.0, 12.0), _box(accent, accent, 2, 16.0, 12.0))
	theme.set_stylebox(&"disabled", &"MenuBig", _box(Color.TRANSPARENT, line, 2, 16.0, 12.0))
	_set_button_colors(theme, &"MenuBig", text, text, on_accent)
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

	# Panels. The frame has no side or top margin: the band fills it edge to edge.
	theme.set_stylebox(&"panel", &"PanelContainer", _box(CARD, line, 1, 14.0, 12.0))
	theme.set_type_variation(&"MenuFrame", &"PanelContainer")
	var frame := _box(BACKGROUND, FRAME, FRAME_WIDTH, 0.0, 16.0)
	frame.content_margin_top = 0.0
	theme.set_stylebox(&"panel", &"MenuFrame", frame)
	theme.set_type_variation(&"MenuWindow", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuWindow", _box(BACKGROUND, FRAME, FRAME_WIDTH, 22.0, 16.0))
	theme.set_type_variation(&"MenuBand", &"PanelContainer")
	var band := _box(BAND, Color.TRANSPARENT, 0, SIDE_MARGIN, 0.0)
	band.content_margin_top = 12.0
	band.content_margin_bottom = 10.0
	theme.set_stylebox(&"panel", &"MenuBand", band)
	theme.set_type_variation(&"MenuBody", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuBody", _empty(SIDE_MARGIN, 12.0, SIDE_MARGIN, 0.0))
	theme.set_type_variation(&"MenuFooter", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFooter", _empty(SIDE_MARGIN, 12.0, SIDE_MARGIN, 0.0))
	theme.set_type_variation(&"MenuTooltip", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuTooltip", _box(BAND, accent, 1, 10.0, 7.0))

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
	var grabber := _box(Color(accent, 0.45), Color.TRANSPARENT, 0, 3.0, 0.0)
	var grabber_on := _box(accent, Color.TRANSPARENT, 0, 3.0, 0.0)
	theme.set_stylebox(&"scroll", &"VScrollBar", scroll_track)
	theme.set_stylebox(&"grabber", &"VScrollBar", grabber)
	theme.set_stylebox(&"grabber_highlight", &"VScrollBar", grabber_on)
	theme.set_stylebox(&"grabber_pressed", &"VScrollBar", grabber_on)
	return theme

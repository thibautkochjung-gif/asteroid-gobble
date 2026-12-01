class_name HalcyonSkin
extends MenuSkin

# "Instrument": Halcyon gear, matched to the cockpit's rose gold and black onyx. Smoked onyx glass
# over a lighter veil, so the view stays visible behind the menu (the game is paused as usual).
# Jura, a thin technical face, for the text and Italiana for the title; the picked tab is a rose gold
# pill; rounded corners; hairline gauges ending on a dot.
# Halcyon hulls carry a precision scanner: the menu keeps an assay column on the right whatever
# the tab (HalcyonAssayPanel).

const TITLE_FONT_PATH := "res://UI/Fonts/italiana_regular.ttf"
const HEADING_FONT_PATH := "res://UI/Fonts/jura_medium.ttf"
const BODY_FONT_PATH := "res://UI/Fonts/jura_light.ttf"
const VALUE_FONT_PATH := "res://UI/Fonts/dm_mono_regular.ttf"

const TITLE_SIZE: int = 28
const VALUE_TITLE_SIZE: int = 24 # Module names and big values in the tabs
const HEADING_SIZE: int = 14
const BODY_SIZE: int = 15
const SMALL_SIZE: int = 13
const VALUE_SIZE: int = 13
const TAB_SIZE: int = 15

const BACKGROUND := Color(0.024, 0.016, 0.03, 0.82) # Smoked onyx
const FRAME := Color(0.925, 0.729, 0.627, 0.45)
const CARD := Color(0.0, 0.0, 0.0, 0.25)
const CARD_BORDER := Color(0.925, 0.729, 0.627, 0.14)
const BUTTON := Color(0.0, 0.0, 0.0, 0.2)
const CORNER_RADIUS: int = 8
const SIDE_MARGIN: float = 26.0
const GAUGE_DOT: float = 2.5


func _init() -> void:
	accent = Color("ecbaa0") # Rose gold
	text = Color("f5ecd6")
	dim = Color("b09cbc")
	line = Color(0.925, 0.729, 0.627, 0.22)
	track = Color(0.0, 0.0, 0.0, 0.35)
	warn = Color("f0a860")
	bad = Color("ff4f6a")
	on_accent = Color("1a0f14")
	stripe_color = Color(0.925, 0.729, 0.627, 0.3)
	stripe_height = 1.0
	veil_color = Color(0.02, 0.0, 0.03, 0.45)
	title_text = "Halcyon"
	prompt_title_text = "Mark this place"
	uppercase = false
	chip_marks = ["", ""] # The chip's outline shows it's on; the swatch is enough


func make_side_panel() -> Control:
	return HalcyonAssayPanel.new()


# --- Drawing


# Hairline track, a 2 px fill ending on a dot.
func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var y := gauge.size.y / 2.0
	gauge.draw_line(Vector2(0.0, y), Vector2(gauge.size.x, y), line, 1.0)

	if ratio > 0.0:
		var end := gauge.size.x * ratio
		gauge.draw_line(Vector2(0.0, y), Vector2(end, y), color, 2.0)
		gauge.draw_circle(Vector2(end, y), GAUGE_DOT, color)


func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, Color(accent, 0.06))
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, accent, 1.0, true)


func draw_part(control: Control, at: Vector2, color: Color) -> void:
	control.draw_circle(at, 4.0, color)
	control.draw_arc(at, 6.5, 0.0, TAU, 24, Color(color, 0.4), 1.0, true)


# A round stone of the material's colour.
func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(Color.TRANSPARENT)

	for y in 12:
		for x in 12:
			var distance := Vector2(x - 5.5, y - 5.5).length()

			if distance < 5.0:
				image.set_pixel(x, y, color)
			elif distance < 6.0:
				image.set_pixel(x, y, Color(color, 0.4))


# --- Theme


func _build_theme() -> Theme:
	var theme := Theme.new()
	var title_font: Font = load(TITLE_FONT_PATH)
	var heading_font: Font = load(HEADING_FONT_PATH)
	var body_font: Font = load(BODY_FONT_PATH)
	var value_font: Font = load(VALUE_FONT_PATH)
	theme.default_font = body_font
	theme.default_font_size = BODY_SIZE

	theme.set_color(&"font_color", &"Label", text)
	_add_label(theme, &"MenuHeading", heading_font, HEADING_SIZE, dim)
	_add_label(theme, &"MenuTitle", heading_font, VALUE_TITLE_SIZE, accent) # Italiana's figures misread big ("IOO"): only the band title uses it
	_add_label(theme, &"MenuSmall", body_font, SMALL_SIZE, dim)
	_add_label(theme, &"MenuValue", value_font, VALUE_SIZE, text)
	_add_label(theme, &"MenuKey", value_font, 11, text)
	theme.set_stylebox(&"normal", &"MenuKey", _rounded(Color.TRANSPARENT, dim, 1, 5.0, 0.0))
	_add_label(theme, &"MenuTag", value_font, 10, dim)
	theme.set_stylebox(&"normal", &"MenuTag", _rounded(Color.TRANSPARENT, line, 1, 6.0, 1.0))

	_add_label(theme, &"MenuBandTitle", title_font, TITLE_SIZE, accent)
	_add_label(theme, &"MenuBandSmall", body_font, SMALL_SIZE, dim)
	_add_label(theme, &"MenuBandValue", value_font, VALUE_SIZE, accent)
	_add_label(theme, &"MenuBandKey", value_font, 11, accent)
	theme.set_stylebox(&"normal", &"MenuBandKey", _rounded(Color.TRANSPARENT, dim, 1, 5.0, 0.0))

	_set_button_boxes(theme, &"Button", _rounded(BUTTON, line, 1), _rounded(Color(accent, 0.08), accent, 1), _rounded(Color(accent, 0.18), accent, 1))
	theme.set_stylebox(&"disabled", &"Button", _rounded(Color.TRANSPARENT, Color(line, 0.5), 1))
	_set_button_colors(theme, &"Button", text, accent)

	# Tabs: a rose gold pill when picked.
	theme.set_type_variation(&"MenuTab", &"Button")
	var tab_normal := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 14.0, 8.0)
	var tab_hover := _box(Color(accent, 0.06), Color.TRANSPARENT, 0, 14.0, 8.0)
	tab_hover.set_corner_radius_all(14)
	var tab_on := _box(accent, accent, 0, 14.0, 8.0)
	tab_on.set_corner_radius_all(14)
	_set_button_boxes(theme, &"MenuTab", tab_normal, tab_hover, tab_on)
	_set_button_colors(theme, &"MenuTab", dim, on_accent, on_accent)
	theme.set_color(&"font_hover_color", &"MenuTab", text)
	theme.set_font(&"font", &"MenuTab", heading_font)
	theme.set_font_size(&"font_size", &"MenuTab", TAB_SIZE)

	# List items (module list): a hairline on the left when picked.
	theme.set_type_variation(&"MenuListItem", &"Button")
	var item_normal := _rounded(Color.TRANSPARENT, Color.TRANSPARENT, 0, 12.0, 7.0)
	var item_hover := _rounded(Color(accent, 0.05), Color.TRANSPARENT, 0, 12.0, 7.0)
	var item_on := _rounded(Color(accent, 0.1), accent, 0, 12.0, 7.0)
	item_on.border_width_left = 1
	_set_button_boxes(theme, &"MenuListItem", item_normal, item_hover, item_on)
	_set_button_colors(theme, &"MenuListItem", text, accent, accent)
	theme.set_constant(&"h_separation", &"MenuListItem", 10)

	theme.set_type_variation(&"MenuChip", &"Button")
	_set_button_boxes(theme, &"MenuChip", _rounded(Color.TRANSPARENT, line, 1, 12.0, 6.0), _rounded(Color(accent, 0.05), dim, 1, 12.0, 6.0), _rounded(Color(accent, 0.12), accent, 1, 12.0, 6.0))
	_set_button_colors(theme, &"MenuChip", dim, text, text)
	theme.set_constant(&"h_separation", &"MenuChip", 8)

	theme.set_type_variation(&"MenuDanger", &"Button")
	_set_button_boxes(theme, &"MenuDanger", _rounded(Color.TRANSPARENT, Color(bad, 0.5), 1, 8.0, 2.0), _rounded(Color(bad, 0.1), bad, 1, 8.0, 2.0), _rounded(Color(bad, 0.22), bad, 1, 8.0, 2.0))
	_set_button_colors(theme, &"MenuDanger", bad, bad)
	theme.set_font(&"font", &"MenuDanger", value_font)
	theme.set_font_size(&"font_size", &"MenuDanger", 11)

	# The big call button.
	theme.set_type_variation(&"MenuBig", &"Button")
	_set_button_boxes(theme, &"MenuBig", _rounded(Color.TRANSPARENT, accent, 1, 18.0, 12.0), _rounded(Color(accent, 0.12), accent, 1, 18.0, 12.0), _rounded(accent, accent, 1, 18.0, 12.0))
	theme.set_stylebox(&"disabled", &"MenuBig", _rounded(Color.TRANSPARENT, line, 1, 18.0, 12.0))
	_set_button_colors(theme, &"MenuBig", accent, accent, on_accent)
	theme.set_font(&"font", &"MenuBig", title_font)
	theme.set_font_size(&"font_size", &"MenuBig", 22)

	# Info icons: a small ring with an "i".
	theme.set_type_variation(&"MenuInfo", &"Button")
	var ring := _box(Color.TRANSPARENT, dim, 1, 0.0, 0.0)
	ring.set_corner_radius_all(9)
	var ring_hover := ring.duplicate() as StyleBoxFlat
	ring_hover.border_color = accent
	_set_button_boxes(theme, &"MenuInfo", ring, ring_hover, ring_hover)
	_set_button_colors(theme, &"MenuInfo", dim, accent)
	theme.set_font(&"font", &"MenuInfo", heading_font)
	theme.set_font_size(&"font_size", &"MenuInfo", 12)

	# Panels. The frame has no side or top margin: the band fills it edge to edge.
	theme.set_stylebox(&"panel", &"PanelContainer", _rounded(CARD, CARD_BORDER, 1, 16.0, 14.0))
	theme.set_type_variation(&"MenuFrame", &"PanelContainer")
	var frame := _rounded(BACKGROUND, FRAME, 1, 0.0, 18.0)
	frame.content_margin_top = 0.0
	frame.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	frame.shadow_size = 18
	theme.set_stylebox(&"panel", &"MenuFrame", frame)
	theme.set_type_variation(&"MenuWindow", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuWindow", _rounded(BACKGROUND, FRAME, 1, 24.0, 18.0))
	theme.set_type_variation(&"MenuBand", &"PanelContainer")
	var band := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, SIDE_MARGIN, 0.0)
	band.content_margin_top = 16.0
	band.content_margin_bottom = 10.0
	theme.set_stylebox(&"panel", &"MenuBand", band)
	theme.set_type_variation(&"MenuBody", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuBody", _empty(SIDE_MARGIN, 16.0, SIDE_MARGIN, 0.0))
	theme.set_type_variation(&"MenuFooter", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFooter", _empty(SIDE_MARGIN, 12.0, SIDE_MARGIN, 0.0))
	theme.set_type_variation(&"MenuTooltip", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuTooltip", _rounded(Color(0.03, 0.02, 0.04, 0.96), accent, 1, 12.0, 8.0))

	var separator := StyleBoxLine.new()
	separator.color = line
	theme.set_stylebox(&"separator", &"HSeparator", separator)

	theme.set_stylebox(&"normal", &"LineEdit", _rounded(track, line, 1, 8.0, 4.0))
	theme.set_stylebox(&"focus", &"LineEdit", _rounded(track, accent, 1, 8.0, 4.0))
	theme.set_color(&"font_color", &"LineEdit", text)
	theme.set_color(&"caret_color", &"LineEdit", accent)
	theme.set_color(&"selection_color", &"LineEdit", Color(accent, 0.3))

	# Thin scroll bars.
	var scroll_track := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 2.0, 0.0)
	var grabber := _rounded(Color(accent, 0.4), Color.TRANSPARENT, 0, 2.0, 0.0)
	var grabber_on := _rounded(accent, Color.TRANSPARENT, 0, 2.0, 0.0)
	theme.set_stylebox(&"scroll", &"VScrollBar", scroll_track)
	theme.set_stylebox(&"grabber", &"VScrollBar", grabber)
	theme.set_stylebox(&"grabber_highlight", &"VScrollBar", grabber_on)
	theme.set_stylebox(&"grabber_pressed", &"VScrollBar", grabber_on)
	return theme


func _rounded(background_color: Color, border: Color, border_width: int = 1, margin_x: float = 10.0, margin_y: float = 5.0) -> StyleBoxFlat:
	var box := _box(background_color, border, border_width, margin_x, margin_y)
	box.set_corner_radius_all(CORNER_RADIUS)
	box.anti_aliasing = true
	return box

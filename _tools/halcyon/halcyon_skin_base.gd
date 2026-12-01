extends MenuSkin

# MOCKUP. Shared theme builder of the three Halcyon menu proposals (skin_maison, skin_folio,
# skin_instrument). Each sets the fonts, colours and a few switches in _init(); this builds the
# Theme from them. Once a direction is picked, it becomes one HalcyonSkin in UI/ShipMenu/Skins/.

const FONTS := "res://_tools/halcyon/fonts/"

var title_font: Font
var heading_font: Font
var body_font: Font
var value_font: Font
var tab_font: Font

var title_size: int = 26
var heading_size: int = 16
var body_size: int = 16
var small_size: int = 14
var value_size: int = 13
var tab_size: int = 18

var background: Color
var frame_color: Color
var frame_width: int = 1
var band_color: Color
var card_color: Color
var card_border: Color
var button_color: Color
var band_text: Color # Title and values on the band
var band_dim: Color
var tab_text: Color
var tab_on_text: Color
var tab_on_fill: Color = Color.TRANSPARENT
var tab_style: StringName = &"underline" # underline, plate, pill
var corner_radius: int = 0
var side_margin: float = 26.0


func _font(file: String) -> Font:
	return load(FONTS + file)


# Thin gauges: a hairline track and a 2 px fill ending on a dot.
func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var y := gauge.size.y / 2.0
	gauge.draw_line(Vector2(0.0, y), Vector2(gauge.size.x, y), line, 1.0)

	if ratio > 0.0:
		var end := gauge.size.x * ratio
		gauge.draw_line(Vector2(0.0, y), Vector2(end, y), color, 2.0)
		gauge.draw_circle(Vector2(end, y), 2.5, color)


func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, Color(accent, 0.06))
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, accent, 1.0, true)


func draw_part(control: Control, at: Vector2, color: Color) -> void:
	control.draw_circle(at, 4.0, color)
	control.draw_arc(at, 6.5, 0.0, TAU, 24, Color(color, 0.4), 1.0, true)


func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(Color.TRANSPARENT)

	for y in 12:
		for x in 12:
			var distance := Vector2(x - 5.5, y - 5.5).length()

			if distance < 5.0:
				image.set_pixel(x, y, color)
			elif distance < 6.0:
				image.set_pixel(x, y, Color(color, 0.4))


func _build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = body_font
	theme.default_font_size = body_size

	theme.set_color(&"font_color", &"Label", text)
	_add_label(theme, &"MenuHeading", heading_font, heading_size, dim)
	_add_label(theme, &"MenuTitle", title_font, title_size, accent)
	_add_label(theme, &"MenuSmall", body_font, small_size, dim)
	_add_label(theme, &"MenuValue", value_font, value_size, text)
	_add_label(theme, &"MenuKey", value_font, 11, text)
	theme.set_stylebox(&"normal", &"MenuKey", _rounded(Color.TRANSPARENT, dim, 1, 5.0, 0.0))
	_add_label(theme, &"MenuTag", value_font, 10, dim)
	theme.set_stylebox(&"normal", &"MenuTag", _rounded(Color.TRANSPARENT, line, 1, 6.0, 1.0))

	_add_label(theme, &"MenuBandTitle", title_font, title_size, band_text)
	_add_label(theme, &"MenuBandSmall", body_font, small_size, band_dim)
	_add_label(theme, &"MenuBandValue", value_font, value_size, band_text)
	_add_label(theme, &"MenuBandKey", value_font, 11, band_text)
	theme.set_stylebox(&"normal", &"MenuBandKey", _rounded(Color.TRANSPARENT, band_dim, 1, 5.0, 0.0))

	_set_button_boxes(theme, &"Button", _rounded(button_color, line, 1), _rounded(Color(accent, 0.08), accent, 1), _rounded(Color(accent, 0.18), accent, 1))
	theme.set_stylebox(&"disabled", &"Button", _rounded(Color.TRANSPARENT, Color(line, 0.5), 1))
	_set_button_colors(theme, &"Button", text, accent)

	_build_tabs(theme)

	theme.set_type_variation(&"MenuListItem", &"Button")
	var item_normal := _rounded(Color.TRANSPARENT, Color.TRANSPARENT, 0, 12.0, 7.0)
	var item_hover := _rounded(Color(accent, 0.05), Color.TRANSPARENT, 0, 12.0, 7.0)
	var item_on := _rounded(Color(accent, 0.1), Color.TRANSPARENT, 0, 12.0, 7.0)
	item_on.border_width_left = 1
	item_on.border_color = accent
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

	theme.set_type_variation(&"MenuBig", &"Button")
	_set_button_boxes(theme, &"MenuBig", _rounded(Color.TRANSPARENT, accent, 1, 18.0, 12.0), _rounded(Color(accent, 0.12), accent, 1, 18.0, 12.0), _rounded(accent, accent, 1, 18.0, 12.0))
	theme.set_stylebox(&"disabled", &"MenuBig", _rounded(Color.TRANSPARENT, line, 1, 18.0, 12.0))
	_set_button_colors(theme, &"MenuBig", accent, accent, on_accent)
	theme.set_font(&"font", &"MenuBig", title_font)
	theme.set_font_size(&"font_size", &"MenuBig", 22)

	theme.set_type_variation(&"MenuInfo", &"Button")
	var ring := _box(Color.TRANSPARENT, dim, 1, 0.0, 0.0)
	ring.set_corner_radius_all(9)
	var ring_hover := ring.duplicate() as StyleBoxFlat
	ring_hover.border_color = accent
	_set_button_boxes(theme, &"MenuInfo", ring, ring_hover, ring_hover)
	_set_button_colors(theme, &"MenuInfo", dim, accent)
	theme.set_font(&"font", &"MenuInfo", heading_font)
	theme.set_font_size(&"font_size", &"MenuInfo", 12)

	theme.set_stylebox(&"panel", &"PanelContainer", _rounded(card_color, card_border, 1, 16.0, 14.0))
	theme.set_type_variation(&"MenuFrame", &"PanelContainer")
	var frame := _rounded(background, frame_color, frame_width, 0.0, 18.0)
	frame.content_margin_top = 0.0
	frame.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	frame.shadow_size = 18
	theme.set_stylebox(&"panel", &"MenuFrame", frame)
	theme.set_type_variation(&"MenuWindow", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuWindow", _rounded(background, frame_color, frame_width, 24.0, 18.0))
	theme.set_type_variation(&"MenuBand", &"PanelContainer")
	var band := _rounded(band_color, Color.TRANSPARENT, 0, side_margin, 0.0)
	band.content_margin_top = 16.0
	band.content_margin_bottom = 0.0
	band.corner_radius_bottom_left = 0
	band.corner_radius_bottom_right = 0
	theme.set_stylebox(&"panel", &"MenuBand", band)
	theme.set_type_variation(&"MenuBody", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuBody", _empty(side_margin, 16.0, side_margin, 0.0))
	theme.set_type_variation(&"MenuFooter", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFooter", _empty(side_margin, 12.0, side_margin, 0.0))
	theme.set_type_variation(&"MenuTooltip", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuTooltip", _rounded(band_color, accent, 1, 12.0, 8.0))

	var separator := StyleBoxLine.new()
	separator.color = line
	theme.set_stylebox(&"separator", &"HSeparator", separator)

	theme.set_stylebox(&"normal", &"LineEdit", _rounded(track, line, 1, 8.0, 4.0))
	theme.set_stylebox(&"focus", &"LineEdit", _rounded(track, accent, 1, 8.0, 4.0))
	theme.set_color(&"font_color", &"LineEdit", text)
	theme.set_color(&"caret_color", &"LineEdit", accent)
	theme.set_color(&"selection_color", &"LineEdit", Color(accent, 0.3))

	var scroll_track := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 2.0, 0.0)
	var grabber := _rounded(Color(accent, 0.4), Color.TRANSPARENT, 0, 2.0, 0.0)
	var grabber_on := _rounded(accent, Color.TRANSPARENT, 0, 2.0, 0.0)
	theme.set_stylebox(&"scroll", &"VScrollBar", scroll_track)
	theme.set_stylebox(&"grabber", &"VScrollBar", grabber)
	theme.set_stylebox(&"grabber_highlight", &"VScrollBar", grabber_on)
	theme.set_stylebox(&"grabber_pressed", &"VScrollBar", grabber_on)
	return theme


func _build_tabs(theme: Theme) -> void:
	theme.set_type_variation(&"MenuTab", &"Button")
	var normal := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 14.0, 8.0)
	var hover := _box(Color(accent, 0.05), Color.TRANSPARENT, 0, 14.0, 8.0)
	var on: StyleBoxFlat

	match tab_style:
		&"plate":
			on = _box(tab_on_fill, tab_on_fill, 0, 14.0, 8.0)
		&"pill":
			on = _box(tab_on_fill, tab_on_fill, 0, 14.0, 8.0)
			on.set_corner_radius_all(14)
			hover.set_corner_radius_all(14)
		_:
			on = _box(Color.TRANSPARENT, tab_on_text, 0, 14.0, 8.0)
			on.border_width_bottom = 1

	_set_button_boxes(theme, &"MenuTab", normal, hover, on)
	_set_button_colors(theme, &"MenuTab", tab_text, tab_on_text, tab_on_text)
	theme.set_font(&"font", &"MenuTab", tab_font)
	theme.set_font_size(&"font_size", &"MenuTab", tab_size)


func _rounded(background_color: Color, border: Color, border_width: int = 1, margin_x: float = 10.0, margin_y: float = 5.0) -> StyleBoxFlat:
	var box := _box(background_color, border, border_width, margin_x, margin_y)
	box.set_corner_radius_all(corner_radius)
	box.anti_aliasing = true
	return box

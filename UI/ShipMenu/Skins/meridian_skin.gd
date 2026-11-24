class_name MeridianSkin
extends MenuSkin

# "Livery": the menu wears the Meridian paint. A pale band on top (the bow colour) with the header and
# the tabs, a navy pinstripe, the slate body below (the stern colour). The picked tab is a slate block
# that runs into the body. Two corners are cut like the hull's chamfers. Rounded, friendly controls,
# sentence case, one sans-serif face: corporate and easy, the "Toyota of the belt".
# Corner cuts: a StyleBoxFlat with corner_detail 1 draws its rounded corners as straight bevels.

const REGULAR_FONT_PATH := "res://UI/Fonts/inter_regular.otf"
const SEMIBOLD_FONT_PATH := "res://UI/Fonts/inter_semibold.otf"
const BOLD_FONT_PATH := "res://UI/Fonts/inter_bold.otf"

const BODY_SIZE: int = 15
const SMALL_SIZE: int = 13
const HEADING_SIZE: int = 16
const TITLE_SIZE: int = 24
const BAND_TITLE_SIZE: int = 26

const CHAMFER: int = 36 # The frame's two cut corners
const RADIUS: int = 10 # Buttons and cards

# The paint, on top of MenuSkin's roles.
const BAND := Color("b9cad8") # Pale bow
const BAND_HOVER := Color("a9bccd")
const INK := Color("14273a") # Text on the band and on pale fills
const INK_SOFT := Color("2b4157")
const INK_DIM := Color("3a5066")
const BODY := Color("2a3743") # Slate stern
const DEEP := Color("232e39") # Footer
const CARD := Color("33414e")
const RAISED := Color("3a4957") # Buttons, keys
const RAISED_HOVER := Color("46576a")
const HULL_FILL := Color("3d4c5a")


func _init() -> void:
	accent = Color("8fb5d2") # Sky
	text = Color("e6eef4")
	dim = Color("a2b5c5")
	line = Color("3d4c5a")
	track = Color("1f2a34")
	warn = Color("e0ad62")
	bad = Color("e8806a")
	on_accent = INK
	stripe_color = Color("1c3756") # Navy pinstripe
	stripe_height = 6.0
	title_text = "Meridian"
	prompt_title_text = "Beacon"
	uppercase = false
	chip_marks = ["", ""] # The fill says it


# --- Drawing


# One rounded track, filled in one piece.
func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var height := gauge.size.y
	var back := StyleBoxFlat.new()
	back.bg_color = track
	back.set_corner_radius_all(int(height / 2.0))
	gauge.draw_style_box(back, Rect2(Vector2.ZERO, gauge.size))

	if ratio <= 0.0:
		return

	var fill := back.duplicate() as StyleBoxFlat
	fill.bg_color = color
	var width := maxf(gauge.size.x * ratio, height) # Never thinner than round
	gauge.draw_style_box(fill, Rect2(Vector2.ZERO, Vector2(width, height)))


func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, HULL_FILL)
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, BAND, 1.5)


func draw_part(control: Control, at: Vector2, color: Color) -> void:
	control.draw_circle(at, 5.5, INK)
	control.draw_circle(at, 4.0, color)


# A round dot.
func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(Color.TRANSPARENT)
	var center := Vector2(5.5, 5.5)

	for y in 12:
		for x in 12:
			if Vector2(x, y).distance_to(center) <= 5.5:
				image.set_pixel(x, y, color)


# --- Theme


func _build_theme() -> Theme:
	var theme := Theme.new()
	var regular: Font = load(REGULAR_FONT_PATH)
	var semibold: Font = load(SEMIBOLD_FONT_PATH)
	var bold: Font = load(BOLD_FONT_PATH)
	theme.default_font = regular
	theme.default_font_size = BODY_SIZE

	_add_labels(theme, regular, semibold, bold)
	_add_buttons(theme, semibold, bold)
	_add_panels(theme)

	var separator := StyleBoxLine.new()
	separator.color = line
	theme.set_stylebox(&"separator", &"HSeparator", separator)

	var field := _fill(track, 8, 10.0, 6.0)
	var field_focus := field.duplicate() as StyleBoxFlat
	field_focus.border_color = accent
	field_focus.set_border_width_all(1)
	theme.set_stylebox(&"normal", &"LineEdit", field)
	theme.set_stylebox(&"focus", &"LineEdit", field_focus)
	theme.set_color(&"font_color", &"LineEdit", text)
	theme.set_color(&"caret_color", &"LineEdit", accent)
	theme.set_color(&"selection_color", &"LineEdit", Color(accent, 0.35))

	theme.set_stylebox(&"scroll", &"VScrollBar", _fill(track, 4, 4.0, 0.0))
	theme.set_stylebox(&"grabber", &"VScrollBar", _fill(Color(accent, 0.45), 4, 4.0, 0.0))
	theme.set_stylebox(&"grabber_highlight", &"VScrollBar", _fill(accent, 4, 4.0, 0.0))
	theme.set_stylebox(&"grabber_pressed", &"VScrollBar", _fill(accent, 4, 4.0, 0.0))
	return theme


func _add_labels(theme: Theme, regular: Font, semibold: Font, bold: Font) -> void:
	theme.set_color(&"font_color", &"Label", text)
	_add_label(theme, &"MenuHeading", semibold, HEADING_SIZE, Color("d3dee7"))
	_add_label(theme, &"MenuTitle", bold, TITLE_SIZE, text)
	_add_label(theme, &"MenuSmall", regular, SMALL_SIZE, dim)
	_add_label(theme, &"MenuValue", semibold, BODY_SIZE, text)
	_add_label(theme, &"MenuKey", bold, 12, text)
	theme.set_stylebox(&"normal", &"MenuKey", _fill(RAISED, 5, 7.0, 1.0))
	_add_label(theme, &"MenuTag", semibold, 12, dim)
	theme.set_stylebox(&"normal", &"MenuTag", _fill(RAISED, 9, 8.0, 2.0))

	# On the pale band: dark ink.
	_add_label(theme, &"MenuBandTitle", bold, BAND_TITLE_SIZE, INK)
	_add_label(theme, &"MenuBandSmall", regular, BODY_SIZE, INK_DIM)
	_add_label(theme, &"MenuBandValue", semibold, 14, INK)
	_add_label(theme, &"MenuBandKey", bold, 12, BAND)
	theme.set_stylebox(&"normal", &"MenuBandKey", _fill(INK, 5, 7.0, 1.0))


func _add_buttons(theme: Theme, semibold: Font, bold: Font) -> void:
	theme.set_font(&"font", &"Button", semibold)
	_set_button_boxes(theme, &"Button", _fill(RAISED, RADIUS, 14.0, 7.0), _fill(RAISED_HOVER, RADIUS, 14.0, 7.0), _fill(BAND, RADIUS, 14.0, 7.0))
	theme.set_stylebox(&"disabled", &"Button", _fill(CARD, RADIUS, 14.0, 7.0))
	_set_button_colors(theme, &"Button", text, text, INK)

	# Tabs, on the band: ink on pale; the picked one is a slate block that runs into the body.
	theme.set_type_variation(&"MenuTab", &"Button")
	_set_button_boxes(theme, &"MenuTab", _fill(Color.TRANSPARENT, 0, 16.0, 9.0, 11.0), _fill(BAND_HOVER, 0, 16.0, 9.0, 11.0), _fill(BODY, 0, 16.0, 9.0, 11.0))
	_set_button_colors(theme, &"MenuTab", INK_SOFT, INK, Color.WHITE)
	theme.set_font(&"font", &"MenuTab", semibold)
	theme.set_font_size(&"font_size", &"MenuTab", 15)

	# List items (module list): pale pill when picked.
	theme.set_type_variation(&"MenuListItem", &"Button")
	_set_button_boxes(theme, &"MenuListItem", _fill(Color.TRANSPARENT, RADIUS, 12.0, 7.0), _fill(CARD, RADIUS, 12.0, 7.0), _fill(BAND, RADIUS, 12.0, 7.0))
	_set_button_colors(theme, &"MenuListItem", text, text, INK)
	theme.set_constant(&"h_separation", &"MenuListItem", 10)

	# Chips (material filters): a dark tile when off, sky when on.
	theme.set_type_variation(&"MenuChip", &"Button")
	_set_button_boxes(theme, &"MenuChip", _fill(Color("2e3a46"), RADIUS, 12.0, 8.0), _fill(RAISED, RADIUS, 12.0, 8.0), _fill(accent, RADIUS, 12.0, 8.0))
	_set_button_colors(theme, &"MenuChip", dim, text, INK)
	theme.set_constant(&"h_separation", &"MenuChip", 9)

	# Danger (dump, switch off): a red tint.
	theme.set_type_variation(&"MenuDanger", &"Button")
	_set_button_boxes(theme, &"MenuDanger", _fill(Color(bad, 0.16), 8, 10.0, 3.0), _fill(Color(bad, 0.3), 8, 10.0, 3.0), _fill(Color(bad, 0.5), 8, 10.0, 3.0))
	_set_button_colors(theme, &"MenuDanger", Color("f3b2a3"), Color("f3b2a3"), Color.WHITE)
	theme.set_font(&"font", &"MenuDanger", bold)
	theme.set_font_size(&"font_size", &"MenuDanger", SMALL_SIZE)

	# The big call button: pale, like the band.
	theme.set_type_variation(&"MenuBig", &"Button")
	_set_button_boxes(theme, &"MenuBig", _fill(BAND, 12, 18.0, 12.0), _fill(Color("cddae5"), 12, 18.0, 12.0), _fill(accent, 12, 18.0, 12.0))
	theme.set_stylebox(&"disabled", &"MenuBig", _fill(CARD, 12, 18.0, 12.0))
	_set_button_colors(theme, &"MenuBig", INK, INK)
	theme.set_font(&"font", &"MenuBig", bold)
	theme.set_font_size(&"font_size", &"MenuBig", 18)

	# Info icons: a small ring with an "i".
	theme.set_type_variation(&"MenuInfo", &"Button")
	var ring := _box(Color.TRANSPARENT, dim, 1, 0.0, 0.0)
	ring.set_corner_radius_all(9)
	var ring_hover := ring.duplicate() as StyleBoxFlat
	ring_hover.border_color = text
	_set_button_boxes(theme, &"MenuInfo", ring, ring_hover, ring_hover)
	_set_button_colors(theme, &"MenuInfo", dim, text)
	theme.set_font(&"font", &"MenuInfo", bold)
	theme.set_font_size(&"font_size", &"MenuInfo", 11)


func _add_panels(theme: Theme) -> void:
	theme.set_stylebox(&"panel", &"PanelContainer", _fill(CARD, 12, 16.0, 14.0))

	# The menu: no box of its own, the four parts below paint it.
	theme.set_type_variation(&"MenuFrame", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFrame", _empty(0.0, 0.0, 0.0, 0.0))

	theme.set_type_variation(&"MenuBand", &"PanelContainer")
	var band := _fill(BAND, 0, 30.0, 18.0, 0.0)
	band.corner_radius_top_right = CHAMFER
	band.corner_detail = 1
	theme.set_stylebox(&"panel", &"MenuBand", band)

	theme.set_type_variation(&"MenuBody", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuBody", _fill(BODY, 0, 26.0, 20.0))

	theme.set_type_variation(&"MenuFooter", &"PanelContainer")
	var footer := _fill(DEEP, 0, 30.0, 9.0)
	footer.corner_radius_bottom_left = CHAMFER
	footer.corner_detail = 1
	theme.set_stylebox(&"panel", &"MenuFooter", footer)

	# A standalone panel (beacon prompt): slate, with the same two cuts.
	theme.set_type_variation(&"MenuWindow", &"PanelContainer")
	var window := _fill(BODY, 0, 26.0, 20.0)
	window.corner_radius_top_right = CHAMFER
	window.corner_radius_bottom_left = CHAMFER
	window.corner_detail = 1
	window.border_width_top = int(stripe_height)
	window.border_color = stripe_color
	theme.set_stylebox(&"panel", &"MenuWindow", window)

	theme.set_type_variation(&"MenuTooltip", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuTooltip", _fill(Color("152331"), 8, 12.0, 9.0))


# A flat, rounded box. bottom: a different bottom margin (tabs sit on the band's edge).
func _fill(background: Color, radius: int, margin_x: float, margin_y: float, bottom: float = -1.0) -> StyleBoxFlat:
	var box := _box(background, Color.TRANSPARENT, 0, margin_x, margin_y)
	box.set_corner_radius_all(radius)

	if bottom >= 0.0:
		box.content_margin_bottom = bottom

	return box

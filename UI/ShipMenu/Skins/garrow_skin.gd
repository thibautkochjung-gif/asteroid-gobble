class_name GarrowSkin
extends MenuSkin

# "Green screen": an old monochrome terminal bolted into a yellow bezel, like the rest of the Garrow
# dashboard (CockpitPalette). The header, the tab and the status line are on the screen; the tabs are
# physical keys on the bezel, under the screen (tabs_below). Picked things are shown in inverse video.
# Garrow ships are cheap and old: no glow, no animation, one green.

const SCREEN_FONT_PATH := "res://UI/Fonts/ibm_plex_mono_regular.ttf" # A VT323-like pixel font would fit here too
const SCREEN_BOLD_FONT_PATH := "res://UI/Fonts/ibm_plex_mono_bold.ttf"
const KEY_FONT_PATH := "res://UI/Fonts/tektur_medium.ttf"

const BODY_SIZE: int = 14
const SMALL_SIZE: int = 13
const HEADING_SIZE: int = 14
const TITLE_SIZE: int = 20
const KEY_SIZE: int = 15

const SCREEN := Color("0b1408")
const SCREEN_EDGE := Color("3a3220") # The rubber seal around the glass
const EDGE_WIDTH: int = 4
const KEY := Color("2a2520")
const KEY_HOVER := Color("3a332b")
const KEY_DOWN := Color("4a4236")
const KEY_TRAVEL: int = 3 # How far a key goes down when it's the picked tab
const SEGMENT: float = 6.0 # Bars are drawn in blocks, like "####"
const SEGMENT_GAP: float = 2.0


func _init() -> void:
	accent = Color("b8f08e") # Bright green: picked, fine
	text = Color("9fd77a")
	dim = Color("5c8a40")
	line = Color("2c4a1f")
	track = Color("12200c")
	warn = Color("e3a84a")
	bad = Color("ff6a3d")
	on_accent = SCREEN
	stripe_color = line
	stripe_height = 1.0
	title_text = "GARROW OS 2.11"
	prompt_title_text = "BEACON"
	uppercase = true
	chip_marks = ["[x] ", "[ ] "]
	tabs_below = true


# --- Drawing


func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var outline := Rect2(Vector2.ZERO, gauge.size)
	gauge.draw_rect(outline, track)

	var filled := outline.size.x * ratio
	var x := 0.0

	while x < filled:
		var width := minf(SEGMENT, filled - x)
		gauge.draw_rect(Rect2(Vector2(x, 0.0), Vector2(width, outline.size.y)), color)
		x += SEGMENT + SEGMENT_GAP


func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, Color(text, 0.06))
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, text, 1.5)


func draw_part(control: Control, at: Vector2, color: Color) -> void:
	control.draw_rect(Rect2(at - Vector2.ONE * 4.0, Vector2.ONE * 8.0), color)


# A square of the material's colour in a screen-coloured border.
func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(SCREEN)
	image.fill_rect(Rect2i(1, 1, 10, 10), color)


# --- Theme


func _build_theme() -> Theme:
	var theme := Theme.new()
	var screen: Font = UiFonts.sturdy(load(SCREEN_FONT_PATH))
	var bold: Font = load(SCREEN_BOLD_FONT_PATH)
	var key: Font = load(KEY_FONT_PATH)
	theme.default_font = screen
	theme.default_font_size = BODY_SIZE

	_add_labels(theme, screen, bold)
	_add_buttons(theme, bold, key)
	_add_panels(theme)

	var separator := StyleBoxLine.new()
	separator.color = line
	theme.set_stylebox(&"separator", &"HSeparator", separator)

	theme.set_stylebox(&"normal", &"LineEdit", _box(track, line, 1, 8.0, 4.0))
	theme.set_stylebox(&"focus", &"LineEdit", _box(track, text, 1, 8.0, 4.0))
	theme.set_color(&"font_color", &"LineEdit", accent)
	theme.set_color(&"caret_color", &"LineEdit", accent)
	theme.set_color(&"selection_color", &"LineEdit", Color(text, 0.35))

	var scroll_track := _box(track, Color.TRANSPARENT, 0, 3.0, 0.0)
	var grabber := _box(dim, Color.TRANSPARENT, 0, 3.0, 0.0)
	var grabber_on := _box(text, Color.TRANSPARENT, 0, 3.0, 0.0)
	theme.set_stylebox(&"scroll", &"VScrollBar", scroll_track)
	theme.set_stylebox(&"grabber", &"VScrollBar", grabber)
	theme.set_stylebox(&"grabber_highlight", &"VScrollBar", grabber_on)
	theme.set_stylebox(&"grabber_pressed", &"VScrollBar", grabber_on)
	return theme


# Everything written is on the screen, the band included.
func _add_labels(theme: Theme, screen: Font, bold: Font) -> void:
	theme.set_color(&"font_color", &"Label", text)
	_add_label(theme, &"MenuHeading", bold, HEADING_SIZE, accent)
	_add_label(theme, &"MenuTitle", bold, TITLE_SIZE, accent)
	_add_label(theme, &"MenuSmall", screen, SMALL_SIZE, dim)
	_add_label(theme, &"MenuValue", bold, BODY_SIZE, text)
	_add_label(theme, &"MenuKey", bold, SMALL_SIZE, text)
	theme.set_stylebox(&"normal", &"MenuKey", _box(Color.TRANSPARENT, dim, 1, 5.0, 0.0))
	_add_label(theme, &"MenuTag", bold, 11, dim)
	theme.set_stylebox(&"normal", &"MenuTag", _box(Color.TRANSPARENT, line, 1, 6.0, 1.0))

	_add_label(theme, &"MenuBandTitle", bold, TITLE_SIZE, accent)
	_add_label(theme, &"MenuBandSmall", screen, SMALL_SIZE, dim)
	_add_label(theme, &"MenuBandValue", bold, BODY_SIZE, text)
	_add_label(theme, &"MenuBandKey", bold, SMALL_SIZE, text)
	theme.set_stylebox(&"normal", &"MenuBandKey", _box(Color.TRANSPARENT, dim, 1, 5.0, 0.0))


func _add_buttons(theme: Theme, bold: Font, key: Font) -> void:
	# Screen buttons: a dim outline, inverse video when pressed or picked.
	theme.set_font(&"font", &"Button", bold)
	_set_button_boxes(theme, &"Button", _box(Color.TRANSPARENT, dim), _box(line, text), _box(text, text))
	theme.set_stylebox(&"disabled", &"Button", _box(Color.TRANSPARENT, line))
	_set_button_colors(theme, &"Button", text, accent, on_accent)

	# Tabs: physical keys on the bezel. The picked one stays pushed down.
	theme.set_type_variation(&"MenuTab", &"Button")
	_set_button_boxes(theme, &"MenuTab", _key(KEY, KEY_TRAVEL), _key(KEY_HOVER, KEY_TRAVEL), _key(KEY_DOWN, 1))
	_set_button_colors(theme, &"MenuTab", CockpitPalette.CREAM, Color.WHITE)
	theme.set_font(&"font", &"MenuTab", key)
	theme.set_font_size(&"font_size", &"MenuTab", KEY_SIZE)

	# List items (module list): inverse video when picked.
	theme.set_type_variation(&"MenuListItem", &"Button")
	var item := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 10.0, 5.0)
	_set_button_boxes(theme, &"MenuListItem", item, _box(line, Color.TRANSPARENT, 0, 10.0, 5.0), _box(text, Color.TRANSPARENT, 0, 10.0, 5.0))
	_set_button_colors(theme, &"MenuListItem", text, accent, on_accent)
	theme.set_constant(&"h_separation", &"MenuListItem", 10)

	# Chips (material filters): "[ ]" dim when off, "[x]" lit when on. No box, like a terminal.
	theme.set_type_variation(&"MenuChip", &"Button")
	var chip := _box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 6.0, 4.0)
	_set_button_boxes(theme, &"MenuChip", chip, _box(line, Color.TRANSPARENT, 0, 6.0, 4.0), chip)
	_set_button_colors(theme, &"MenuChip", dim, accent)
	theme.set_color(&"font_hover_color", &"MenuChip", text)
	theme.set_constant(&"h_separation", &"MenuChip", 8)

	# Danger (dump, switch off): orange outline, orange inverse when pressed.
	theme.set_type_variation(&"MenuDanger", &"Button")
	_set_button_boxes(theme, &"MenuDanger", _box(Color.TRANSPARENT, Color(bad, 0.6), 1, 8.0, 2.0), _box(Color(bad, 0.15), bad, 1, 8.0, 2.0), _box(bad, bad, 1, 8.0, 2.0))
	_set_button_colors(theme, &"MenuDanger", bad, bad, on_accent)
	theme.set_font(&"font", &"MenuDanger", bold)
	theme.set_font_size(&"font_size", &"MenuDanger", SMALL_SIZE)

	# The big call button: a double-width outline, inverse on hover.
	theme.set_type_variation(&"MenuBig", &"Button")
	_set_button_boxes(theme, &"MenuBig", _box(Color.TRANSPARENT, text, 2, 16.0, 10.0), _box(text, text, 2, 16.0, 10.0), _box(accent, accent, 2, 16.0, 10.0))
	theme.set_stylebox(&"disabled", &"MenuBig", _box(Color.TRANSPARENT, line, 2, 16.0, 10.0))
	_set_button_colors(theme, &"MenuBig", text, on_accent)
	theme.set_font_size(&"font_size", &"MenuBig", 18)

	# Info icons: a small ring with an "i".
	theme.set_type_variation(&"MenuInfo", &"Button")
	var ring := _box(Color.TRANSPARENT, dim, 1, 0.0, 0.0)
	ring.set_corner_radius_all(9)
	var ring_hover := ring.duplicate() as StyleBoxFlat
	ring_hover.border_color = accent
	_set_button_boxes(theme, &"MenuInfo", ring, ring_hover, ring_hover)
	_set_button_colors(theme, &"MenuInfo", dim, accent)
	theme.set_font_size(&"font_size", &"MenuInfo", 11)


# The frame is the bezel. The band, the body and the footer are the screen, in three pieces: the
# rubber seal runs around the outside of the three.
func _add_panels(theme: Theme) -> void:
	theme.set_stylebox(&"panel", &"PanelContainer", _box(Color.TRANSPARENT, line, 1, 14.0, 12.0))

	theme.set_type_variation(&"MenuFrame", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuFrame", _bezel(18.0, 16.0))

	theme.set_type_variation(&"MenuBand", &"PanelContainer")
	var band := _screen(20.0, 12.0)
	band.border_width_bottom = 0
	band.corner_radius_top_left = 4
	band.corner_radius_top_right = 4
	band.content_margin_bottom = 10.0
	theme.set_stylebox(&"panel", &"MenuBand", band)

	theme.set_type_variation(&"MenuBody", &"PanelContainer")
	var body := _screen(20.0, 14.0)
	body.border_width_top = 0
	body.border_width_bottom = 0
	theme.set_stylebox(&"panel", &"MenuBody", body)

	# The status line at the bottom of the screen.
	theme.set_type_variation(&"MenuFooter", &"PanelContainer")
	var footer := _screen(20.0, 8.0)
	footer.border_width_top = 0
	footer.corner_radius_bottom_left = 4
	footer.corner_radius_bottom_right = 4
	theme.set_stylebox(&"panel", &"MenuFooter", footer)

	# A standalone panel (beacon prompt): a small screen in a thinner bezel.
	theme.set_type_variation(&"MenuWindow", &"PanelContainer")
	var window := _screen(22.0, 16.0)
	window.border_color = CockpitPalette.YELLOW
	window.set_border_width_all(10)
	window.expand_margin_left = 2.0
	window.expand_margin_right = 2.0
	window.expand_margin_top = 2.0
	window.expand_margin_bottom = 2.0
	theme.set_stylebox(&"panel", &"MenuWindow", window)

	theme.set_type_variation(&"MenuTooltip", &"PanelContainer")
	theme.set_stylebox(&"panel", &"MenuTooltip", _box(SCREEN, text, 1, 10.0, 7.0))


func _bezel(margin_x: float, margin_y: float) -> StyleBoxFlat:
	var bezel := _box(CockpitPalette.YELLOW, CockpitPalette.OUTLINE, 3, margin_x, margin_y)
	bezel.set_corner_radius_all(6)
	return bezel


func _screen(margin_x: float, margin_y: float) -> StyleBoxFlat:
	return _box(SCREEN, SCREEN_EDGE, EDGE_WIDTH, margin_x, margin_y)


# A key cap. travel: the dark edge under the key; a pressed key loses some of it and sits lower.
func _key(color: Color, travel: int) -> StyleBoxFlat:
	var key := _box(color, CockpitPalette.OUTLINE, 0, 12.0, 4.0)
	key.border_width_bottom = travel
	key.content_margin_top = 4.0 + KEY_TRAVEL - travel
	key.set_corner_radius_all(3)
	return key

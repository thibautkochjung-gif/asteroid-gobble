class_name HubStyle
extends RefCounted

# Shared look for the station screens, "Ring Terminal": dark glass panels drawn with thin
# scope-green lines, like the callouts on the station map. Rows are separated by hairlines rather
# than boxed. Each panel has one filled button (primary()) for its main action; every other button
# is outlined (button()), or orange when it gives something up (danger()).
# Text is set in Bahnschrift (Windows' DIN font) when the system has it, else Inter. Figures and
# small captions use IBM Plex Mono. To ship a font of our own, change body_font() and strong_font().
#
# The station is drawn on a 1280x720 stage scaled to the window, so a stage pixel is rarely a screen
# pixel. Boxes are drawn without anti-aliasing: a 1 px anti-aliased border that lands between two
# screen pixels fades to almost nothing. (Text stays sharp because the hub sets the viewport's font
# oversampling to the stage's real scale: see hub.gd, _fit_stage.)

const LINE := Color(0.62, 0.84, 0.48) # The scope green of the map callouts
const FRAME := Color(0.62, 0.84, 0.48, 0.75) # A panel's outline
const FAINT_LINE := Color(0.62, 0.84, 0.48, 0.4) # Rules under headers, wells, frames
const RULE := Color(1.0, 1.0, 1.0, 0.1) # Hairline between rows
const PANEL_BG := Color(0.027, 0.043, 0.035, 0.94)
const TAG_BG := Color(0.03, 0.055, 0.035, 0.9)
const WELL_BG := Color(0.0, 0.0, 0.0, 0.4) # Lists recessed into a panel (well())
const FRAME_BG := Color(0.012, 0.02, 0.016) # Behind a ship preview or a map
const SCRIM := Color(0.0, 0.0, 0.0, 0.4) # Dims the station behind an open panel
const TEXT := Color(0.91, 0.87, 0.78)
const MUTED := Color(0.7, 0.67, 0.61) # Rows with nothing in them, secondary text
const DIM := Color(0.62, 0.65, 0.57) # Captions, hints
const GOOD := Color(0.62, 0.84, 0.48)
const BAD := Color(0.94, 0.54, 0.36)
const WARN := Color(0.95, 0.78, 0.36) # Amber: needs attention, or apart from the rest (bought tips)
const ACCENT := Color(0.78, 0.94, 0.66)
const INK := Color(0.04, 0.075, 0.04) # Text on a filled green button
const STAGE_SIZE := Vector2(1280.0, 720.0) # Station windows are laid out at this size, then scaled to the window
const SCROLLBAR_WIDTH: float = 4.0 # px
const SCROLLBAR_GAP: int = 6 # px between a scroll box's content and its bar

# Type sizes. Pick a role, never a number: a size that fits none of these is a sign the layout
# needs rethinking, not a new size.
const DISPLAY_SIZE: int = 34 # The station's name, a figure that is the whole point of a panel (the debt)
const TITLE_SIZE: int = 28 # A window's title
const HEADING_SIZE: int = 20 # A section's or a selection's name: the picked slot, the drop point
const SUBHEAD_SIZE: int = 17 # A card's name (a contract, a hull, a note), a line that sums things up
const BODY_SIZE: int = 15 # Everything else
const SMALL_SIZE: int = 14 # Details, hints, figures in rows. Was 13: too thin on a small screen
const CAPTION_SIZE: int = 14 # Uppercase mono captions (caption())
const PRIMARY_SIZE: int = 17 # The panel's main button (primary())
const BUTTON_SIZE: int = 15 # Every other button
const COMPACT_BUTTON_SIZE: int = 14 # A button inside a list row

# Window widths. A window takes the narrowest one its content fits.
const NARROW_WIDTH: float = 440.0 # One column: a report, a placeholder
const DIALOG_WIDTH: float = 620.0 # The pause menu
const MEDIUM_WIDTH: float = 940.0 # A table: the exchange, the factories
const WIDE_WIDTH: float = 1180.0 # Two or three columns: the mechanic, the shipyard, the undock, the office, the guild

const MONO_FONT: Font = preload("res://UI/Fonts/ibm_plex_mono_regular.ttf")
const FALLBACK_FONT: Font = preload("res://UI/Fonts/inter_regular.otf")
const FALLBACK_STRONG_FONT: Font = preload("res://UI/Fonts/inter_semibold.otf")
const SYSTEM_FONT_NAME := "Bahnschrift"
const SEMI_CONDENSED: int = 87 # Font stretch, %

static var _theme: Theme
static var _body_font: Font
static var _strong_font: Font
static var _caption_font: Font
static var _mono_font: Font


# --- Fonts and theme


static func body_font() -> Font:
	if _body_font == null:
		_body_font = _system_font(400) if _has_system_font() else FALLBACK_FONT

	return _body_font


# Titles, names, button text.
static func strong_font() -> Font:
	if _strong_font == null:
		_strong_font = _system_font(600) if _has_system_font() else FALLBACK_STRONG_FONT

	return _strong_font


# Figures. Emboldened a little (UiFonts.sturdy), or they break up on a small screen.
static func mono_font() -> Font:
	if _mono_font == null:
		_mono_font = UiFonts.sturdy(MONO_FONT)

	return _mono_font


# Small uppercase captions: the mono font, spaced out.
static func caption_font() -> Font:
	if _caption_font == null:
		var variation := FontVariation.new()
		variation.base_font = mono_font()
		variation.spacing_glyph = 1
		_caption_font = variation

	return _caption_font


# Set on the station screen's root: every control under it uses the station's fonts.
static func get_theme() -> Theme:
	if _theme != null:
		return _theme

	_theme = Theme.new()
	_theme.default_font = body_font()
	_theme.default_font_size = BODY_SIZE
	_theme.set_color(&"font_color", &"Label", TEXT)
	_theme.set_color(&"font_color", &"CheckBox", TEXT)
	_theme.set_color(&"font_hover_color", &"CheckBox", ACCENT)
	_theme.set_color(&"font_pressed_color", &"CheckBox", TEXT)
	_theme.set_color(&"font_disabled_color", &"CheckBox", MUTED)
	_theme.set_stylebox(&"panel", &"TooltipPanel", box(Color(0.02, 0.035, 0.025, 0.96), FAINT_LINE, 1, 8))
	_theme.set_color(&"font_color", &"TooltipLabel", TEXT)
	_add_check_box(_theme)
	_add_slider(_theme)
	_add_line_edit(_theme)
	_add_popup_menu(_theme)
	return _theme


# Godot's own controls, in the station's look, so a CheckBox or a slider needs no styling where
# it's used.


static func _add_check_box(target: Theme) -> void:
	var plain := box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4)
	target.set_stylebox(&"normal", &"CheckBox", plain)
	target.set_stylebox(&"pressed", &"CheckBox", plain)
	target.set_stylebox(&"hover", &"CheckBox", plain)
	target.set_stylebox(&"hover_pressed", &"CheckBox", plain)
	target.set_stylebox(&"disabled", &"CheckBox", plain)
	target.set_stylebox(&"focus", &"CheckBox", StyleBoxEmpty.new())
	target.set_constant(&"h_separation", &"CheckBox", 8)
	target.set_icon(&"unchecked", &"CheckBox", _check_texture(LINE, false))
	target.set_icon(&"checked", &"CheckBox", _check_texture(LINE, true))
	target.set_icon(&"unchecked_disabled", &"CheckBox", _check_texture(Color(MUTED, 0.4), false))
	target.set_icon(&"checked_disabled", &"CheckBox", _check_texture(Color(MUTED, 0.4), true))
	target.set_color(&"font_hover_pressed_color", &"CheckBox", ACCENT)


# A thin groove, the part up to the grabber filled green, a grabber that lights up under the mouse.
static func _add_slider(target: Theme) -> void:
	var track := box(Color(1.0, 1.0, 1.0, 0.08), Color.TRANSPARENT, 0, 0)
	track.content_margin_top = 2
	track.content_margin_bottom = 2
	var filled := box(LINE, Color.TRANSPARENT, 0, 0)
	filled.content_margin_top = 2
	filled.content_margin_bottom = 2
	target.set_stylebox(&"slider", &"HSlider", track)
	target.set_stylebox(&"grabber_area", &"HSlider", filled)
	target.set_stylebox(&"grabber_area_highlight", &"HSlider", filled)
	target.set_stylebox(&"focus", &"HSlider", StyleBoxEmpty.new())
	target.set_icon(&"grabber", &"HSlider", _bar_texture(TEXT))
	target.set_icon(&"grabber_highlight", &"HSlider", _bar_texture(ACCENT))
	target.set_icon(&"grabber_disabled", &"HSlider", _bar_texture(Color(MUTED, 0.4)))


# A field to type in: recessed like a well, outlined brighter while typing.
static func _add_line_edit(target: Theme) -> void:
	target.set_stylebox(&"normal", &"LineEdit", box(WELL_BG, FAINT_LINE, 1, 6))
	target.set_stylebox(&"focus", &"LineEdit", box(Color.TRANSPARENT, ACCENT, 1, 6))
	target.set_stylebox(&"read_only", &"LineEdit", box(Color.TRANSPARENT, RULE, 1, 6))
	target.set_color(&"font_color", &"LineEdit", TEXT)
	target.set_color(&"font_placeholder_color", &"LineEdit", DIM)
	target.set_color(&"caret_color", &"LineEdit", ACCENT)
	target.set_color(&"selection_color", &"LineEdit", Color(LINE, 0.3))


# The list a dropdown opens (OptionButton) and right-click menus.
static func _add_popup_menu(target: Theme) -> void:
	target.set_stylebox(&"panel", &"PopupMenu", box(PANEL_BG, FRAME, 1, 4))
	target.set_stylebox(&"hover", &"PopupMenu", box(Color(LINE, 0.14), Color.TRANSPARENT, 0, 4))
	target.set_color(&"font_color", &"PopupMenu", TEXT)
	target.set_color(&"font_hover_color", &"PopupMenu", ACCENT)
	target.set_color(&"font_disabled_color", &"PopupMenu", Color(MUTED, 0.6))
	target.set_color(&"font_separator_color", &"PopupMenu", DIM)


# A CheckBox's box, 14 px: outlined, with a filled square inside once ticked.
static func _check_texture(color: Color, is_checked: bool) -> ImageTexture:
	var side := 14
	var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)

	for i in side:
		image.set_pixel(i, 0, color)
		image.set_pixel(i, side - 1, color)
		image.set_pixel(0, i, color)
		image.set_pixel(side - 1, i, color)

	if is_checked:
		image.fill_rect(Rect2i(3, 3, side - 6, side - 6), color)

	return ImageTexture.create_from_image(image)


# A slider's grabber: an upright bar.
static func _bar_texture(color: Color) -> ImageTexture:
	var image := Image.create(6, 16, false, Image.FORMAT_RGBA8)
	image.fill(color)
	return ImageTexture.create_from_image(image)


static func _has_system_font() -> bool:
	return OS.get_system_fonts().has(SYSTEM_FONT_NAME)


static func _system_font(weight: int) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([SYSTEM_FONT_NAME])
	font.font_weight = weight
	font.font_stretch = SEMI_CONDENSED
	font.fallbacks = [FALLBACK_FONT]
	UiFonts.tune_font(font)
	return font


# --- Scale


# Screen px per stage px: how much a station window is scaled to fill a view of `view_size`. Every
# station-style window uses it, so a 15 px label looks the same at the station and in the pause menu.
static func get_stage_scale(view_size: Vector2) -> float:
	return minf(view_size.x / STAGE_SIZE.x, view_size.y / STAGE_SIZE.y)


# Text drawn scaled is blurry unless the viewport rasterizes it at the scale it's shown. `viewport`:
# the one the window is drawn in. Returns the oversampling set.
static func sharpen_text(viewport: Viewport, stage_scale: float) -> float:
	var view := viewport.get_visible_rect().size
	var screen_per_view := float(viewport.get_window().size.x) / view.x
	viewport.oversampling_override = stage_scale * screen_per_view
	return viewport.oversampling_override


# --- Boxes


static func box(bg: Color, border: Color, border_width: int = 1, margin: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_content_margin_all(margin)
	style.anti_aliasing = false
	return style


# A recessed box for a list inside a panel: darker than the panel, thinly outlined, so a list that
# scrolls on its own reads as a window into the panel.
static func well() -> StyleBoxFlat:
	var style := box(WELL_BG, FAINT_LINE, 1, 8)
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style


# Around a ship preview or a map.
static func frame() -> StyleBoxFlat:
	return box(FRAME_BG, FAINT_LINE, 1, 0)


# A block of related lines (a contract, an upgrade): barely lighter than the panel. Lit: outlined in green.
static func card(is_lit: bool = false) -> StyleBoxFlat:
	return box(Color(1.0, 1.0, 1.0, 0.025), LINE if is_lit else RULE, 1, 12)


# One line of a list: a hairline under it.
static func row(margin_y: int = 6) -> StyleBoxFlat:
	var style := box(Color.TRANSPARENT, RULE, 0, 4)
	style.border_width_bottom = 1
	style.content_margin_top = margin_y
	style.content_margin_bottom = margin_y
	return style


# A row that is picked or previewed: the row() hairline gives way to a faint green fill and a
# green bar on the left, as on a picked choice().
static func lit_row(is_lit: bool, margin_y: int = 6) -> StyleBoxFlat:
	if not is_lit:
		return row(margin_y)

	var style := picked(4)
	style.content_margin_top = margin_y
	style.content_margin_bottom = margin_y
	return style


# The picked state of anything chosen from a list: a faint green fill, a green bar on the left.
static func picked(margin: int = 8) -> StyleBoxFlat:
	var style := box(Color(LINE, 0.11), LINE, 0, margin)
	style.border_width_left = 2
	return style


# Something clickable in a list, under the mouse.
static func hovered(margin: int = 8) -> StyleBoxFlat:
	return box(Color(1.0, 1.0, 1.0, 0.045), Color.TRANSPARENT, 0, margin)


# A 1 px line across a column, under a header or above a footer.
static func rule(color: Color = FAINT_LINE) -> ColorRect:
	var line := ColorRect.new()
	line.color = color
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


# --- Text


static func label(text: String, font_size: int = BODY_SIZE, color: Color = TEXT) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override(&"font_size", font_size)
	result.add_theme_color_override(&"font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


# Titles and names.
static func strong(text: String, font_size: int = SUBHEAD_SIZE, color: Color = TEXT) -> Label:
	var result := label(text, font_size, color)
	result.add_theme_font_override(&"font", strong_font())
	return result


# Figures: prices, quantities, percentages. Right-aligned by default, so columns line up.
static func figure(text: String, font_size: int = SMALL_SIZE, color: Color = TEXT) -> Label:
	var result := label(text, font_size, color)
	result.add_theme_font_override(&"font", mono_font())
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return result


# A small uppercase caption over a column or a section.
static func caption(text: String, color: Color = DIM) -> Label:
	var result := label(text.to_upper(), CAPTION_SIZE, color)
	result.add_theme_font_override(&"font", caption_font())
	return result


# A small square of an ore's colour, in front of its name. Gems get a diamond.
static func swatch(color: Color, is_diamond: bool = false) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(12.0, 12.0)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chip := ColorRect.new()
	chip.color = color
	chip.size = Vector2(9.0, 9.0) if is_diamond else Vector2(10.0, 10.0)
	chip.position = (holder.custom_minimum_size - chip.size) * 0.5
	chip.pivot_offset = chip.size * 0.5
	chip.rotation_degrees = 45.0 if is_diamond else 0.0
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(chip)
	return holder


# --- Buttons


# Outlined in green: every button that isn't the panel's main action.
static func button(text: String, font_size: int = BUTTON_SIZE) -> Button:
	return _outlined(text, font_size, LINE)


# Outlined in orange: selling back, dropping, switching off.
static func danger(text: String, font_size: int = BUTTON_SIZE) -> Button:
	return _outlined(text, font_size, BAD)


# Filled green: the one main action of a panel. Always in capitals, always the same size: set
# later texts in capitals too ("REPAIR · 1,200 cr").
static func primary(text: String) -> Button:
	var result := _base_button(text.to_upper(), PRIMARY_SIZE)
	result.custom_minimum_size = Vector2(0, 40)
	result.add_theme_stylebox_override(&"normal", box(LINE, LINE, 0, 10))
	result.add_theme_stylebox_override(&"hover", box(ACCENT, ACCENT, 0, 10))
	result.add_theme_stylebox_override(&"pressed", box(Color(0.5, 0.7, 0.38), LINE, 0, 10))
	result.add_theme_stylebox_override(&"disabled", box(Color(LINE, 0.12), Color(LINE, 0.12), 0, 10))
	result.add_theme_stylebox_override(&"focus", box(Color.TRANSPARENT, ACCENT, 1, 10))

	for state in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		result.add_theme_color_override(state, INK)

	result.add_theme_color_override(&"font_disabled_color", Color(LINE, 0.45))
	return result


# A square button with a glyph only, outlined like button(). Used for close.
static func icon_button(glyph: HubIcon.Glyph, tip: String) -> Button:
	var result := _outlined("", BUTTON_SIZE, LINE)
	result.custom_minimum_size = Vector2(34, 34)
	result.tooltip_text = tip
	result.add_child(HubIcon.new(glyph, LINE))
	return result


static func _outlined(text: String, font_size: int, color: Color) -> Button:
	var result := _base_button(text, font_size)
	result.custom_minimum_size = Vector2(0, 30)
	result.add_theme_stylebox_override(&"normal", box(Color.TRANSPARENT, Color(color, 0.8), 1, 6))
	result.add_theme_stylebox_override(&"hover", box(Color(color, 0.14), color, 1, 6))
	result.add_theme_stylebox_override(&"pressed", box(Color(color, 0.28), color, 1, 6))
	result.add_theme_stylebox_override(&"hover_pressed", box(Color(color, 0.28), color, 1, 6))
	result.add_theme_stylebox_override(&"disabled", box(Color.TRANSPARENT, Color(MUTED, 0.25), 1, 6))
	result.add_theme_stylebox_override(&"focus", box(Color.TRANSPARENT, Color(color, 0.6), 1, 6))
	result.add_theme_color_override(&"font_color", color)
	result.add_theme_color_override(&"font_hover_color", color.lightened(0.3))
	result.add_theme_color_override(&"font_pressed_color", color.lightened(0.3))
	result.add_theme_color_override(&"font_hover_pressed_color", color.lightened(0.3))
	result.add_theme_color_override(&"font_focus_color", color)
	result.add_theme_color_override(&"font_disabled_color", Color(MUTED, 0.6))
	return result


static func _base_button(text: String, font_size: int) -> Button:
	var result := Button.new()
	result.text = text
	result.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	result.add_theme_font_override(&"font", strong_font())
	result.add_theme_font_size_override(&"font_size", font_size)
	return result


# A choice in a list (an ore, a hull, a tip): a flat row that lights up, with a green bar on its
# left once picked. One per ButtonGroup. With no group (toggle_mode turned off), a clickable row.
static func choice(text: String, group: ButtonGroup) -> Button:
	var result := _base_button(text, BODY_SIZE)
	result.add_theme_font_override(&"font", body_font())
	result.toggle_mode = true
	result.button_group = group
	result.alignment = HORIZONTAL_ALIGNMENT_LEFT
	result.custom_minimum_size = Vector2(0, 32)
	var normal := box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8)
	var picked_style := picked()
	result.add_theme_stylebox_override(&"normal", normal)
	result.add_theme_stylebox_override(&"hover", hovered())
	result.add_theme_stylebox_override(&"pressed", picked_style)
	result.add_theme_stylebox_override(&"hover_pressed", picked_style)
	result.add_theme_stylebox_override(&"disabled", normal)
	result.add_theme_stylebox_override(&"focus", box(Color.TRANSPARENT, Color(LINE, 0.4), 1, 8))
	result.add_theme_color_override(&"font_color", TEXT)
	result.add_theme_color_override(&"font_hover_color", ACCENT)
	result.add_theme_color_override(&"font_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_hover_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_focus_color", TEXT)
	result.add_theme_color_override(&"font_disabled_color", Color(MUTED, 0.6))
	return result


# A tab: text over a line that turns green once picked. One per ButtonGroup.
static func tab(text: String, group: ButtonGroup) -> Button:
	var result := _base_button(text, BUTTON_SIZE)
	result.toggle_mode = true
	result.button_group = group
	var normal := box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4)
	normal.border_width_bottom = 2
	normal.content_margin_left = 2
	normal.content_margin_right = 2
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = Color(LINE, 0.35)
	var underlined := normal.duplicate() as StyleBoxFlat
	underlined.border_color = LINE
	result.add_theme_stylebox_override(&"normal", normal)
	result.add_theme_stylebox_override(&"hover", hover)
	result.add_theme_stylebox_override(&"pressed", underlined)
	result.add_theme_stylebox_override(&"hover_pressed", underlined)
	result.add_theme_stylebox_override(&"focus", normal)
	result.add_theme_color_override(&"font_color", MUTED)
	result.add_theme_color_override(&"font_hover_color", TEXT)
	result.add_theme_color_override(&"font_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_hover_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_focus_color", MUTED)
	return result


# One part of a segmented switch (insurance plans, credit steps): outlined cells, the picked one filled.
static func segment(text: String, group: ButtonGroup) -> Button:
	var result := _base_button(text, BUTTON_SIZE)
	result.toggle_mode = true
	result.button_group = group
	result.custom_minimum_size = Vector2(0, 34)
	var normal := box(Color.TRANSPARENT, Color(LINE, 0.4), 1, 6)
	result.add_theme_stylebox_override(&"normal", normal)
	result.add_theme_stylebox_override(&"hover", box(Color(LINE, 0.08), Color(LINE, 0.7), 1, 6))
	result.add_theme_stylebox_override(&"pressed", box(Color(LINE, 0.2), LINE, 1, 6))
	result.add_theme_stylebox_override(&"hover_pressed", box(Color(LINE, 0.2), LINE, 1, 6))
	result.add_theme_stylebox_override(&"disabled", box(Color.TRANSPARENT, Color(MUTED, 0.2), 1, 6))
	result.add_theme_stylebox_override(&"focus", normal)
	result.add_theme_color_override(&"font_color", TEXT)
	result.add_theme_color_override(&"font_hover_color", ACCENT)
	result.add_theme_color_override(&"font_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_hover_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_focus_color", TEXT)
	result.add_theme_color_override(&"font_disabled_color", Color(MUTED, 0.6))
	return result


# A line of a list with a button at its end: a name (and a muted detail), a figure, then the
# action. Added to `parent`. Returns the button, or null when `action` is empty (nothing to do).
static func add_action_row(parent: Container, text: String, detail: String, figure_text: String, action: String, is_danger: bool = false) -> Button:
	var line := PanelContainer.new()
	line.add_theme_stylebox_override(&"panel", row(5))
	parent.add_child(line)

	var items := HBoxContainer.new()
	items.add_theme_constant_override(&"separation", 10)
	line.add_child(items)

	var name_label := label(text)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	items.add_child(name_label)

	if not detail.is_empty():
		var detail_label := label(detail, SMALL_SIZE, MUTED)
		items.add_child(detail_label)

	if not figure_text.is_empty():
		var value := figure(figure_text)
		value.custom_minimum_size = Vector2(80.0, 0.0)
		items.add_child(value)

	if action.is_empty():
		return null

	var result := danger(action, COMPACT_BUTTON_SIZE) if is_danger else button(action, COMPACT_BUTTON_SIZE)
	result.custom_minimum_size = Vector2(56.0, 26.0)
	items.add_child(result)
	return result


# --- Scrolling


# A scroll box that only scrolls up and down, with the station's thin scroll bar.
static func scroll(height: float = 0.0) -> ScrollContainer:
	var result := ScrollContainer.new()
	result.custom_minimum_size = Vector2(0.0, height)
	result.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	result.add_theme_constant_override(&"scrollbar_v_separation", SCROLLBAR_GAP)
	style_scroll_bar(result.get_v_scroll_bar())
	return result


# A thin bar: a faint groove, a grabber that turns green under the mouse.
static func style_scroll_bar(bar: ScrollBar) -> void:
	var groove := _scroll_bar_part(Color(1.0, 1.0, 1.0, 0.05))
	bar.add_theme_stylebox_override(&"scroll", groove)
	bar.add_theme_stylebox_override(&"scroll_focus", groove)
	bar.add_theme_stylebox_override(&"grabber", _scroll_bar_part(Color(TEXT, 0.4)))
	bar.add_theme_stylebox_override(&"grabber_highlight", _scroll_bar_part(LINE))
	bar.add_theme_stylebox_override(&"grabber_pressed", _scroll_bar_part(ACCENT))


# The bar's width comes from these margins.
static func _scroll_bar_part(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.anti_aliasing = false
	style.content_margin_left = SCROLLBAR_WIDTH * 0.5
	style.content_margin_right = SCROLLBAR_WIDTH * 0.5
	return style


# --- Numbers


static func format_credits(amount: int) -> String:
	var digits := str(absi(amount))
	var grouped := ""

	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			grouped += ","

		grouped += digits[i]

	return ("-" if amount < 0 else "") + grouped + " cr"


# A change in percent with an arrow: "▲ 9%", "▼ 2%", "—" for none.
static func format_change(percent: int) -> String:
	if percent == 0:
		return "—"

	return "%s %d%%" % ["▲" if percent > 0 else "▼", absi(percent)]


static func change_color(percent: int) -> Color:
	return GOOD if percent > 0 else BAD if percent < 0 else DIM

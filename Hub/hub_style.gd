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
const ACCENT := Color(0.78, 0.94, 0.66)
const INK := Color(0.04, 0.075, 0.04) # Text on a filled green button
const SCROLLBAR_WIDTH: float = 4.0 # px
const SCROLLBAR_GAP: int = 6 # px between a scroll box's content and its bar
const CAPTION_SIZE: int = 13

const MONO_FONT: Font = preload("res://UI/Fonts/ibm_plex_mono_regular.ttf")
const FALLBACK_FONT: Font = preload("res://UI/Fonts/inter_regular.otf")
const FALLBACK_STRONG_FONT: Font = preload("res://UI/Fonts/inter_semibold.otf")
const SYSTEM_FONT_NAME := "Bahnschrift"
const SEMI_CONDENSED: int = 87 # Font stretch, %

static var _theme: Theme
static var _body_font: Font
static var _strong_font: Font
static var _caption_font: Font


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


# Figures.
static func mono_font() -> Font:
	return MONO_FONT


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
	_theme.default_font_size = 16
	_theme.set_color(&"font_color", &"Label", TEXT)
	_theme.set_color(&"font_color", &"CheckBox", TEXT)
	_theme.set_color(&"font_hover_color", &"CheckBox", ACCENT)
	_theme.set_color(&"font_pressed_color", &"CheckBox", TEXT)
	_theme.set_color(&"font_disabled_color", &"CheckBox", MUTED)
	_theme.set_stylebox(&"panel", &"TooltipPanel", box(Color(0.02, 0.035, 0.025, 0.96), FAINT_LINE, 1, 8))
	_theme.set_color(&"font_color", &"TooltipLabel", TEXT)
	return _theme


static func _has_system_font() -> bool:
	return OS.get_system_fonts().has(SYSTEM_FONT_NAME)


static func _system_font(weight: int) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([SYSTEM_FONT_NAME])
	font.font_weight = weight
	font.font_stretch = SEMI_CONDENSED
	font.fallbacks = [FALLBACK_FONT]
	return font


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


# A 1 px line across a column, under a header or above a footer.
static func rule(color: Color = FAINT_LINE) -> ColorRect:
	var line := ColorRect.new()
	line.color = color
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


# --- Text


static func label(text: String, font_size: int = 16, color: Color = TEXT) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_size_override(&"font_size", font_size)
	result.add_theme_color_override(&"font_color", color)
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


# Titles and names.
static func strong(text: String, font_size: int = 16, color: Color = TEXT) -> Label:
	var result := label(text, font_size, color)
	result.add_theme_font_override(&"font", strong_font())
	return result


# Figures: prices, quantities, percentages. Right-aligned by default, so columns line up.
static func figure(text: String, font_size: int = 14, color: Color = TEXT) -> Label:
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
static func button(text: String, font_size: int = 15) -> Button:
	return _outlined(text, font_size, LINE)


# Outlined in orange: selling back, dropping, switching off.
static func danger(text: String, font_size: int = 15) -> Button:
	return _outlined(text, font_size, BAD)


# Filled green: the one main action of a panel.
static func primary(text: String, font_size: int = 17) -> Button:
	var result := _base_button(text, font_size)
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
	var result := _outlined("", 15, LINE)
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
	var result := _base_button(text, 15)
	result.add_theme_font_override(&"font", body_font())
	result.toggle_mode = true
	result.button_group = group
	result.alignment = HORIZONTAL_ALIGNMENT_LEFT
	result.custom_minimum_size = Vector2(0, 32)
	var normal := box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 8)
	var hover := box(Color(1.0, 1.0, 1.0, 0.045), Color.TRANSPARENT, 0, 8)
	var picked := box(Color(LINE, 0.11), LINE, 0, 8)
	picked.border_width_left = 2
	result.add_theme_stylebox_override(&"normal", normal)
	result.add_theme_stylebox_override(&"hover", hover)
	result.add_theme_stylebox_override(&"pressed", picked)
	result.add_theme_stylebox_override(&"hover_pressed", picked)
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
	var result := _base_button(text, 16)
	result.toggle_mode = true
	result.button_group = group
	var normal := box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4)
	normal.border_width_bottom = 2
	normal.content_margin_left = 2
	normal.content_margin_right = 2
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = Color(LINE, 0.35)
	var picked := normal.duplicate() as StyleBoxFlat
	picked.border_color = LINE
	result.add_theme_stylebox_override(&"normal", normal)
	result.add_theme_stylebox_override(&"hover", hover)
	result.add_theme_stylebox_override(&"pressed", picked)
	result.add_theme_stylebox_override(&"hover_pressed", picked)
	result.add_theme_stylebox_override(&"focus", normal)
	result.add_theme_color_override(&"font_color", MUTED)
	result.add_theme_color_override(&"font_hover_color", TEXT)
	result.add_theme_color_override(&"font_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_hover_pressed_color", ACCENT)
	result.add_theme_color_override(&"font_focus_color", MUTED)
	return result


# One part of a segmented switch (insurance plans, credit steps): outlined cells, the picked one filled.
static func segment(text: String, group: ButtonGroup) -> Button:
	var result := _base_button(text, 15)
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

	var name_label := label(text, 16)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	items.add_child(name_label)

	if not detail.is_empty():
		var detail_label := label(detail, 13, MUTED)
		items.add_child(detail_label)

	if not figure_text.is_empty():
		var value := figure(figure_text, 13)
		value.custom_minimum_size = Vector2(80.0, 0.0)
		items.add_child(value)

	if action.is_empty():
		return null

	var result := danger(action, 14) if is_danger else button(action, 14)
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

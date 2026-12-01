class_name MenuSkin
extends RefCounted

# The look of the ship menu and the beacon prompt. Each ship brand has its own (for_brand): the menu
# belongs to the cockpit, so a Meridian hull gets the Meridian menu.
# A subclass (GarrowSkin, MeridianSkin, VectorSkin, CdsSkin, HalcyonSkin) sets the palette in _init(), builds the Theme in _build_theme()
# and draws the custom pieces (_draw_... functions). Everything the tabs call lives here, so a tab never
# knows which brand it is drawn in: it asks get_current() (ShipMenuTab.style) and uses what it gets.
#
# Theme variations every skin must define:
# - Frame, in this order: MenuFrame (the whole menu), MenuBand (header and tabs), MenuBody (the tab),
#   MenuFooter. MenuWindow is a standalone panel (the beacon prompt).
# - Labels: MenuTitle, MenuHeading, MenuSmall, MenuValue, MenuKey, MenuTag, and MenuBandTitle,
#   MenuBandSmall, MenuBandValue, MenuBandKey for the ones sitting on the band.
# - Buttons: MenuTab, MenuListItem, MenuChip, MenuDanger, MenuBig, MenuInfo.
# - Panels: PanelContainer (cards), MenuTooltip.

static var _current: MenuSkin
static var _by_brand: Dictionary[StringName, MenuSkin] = {}

var accent: Color # Fine, picked, positive amounts
var text: Color
var dim: Color # Secondary text
var line: Color
var track: Color # Behind bars and fields
var warn: Color
var bad: Color
var on_accent: Color # Text on an accent fill
var stripe_color: Color # Between the band and the body
var stripe_height: float = 1.0

var title_text: String = "" # The menu's header
var prompt_title_text: String = "" # The beacon prompt's header
var uppercase: bool = false # Headings, tags and button labels in capitals
var chip_marks: Array[String] = ["", ""] # Before a chip's name: [ticked, not ticked]
var tabs_below: bool = false # Tabs under the body, out of the band (Garrow: keys under the screen)
var veil_color: Color = Color(0.0, 0.0, 0.0, 0.65) # Over the game, behind the menu

var _theme: Theme
var _swatches: Dictionary[Color, ImageTexture] = {}


static func get_current() -> MenuSkin:
	if _current == null:
		_current = for_brand(&"")

	return _current


# The skin of the hull the player flies, made current. The menu and the beacon prompt call it when they
# open, so a new ship gets its menu without restarting.
# ship: the ship node, when there is one. Its scene picks the hull, so a test run (F6) on main.tscn's
# Bucket gets the Bucket's menu whatever the saved loadout says. Without it: the loadout's hull.
static func use_ship_brand(ship: Node = null) -> MenuSkin:
	var hull := GameState.get_hull()

	if ship != null:
		for candidate in GameState.ECONOMY.hulls:
			if candidate.scene_path == ship.scene_file_path:
				hull = candidate
				break

	_current = for_brand(hull.brand)
	return _current


static func for_brand(brand: StringName) -> MenuSkin:
	if not _by_brand.has(brand):
		_by_brand[brand] = _make_skin(brand)

	return _by_brand[brand]


# A new brand look: a MenuSkin subclass and a line here. Brands without one use Garrow's, the default
# brand (HullDefinition.brand).
static func _make_skin(brand: StringName) -> MenuSkin:
	match brand:
		&"meridian":
			return MeridianSkin.new()
		&"kestrel":
			return VectorSkin.new()
		&"cds":
			return CdsSkin.new()
		&"halcyon":
			return HalcyonSkin.new()

	return GarrowSkin.new()


# "4 200 cr", negative amounts with a minus sign.
static func format_credits(amount: int) -> String:
	var digits := str(absi(amount))
	var grouped := ""

	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			grouped += " "

		grouped += digits[i]

	return "%s%s cr" % ["-" if amount < 0 else "", grouped]


func get_theme() -> Theme:
	if _theme == null:
		_theme = _build_theme()

	return _theme


# A column the menu keeps on the right of every tab, or null for none (most brands). The menu calls
# its refresh(menu) when it opens, if it has one. Halcyon: the precision scanner's assay.
func make_side_panel() -> Control:
	return null


# For words written in the code: "Switch off" becomes "SWITCH OFF" in a skin that writes in capitals.
func shout(words: String) -> String:
	return words.to_upper() if uppercase else words


# Accent when fine, warn when worn, bad under the 20 % where parts stop working (PartHealth).
func get_health_color(ratio: float) -> Color:
	if ratio >= 0.6:
		return accent

	if ratio >= 0.2:
		return warn

	return bad


# --- Pieces


func make_label(words: String, variation: StringName = &"", color: Variant = null) -> Label:
	var label := Label.new()
	label.text = words
	label.theme_type_variation = variation

	if color != null:
		label.add_theme_color_override("font_color", color)

	return label


func make_heading(words: String) -> Label:
	var label := make_label(words, &"MenuHeading")
	label.uppercase = uppercase
	return label


# Heading, optional info icon, and an optional control pushed to the right.
func make_heading_row(words: String, tip: String = "", right: Control = null) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(make_heading(words))

	if not tip.is_empty():
		row.add_child(MenuInfo.new(tip))

	if right != null:
		row.add_child(make_spacer())
		row.add_child(right)

	return row


func make_row(left: Control, right: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(left)
	row.add_child(make_spacer())
	row.add_child(right)
	return row


func make_spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer


func make_key(words: String, variation: StringName = &"MenuKey") -> Label:
	return make_label(words, variation)


func make_lamp(color: Color, words: String, variation: StringName = &"MenuValue") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	var light := ColorRect.new()
	light.color = color
	light.custom_minimum_size = Vector2(9.0, 9.0)
	light.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(light)
	var label := make_label(words, variation)
	label.uppercase = uppercase
	row.add_child(label)
	return row


# Its look comes from the theme's LineEdit styles.
func make_line_edit(words: String, max_length: int = 0) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = words
	edit.max_length = max_length
	return edit


func make_bar(ratio: float, color: Variant = null, height: float = 10.0) -> MenuGauge:
	var bar := MenuGauge.new()
	bar.ratio = ratio
	bar.color = accent if color == null else color
	bar.custom_minimum_size.y = height
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return bar


# A small mark of the material's colour, for buttons and tables.
func get_swatch(color: Color) -> ImageTexture:
	if not _swatches.has(color):
		var image := Image.create(12, 12, false, Image.FORMAT_RGBA8)
		_paint_swatch(image, color)
		_swatches[color] = ImageTexture.create_from_image(image)

	return _swatches[color]


func make_swatch(color: Color) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = get_swatch(color)
	rect.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	rect.custom_minimum_size = Vector2(14.0, 14.0)
	return rect


# --- Drawing, called by the pieces from their _draw(). Override in a skin to change the look.


func draw_gauge(gauge: Control, ratio: float, color: Color) -> void:
	var outline := Rect2(Vector2.ZERO, gauge.size)
	gauge.draw_rect(outline, track)
	gauge.draw_rect(Rect2(outline.position, Vector2(outline.size.x * ratio, outline.size.y)), color)


func draw_card(_card: Control) -> void:
	pass


# The hull from above, in the schematic's coordinates.
func draw_hull(control: Control, points: PackedVector2Array) -> void:
	control.draw_colored_polygon(points, Color(accent, 0.1))
	var closed := points.duplicate()
	closed.append(points[0])
	control.draw_polyline(closed, accent, 1.5)


# One damageable part on the schematic.
func draw_part(control: Control, at: Vector2, color: Color) -> void:
	control.draw_circle(at, 4.0, color)


func _paint_swatch(image: Image, color: Color) -> void:
	image.fill(color)


# --- Theme


func _build_theme() -> Theme:
	push_error("MenuSkin: %s doesn't build a theme." % get_script().get_global_name())
	return Theme.new()


func _add_label(theme: Theme, variation: StringName, font: Font, font_size: int, color: Color) -> void:
	theme.set_type_variation(variation, &"Label")
	theme.set_font(&"font", variation, font)
	theme.set_font_size(&"font_size", variation, font_size)
	theme.set_color(&"font_color", variation, color)


func _set_button_boxes(theme: Theme, type: StringName, normal: StyleBox, hover: StyleBox, pressed: StyleBox) -> void:
	theme.set_stylebox(&"normal", type, normal)
	theme.set_stylebox(&"hover", type, hover)
	theme.set_stylebox(&"pressed", type, pressed)
	theme.set_stylebox(&"hover_pressed", type, pressed)
	theme.set_stylebox(&"focus", type, StyleBoxEmpty.new())


# active: hovered and pressed. pressed_color: when the button's fill changes too much for active.
func _set_button_colors(theme: Theme, type: StringName, normal: Color, active: Color, pressed_color: Variant = null) -> void:
	var pressed: Color = active if pressed_color == null else pressed_color
	theme.set_color(&"font_color", type, normal)
	theme.set_color(&"font_focus_color", type, normal)
	theme.set_color(&"font_hover_color", type, active)
	theme.set_color(&"font_pressed_color", type, pressed)
	theme.set_color(&"font_hover_pressed_color", type, pressed)
	theme.set_color(&"font_disabled_color", type, Color(dim, 0.45))


func _box(background: Color, border: Color, border_width: int = 1, margin_x: float = 10.0, margin_y: float = 5.0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = background
	box.border_color = border
	box.set_border_width_all(border_width)
	box.content_margin_left = margin_x
	box.content_margin_right = margin_x
	box.content_margin_top = margin_y
	box.content_margin_bottom = margin_y
	return box


# A box with no fill and no border, only margins.
func _empty(left: float, top: float, right: float, bottom: float) -> StyleBoxEmpty:
	var box := StyleBoxEmpty.new()
	box.content_margin_left = left
	box.content_margin_top = top
	box.content_margin_right = right
	box.content_margin_bottom = bottom
	return box

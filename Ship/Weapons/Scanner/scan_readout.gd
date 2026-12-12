class_name ScanReadout
extends Control

# What a scanner says about each rock its scan line has crossed lately (Scanner.readout_rocks),
# next to the rock, in screen space. Two looks, like the two builds:
# - basic: yellow corner ticks around the rock and a small dark tag with a hazard stripe, in the
#   cockpit's colours. It says SCANNING with a progress bar, then POSSIBLE ORE: and one to three
#   guesses once the line has met ore, or NO ORE DETECTED once it has covered the whole rock.
# - precision: cyan brackets, a scan line going over the rock, and a data block: the ore, how many
#   ore cells have been found, what they're worth, and how much of the rock has been scanned.
# It lives on a CanvasLayer under the scanner, so it goes away with it.
# scanner: a Scanner, or the Sparrowhawk's SideScanArray. Both have readout_rocks, precise,
# get_progress(), is_fully_scanned(), get_probable_ores() and get_found_value().
#
# The player's filter (ship menu, Modules, "Scan readout"; get_filter()): ores and gems to leave out,
# a lowest value worth showing (precision only: the basic build doesn't know values), and whether
# rocks with nothing in them get a NO ORE DETECTED tag. By default they don't. A rock the filter
# leaves out keeps dim brackets and no text, so the player still sees it has been scanned. While a
# rock is still being scanned and nothing has been found, it says SCANNING... with its progress.
#
# Hover: the mouse over a fully scanned rock shows its readout again, long after the scan, in the
# look of the best scanner aboard (precision over basic: only that one's readout answers, so two
# scanners don't stack two tags). The player asked for it: the filter doesn't apply, and an empty
# rock says NO ORE DETECTED. The rock under the mouse comes from the flight computer
# (ShipComputer.hovered) when it reads rocks, else from a point query here. When the computer's own
# readout (RockReadout) is on the same rock, the text moves down below its lines.
#
# The text always stays on screen (_place_text): right of the rock, or left of it when the right
# side has no room, then pushed inside the screen's edges. A rock bigger than the view, or partly
# off it, gets its text beside the part that shows; a rock wholly off screen (the scanner reaches
# farther than the view), at the edge nearest to it.

const BRACKET_ARM: float = 9.0
const BRACKET_MARGIN: float = 6.0
const TEXT_GAP: float = 10.0 # Between the brackets and the text
const TAG_PADDING := Vector2(8.0, 5.0)
const STRIPE_WIDTH: float = 5.0
const BAR_HEIGHT: float = 4.0
const SETTINGS_KEY: String = "scan_readout" # In the loadout's module_settings
const MIN_VALUE_STEPS: Array[int] = [0, 500, 2000, 5000, 15000] # Credits. The choices in the ship menu
const HIDDEN_ALPHA: float = 0.35 # Brackets of a rock with nothing to show
const HOVER_FILTER: Dictionary = { "show_empty": true } # Everything, empty rocks included
const COMPUTER_LINE_HEIGHT: float = 14.0 # One line of RockReadout (font 12 + 2)
const SCREEN_MARGIN: float = 8.0 # px the text keeps from the screen's edges (_place_text)

@export var font_size: int = 13
@export var small_font_size: int = 10

@export_group("Basic")
@export var tag_color: Color = Color(CockpitPalette.STEEL_DARK, 0.92)
@export var text_color: Color = CockpitPalette.YELLOW_LIT
@export var caption_color: Color = CockpitPalette.TILE_OFF_TEXT
@export var tick_color: Color = CockpitPalette.YELLOW

@export_group("Precision")
@export var tech_color: Color = Color(0.4, 0.95, 1.0)
@export var tech_dim_color: Color = Color(0.4, 0.95, 1.0, 0.35)
@export var scan_line_period: float = 1.6 # s for the scan line to cross the rock

var scanner: Node

var _time: float = 0.0
var _text_shift: float = 0.0 # px down for the text of the rock being drawn (under RockReadout's lines)
var _hover_owner: Node # The scanner aboard whose readout answers hovering. Found once


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	if scanner == null:
		return

	var filter := get_filter()
	var computer := _get_computer()
	var hovered := _get_hovered_rock(computer) if _owns_hover() else null

	if hovered != null and not scanner.is_fully_scanned(hovered):
		hovered = null

	for rock in scanner.readout_rocks:
		if is_instance_valid(rock) and rock != hovered:
			_draw_rock(rock, filter, computer)

	if hovered != null:
		_draw_rock(hovered, HOVER_FILTER, computer)


func _draw_rock(rock: Asteroid, filter: Dictionary, computer: ShipComputer) -> void:
	var bounds := _get_screen_bounds(rock).grow(BRACKET_MARGIN)
	_text_shift = _get_computer_lines(rock, computer) * COMPUTER_LINE_HEIGHT

	if _text_shift > 0.0:
		_text_shift += 6.0

	if scanner.precise:
		_draw_precise(rock, bounds, filter)
	else:
		_draw_basic(rock, bounds, filter)


# --- Hover


func _get_computer() -> ShipComputer:
	var ship: Node = scanner.get(&"ship")
	return ship.get_node_or_null(^"Computer") as ShipComputer if ship != null else null


# Lines RockReadout writes beside this rock: REL and CLOSING, plus MATCH on the matched rock.
func _get_computer_lines(rock: Asteroid, computer: ShipComputer) -> int:
	if computer == null:
		return 0

	if computer.order == ShipComputer.Order.MATCH and computer.target == rock:
		return 3

	return 2 if computer.hovered == rock else 0


func _get_hovered_rock(computer: ShipComputer) -> Asteroid:
	if computer != null and computer.module != null and computer.module.can_read_rocks:
		return computer.hovered if is_instance_valid(computer.hovered) else null

	var ship := scanner.get(&"ship") as Node2D

	if ship == null:
		return null

	var query := PhysicsPointQueryParameters2D.new()
	query.position = ship.get_global_mouse_position()

	for hit in ship.get_world_2d().direct_space_state.intersect_point(query, 16):
		var rock := hit.collider as Asteroid

		if rock != null and not rock.is_queued_for_deletion():
			return rock

	return null


# True if this readout's scanner is the one that answers hovering: the first precision scanner
# aboard, else the first scanner.
func _owns_hover() -> bool:
	if not is_instance_valid(_hover_owner):
		_hover_owner = _find_hover_owner()

	return _hover_owner == scanner


func _find_hover_owner() -> Node:
	var ship: Node = scanner.get(&"ship")

	if ship == null:
		return scanner

	var best: Node = null

	for node in ship.find_children("*", "Node", true, false):
		if not &"readout_rocks" in node or not &"precise" in node:
			continue

		if best == null or node.precise and not best.precise:
			best = node

	return best if best != null else scanner


# { "hidden": Array of CellMaterials.Id, "min_value": credits, "show_empty": bool }. Saved with the
# ship (GameState.set_module_settings), read each frame: a change in the menu shows right away.
static func get_filter() -> Dictionary:
	if GameState.loadout == null:
		return {}

	return GameState.loadout.module_settings.get(SETTINGS_KEY, {})


# --- Basic: a tag


func _draw_basic(rock: Asteroid, bounds: Rect2, filter: Dictionary) -> void:
	var is_complete: bool = scanner.is_fully_scanned(rock)
	var hidden: Array = filter.get("hidden", [])
	var line := ""

	if rock.scan_found_ore:
		var guesses: Array[int] = scanner.get_probable_ores(rock)

		# Shown if any guess is wanted: the guesses are all the player knows
		if guesses.any(func(ore: int) -> bool: return not hidden.has(ore)):
			var names := PackedStringArray()

			for ore in guesses:
				names.append(CellMaterials.get_material(ore).display_name.to_upper())

			line = "POSSIBLE ORE: " + ", ".join(names)
	elif not is_complete:
		line = "SCANNING..."
	elif filter.get("show_empty", false) and not rock.scan_found_gas:
		line = "NO ORE DETECTED"

	if rock.scan_found_gas:
		line = "GAS PRESENT" if line.is_empty() or line == "SCANNING..." else line + " · GAS PRESENT"

	if line.is_empty():
		_draw_brackets(bounds, Color(tick_color, HIDDEN_ALPHA), BRACKET_ARM * 0.7)
		return

	_draw_brackets(bounds, tick_color, BRACKET_ARM * 0.7)

	var font := get_theme_default_font()
	var caption := "SCAN %d%%" % roundi(scanner.get_progress(rock) * 100.0)
	var text_width := maxf(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x, 90.0)
	var height := TAG_PADDING.y * 2.0 + small_font_size + 3.0 + font_size

	if not is_complete:
		height += BAR_HEIGHT + 5.0

	var tag_size := Vector2(STRIPE_WIDTH + TAG_PADDING.x * 2.0 + text_width, height)
	var tag := Rect2(_place_text(bounds, tag_size), tag_size)

	# Shadow, panel, outline, then the hazard stripe down its left edge.
	draw_rect(Rect2(tag.position + Vector2(2.0, 2.0), tag.size), Color(0.0, 0.0, 0.0, 0.4))
	draw_rect(tag, tag_color)
	draw_rect(tag, CockpitPalette.OUTLINE, false, 1.0)
	var stripe_rows := ceili(tag.size.y / STRIPE_WIDTH)

	for i in stripe_rows:
		var row_y := tag.position.y + i * STRIPE_WIDTH
		var cell := Rect2(tag.position.x, row_y, STRIPE_WIDTH, minf(STRIPE_WIDTH, tag.end.y - row_y))
		draw_rect(cell, CockpitPalette.YELLOW if i % 2 == 0 else CockpitPalette.OUTLINE)

	var x := tag.position.x + STRIPE_WIDTH + TAG_PADDING.x
	var y := tag.position.y + TAG_PADDING.y + small_font_size
	draw_string(font, Vector2(x, y), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, small_font_size, caption_color)
	y += 3.0 + font_size
	draw_string(font, Vector2(x, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)

	if not is_complete:
		var bar := Rect2(x, y + 5.0, text_width, BAR_HEIGHT)
		draw_rect(bar, CockpitPalette.OUTLINE)
		draw_rect(Rect2(bar.position, Vector2(bar.size.x * scanner.get_progress(rock), bar.size.y)), CockpitPalette.YELLOW)


# --- Precision: tech readout


func _draw_precise(rock: Asteroid, bounds: Rect2, filter: Dictionary) -> void:
	var hidden: Array = filter.get("hidden", [])
	var min_value := float(filter.get("min_value", 0))
	var is_complete: bool = scanner.is_fully_scanned(rock)
	var ore_name := CellMaterials.get_material(rock.ore_type).display_name.to_upper()
	var lines: Array[String] = []
	var dim_lines: Array[String] = []

	var found := rock.get_revealed_ore_count()
	var stones := rock.get_gem_stones(true)
	var is_ore_shown := found > 0 and not hidden.has(rock.ore_type)
	var value: float = scanner.get_found_value(rock) if is_ore_shown else 0.0

	if is_ore_shown:
		lines.append(ore_name)
		lines.append("%d ORE CELLS FOUND" % found)
		lines.append("VALUE FOUND  %s CR" % _format_credits(scanner.get_found_value(rock)))

	# Each stone as seen so far: what it would sell for whole, once cut free. Twins are two stones.
	for stone in stones:
		if hidden.has(stone.x):
			continue

		value += CellMaterials.get_gem_value(stone.x, stone.y)
		lines.append("%s  %d CELLS" % [CellMaterials.get_gem_name(stone.x, stone.y).to_upper(), stone.y])
		lines.append("STONE VALUE  %s CR" % _format_credits(CellMaterials.get_gem_value(stone.x, stone.y)))

	# Not worth showing yet. Still scanning: there may be more to find.
	if value < min_value:
		lines.clear()

	var gas_found: Dictionary[int, float] = rock.get_revealed_gas()

	for gas in gas_found:
		lines.append("%s POCKET  %d U" % [CellMaterials.get_material(gas).display_name.to_upper(), floori(gas_found[gas])])

	var is_empty_rock := found == 0 and stones.is_empty() and gas_found.is_empty()

	# Still scanning, with nothing found or only finds below the lowest value: more may turn up.
	# Finds of hidden ores alone: nothing to say.
	if lines.is_empty() and not is_complete and (is_empty_rock or value > 0.0):
		lines.append("SCANNING...")
	elif lines.is_empty() and is_empty_rock and filter.get("show_empty", false):
		lines.append("NO ORE DETECTED")
		dim_lines.append("TRACES  " + ore_name)

	if lines.is_empty():
		_draw_brackets(bounds, Color(tech_color, HIDDEN_ALPHA), BRACKET_ARM)
		return

	_draw_brackets(bounds, tech_color, BRACKET_ARM)
	_draw_scan_line(bounds)

	var font := get_theme_default_font()
	var progress: float = scanner.get_progress(rock)
	var caption := "SCANNED %d%%" % roundi(progress * 100.0)
	var block := _measure_precise(font, lines, dim_lines, caption)
	var at := _place_text(bounds, block) + Vector2(0.0, small_font_size)
	_draw_tech_text(font, at, "SPECTRAL ANALYSIS", small_font_size, tech_dim_color)
	at.y += small_font_size + 6.0

	for line in lines:
		at.y += font_size - small_font_size
		_draw_tech_text(font, at, line, font_size, tech_color)
		at.y += small_font_size + 5.0

	for line in dim_lines:
		_draw_tech_text(font, at, line, small_font_size, tech_dim_color)
		at.y += small_font_size + 5.0

	_draw_tech_text(font, at, caption, small_font_size, tech_dim_color)
	var bar := Rect2(at.x, at.y + 4.0, 90.0, 4.0)
	draw_rect(bar, tech_dim_color, false, 1.0)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * progress, bar.size.y)), tech_color)


func _draw_brackets(bounds: Rect2, color: Color, arm: float) -> void:
	var corners := [bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)]
	var center := bounds.get_center()

	for corner: Vector2 in corners:
		var inward := Vector2(signf(center.x - corner.x), signf(center.y - corner.y)) * arm
		var points := PackedVector2Array([corner + Vector2(inward.x, 0.0), corner, corner + Vector2(0.0, inward.y)])
		draw_polyline(points, CockpitPalette.SHADOW, 4.0)
		draw_polyline(points, color, 2.0)


# A thin line going down over the rock, again and again, with a faint trail.
func _draw_scan_line(bounds: Rect2) -> void:
	var progress := fmod(_time, scan_line_period) / scan_line_period
	var y := bounds.position.y + bounds.size.y * progress

	for i in 4:
		var trail_y := y - i * 3.0

		if trail_y < bounds.position.y:
			break

		var color := tech_color
		color.a = 0.5 / (i + 1)
		draw_line(Vector2(bounds.position.x, trail_y), Vector2(bounds.end.x, trail_y), color, 1.0)


func _draw_tech_text(font: Font, at: Vector2, text: String, text_size: int, color: Color) -> void:
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, 4, CockpitPalette.SHADOW)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size, color)


# "12 480"
func _format_credits(amount: float) -> String:
	var digits := str(roundi(amount))
	var grouped := ""

	for i in digits.length():
		if i > 0 and (digits.length() - i) % 3 == 0:
			grouped += " "

		grouped += digits[i]

	return grouped


# --- Bounds


# Top-left corner (screen) for a block of text of `block_size` beside a rock whose screen box is
# `rock_bounds`. Right of the part of the rock that shows; left of it when the right side has no
# room; then pushed inside the screen (SCREEN_MARGIN). A rock wholly off screen: the edge nearest it.
func _place_text(rock_bounds: Rect2, block_size: Vector2) -> Vector2:
	var screen := get_viewport_rect().grow(-SCREEN_MARGIN)
	var shown := rock_bounds.intersection(screen)

	if shown.size == Vector2.ZERO:
		shown = Rect2(rock_bounds.get_center().clamp(screen.position, screen.end), Vector2.ZERO)

	var x := shown.end.x + TEXT_GAP

	if x + block_size.x > screen.end.x:
		x = shown.position.x - TEXT_GAP - block_size.x

	x = clampf(x, screen.position.x, maxf(screen.end.x - block_size.x, screen.position.x))
	var y := clampf(shown.position.y + _text_shift, screen.position.y, maxf(screen.end.y - block_size.y, screen.position.y))
	return Vector2(x, y)


# Width and height of the precision readout's block, as _draw_precise lays it out: the caption,
# the lines, the dim lines, then the progress caption and its bar.
func _measure_precise(font: Font, lines: Array[String], dim_lines: Array[String], caption: String) -> Vector2:
	var width := maxf(90.0, _get_text_width(font, "SPECTRAL ANALYSIS", small_font_size)) # 90: the bar
	width = maxf(width, _get_text_width(font, caption, small_font_size))

	for line in lines:
		width = maxf(width, _get_text_width(font, line, font_size))

	for line in dim_lines:
		width = maxf(width, _get_text_width(font, line, small_font_size))

	var height := small_font_size * 2.0 + 6.0 + lines.size() * (font_size + 5.0) + dim_lines.size() * (small_font_size + 5.0) + 8.0
	return Vector2(width + 2.0, height) # + the text outline


func _get_text_width(font: Font, text: String, text_size: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_size).x


# The rock's collision rectangles, merged into one box, then that box on screen.
func _get_screen_bounds(rock: Asteroid) -> Rect2:
	var rects := rock.get_collision_rects()

	if rects.is_empty():
		var point := get_viewport().get_canvas_transform() * rock.global_position
		return Rect2(point, Vector2.ZERO)

	var local := Rect2(rects[0])

	for rect in rects:
		local = local.merge(Rect2(rect))

	local = Rect2(local.position * rock.cell_size, local.size * rock.cell_size)

	var to_screen := get_viewport().get_canvas_transform() * rock.global_transform
	var corners := [
		local.position,
		Vector2(local.end.x, local.position.y),
		local.end,
		Vector2(local.position.x, local.end.y),
	]
	var bounds := Rect2(to_screen * local.position, Vector2.ZERO)

	for corner in corners:
		bounds = bounds.expand(to_screen * corner)

	return bounds

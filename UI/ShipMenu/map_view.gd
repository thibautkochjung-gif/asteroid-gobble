class_name MapView
extends Control

# The map drawing in the ship menu's Map tab (MapTab fills it in, then calls queue_redraw()).
# Everything is in the field's space (px), drawn at `zoom` map pixels per field pixel around
# `center`. Mouse wheel zooms on the cursor, any mouse button drags the map.
# Rocks: grey = nothing known; ore colour = ore seen (by eye or precision scan); ring cut in the
# colours of the guessed ores = possible ore (basic scan); hollow = scanned, no ore.
# With ores picked in `highlight`, rocks that have them get a white ring and everything else fades.

signal hovered(entry: FieldSurvey.Entry) # Null when the cursor leaves a rock

const MIN_ZOOM: float = 1.0 / 400.0 # ~400 km across a 1000 px map
const MAX_ZOOM: float = 0.5
const ZOOM_STEP: float = 1.25
const MIN_ROCK_PX: float = 1.5
const HIGHLIGHT_MIN_PX: float = 4.0 # Picked rocks never shrink below this, so they can be found zoomed out
const FADED_ALPHA: float = 0.22
const HOVER_RADIUS: float = 8.0 # px around the cursor

var chart: Array[FieldSurvey.Entry] = []
var highlight: Dictionary[int, bool] = {} # Ore ids picked in the tab
var ship_position := Vector2.ZERO
var ship_rotation: float = 0.0
var has_ship: bool = false
var drop_off := Vector2.ZERO
var has_drop_off: bool = false
var beacons: Array[Dictionary] = [] # { "position": Vector2, "name": String }
var mothership := Vector2.ZERO
var has_mothership: bool = false
var center := Vector2.ZERO # Field px at the middle of the map
var zoom: float = 0.05 # Map px per field px

var _dragging: bool = false
var _hover: FieldSurvey.Entry


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE


func to_map(field_point: Vector2) -> Vector2:
	return size * 0.5 + (field_point - center) * zoom


func to_field(map_point: Vector2) -> Vector2:
	return center + (map_point - size * 0.5) / zoom


# Frames `area` (field px) with a margin.
func frame(area: Rect2) -> void:
	center = area.get_center()
	var span := area.size.max(Vector2.ONE)
	var fit := size * 0.85 / span
	zoom = clampf(minf(fit.x, fit.y), MIN_ZOOM, MAX_ZOOM)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton

	if button != null:
		if button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_at(button.position, ZOOM_STEP)
		elif button.pressed and button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_at(button.position, 1.0 / ZOOM_STEP)
		elif button.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_dragging = button.pressed

		accept_event()
		return

	var motion := event as InputEventMouseMotion

	if motion == null:
		return

	if _dragging:
		center -= motion.relative / zoom
		queue_redraw()
	else:
		_update_hover(motion.position)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_dragging = false
		_set_hover(null)


func _zoom_at(map_point: Vector2, factor: float) -> void:
	var anchor := to_field(map_point)
	zoom = clampf(zoom * factor, MIN_ZOOM, MAX_ZOOM)
	center = anchor - (map_point - size * 0.5) / zoom # The point under the cursor stays put
	queue_redraw()


func _update_hover(map_point: Vector2) -> void:
	var best: FieldSurvey.Entry = null
	var best_distance := INF

	for entry in chart:
		var distance := to_map(entry.position).distance_to(map_point) - _get_rock_px(entry)

		if distance < HOVER_RADIUS and distance < best_distance:
			best = entry
			best_distance = distance

	_set_hover(best)


func _set_hover(entry: FieldSurvey.Entry) -> void:
	if entry == _hover:
		return

	_hover = entry
	hovered.emit(entry)
	queue_redraw()


# --- Drawing


func _draw() -> void:
	var style := MenuSkin.get_current()
	draw_rect(Rect2(Vector2.ZERO, size), style.track)
	_draw_grid(style)

	for entry in chart:
		_draw_rock(entry, style)

	if _hover != null:
		draw_arc(to_map(_hover.position), _get_rock_px(_hover) + 4.0, 0.0, TAU, 32, style.text, 1.0)

	if has_drop_off:
		_draw_drop_off(style)

	for beacon in beacons:
		_draw_beacon(beacon, style)

	if has_mothership:
		_draw_label_marker(to_map(mothership), "Mothership", style.warn)

	if has_ship:
		_draw_ship(style)

	_draw_scale_bar(style)
	draw_rect(Rect2(Vector2.ZERO, size), style.line, false, 1.0)


# Lines every 1, 10 or 100 km, whichever leaves them 40 px apart or more.
func _draw_grid(style: MenuSkin) -> void:
	var step := BeltSettings.PX_PER_KM

	while step * zoom < 40.0:
		step *= 10.0

	var top_left := to_field(Vector2.ZERO)
	var bottom_right := to_field(size)
	var color := Color(style.line, 0.35)
	var x := floorf(top_left.x / step) * step

	while x <= bottom_right.x:
		var at := to_map(Vector2(x, 0.0)).x
		draw_line(Vector2(at, 0.0), Vector2(at, size.y), color, 1.0)
		x += step

	var y := floorf(top_left.y / step) * step

	while y <= bottom_right.y:
		var at := to_map(Vector2(0.0, y)).y
		draw_line(Vector2(0.0, at), Vector2(size.x, at), color, 1.0)
		y += step


func _get_rock_px(entry: FieldSurvey.Entry) -> float:
	var px := maxf(entry.radius * zoom, MIN_ROCK_PX)

	if _is_picked(entry):
		px = maxf(px, HIGHLIGHT_MIN_PX)

	return px


func _is_picked(entry: FieldSurvey.Entry) -> bool:
	return not highlight.is_empty() and entry.has_any(highlight, true)


func _draw_rock(entry: FieldSurvey.Entry, style: MenuSkin) -> void:
	var at := to_map(entry.position)
	var px := _get_rock_px(entry)

	if at.x < -px or at.y < -px or at.x > size.x + px or at.y > size.y + px:
		return

	var alpha := 1.0

	if not highlight.is_empty() and not _is_picked(entry):
		alpha = FADED_ALPHA

	match entry.ore_state:
		FieldSurvey.OreState.KNOWN:
			draw_circle(at, px, Color(CellMaterials.get_material(entry.ore_type).color, alpha))
		FieldSurvey.OreState.POSSIBLE:
			draw_circle(at, px, Color(style.dim, 0.5 * alpha))
			_draw_guess_ring(at, px + 1.5, entry.guesses, alpha)
		FieldSurvey.OreState.NONE:
			draw_arc(at, px, 0.0, TAU, 24, Color(style.dim, 0.7 * alpha), 1.0)
		FieldSurvey.OreState.SIGNAL:
			draw_circle(at, px, Color(style.dim, 0.6 * alpha))
			_draw_dashed_ring(at, px + 2.0, Color(style.warn, alpha))
		_:
			draw_circle(at, px, Color(style.dim, 0.6 * alpha))

	if _is_picked(entry):
		var ring := px + 3.0

		if entry.ore_state == FieldSurvey.OreState.POSSIBLE:
			_draw_dashed_ring(at, ring + 1.5, style.text)
		else:
			draw_arc(at, ring, 0.0, TAU, 32, style.text, 1.5)


# One arc per guessed ore, in its colour: "one of these".
func _draw_guess_ring(at: Vector2, radius: float, guesses: Array[int], alpha: float) -> void:
	if guesses.is_empty():
		return

	var share := TAU / guesses.size()
	var gap := 0.35 if guesses.size() > 1 else 0.0

	for i in guesses.size():
		var color := Color(CellMaterials.get_material(guesses[i]).color, alpha)
		draw_arc(at, radius, i * share + gap * 0.5, (i + 1) * share - gap * 0.5, 12, color, 2.0)


func _draw_dashed_ring(at: Vector2, radius: float, color: Color) -> void:
	var dashes := 12
	var share := TAU / dashes

	for i in dashes:
		draw_arc(at, radius, i * share, i * share + share * 0.5, 4, color, 1.5)


func _draw_ship(style: MenuSkin) -> void:
	var at := to_map(ship_position)
	var forward := Vector2.from_angle(ship_rotation) # The nose is +x, as in HudRadar
	var side := forward.orthogonal()
	var points := PackedVector2Array([at + forward * 9.0, at - forward * 6.0 + side * 6.0, at - forward * 3.0, at - forward * 6.0 - side * 6.0])
	draw_colored_polygon(points, style.accent)
	_draw_text(at + Vector2(10.0, -8.0), "You", style.accent)


func _draw_drop_off(style: MenuSkin) -> void:
	var at := to_map(drop_off)
	var arm := 5.0
	draw_line(at + Vector2(-arm, -arm), at + Vector2(arm, arm), style.warn, 2.0)
	draw_line(at + Vector2(-arm, arm), at + Vector2(arm, -arm), style.warn, 2.0)
	_draw_text(at + Vector2(8.0, -6.0), "Drop-off", style.warn)


func _draw_beacon(beacon: Dictionary, style: MenuSkin) -> void:
	var at := to_map(beacon["position"])
	var points := PackedVector2Array([at + Vector2(0.0, -6.0), at + Vector2(5.0, 0.0), at + Vector2(0.0, 6.0), at + Vector2(-5.0, 0.0)])
	draw_colored_polygon(points, style.accent)
	_draw_text(at + Vector2(8.0, -6.0), beacon["name"], style.accent)


func _draw_label_marker(at: Vector2, words: String, color: Color) -> void:
	draw_rect(Rect2(at - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), color, false, 2.0)
	_draw_text(at + Vector2(8.0, -6.0), words, color)


func _draw_scale_bar(style: MenuSkin) -> void:
	var km := 0.1

	while km * BeltSettings.PX_PER_KM * zoom < 60.0:
		km = _next_nice(km)

	var length := km * BeltSettings.PX_PER_KM * zoom
	var start := Vector2(12.0, size.y - 14.0)
	var words := "%d m" % roundi(km * 1000.0) if km < 1.0 else "%d km" % roundi(km)
	draw_line(start, start + Vector2(length, 0.0), style.text, 2.0)
	draw_line(start + Vector2(0.0, -4.0), start + Vector2(0.0, 2.0), style.text, 2.0)
	draw_line(start + Vector2(length, -4.0), start + Vector2(length, 2.0), style.text, 2.0)
	_draw_text(start + Vector2(length + 6.0, 4.0), words, style.text)


# 1, 2, 5, 10, 20, 50...
func _next_nice(value: float) -> float:
	var power := pow(10.0, floorf(log(value) / log(10.0) + 0.0001))
	var lead := roundf(value / power)

	if lead < 2.0:
		return 2.0 * power

	if lead < 5.0:
		return 5.0 * power

	return 10.0 * power


func _draw_text(at: Vector2, words: String, color: Color) -> void:
	var font := get_theme_default_font()
	var font_size := 11
	# A dark edge keeps labels readable over rocks
	draw_string_outline(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 3, Color(0.0, 0.0, 0.0, 0.8))
	draw_string(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)

class_name OfficeScreen
extends Control

# The captain's office, opened from the station map: a room on the rim deck, seen in isometric
# pixel art with its neighbours dimmed around it (Hub/Art/Office, made by _tools/office_art).
# Four things in the room open the office panel (OfficePanel) on their tab: the wall chart
# (cartography), the terminal (newsletter), the capsule tube (prospectors' tips) and the safe
# (credit). Callout tags name them, like on the station map. The field notes have no object in the
# room yet: their tag stands alone, under the safe's.
#
# Small things move so the room feels lived in: ships pass the window, the ceiling strip flickers
# now and then, a scan line sweeps the wall chart and its pins blink, and a capsule drops down the
# tube from time to time. They're drawn in stage px from points saved with the art (office.json):
# the window and the chart are flat on their walls, given as an origin and the ends of two axes.
#
# office.png is wider than the stage (padding on both sides, see _tools/office_art/office.py) and
# centred on it, so a window wider than 16:9 shows more of the station rather than bars. The other
# layers are stage-sized.
#
# Layers, back to front: the space behind the window and the ships passing it, the room (its window
# glass is transparent), the strip's flicker, the chart and tube animations, hover highlights,
# click areas, callouts.

signal closed
signal service_opened(tab: OfficePanel.Tab)

const STAGE_SIZE := HubStyle.STAGE_SIZE
const ART_SCALE: float = 2.0 # Stage px per image pixel
const ART_PATH: String = "res://Hub/Art/Office/"
const SERVICES: Array[StringName] = [&"charts", &"newsletter", &"leads", &"credit"]
const TABS := { &"charts": OfficePanel.Tab.CHARTS, &"newsletter": OfficePanel.Tab.NEWSLETTER, &"leads": OfficePanel.Tab.LEADS, &"credit": OfficePanel.Tab.CREDIT }
const NAMES := { &"charts": "CARTOGRAPHY", &"newsletter": "MARKET NEWSLETTER", &"leads": "PROSPECTOR TIPS", &"credit": "CREDIT" }
const TAGS := {
	&"charts": Rect2(930, 96, 326, 58),
	&"newsletter": Rect2(470, 640, 360, 58),
	&"leads": Rect2(980, 300, 276, 58),
	&"credit": Rect2(24, 470, 330, 58),
}

const NOTES_TAG := Rect2(24, 548, 330, 58)

const BACKDROP_COLOR := Color8(7, 6, 11) # The darkest colour of the art, along its edges
const SHIP_COUNT: int = 3
const SWEEP_PERIOD: float = 7.0 # s for the chart's scan line to cross the chart
const CAPSULE_FALL_TIME: float = 1.1 # s

var _pixel_material: Material
var _meta: Dictionary = {}
var _ui: Dictionary[StringName, Dictionary] = {} # Service -> { highlight, title, status, lines }
var _hovered: StringName = &""
var _time: float = 0.0
var _ships: Array[Dictionary] = [] # { u, v, speed, length, color }
var _strip: TextureRect
var _flicker_left: float = 0.0 # s of flickering left
var _flicker_wait: float = 3.0 # s to the next bout
var _capsule_time: float = -1.0 # s since the capsule left the top. < 0: none falling
var _capsule_wait: float = 5.0
var _bin_blink: float = 0.0 # s of bin light blinking left
var _sky_fx: Control
var _room_fx: Control
var _rng := RandomNumberGenerator.new()
var _notes_status: Label


func _init(pixel_material: Material) -> void:
	_pixel_material = pixel_material
	size = STAGE_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rng.randomize()


func _ready() -> void:
	_meta = JSON.parse_string(FileAccess.get_file_as_string(ART_PATH + "office.json"))

	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP_COLOR
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Covers the whole screen, even past the art's padding (wider than about 2.7:1)
	backdrop.position = Vector2(-2000.0, -2000.0)
	backdrop.size = STAGE_SIZE + Vector2(4000.0, 4000.0)
	add_child(backdrop)

	add_child(_art("office_window.png"))
	_sky_fx = _fx_layer(_draw_sky)
	add_child(_art("office.png"))
	_strip = _art("office_strip.png")
	_strip.modulate.a = 0.0
	add_child(_strip)
	_room_fx = _fx_layer(_draw_room)

	for i in SHIP_COUNT:
		_ships.append(_new_ship(_rng.randf()))

	_build_services()
	_build_notes_tag()
	_build_back_button()
	GameState.credits_changed.connect(refresh)
	GameState.office_changed.connect(refresh)
	GameState.storage_changed.connect(refresh)
	refresh()


func _process(delta: float) -> void:
	_time += delta
	_update_ships(delta)
	_update_flicker(delta)
	_update_capsule(delta)
	_sky_fx.queue_redraw()
	_room_fx.queue_redraw()


func close() -> void:
	closed.emit()
	queue_free()


func refresh() -> void:
	var next_chart := GameState.chart_level + 1

	if next_chart < GameState.ECONOMY.chart_prices.size():
		_set_status(&"charts", "%s · next: %s" % [_chart_short_name(GameState.chart_level), _chart_short_name(next_chart)])
	else:
		_set_status(&"charts", "%s · fully upgraded" % _chart_short_name(GameState.chart_level))

	var tier := GameState.newsletter.tier

	if tier == 0:
		_set_status(&"newsletter", "The Belt Ledger · not subscribed")
	else:
		var issue_text := "this issue ready" if GameState.has_newsletter_issue() else "next issue after your run"
		_set_status(&"newsletter", "The Belt Ledger, %s · %s" % [Newsletter.TIER_NAMES[tier], issue_text])

	var offers := GameState.prospecting.offers
	var owned := GameState.prospecting.owned.size()
	var cheapest := -1

	for lead in offers:
		cheapest = lead.price if cheapest < 0 else mini(cheapest, lead.price)

	var leads_text := "%d tip%s for sale · from %s" % [offers.size(), "s" if offers.size() != 1 else "", HubStyle.format_credits(cheapest)] if cheapest >= 0 else "No tips today"

	if owned > 0:
		leads_text += " · %d bought" % owned

	_set_status(&"leads", leads_text)

	if GameState.debt > 0:
		_set_status(&"credit", "Debt %s · +%s at next undock" % [HubStyle.format_credits(GameState.debt), HubStyle.format_credits(GameState.get_interest())], HubStyle.BAD)
	else:
		_set_status(&"credit", "No debt · %s available" % HubStyle.format_credits(GameState.get_available_credit()))

	var open := 0
	var total := 0

	for ore_id in CellMaterials.TRADED:
		open += OreTraits.count_unlocked(ore_id, GameState.get_sold(ore_id))
		total += OreTraits.get_notes(ore_id).size()

	_notes_status.text = "%d of %d notes learned" % [open, total]


func _chart_short_name(level: int) -> String:
	return "Mk %s" % ["I", "II", "III", "IV"][level]


func _set_status(id: StringName, text: String, color: Color = HubStyle.TEXT) -> void:
	_ui[id].status.text = text
	_ui[id].status.add_theme_color_override(&"font_color", color)


# --- Building


func _art(file: String) -> TextureRect:
	var texture: Texture2D = load(ART_PATH + file)
	var rect := TextureRect.new()
	rect.texture = texture
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.size = texture.get_size() * ART_SCALE
	rect.position.x = (STAGE_SIZE.x - rect.size.x) * 0.5 # Centred: only office.png is wider than the stage
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rect.material = _pixel_material
	return rect


func _fx_layer(draw_function: Callable) -> Control:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.size = STAGE_SIZE
	layer.draw.connect(draw_function)
	add_child(layer)
	return layer


# Highlights, click areas and callout tags, one set per service. Same look as the station map.
func _build_services() -> void:
	var highlights := Control.new()
	highlights.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(highlights)
	var areas := Control.new()
	areas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	areas.size = STAGE_SIZE
	add_child(areas)
	var callouts := Control.new()
	callouts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(callouts)

	for id in SERVICES:
		var highlight := _art("office_highlight_%s.png" % id)
		highlight.visible = false
		highlights.add_child(highlight)

		var area := HubArea.new()
		area.setup(id, load(ART_PATH + "office_area_%s.png" % id), STAGE_SIZE, ART_SCALE)
		area.entered.connect(_on_hover)
		area.exited.connect(_on_unhover)
		area.pressed.connect(_on_pressed)
		areas.add_child(area)

		var tag_rect: Rect2 = TAGS[id]
		var anchor := _point(_meta.anchors[String(id)])
		var line := Line2D.new()
		line.width = 2.0
		line.default_color = HubStyle.GOOD
		var edge := Vector2(tag_rect.position.x if anchor.x < tag_rect.position.x else tag_rect.end.x, tag_rect.position.y + 22.0)

		if anchor.x > tag_rect.position.x and anchor.x < tag_rect.end.x:
			edge = Vector2(anchor.x, tag_rect.position.y if anchor.y < tag_rect.position.y else tag_rect.end.y)

		var elbow := Vector2(anchor.x, edge.y) if absf(anchor.y - edge.y) > 40.0 else Vector2((anchor.x + edge.x) * 0.5, edge.y)
		line.points = PackedVector2Array([anchor, elbow, edge])
		callouts.add_child(line)

		var marker := Line2D.new()
		marker.width = 2.0
		marker.default_color = HubStyle.GOOD
		marker.closed = true
		marker.points = PackedVector2Array([anchor + Vector2(-4, -4), anchor + Vector2(4, -4), anchor + Vector2(4, 4), anchor + Vector2(-4, 4)])
		callouts.add_child(marker)

		var tag := Button.new()
		tag.position = tag_rect.position
		tag.size = tag_rect.size
		tag.add_theme_stylebox_override(&"normal", HubStyle.box(HubStyle.TAG_BG, HubStyle.GOOD, 2, 6))
		tag.add_theme_stylebox_override(&"hover", HubStyle.box(HubStyle.TAG_BG, HubStyle.ACCENT, 2, 6))
		tag.add_theme_stylebox_override(&"pressed", HubStyle.box(HubStyle.TAG_BG, HubStyle.ACCENT, 2, 6))
		tag.add_theme_stylebox_override(&"focus", HubStyle.box(Color.TRANSPARENT, HubStyle.ACCENT, 2, 6))
		tag.mouse_entered.connect(_on_hover.bind(id))
		tag.mouse_exited.connect(_on_unhover.bind(id))
		tag.pressed.connect(_on_pressed.bind(id))
		callouts.add_child(tag)

		var text := VBoxContainer.new()
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.position = Vector2(12.0, 5.0)
		text.add_theme_constant_override(&"separation", 0)
		tag.add_child(text)
		var title := HubStyle.strong(NAMES[id], HubStyle.HEADING_SIZE, HubStyle.GOOD)
		text.add_child(title)
		var status := HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.TEXT)
		text.add_child(status)

		_ui[id] = { "highlight": highlight, "title": title, "status": status, "lines": [line, marker] }


func _build_notes_tag() -> void:
	var tag := Button.new()
	tag.position = NOTES_TAG.position
	tag.size = NOTES_TAG.size
	tag.add_theme_stylebox_override(&"normal", HubStyle.box(HubStyle.TAG_BG, HubStyle.GOOD, 2, 6))
	tag.add_theme_stylebox_override(&"hover", HubStyle.box(HubStyle.TAG_BG, HubStyle.ACCENT, 2, 6))
	tag.add_theme_stylebox_override(&"pressed", HubStyle.box(HubStyle.TAG_BG, HubStyle.ACCENT, 2, 6))
	tag.add_theme_stylebox_override(&"focus", HubStyle.box(Color.TRANSPARENT, HubStyle.ACCENT, 2, 6))
	tag.pressed.connect(func() -> void: service_opened.emit(OfficePanel.Tab.NOTES))
	add_child(tag)

	var text := VBoxContainer.new()
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text.position = Vector2(12.0, 5.0)
	text.add_theme_constant_override(&"separation", 0)
	tag.add_child(text)
	var title := HubStyle.strong("FIELD NOTES", HubStyle.HEADING_SIZE, HubStyle.GOOD)
	text.add_child(title)
	_notes_status = HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.TEXT)
	text.add_child(_notes_status)
	tag.mouse_entered.connect(func() -> void: title.add_theme_color_override(&"font_color", HubStyle.ACCENT))
	tag.mouse_exited.connect(func() -> void: title.add_theme_color_override(&"font_color", HubStyle.GOOD))


func _build_back_button() -> void:
	var back := HubStyle.button("◂  Station map", HubStyle.BUTTON_SIZE)
	back.position = Vector2(24.0, 92.0)
	back.size = Vector2(180.0, 38.0)
	back.tooltip_text = "Back to the station map (Esc)"
	back.pressed.connect(close)
	add_child(back)


# --- Hover and clicks


func _on_hover(id: StringName) -> void:
	_hovered = id
	_update_highlights()


func _on_unhover(id: StringName) -> void:
	if _hovered == id:
		_hovered = &""

	_update_highlights()


func _update_highlights() -> void:
	for id in _ui:
		var is_lit := id == _hovered
		var color := HubStyle.ACCENT if is_lit else HubStyle.GOOD
		_ui[id].highlight.visible = is_lit
		_ui[id].title.add_theme_color_override(&"font_color", color)

		for line in _ui[id].lines:
			(line as Line2D).default_color = color


func _on_pressed(id: StringName) -> void:
	service_opened.emit(TABS[id])


# --- Animation


func _new_ship(start_u: float) -> Dictionary:
	var colors: Array[Color] = [CockpitPalette.STEEL, CockpitPalette.PRIMER, CockpitPalette.READY, CockpitPalette.CREAM, CockpitPalette.YELLOW]
	var going_right := _rng.randf() < 0.5
	return {
		"u": start_u,
		"v": _rng.randf_range(0.15, 0.75),
		"speed": _rng.randf_range(0.02, 0.06) * (1.0 if going_right else -1.0),
		"length": _rng.randf_range(0.03, 0.09),
		"color": colors[_rng.randi() % colors.size()],
		"wait": 0.0,
	}


func _update_ships(delta: float) -> void:
	for i in _ships.size():
		var ship := _ships[i]

		if ship.wait > 0.0:
			ship.wait -= delta
			continue

		ship.u += ship.speed * delta

		if ship.u > 1.2 or ship.u < -0.2:
			var fresh := _new_ship(0.0)
			fresh.u = -0.15 if fresh.speed > 0.0 else 1.15
			fresh.wait = _rng.randf_range(2.0, 9.0)
			_ships[i] = fresh


# Bouts of a few quick flickers, a few seconds apart.
func _update_flicker(delta: float) -> void:
	if _flicker_left > 0.0:
		_flicker_left -= delta
		_strip.modulate.a = 0.85 if fmod(_time * 13.0, 1.0) < 0.45 and _rng.randf() < 0.9 else 0.0

		if _flicker_left <= 0.0:
			_strip.modulate.a = 0.0
			_flicker_wait = _rng.randf_range(4.0, 11.0)

		return

	_flicker_wait -= delta

	if _flicker_wait <= 0.0:
		_flicker_left = _rng.randf_range(0.25, 0.8)


func _update_capsule(delta: float) -> void:
	_bin_blink = maxf(_bin_blink - delta, 0.0)

	if _capsule_time >= 0.0:
		_capsule_time += delta

		if _capsule_time >= CAPSULE_FALL_TIME:
			_capsule_time = -1.0
			_bin_blink = 1.5
			_capsule_wait = _rng.randf_range(8.0, 16.0)

		return

	_capsule_wait -= delta

	if _capsule_wait <= 0.0:
		_capsule_time = 0.0


# Ships passing behind the window glass, flat in the window's plane.
func _draw_sky() -> void:
	var frame: Array = _meta.window

	for ship in _ships:
		if ship.wait > 0.0:
			continue

		var u0: float = ship.u
		var u1: float = ship.u + ship.length
		var v: float = ship.v
		var h := 0.025
		var hull := PackedVector2Array([_on(frame, u0, v - h), _on(frame, u1, v - h), _on(frame, u1, v + h), _on(frame, u0, v + h)])
		_sky_fx.draw_colored_polygon(hull, ship.color)
		var engine_u := u0 - 0.01 if ship.speed > 0.0 else u1 + 0.01
		_sky_fx.draw_rect(Rect2(_snap(_on(frame, engine_u, v)) - Vector2(2, 2), Vector2(4, 4)), CockpitPalette.YELLOW_LIT)


# The chart's scan line and pins, and the capsule in the tube.
func _draw_room() -> void:
	var chart: Array = _meta.chart
	var sweep := fmod(_time / SWEEP_PERIOD, 1.0)

	for k in 6:
		var u := sweep - k * 0.012

		if u < 0.0:
			continue

		_room_fx.draw_line(_on(chart, u, 0.03), _on(chart, u, 0.97), Color(CockpitPalette.SCOPE, 0.5 - k * 0.08), 2.0)

	for i in _meta.pins.size():
		var pin := _point(_meta.pins[i])
		var lit := fmod(_time + i * 0.7, 1.6) < 0.8
		_room_fx.draw_rect(Rect2(_snap(pin) - Vector2(2, 2), Vector2(4, 4)), CockpitPalette.ALARM if lit else CockpitPalette.RUST)

	# A ping ring from the first pin, flat on the chart.
	var ping := fmod(_time / 2.4, 1.0)
	var centre := _chart_uv(_point(_meta.pins[0]))
	var ring := PackedVector2Array()

	for k in 25:
		var angle := TAU * k / 24.0
		ring.append(_on(chart, centre.x + cos(angle) * ping * 0.12, centre.y + sin(angle) * ping * 0.2))

	_room_fx.draw_polyline(ring, Color(CockpitPalette.SCOPE, 0.7 * (1.0 - ping)), 2.0)

	var tube: Array = _meta.tube
	var top := _point(tube[0])
	var bottom := _point(tube[1])

	if _capsule_time >= 0.0:
		var t := _capsule_time / CAPSULE_FALL_TIME
		var at := _snap(top.lerp(bottom, t * t))
		_room_fx.draw_rect(Rect2(at - Vector2(3, 4), Vector2(6, 8)), CockpitPalette.ALARM)

	if _bin_blink > 0.0 and fmod(_bin_blink, 0.5) < 0.25:
		_room_fx.draw_rect(Rect2(_snap(_point(_meta.bin_light)) - Vector2(3, 2), Vector2(6, 4)), CockpitPalette.SCOPE)


# --- Geometry helpers


func _point(value: Array) -> Vector2:
	return Vector2(value[0], value[1])


# A point of a flat frame (origin, end of the u axis, end of the v axis), at (u, v) from 0 to 1.
func _on(frame: Array, u: float, v: float) -> Vector2:
	var origin := _point(frame[0])
	return origin + (_point(frame[1]) - origin) * u + (_point(frame[2]) - origin) * v


# Where a stage point sits on the chart, as (u, v).
func _chart_uv(point: Vector2) -> Vector2:
	var chart: Array = _meta.chart
	var origin := _point(chart[0])
	var axis_u := _point(chart[1]) - origin
	var axis_v := _point(chart[2]) - origin
	var basis := Transform2D(axis_u, axis_v, origin)
	return basis.affine_inverse() * point


# On the art's 2 px grid.
func _snap(point: Vector2) -> Vector2:
	return (point / ART_SCALE).floor() * ART_SCALE

extends Control

# The station screen: Union Ring Four, seen from above. Each service is a part of the station the
# player hovers and clicks: the exchange (market), the repair hangar (mechanic), the drydock (ship
# yard), the guild tower, the captain's office next to Berth 6, the fabrication deck (factories) and
# the hub at the centre (undock).
# Callout tags name each one and show something useful.
# The office opens a screen of its own over the map (OfficeScreen), whose objects open the office
# panel (OfficePanel).
#
# The ring spins for gravity, but it's drawn still: the sky, the traffic and the hub at the centre
# (which doesn't spin, so ships can dock at its axis) turn around it instead.
# Everything is laid out on a 1280x720 stage, scaled to fit the window. The stage doesn't clip: when
# the window isn't 16:9, the sky and the traffic carry on past its edges instead of black bars
# (the sky is big enough for windows up to about 3.7:1). The station art is drawn at
# one image pixel per stage pixel, the sky at two (Hub/Art, made by _tools/station_art: regenerate
# rather than paint over). The art goes through smooth_pixels.gdshader, so its pixels stay even
# whatever the window size.
#
# When a sale unlocks field notes (OreTraits), a notice at the top of the screen says so, with a
# button to read them in the office.
#
# Onboarding (HubGuide): one callout pulses at a time, toward the area a new player needs next, and
# each panel shows a short card the first time it opens. After the shakedown run, the report is
# followed by the repossession notice (RepoPanel).
#
# Debug builds: F9 gives 10,000 cr, F10 starts a new game.
#
# Backdrop mode (is_backdrop, set before it enters the tree): the main menu shows the station
# behind its buttons. Only the station is built, turning and lit: no areas, callouts, header or
# panels, no input. backdrop_center_x and backdrop_zoom move it aside to make room for the menu.

const STAGE_SIZE := HubStyle.STAGE_SIZE
const SKY_SCALE: float = 2.0 # Stage px per sky image pixel. The station art is 1:1
const CENTER := Vector2(640.0, 360.0)
const TRAFFIC_OUTER_RADIUS: float = 1350.0 # px from the centre. Traffic reaches this far, for wide windows
const SPIN_PERIOD: float = 240.0 # s per turn. A real ring this size turns in about a minute: slowed so the screen stays calm
const PANEL_POSITION := Vector2(816.0, 70.0)
const NOTICE_WIDTH: float = 440.0
const NOTICE_TIME: float = 8.0 # s on screen before it fades
const PULSE_SPEED: float = 4.0 # rad/s of the pointed-at callout's glow (HubGuide)

const SKY_TEXTURE: Texture2D = preload("res://Hub/Art/sky.png")
const HUB_CORE_TEXTURE: Texture2D = preload("res://Hub/Art/hub_core.png")
const SMOOTH_PIXELS: Shader = preload("res://Hub/smooth_pixels.gdshader")

# Lift cars run along the six spokes, between the hub collar and the ring. Slow on purpose.
const SPOKE_ANGLES: Array[float] = [30.0, 90.0, 150.0, 210.0, 270.0, 330.0]
const LIFT_NEAR: float = 72.0 # px from the centre
const LIFT_FAR: float = 196.0
const LIFT_TRAVEL_TIME: float = 38.0 # s one way
const LIFT_STOP_TIME: float = 10.0 # s at each end

# Nav lights on the rim and welding sparks in the drydock, in stage px.
const NAV_LIGHTS: Array[Vector2] = [
	Vector2(908, 412), Vector2(868, 510), Vector2(792, 586), Vector2(694, 628), Vector2(588, 628), Vector2(488, 588),
	Vector2(412, 512), Vector2(372, 414), Vector2(370, 308), Vector2(412, 208), Vector2(486, 132), Vector2(584, 92),
	Vector2(692, 90), Vector2(790, 132), Vector2(866, 206), Vector2(908, 304),
]
const SPARKS: Array[Vector2] = [Vector2(962, 346), Vector2(1004, 378), Vector2(944, 372), Vector2(1030, 352)]

# The clickable parts. `tag` is the callout's box, `anchor` the point it marks on the station.
const AREAS := {
	&"market": { "name": "COMMODITIES EXCHANGE", "tag": Rect2(24, 112, 330, 58), "anchor": Vector2(404, 247) },
	&"mechanic": { "name": "MECHANIC", "tag": Rect2(24, 600, 330, 58), "anchor": Vector2(423, 529) },
	&"shipyard": { "name": "SHIPYARD", "tag": Rect2(930, 470, 330, 58), "anchor": Vector2(954, 360) },
	&"guild": { "name": "MINING GUILD", "tag": Rect2(930, 96, 330, 58), "anchor": Vector2(803, 156) },
	&"undock": { "name": "UNDOCK", "tag": Rect2(880, 630, 330, 58), "anchor": Vector2(660, 380) },
	&"office": { "name": "CAPTAIN'S OFFICE", "tag": Rect2(1000, 220, 260, 58), "anchor": Vector2(858, 260) },
	&"factory": { "name": "FABRICATION DECK", "tag": Rect2(24, 400, 260, 58), "anchor": Vector2(352, 421) },
}

var _ui: Dictionary[StringName, Dictionary] = {} # Area id -> { highlight, tag, line, status }
var _hovered: StringName = &""
var _open_id: StringName = &""
var _panel: HubPanel
var _place_pending: bool = false
var _time: float = 0.0
var _lights: Array[ColorRect] = []
var _sparks: Array[ColorRect] = []
var _credits_label: Label
var _title_label: Label
var _subtitle_label: Label
var _office: OfficeScreen
var _scrim: ColorRect # Dims the station while a panel is open
var _pixel_material := ShaderMaterial.new()
var _notice: PanelContainer
var _guide: HubGuide

var is_backdrop: bool = false # Set before add_child: see "Backdrop mode" above
var backdrop_center_x: float = 0.5 # Share of the window's width where the ring's centre sits
var backdrop_zoom: float = 1.0 # Times the station's usual size

@onready var stage: Control = $Stage
@onready var spin: Control = $Stage/Spin
@onready var details: Control = $Stage/Details
@onready var highlights: Control = $Stage/Highlights
@onready var areas: Control = $Stage/Areas
@onready var callouts: Control = $Stage/Callouts
@onready var header: Control = $Stage/Header
@onready var panels: Control = $Stage/Panels
@onready var station: TextureRect = $Stage/Station


func _ready() -> void:
	theme = HubStyle.get_theme()
	_pixel_material.shader = SMOOTH_PIXELS

	# The hub's root samples textures with Nearest, for the station's pixel art. Text inherits that
	# too, and a glyph scaled with Nearest loses whole rows and columns of pixels: the bar of a "T",
	# the middle of a "2". Everything that's mostly text samples smoothly instead.
	for text_layer: Control in [callouts, header, panels]:
		text_layer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_build_scrim()
	_use_smooth_pixels(station)
	_fit_stage()
	get_viewport().size_changed.connect(_fit_stage)
	Settings.changed.connect(_on_setting_changed)

	_build_spin()
	_build_details()

	if is_backdrop:
		for part: Control in [highlights, areas, callouts, header, panels]:
			part.visible = false

		mouse_filter = Control.MOUSE_FILTER_IGNORE
		return

	_build_areas()
	_build_header()

	GameState.credits_changed.connect(_refresh_status)
	GameState.storage_changed.connect(_refresh_status)
	GameState.prices_changed.connect(_refresh_status)
	GameState.loadout_changed.connect(_refresh_status)
	GameState.guild_changed.connect(_refresh_status)
	GameState.office_changed.connect(_refresh_status)
	GameState.factories_changed.connect(_refresh_status)
	_refresh_status()

	_guide = HubGuide.new()
	_guide.hub = self
	add_child(_guide)

	if not GameState.last_report.is_empty():
		var report := GameState.last_report
		var report_panel := ReportPanel.new(report)
		_show_panel(&"report", report_panel)
		GameState.last_report = {}

		if report.has("repossessed"):
			report_panel.closed.connect(func() -> void: _show_panel.call_deferred(&"repo", RepoPanel.new(str(report.repossessed))))

	GameState.field_notes_unlocked.connect(_show_new_notes)
	_show_new_notes() # Notes from guild deliveries at the end of the run
	_check_demo_complete.call_deferred()


# The override is the hub's: the rest of the game uses the window's own oversampling.
func _exit_tree() -> void:
	get_viewport().oversampling_override = 0.0


func _process(delta: float) -> void:
	_time += delta
	spin.rotation += TAU / SPIN_PERIOD * delta

	for i in _lights.size():
		_lights[i].visible = fmod(_time + i * 0.37, 1.8) < 1.0

	for i in _sparks.size():
		_sparks[i].visible = fmod(_time * (1.0 + i * 0.13) + i * 0.4, 1.1) < 0.25

	_update_highlights()


func _unhandled_input(event: InputEvent) -> void:
	if is_backdrop:
		return

	if event.is_action_pressed(&"ui_cancel") and _panel != null:
		_panel.close_panel()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"ui_cancel") and _office != null:
		_office.close()
		get_viewport().set_input_as_handled()
		return

	var key := event as InputEventKey

	if not OS.is_debug_build() or key == null or not key.pressed or key.echo:
		return

	if key.keycode == KEY_F9:
		GameState.earn(10000)
		GameState.save_game()
		_refresh_status()
	elif key.keycode == KEY_F10:
		GameState.new_game()
		get_tree().reload_current_scene()


func _fit_stage() -> void:
	var view := get_viewport_rect().size
	var scale_factor := HubStyle.get_stage_scale(view)
	var shown_scale := scale_factor * backdrop_zoom if is_backdrop else scale_factor
	stage.scale = Vector2(shown_scale, shown_scale)
	stage.position = (view - STAGE_SIZE * shown_scale) * 0.5

	if is_backdrop:
		stage.position.x = view.x * backdrop_center_x - STAGE_SIZE.x * 0.5 * shown_scale

	# Fonts are rasterized for the window's stretch only, not for the stage's scale on top of it:
	# scaled afterwards, letters lose or double pixel columns and look thin in places. Telling the
	# viewport the real scale (screen px per stage px) rasterizes them at the size they're shown.
	# The UI size (Settings.ui_scale) doesn't change the station's size on screen (the stage fills the
	# window either way) but the header and the panels grow with it: their text is drawn bigger.
	var ui_scale := Settings.ui_scale
	HubStyle.sharpen_text(get_viewport(), scale_factor * ui_scale)

	# The header (station name, credits, debug hint) covers the whole screen rather than the stage,
	# so its parts sit in the screen's corners when the window isn't 16:9.
	header.position = -stage.position / scale_factor
	header.scale = Vector2(ui_scale, ui_scale)
	header.size = view / scale_factor / ui_scale

	if _scrim != null:
		_scrim.position = header.position
		_scrim.size = view / scale_factor


func _on_setting_changed(key: StringName) -> void:
	if key != &"ui_scale":
		return

	_fit_stage()

	if _panel != null:
		_queue_place_panel()


# --- Building the screen


# Over the station (and the office screen), under the header and the panels, whole screen (placed
# by _fit_stage). The map stays clickable through it: clicking another part of the station opens
# its panel instead.
func _build_scrim() -> void:
	_scrim = ColorRect.new()
	_scrim.color = HubStyle.SCRIM
	_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scrim.visible = false
	stage.add_child(_scrim)


# The sky, the traffic and the hub, on a pivot at the centre of the ring.
func _build_spin() -> void:
	var sky := _texture_rect(SKY_TEXTURE, SKY_SCALE)
	sky.position = -sky.size * 0.5
	spin.add_child(sky)

	# Two seeds: the inner ships stay where they were before the outer band was added.
	_add_traffic(1, 14, 330.0, 760.0)
	# Same density further out. Only seen on windows wider (or taller) than 16:9.
	var inner_area := 760.0 ** 2 - 330.0 ** 2
	var outer_area := TRAFFIC_OUTER_RADIUS ** 2 - 760.0 ** 2
	_add_traffic(2, roundi(14.0 * outer_area / inner_area), 760.0, TRAFFIC_OUTER_RADIUS)

	var hub_core := _texture_rect(HUB_CORE_TEXTURE)
	hub_core.position = -hub_core.size * 0.5
	spin.add_child(hub_core)

	# Departures: ships leaving the hub along three lanes.
	for i in 3:
		var lane := Control.new()
		lane.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lane.rotation = deg_to_rad(45.0 + i * 120.0)
		spin.add_child(lane)
		var ship := _ship_rect(CockpitPalette.READY if i % 2 == 0 else CockpitPalette.PRIMER, 10.0)
		lane.add_child(ship)
		ship.modulate.a = 0.0
		var tween := create_tween().set_loops()
		tween.tween_interval(i * 3.0)
		tween.tween_callback(func() -> void: ship.position.x = 70.0)
		tween.tween_property(ship, "modulate:a", 1.0, 0.6)
		tween.parallel().tween_property(ship, "position:x", 330.0, 9.0)
		tween.tween_property(ship, "modulate:a", 0.0, 0.5)
		tween.tween_interval(9.0 - i * 3.0)


# Ships drifting slowly back and forth, scattered between `min_radius` and `max_radius` (px from the centre).
func _add_traffic(seed_value: int, count: int, min_radius: float, max_radius: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	for i in count:
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var angle := rng.randf() * TAU
		holder.position = Vector2.from_angle(angle) * rng.randf_range(min_radius, max_radius)
		holder.rotation = rng.randf() * TAU
		spin.add_child(holder)
		var ship := _ship_rect([CockpitPalette.PRIMER, CockpitPalette.READY, CockpitPalette.STEEL, CockpitPalette.CREAM, CockpitPalette.RUST][rng.randi() % 5], [8.0, 10.0, 14.0, 22.0][rng.randi() % 4])
		holder.add_child(ship)
		var tween := create_tween().set_loops()
		tween.tween_property(ship, "position:x", 24.0, rng.randf_range(9.0, 20.0)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_property(ship, "position:x", -24.0, rng.randf_range(9.0, 20.0)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


# Nav lights, lift cars and sparks: they belong to the ring, so they don't turn.
func _build_details() -> void:
	for point in NAV_LIGHTS:
		var light := _square(point, 4.0, CockpitPalette.ALARM if _lights.size() % 2 else CockpitPalette.SCOPE)
		details.add_child(light)
		_lights.append(light)

	for point in SPARKS:
		var spark := _square(point, 4.0, Color.WHITE)
		details.add_child(spark)
		_sparks.append(spark)

	for i in SPOKE_ANGLES.size():
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.position = CENTER
		holder.rotation = deg_to_rad(SPOKE_ANGLES[i])
		details.add_child(holder)

		var car := ColorRect.new()
		car.mouse_filter = Control.MOUSE_FILTER_IGNORE
		car.color = CockpitPalette.YELLOW
		car.size = Vector2(10.0, 8.0)
		car.position = Vector2(lerpf(LIFT_NEAR, LIFT_FAR, float(i % 3) / 2.0), -4.0)
		holder.add_child(car)

		# Each car starts somewhere along its run, so they don't move in step.
		var tween := create_tween().set_loops()
		tween.tween_interval(i * 4.0)
		tween.tween_property(car, "position:x", LIFT_FAR, LIFT_TRAVEL_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_interval(LIFT_STOP_TIME)
		tween.tween_property(car, "position:x", LIFT_NEAR, LIFT_TRAVEL_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tween.tween_interval(LIFT_STOP_TIME)


func _build_areas() -> void:
	for id in AREAS:
		var data: Dictionary = AREAS[id]

		var highlight := _texture_rect(load("res://Hub/Art/highlight_%s.png" % id))
		highlight.visible = false
		highlights.add_child(highlight)

		var area := HubArea.new()
		area.setup(id, load("res://Hub/Art/area_%s.png" % id), STAGE_SIZE, 1.0)
		area.entered.connect(_on_hover)
		area.exited.connect(_on_unhover)
		area.pressed.connect(_open)
		areas.add_child(area)

		var tag_rect: Rect2 = data.tag
		var anchor: Vector2 = data.anchor
		var line := Line2D.new()
		line.width = 2.0
		line.default_color = HubStyle.GOOD
		var edge := Vector2(tag_rect.position.x if anchor.x < tag_rect.position.x else tag_rect.end.x, tag_rect.position.y + 22.0)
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
		var normal_box := HubStyle.box(HubStyle.TAG_BG, HubStyle.GOOD, 2, 6) # Its border glows when HubGuide points here
		tag.add_theme_stylebox_override(&"normal", normal_box)
		tag.add_theme_stylebox_override(&"hover", HubStyle.box(HubStyle.TAG_BG, HubStyle.ACCENT, 2, 6))
		tag.add_theme_stylebox_override(&"pressed", HubStyle.box(HubStyle.TAG_BG, HubStyle.ACCENT, 2, 6))
		tag.add_theme_stylebox_override(&"focus", HubStyle.box(Color.TRANSPARENT, HubStyle.ACCENT, 2, 6))
		tag.mouse_entered.connect(_on_hover.bind(id))
		tag.mouse_exited.connect(_on_unhover.bind(id))
		tag.pressed.connect(_open.bind(id))
		callouts.add_child(tag)

		var text := VBoxContainer.new()
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.position = Vector2(12.0, 5.0)
		text.add_theme_constant_override(&"separation", 0)
		tag.add_child(text)
		var title := HubStyle.strong(data.name, HubStyle.HEADING_SIZE, HubStyle.GOOD)
		text.add_child(title)
		var status := HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.TEXT)
		text.add_child(status)

		_ui[id] = { "highlight": highlight, "tag": tag, "lines": [line, marker], "title": title, "status": status, "normal_box": normal_box }


func _build_header() -> void:
	_title_label = HubStyle.strong("UNION RING FOUR", HubStyle.DISPLAY_SIZE, HubStyle.TEXT)
	_title_label.position = Vector2(24.0, 14.0)
	_title_label.add_theme_color_override(&"font_shadow_color", Color.BLACK)
	_title_label.add_theme_constant_override(&"shadow_offset_x", 3)
	_title_label.add_theme_constant_override(&"shadow_offset_y", 3)
	header.add_child(_title_label)

	_subtitle_label = HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.DIM)
	_subtitle_label.position = Vector2(26.0, 58.0)
	header.add_child(_subtitle_label)
	_set_header_place(false)

	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.TAG_BG, HubStyle.FAINT_LINE, 1, 8))
	plate.custom_minimum_size = Vector2(196.0, 0.0)
	header.add_child(plate)
	# Pinned to the top right corner of the screen
	plate.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	plate.offset_right = -24.0
	plate.offset_left = -24.0 - plate.custom_minimum_size.x
	plate.offset_top = 18.0
	_credits_label = HubStyle.strong("", HubStyle.HEADING_SIZE, HubStyle.GOOD)
	_credits_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	plate.add_child(_credits_label)

	if OS.is_debug_build():
		var hint := HubStyle.label("Debug: F9 +10,000 cr · F10 new game · F7 screen shape", HubStyle.SMALL_SIZE, HubStyle.DIM)
		header.add_child(hint)
		hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
		hint.offset_left = 26.0
		hint.offset_bottom = -12.0
		hint.offset_top = -12.0


# --- State


func _refresh_status() -> void:
	_credits_label.text = HubStyle.format_credits(GameState.credits)
	_credits_label.add_theme_color_override(&"font_color", HubStyle.BAD if GameState.credits < 0 else HubStyle.GOOD)

	var held := GameState.get_storage_value()
	var cobalt := CellMaterials.Id.COBALT
	var market_text := "Your bay: worth %s" % HubStyle.format_credits(held) if held > 0 else "Cobalt %.1f cr · gold %.1f cr" % [GameState.get_price(cobalt), GameState.get_price(CellMaterials.Id.GOLD)]
	var hull_text := "Hull %d%%" % roundi(GameState.hull_ratio * 100.0)

	if GameState.needs_repair():
		hull_text += ", repairs advised"
	elif not GameState.spares.is_empty():
		hull_text += " · spares in storage"

	_ui[&"market"].status.text = market_text
	_ui[&"mechanic"].status.text = hull_text
	_ui[&"mechanic"].status.add_theme_color_override(&"font_color", HubStyle.BAD if GameState.needs_repair() else HubStyle.TEXT)
	_ui[&"shipyard"].status.text = "%d ship%s · flying the %s" % [GameState.ships.size(), "s" if GameState.ships.size() > 1 else "", GameState.get_hull().display_name.trim_prefix("The ")]
	_ui[&"guild"].status.text = "%d/%d contracts · rank %s" % [GameState.guild.active.size(), Guild.MAX_ACTIVE, GuildPanel.ROMAN[GameState.get_guild_rank() - 1]]
	_ui[&"undock"].status.text = "Hub lift · mothership turns at %d km" % roundi(GameState.get_next_route().turnaround.x)
	_ui[&"office"].status.text = "Debt %s" % HubStyle.format_credits(GameState.debt) if GameState.debt > 0 else "Charts, newsletter, tips, credit, notes"
	_ui[&"office"].status.add_theme_color_override(&"font_color", HubStyle.BAD if GameState.debt > 0 else HubStyle.TEXT)
	_refresh_factory_status()


# Locked, a factory to lease, or how many factories are short of inputs for the next run.
func _refresh_factory_status() -> void:
	var status: Label = _ui[&"factory"].status
	var factories := GameState.factories
	var needed := GameState.ECONOMY.factory_rank
	var short := 0

	if not Edition.has_feature(Edition.Feature.FACTORIES):
		status.text = "Full game only"
		return

	for factory in factories.list:
		var recipe := factories.get_factory_recipe(factory)

		if recipe != null and Factories.get_missing_input(recipe, GameState.storage) >= 0:
			short += 1

	if GameState.get_guild_rank() < needed:
		status.text = "Opens at guild rank %s" % GuildPanel.ROMAN[needed - 1]
	elif factories.list.is_empty():
		status.text = "Lease a factory · %s" % HubStyle.format_credits(factories.get_next_lease_price())
	elif short > 0:
		status.text = "%d short of inputs" % short
	else:
		status.text = "%d factor%s ready" % [factories.list.size(), "y" if factories.list.size() == 1 else "ies"]

	status.add_theme_color_override(&"font_color", HubStyle.BAD if short > 0 else HubStyle.TEXT)


func _on_hover(id: StringName) -> void:
	_hovered = id
	_update_highlights()


func _on_unhover(id: StringName) -> void:
	if _hovered == id:
		_hovered = &""

	_update_highlights()


# Called every frame too: the callout HubGuide points at glows between green and amber.
func _update_highlights() -> void:
	var pulse := _guide.pulse if _guide != null else &""
	var glow := 0.5 + 0.5 * sin(_time * PULSE_SPEED)

	for id in _ui:
		var is_lit := id == _hovered or id == _open_id or id == &"office" and _office != null
		var color := HubStyle.ACCENT if is_lit else HubStyle.GOOD

		if id == pulse and not is_lit:
			color = HubStyle.GOOD.lerp(HubStyle.WARN, glow)

		(_ui[id].normal_box as StyleBoxFlat).border_color = color
		_ui[id].highlight.visible = is_lit
		_ui[id].title.add_theme_color_override(&"font_color", color)

		for line in _ui[id].lines:
			(line as Line2D).default_color = color


func _open(id: StringName) -> void:
	var title: String = AREAS[id].name
	Feedback.log_event("station_screen", title)

	match id:
		&"market":
			_show_panel(id, MarketPanel.new())
		&"undock":
			_show_panel(id, UndockPanel.new())
		&"mechanic":
			_show_panel(id, MechanicPanel.new())
		&"shipyard":
			_show_panel(id, ShipyardPanel.new())
		&"guild":
			_show_panel(id, GuildPanel.new())
		&"office":
			_open_office()
		&"factory":
			if Edition.has_feature(Edition.Feature.FACTORIES):
				_show_panel(id, FactoryPanel.new())
		_:
			_show_panel(id, ServicePanel.new(id, title))


# The office screen covers the station map until it's closed. Its objects open the office panel.
func _open_office() -> void:
	if _office != null:
		return

	_hovered = &""
	_office = OfficeScreen.new(_pixel_material)
	_office.closed.connect(_on_office_closed)
	_office.service_opened.connect(func(tab: OfficePanel.Tab) -> void: _show_panel(&"office", OfficePanel.new(tab)))
	stage.add_child(_office)
	stage.move_child(_office, header.get_index()) # Under the header (credits) and the panels
	_set_header_place(true)
	_update_highlights()


func _on_office_closed() -> void:
	_office = null
	_set_header_place(false)

	if _panel != null:
		_panel.close_panel()

	_update_highlights()


func _set_header_place(in_office: bool) -> void:
	_title_label.text = "CAPTAIN'S OFFICE" if in_office else "UNION RING FOUR"
	_subtitle_label.text = "Rim deck, outer hull side, next to Berth 6" if in_office else "Berth 6 · ring spin 1 rpm · 0.9 g on the rim"


func _show_panel(id: StringName, panel: HubPanel) -> void:
	if _panel != null:
		_panel.close_panel()

	_panel = panel
	_open_id = id
	stage.move_child(_scrim, header.get_index() - 1 if _scrim.get_index() < header.get_index() else header.get_index())
	_scrim.visible = true
	panel.closed.connect(_on_panel_closed.bind(panel))
	# A panel's size follows its content, so it's placed again whenever that changes.
	panel.minimum_size_changed.connect(_queue_place_panel)
	panel.modulate.a = 0.0 # Hidden until placed, so it doesn't flash in the corner for a frame
	panels.add_child(panel)
	_queue_place_panel()
	_update_highlights()
	_guide.on_panel_shown(id, panel)


# Placing waits for the end of the frame, once the containers have laid everything out: during
# the first pass the sizes are still wrong.
func _queue_place_panel() -> void:
	if _place_pending:
		return

	_place_pending = true
	_place_panel.call_deferred()


# Wide panels (the mechanic) sit in the middle of the stage, the others on the right. Sized to
# their content and always kept inside the stage (UiFit).
func _place_panel() -> void:
	_place_pending = false
	var panel := _panel

	if not is_instance_valid(panel):
		return

	# A Control grows to fit its content but never shrinks back on its own. Flow containers ask for
	# a lot of height while they're still narrow, during the first layout pass: without this the
	# panel keeps that height, with a big empty area at the bottom.
	# Shown at the UI size: as tall as the stage once scaled, then the body scrolls.
	var ui_scale := Settings.ui_scale
	panel.set_max_body_height(STAGE_SIZE.y / ui_scale - HubPanel.CHROME_HEIGHT)
	panel.reset_size()
	var shown := UiFit.shrink_to_fit(panel, STAGE_SIZE, ui_scale)
	var is_wide := panel.size.x > HubPanel.PANEL_WIDTH
	var wanted := Vector2((STAGE_SIZE.x - shown.x) * 0.5, PANEL_POSITION.y) if is_wide else PANEL_POSITION
	UiFit.place_inside(panel, Rect2(Vector2.ZERO, STAGE_SIZE), wanted)
	panel.modulate.a = 1.0


func _on_panel_closed(panel: HubPanel) -> void:
	if _panel != panel:
		return

	_panel = null
	_open_id = &""
	_scrim.visible = false
	_update_highlights()
	_refresh_status()
	_check_demo_complete.call_deferred() # The last hull or module of the demo was just bought


# --- Notices


# A one-off line from dispatch at the top of the screen (HubGuide), gone after a while.
func show_tip_notice(text: String) -> void:
	var notice := PanelContainer.new()
	notice.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.PANEL_BG, HubStyle.WARN, 1, 12))
	notice.custom_minimum_size = Vector2(NOTICE_WIDTH, 0.0)
	notice.position = Vector2((STAGE_SIZE.x - NOTICE_WIDTH) * 0.5, 18.0)
	notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(notice)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 4)
	notice.add_child(column)
	column.add_child(HubStyle.caption("Union dispatch", HubStyle.WARN))
	var line := HubStyle.label(text, HubStyle.BODY_SIZE, HubStyle.TEXT)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(line)

	var tween := notice.create_tween()
	tween.tween_interval(NOTICE_TIME)
	tween.tween_property(notice, "modulate:a", 0.0, 0.6)
	tween.tween_callback(notice.queue_free)


# --- Demo complete


# Once per save, with no other panel open: every hull and module of the demo has been owned.
func _check_demo_complete() -> void:
	if _panel != null or GameState.has_seen(GameState.DEMO_COMPLETE_ID) or not GameState.is_demo_complete():
		return

	GameState.mark_seen(GameState.DEMO_COMPLETE_ID)
	GameState.save_game()
	Feedback.log_event("demo_complete", "Every hull and module owned")
	_show_panel(&"demo_complete", DemoCompletePanel.new())


# --- Field notes notice


func _show_new_notes() -> void:
	var notes := GameState.take_new_notes()

	if notes.is_empty():
		return

	if _notice != null:
		_notice.queue_free()

	var last := notes[notes.size() - 1]
	var ore_material := CellMaterials.get_material(last.x)
	var note: Dictionary = OreTraits.get_notes(last.x)[last.y]

	_notice = PanelContainer.new()
	_notice.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.PANEL_BG, HubStyle.LINE, 1, 12))
	_notice.custom_minimum_size = Vector2(NOTICE_WIDTH, 0.0)
	_notice.position = Vector2((STAGE_SIZE.x - NOTICE_WIDTH) * 0.5, 18.0)
	stage.add_child(_notice)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 6)
	_notice.add_child(column)

	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 10)
	column.add_child(top)
	var swatch := HubStyle.swatch(ore_material.color, ore_material.is_gem)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(swatch)
	var caption := HubStyle.caption("New field note · %s" % ore_material.display_name, HubStyle.GOOD)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(caption)

	if notes.size() > 1:
		top.add_child(HubStyle.caption("+%d more" % (notes.size() - 1)))

	column.add_child(HubStyle.strong(note.title, HubStyle.SUBHEAD_SIZE))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 12)
	column.add_child(bottom)
	var hint := HubStyle.label("Read it in the captain's office.", HubStyle.SMALL_SIZE, HubStyle.DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(hint)
	var open := HubStyle.button("Open notes", HubStyle.COMPACT_BUTTON_SIZE)
	open.custom_minimum_size.x = 110.0
	open.pressed.connect(_open_notes.bind(last.x))
	bottom.add_child(open)

	var notice := _notice
	var tween := notice.create_tween()
	tween.tween_interval(NOTICE_TIME)
	tween.tween_property(notice, "modulate:a", 0.0, 0.6)
	tween.tween_callback(func() -> void:
		if _notice == notice:
			_notice = null

		notice.queue_free()
	)


func _open_notes(ore_id: int) -> void:
	if _notice != null:
		_notice.queue_free()
		_notice = null

	_open_office()
	var panel := OfficePanel.new(OfficePanel.Tab.NOTES)
	panel.notes_ore = ore_id
	_show_panel(&"office", panel)


# --- Helpers


# `scale_factor`: stage px per image pixel.
func _texture_rect(texture: Texture2D, scale_factor: float = 1.0) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.size = texture.get_size() * scale_factor
	_use_smooth_pixels(rect)
	return rect


func _use_smooth_pixels(item: CanvasItem) -> void:
	item.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	item.material = _pixel_material


func _square(center: Vector2, side: float, color: Color) -> ColorRect:
	var rect := ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.color = color
	rect.size = Vector2(side, side)
	rect.position = center - rect.size * 0.5
	return rect


# A distant ship: a hull, an outline and an engine glow behind it. Nose toward +x.
func _ship_rect(color: Color, length: float) -> Control:
	var ship := Control.new()
	ship.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var outline := _square(Vector2.ZERO, 1.0, CockpitPalette.OUTLINE)
	outline.size = Vector2(length + 4.0, 8.0)
	outline.position = Vector2(-2.0, -4.0)
	ship.add_child(outline)
	var hull := _square(Vector2.ZERO, 1.0, color)
	hull.size = Vector2(length, 4.0)
	hull.position = Vector2(0.0, -2.0)
	ship.add_child(hull)
	var glow := _square(Vector2(-4.0, 0.0), 2.0, CockpitPalette.YELLOW_LIT)
	glow.size = Vector2(3.0, 2.0)
	ship.add_child(glow)
	return ship

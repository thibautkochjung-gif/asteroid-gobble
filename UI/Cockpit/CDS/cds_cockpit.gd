class_name CdsCockpit
extends Cockpit

# The Ceres Defence Surplus cockpit: a gunner's sight. Red symbology, no panels, a dark red edge
# (CdsVignette). Every tape lies flat in one strip along the bottom of the screen, so the view
# above stays clear (CdsSight draws it all). CDS hulls are surplus warships: the magazine belt sits
# in the middle of the strip, and the speed tape marks where hits get heavy and where they kill.
# Damage control sits under the scope: the hull's integrity, then every part below full condition
# (thrusters, hardpoints, soft points, the doors), worst first.
# This script reads the ship every frame into `view`, a plain dictionary CdsSight draws.

@export var spin_range: float = 30.0 # °/s at each end of the spin tape. CDS hulls turn slowly

var view: Dictionary = {}

var _hard_key_texts: PackedStringArray = []
var _soft_key_texts: PackedStringArray = []
var _door_key_text: String = "?"

@onready var vignette: CdsVignette = %Vignette
@onready var radar: HudRadar = %Radar
@onready var sight: CdsSight = %Sight
@onready var terminal: RichTextLabel = %Terminal


func _build() -> void:
	radar.ship = ship
	rooms.sounding_pulse.connect(radar.show_pulse)


# --- Layout


# Covers the whole screen at the design scale: wide screens spread the blocks of the strip apart.
func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var fit := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)

	scale = Vector2(fit, fit)
	size = viewport_size / fit
	_base_position = Vector2.ZERO
	position = _base_position

	var radar_center := Vector2(CdsSight.RADAR_LEFT + CdsSight.RADAR_RADIUS, size.y * CdsSight.RADAR_HEIGHT)
	radar.size = Vector2.ONE * CdsSight.RADAR_RADIUS * 2.0
	radar.position = radar_center - radar.size / 2.0
	terminal.position = Vector2(size.x - terminal.size.x - 24.0, CdsSight.TOP)

	if _key_hints != null:
		_key_hints.position = _get_key_hints_rect().position


# Centred just above the strip.
func _get_key_hints_rect() -> Rect2:
	var width := 800.0
	var height := 48.0
	return Rect2((size.x - width) / 2.0, size.y - CdsSight.STRIP_HEIGHT - 16.0 - height, width, height)


# Under the radio log.
func get_contracts_position() -> Vector2:
	return Vector2(size.x - 24.0 - HudContracts.WIDTH, terminal.position.y + terminal.size.y + 12.0) * scale


# Between the top row (warnings, status) and the strip.
func get_free_view_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	var top := (CdsSight.TOP + CdsSight.WARNING_SIZE.y + 12.0) * scale.y
	var bottom := viewport_size.y - (CdsSight.STRIP_HEIGHT + 8.0) * scale.y
	return Rect2(0.0, top, viewport_size.x, bottom - top)


func get_contracts_style() -> Dictionary:
	return {
		"font": sight.heading_font,
		"title": "TASKING",
		"uppercase": true,
		"background": CdsPalette.SHADE,
		"strip": CdsPalette.RED,
		"title_color": CdsPalette.RED,
		"text": CdsPalette.RED,
		"done": CdsPalette.HOT,
	}


func _style_key_hints(hints: HudKeyHints) -> void:
	hints.font = sight.bold_font
	hints.key_color = CdsPalette.RED
	hints.key_lit_color = CdsPalette.HOT
	hints.key_ink = CdsPalette.INK
	hints.key_outline = Color.TRANSPARENT
	hints.title_color = CdsPalette.RED
	hints.text_color = CdsPalette.RED
	hints.shadow_color = Color.TRANSPARENT


# The sight flickers as a whole: the symbology, the radar and the log.
func _setup_disturbance() -> void:
	var lights: Array[CanvasItem] = []
	var screens: Array[CanvasItem] = [sight, radar, terminal]
	disturbance.setup(lights, screens)


func _show_key_texts(hard_keys: PackedStringArray, soft_keys: PackedStringArray, door_key: String) -> void:
	_hard_key_texts = hard_keys
	_soft_key_texts = soft_keys
	_door_key_text = door_key


# --- Readouts


func _update_display(_delta: float) -> void:
	view = _read_view()
	sight.view = view
	sight.queue_redraw()
	_update_terminal(terminal, "> ")
	radar.interference = disturbance.level


func _read_view() -> Dictionary:
	var lethal := ship_damage.lethal_speed / pixels_per_meter
	var fuel_ratio := _get_total_fuel_ratio()

	return {
		"speed": _get_speed(),
		"lethal_speed": lethal,
		"heavy_speed": lethal * sqrt(ship_damage.heavy_hit_share), # Where ShipDamage.get_speed_danger starts
		"overspeed_alert": _get_overspeed_alert(),
		"spin": _get_spin(),
		"spin_range": spin_range,
		"warnings": [
			{ "text": "IMPACT", "state": _get_impact_warning() },
			{ "text": "CARGO", "state": _get_cargo_warning() },
			{ "text": "LOW FUEL", "state": _get_low_fuel_warning() },
		],
		"status": _read_status(),
		"radar_range": "%.1f km" % (radar.world_range / pixels_per_meter / 1000.0),
		"magazine_capacity": hardpoints.get_magazine_capacity(),
		"magazine_loaded": hardpoints.get_loaded_ammo(),
		"ammo_reserve": hardpoints.get_ammo(),
		"hardpoints": _read_hardpoints(),
		"pair_text": _read_pair_text(),
		"aux": _read_aux(),
		"door_text": _read_door_text(),
		"door_color": CdsPalette.HOT if hangar.is_jammed() else (CdsPalette.RED if hangar.is_open else CdsPalette.DIM),
		"fuel": fuel_ratio,
		"fuel_text": _get_fuel_text(),
		"fuel_state": _get_low_fuel_warning(),
		"cargo": _get_cargo_ratio(),
		"cargo_text": "%d%%" % roundi(_get_cargo_ratio() * 100.0),
		"cargo_state": _get_cargo_warning(),
		"hull": ship_damage.get_hull_ratio(),
		"hull_state": _get_hull_state(),
		"worn_parts": _read_worn_parts(),
	}


func _get_hull_state() -> HudAnnunciator.State:
	var hull := ship_damage.get_hull_ratio()

	if hull < 0.25:
		return HudAnnunciator.State.ALARM

	if hull < 0.5:
		return HudAnnunciator.State.CAUTION

	return HudAnnunciator.State.OFF


# Every part under 100 %, worst first. Rounded like the readout, so a part at 99.6 % doesn't show as 100 %.
func _read_worn_parts() -> Array[Dictionary]:
	var parts: Array[Dictionary] = []

	for part in ship_damage.get_parts():
		var health := ShipDamage.get_health(part)
		var percent := roundi(health.get_ratio() * 100.0)

		if percent >= 100:
			continue

		var part_name := ShipDamage.get_part_name(part).to_upper().replace("THRUSTER", "THR")
		parts.append({ "name": part_name, "ratio": health.get_ratio(), "percent": percent, "broken": health.is_broken() })

	parts.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["ratio"] < b["ratio"])
	return parts


func _read_status() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	items.append({ "text": "GRIND", "state": &"on" if grinder.is_working else &"off" })
	items.append({ "text": "SMELT", "state": &"on" if _is_smelting() else &"off" })
	var door_state := &"off"

	if hangar.is_jammed():
		door_state = &"bad"
	elif hangar.is_open:
		door_state = &"on"

	items.append({ "text": "DOOR", "state": door_state })

	if computer != null and computer.can_trim():
		items.append({ "text": "TRIM", "state": &"warn" if computer.is_trim_degraded() else &"on" })

	return items


# The active pair only, same rules as Cockpit._show_hardpoint, as data for the sight to draw.
func _read_hardpoints() -> Array[Dictionary]:
	var keys: Array[Dictionary] = []

	for i in hardpoints.get_slot_count():
		if not hardpoints.is_slot_active(i):
			continue

		var weapon := hardpoints.get_weapon(i)
		var key := {
			"key": _hard_key_texts[i] if i < _hard_key_texts.size() else "?",
			"name": _label("Empty"),
			"state": &"empty",
			"health": 1.0,
			"cooldown": 0.0,
		}

		if weapon != null:
			var health := weapon.get_part_health()
			key["name"] = _label(weapon.get_button_title())
			key["health"] = health.get_ratio()
			key["cooldown"] = weapon.get_cooldown_ratio()

			if health.is_broken():
				key["state"] = &"broken"
			elif weapon.is_out_of_ammo():
				key["name"] = _label("No ammo")
				key["state"] = &"cooldown"
				key["cooldown"] = 1.0
			elif weapon.get_cooldown_ratio() > 0.0:
				key["state"] = &"cooldown"
			elif Input.is_action_pressed(hardpoints.get_fire_action(i)):
				key["state"] = &"firing"
			else:
				key["state"] = &"ready"

		keys.append(key)

	return keys


func _read_pair_text() -> String:
	if hardpoints.get_pair_count() > 1:
		return "PAIR %d/%d · %s" % [hardpoints.active_pair + 1, hardpoints.get_pair_count(), get_key_text(ShipHardpoints.SWITCH_ACTION)]

	return "HARDPOINTS"


func _read_aux() -> Array[Dictionary]:
	var keys: Array[Dictionary] = []

	for i in soft_points.get_mount_count():
		var module := soft_points.get_module(i)
		var key := {
			"key": _soft_key_texts[i] if i < _soft_key_texts.size() else "?",
			"short": "—",
			"state": &"empty",
		}

		if module != null:
			key["short"] = module.get_type_name().get_slice(" ", 0).to_upper() # The first word fits under a key
			var health := module.get_part_health()

			if health.is_broken():
				key["state"] = &"broken"
			elif module.is_engaged():
				key["state"] = &"engaged"
			else:
				key["state"] = &"ready"

		keys.append(key)

	return keys


func _read_door_text() -> String:
	var state := "SHUT"

	if hangar.is_jammed():
		state = "JAMMED"
	elif hangar.is_open:
		state = "OPEN"

	return "DOOR %s · %s" % [state, _door_key_text]

class_name KestrelCockpit
extends Cockpit

# The Kestrel Dynamics cockpit: the HUD is projected on the canopy (KestrelCanopy), cyan line art
# with no panels, and the glass shows it: a faint rufous double image of the lines and big readouts
# off the inner pane (the Ghost layer), cold edges and the projector's scanlines (KestrelGlass).
# This script reads the ship every frame into `view`, a plain dictionary both canopy layers draw.
# Kestrel ships are about speed and fragile jets, so the speed tape marks where hits get heavy and
# where they kill, and every thruster shows its health on the hull's wireframe at the radar's centre.

@export var spin_range: float = 180.0 # °/s at each end of the spin tape. Kestrel hulls turn fast
@export var accel_smoothing: float = 4.0 # Higher = the acceleration readout follows faster but jitters more

var view: Dictionary = {}

var _hard_key_texts: PackedStringArray = []
var _soft_key_texts: PackedStringArray = []
var _door_key_text: String = "?"
var _hint_text: String = "" # The footer's key reminders. Rebuilt with the key texts, not every frame
var _hull_polygons: Array[PackedVector2Array] = []
var _wire_scale: float = 1.0
var _side_scan: SideScanArray
var _last_speed: float = 0.0
var _accel: float = 0.0

@onready var glass: KestrelGlass = %Glass
@onready var ghost: KestrelCanopy = %Ghost
@onready var radar: HudRadar = %Radar
@onready var canopy: KestrelCanopy = %Canopy
@onready var terminal: RichTextLabel = %Terminal


func _build() -> void:
	radar.ship = ship
	rooms.sounding_pulse.connect(radar.show_pulse)
	_measure_hull()
	_side_scan = _find_side_scan()
	_last_speed = _get_speed()


# The hull's outline for the wireframe, measured once like HudLoadout: the doors swing, and a
# wireframe that rescaled with them would wobble.
func _measure_hull() -> void:
	_hull_polygons = HudLoadout.get_hull_polygons(ship)

	if _hull_polygons.is_empty():
		return

	var bounds := Rect2(_hull_polygons[0][0], Vector2.ZERO)

	for polygon in _hull_polygons:
		for point in polygon:
			bounds = bounds.expand(point)

	_wire_scale = KestrelCanopy.WIRE_SIZE / maxf(maxf(bounds.size.x, bounds.size.y), 1.0)


func _find_side_scan() -> SideScanArray:
	for node in ship.find_children("*", "", true, false):
		if node is SideScanArray:
			return node as SideScanArray

	return null


# --- Layout


# Covers the whole screen at the design scale, like Meridian's: wide screens push the tapes and
# key blocks apart instead of leaving empty strips.
func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var fit := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)

	scale = Vector2(fit, fit)
	size = viewport_size / fit
	_base_position = Vector2.ZERO
	position = _base_position

	var radar_center := Vector2(size.x / 2.0, size.y - KestrelCanopy.RADAR_BOTTOM)
	radar.size = Vector2.ONE * KestrelCanopy.RADAR_RADIUS * 2.0
	radar.position = radar_center - radar.size / 2.0
	glass.radar_center = radar_center
	glass.radar_radius = KestrelCanopy.RADAR_RADIUS
	glass.queue_redraw()

	if _key_hints != null:
		_key_hints.position = _get_key_hints_rect().position


# Centred above the radar's hull readout.
func _get_key_hints_rect() -> Rect2:
	var width := 800.0
	var height := 48.0
	var bottom := size.y - KestrelCanopy.RADAR_BOTTOM - KestrelCanopy.RADAR_RADIUS - 24.0
	return Rect2((size.x - width) / 2.0, bottom - height, width, height)


func get_contracts_position() -> Vector2:
	return Vector2(size.x - 40.0 - HudContracts.WIDTH, 28.0) * scale


# Between the status lights and the radar's hull readout.
func get_free_view_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	var top := (KestrelCanopy.STATUS_BASELINE + 16.0) * scale.y
	var bottom := viewport_size.y - (KestrelCanopy.RADAR_BOTTOM + KestrelCanopy.RADAR_RADIUS + 24.0) * scale.y
	return Rect2(0.0, top, viewport_size.x, bottom - top)


func get_contracts_style() -> Dictionary:
	return {
		"font": canopy.font,
		"title": "CONTRACTS",
		"uppercase": true,
		"background": Color(KestrelPalette.GLASS, 0.35),
		"strip": KestrelPalette.CYAN,
		"title_color": KestrelPalette.DIM,
		"text": KestrelPalette.TEXT,
		"done": KestrelPalette.CYAN,
	}


func _style_key_hints(hints: HudKeyHints) -> void:
	hints.font = canopy.bold_font
	hints.key_color = KestrelPalette.CYAN
	hints.key_lit_color = KestrelPalette.TEXT
	hints.key_ink = Color("021012")
	hints.key_outline = Color.TRANSPARENT
	hints.title_color = KestrelPalette.CYAN
	hints.text_color = KestrelPalette.TEXT
	hints.shadow_color = Color.TRANSPARENT


# The projection flickers as a whole: both canopy layers, the radar and the log.
func _setup_disturbance() -> void:
	var lights: Array[CanvasItem] = []
	var screens: Array[CanvasItem] = [canopy, ghost, radar, terminal]
	disturbance.setup(lights, screens)


func _show_key_texts(hard_keys: PackedStringArray, soft_keys: PackedStringArray, door_key: String) -> void:
	_hard_key_texts = hard_keys
	_soft_key_texts = soft_keys
	_door_key_text = door_key
	_hint_text = "%s stop · %s match · %s menu · %s map" % [get_key_text(&"kill_momentum"), get_key_text(&"match_velocity"), get_key_text(&"ship_menu"), get_key_text(&"map")]


# --- Readouts


func _update_display(delta: float) -> void:
	view = _read_view(delta)
	canopy.view = view
	ghost.view = view
	canopy.queue_redraw()
	ghost.queue_redraw()
	_update_terminal(terminal, "> ")
	radar.interference = disturbance.level


func _read_view(delta: float) -> Dictionary:
	var speed := _get_speed()

	if delta > 0.0:
		var measured := (speed - _last_speed) / delta
		_accel = lerpf(_accel, measured, 1.0 - exp(-accel_smoothing * delta))

	_last_speed = speed
	var lethal := ship_damage.lethal_speed / pixels_per_meter
	var fuel_warning := _get_low_fuel_warning()
	var cargo_warning := _get_cargo_warning()
	var cargo_ratio := _get_cargo_ratio()
	var fuel_ratio := _get_total_fuel_ratio()

	return {
		"speed": speed,
		"accel": _accel,
		"max_accel": _get_max_accel(),
		"lethal_speed": lethal,
		"heavy_speed": lethal * sqrt(ship_damage.heavy_hit_share), # Where ShipDamage.get_speed_danger starts
		"tape_max": ceilf(lethal * 1.1 / 100.0) * 100.0,
		"overspeed_alert": _get_overspeed_alert(),
		"spin": _get_spin(),
		"spin_range": spin_range,
		"heading": fposmod(rad_to_deg(ship.global_rotation) + 90.0, 360.0), # Nose up the screen = 0°
		"warnings": [
			{ "text": "IMPACT", "state": _get_impact_warning() },
			{ "text": "CARGO", "state": cargo_warning },
			{ "text": "LOW FUEL", "state": fuel_warning },
		],
		"status": _read_status(),
		"hull": ship_damage.get_hull_ratio(),
		"radar_range": "%.1f km" % (radar.world_range / pixels_per_meter / 1000.0),
		"rotation": ship.global_rotation,
		"wire_scale": _wire_scale,
		"hull_polygons": _hull_polygons,
		"thrusters": _read_thrusters(),
		"fuel": fuel_ratio,
		"fuel_text": "%d%%" % roundi(fuel_ratio * 100.0),
		"fuel_color": _warning_color(fuel_warning),
		"cargo": cargo_ratio,
		"cargo_text": "%d%%" % roundi(cargo_ratio * 100.0),
		"cargo_color": _warning_color(cargo_warning),
		"hardpoints": _read_hardpoints(),
		"pair_text": _read_pair_text(),
		"aux": _read_aux(),
		"door_text": _read_door_text(),
		"door_color": KestrelPalette.BAD if hangar.is_jammed() else (KestrelPalette.CYAN if hangar.is_open else KestrelPalette.DIM),
		"hint_text": _hint_text,
	}


# The forward push of the main engines over the ship's mass: what the throttle can do right now.
# Drops when a main engine is damaged.
func _get_max_accel() -> float:
	var force := 0.0

	for part in ship_damage.get_parts():
		var thruster := part as Thruster

		if thruster != null and &"forward_thrust" in thruster.roles:
			force += thruster.get_max_force().length()

	return force / ship.mass / pixels_per_meter if ship.mass > 0.0 else 0.0


func _read_thrusters() -> Array[Dictionary]:
	var out: Array[Dictionary] = []

	for part in ship_damage.get_parts():
		var thruster := part as Thruster

		if thruster == null:
			continue

		var health := thruster.get_part_health()
		out.append({ "position": ship.to_local(thruster.global_position), "health": health.get_ratio(), "broken": health.is_broken() })

	return out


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

	if _side_scan != null:
		items.append({ "text": "SIDE-SCAN", "state": &"on" if _side_scan.is_working() else &"off" })

	return items


# Same rules as Cockpit._show_hardpoint, as data for the canopy to draw.
func _read_hardpoints() -> Array[Dictionary]:
	var keys: Array[Dictionary] = []

	for i in hardpoints.get_slot_count():
		var weapon := hardpoints.get_weapon(i)
		var key := {
			"key": _hard_key_texts[i] if i < _hard_key_texts.size() else "?",
			"name": _label("Empty"),
			"state": &"empty",
			"health": 1.0,
			"cooldown": 0.0,
			"active": hardpoints.is_slot_active(i),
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
			"name": _label("Empty"),
			"state": &"empty",
			"health": 1.0,
		}

		if module != null:
			var health := module.get_part_health()
			key["name"] = _label(module.get_type_name())
			key["health"] = health.get_ratio()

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

	return "%s DOOR %s" % [_door_key_text, state]


static func _warning_color(warning: HudAnnunciator.State) -> Color:
	match warning:
		HudAnnunciator.State.CAUTION:
			return KestrelPalette.WARN
		HudAnnunciator.State.ALARM:
			return KestrelPalette.BAD

	return KestrelPalette.CYAN

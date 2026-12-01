class_name HalcyonCockpit
extends Cockpit

# The Halcyon Instruments cockpit: one rose gold and black onyx fan in the bottom left corner
# (HalcyonFan), the radar under a crystal at its core, the radio log in italics at the top left.
# The rest of the screen is left to the view.
# This script reads the ship every frame into `view`, a plain dictionary HalcyonFan draws.
# Halcyon hulls carry a precision scanner as standard: get_assay() reads every rock in reach, cell
# by cell, for the ship menu's assay column (HalcyonSkin).

const WARNING_STONES: Array[String] = ["crimson", "rose", "amber"] # Impact, cargo, low fuel
const LOG_POSITION := Vector2(26.0, 18.0)

@export var assay_range: float = 1800.0 # px. How far the built-in scanner reads

var view: Dictionary = {}

var _hard_key_texts: PackedStringArray = []
var _soft_key_texts: PackedStringArray = []
var _door_key_text: String = "?"

@onready var fan: HalcyonFan = %Fan
@onready var radar: HudRadar = %Radar
@onready var radar_glass: TextureRect = %RadarGlass
@onready var terminal: RichTextLabel = %Terminal


func _build() -> void:
	radar.ship = ship
	rooms.sounding_pulse.connect(radar.show_pulse)
	_uppercase = false


# --- Layout


# Covers the whole screen at the design scale. The fan stays in the bottom left corner.
func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var fit := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)

	scale = Vector2(fit, fit)
	size = viewport_size / fit
	_base_position = Vector2.ZERO
	position = _base_position
	fan.size = size

	var radar_center := fan.get_radar_center()
	radar.size = Vector2.ONE * HalcyonFan.RADAR_GLASS * 2.0
	radar.position = radar_center - radar.size / 2.0
	radar_glass.size = radar.size
	radar_glass.position = radar.position
	terminal.position = LOG_POSITION

	if _key_hints != null:
		_key_hints.position = _get_key_hints_rect().position


# Bottom right, clear of the plinth.
func _get_key_hints_rect() -> Rect2:
	var width := 700.0
	var height := 48.0
	return Rect2(size.x - width - 24.0, size.y - height - 14.0, width, height)


# Under the radio log.
func get_contracts_position() -> Vector2:
	return Vector2(LOG_POSITION.x, terminal.position.y + terminal.size.y + 10.0) * scale


# Everything above the plinth. The fan only takes the bottom left corner: markers may sit beside it.
func get_free_view_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	var bottom := viewport_size.y - 48.0 * scale.y
	return Rect2(0.0, 0.0, viewport_size.x, bottom)


func get_contracts_style() -> Dictionary:
	return {
		"font": fan.serif_font,
		"title": "Commissions",
		"uppercase": false,
		"background": HalcyonPalette.GLASS,
		"strip": HalcyonPalette.METAL,
		"title_color": HalcyonPalette.METAL,
		"text": HalcyonPalette.TEXT,
		"done": HalcyonPalette.METAL_HIGH,
	}


func _style_key_hints(hints: HudKeyHints) -> void:
	hints.font = fan.mono_font
	hints.key_color = HalcyonPalette.METAL
	hints.key_lit_color = HalcyonPalette.METAL_HIGH
	hints.key_ink = HalcyonPalette.ONYX
	hints.key_outline = Color.TRANSPARENT
	hints.title_color = HalcyonPalette.METAL
	hints.text_color = HalcyonPalette.TEXT
	hints.shadow_color = HalcyonPalette.SHADOW


# The live marks, the radar and the log flicker after a hit; the painted metal doesn't.
func _setup_disturbance() -> void:
	var lights: Array[CanvasItem] = []
	var screens: Array[CanvasItem] = [fan, radar, terminal]
	disturbance.setup(lights, screens)


func _show_key_texts(hard_keys: PackedStringArray, soft_keys: PackedStringArray, door_key: String) -> void:
	_hard_key_texts = hard_keys
	_soft_key_texts = soft_keys
	_door_key_text = door_key


# --- Readouts


func _update_display(_delta: float) -> void:
	view = _read_view()
	fan.view = view
	fan.queue_redraw()
	_update_terminal(terminal, "")
	radar.interference = disturbance.level


func _read_view() -> Dictionary:
	var lethal := ship_damage.lethal_speed / pixels_per_meter
	var hull := ship_damage.get_hull_ratio()
	var hull_state := HudAnnunciator.State.OFF

	if hull < 0.2:
		hull_state = HudAnnunciator.State.ALARM
	elif hull < 0.4:
		hull_state = HudAnnunciator.State.CAUTION

	return {
		"speed": _get_speed(),
		"lethal_speed": lethal,
		"heavy_speed": lethal * sqrt(ship_damage.heavy_hit_share), # Where ShipDamage.get_speed_danger starts
		"tape_max": ceilf(lethal * 1.1 / 20.0) * 20.0,
		"overspeed_alert": _get_overspeed_alert(),
		"spin": _get_spin(),
		"warnings": [
			{ "text": "Impact", "state": _get_impact_warning(), "stone": WARNING_STONES[0] },
			{ "text": "Cargo", "state": _get_cargo_warning(), "stone": WARNING_STONES[1] },
			{ "text": "Low fuel", "state": _get_low_fuel_warning(), "stone": WARNING_STONES[2] },
		],
		"gauges": [
			{ "name": "fuel", "ratio": _get_total_fuel_ratio(), "state": _get_low_fuel_warning() },
			{ "name": "cargo", "ratio": _get_cargo_ratio(), "state": _get_cargo_warning() },
			{ "name": "hull", "ratio": hull, "state": hull_state },
		],
		"status": _read_status(),
		"hardpoints": _read_hardpoints(),
		"pair_text": _read_pair_text(),
		"aux": _read_aux(),
	}


func _read_status() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	items.append({ "text": "Grinder", "state": &"on" if grinder.is_working else &"off" })
	items.append({ "text": "Smelter", "state": &"on" if _is_smelting() else &"off" })
	var door_state := &"off"
	var door_text := "Doors · %s" % _door_key_text

	if hangar.is_jammed():
		door_state = &"bad"
		door_text = "Doors jammed"
	elif hangar.is_open:
		door_state = &"on"

	items.append({ "text": door_text, "state": door_state })

	if computer != null and computer.can_trim():
		items.append({ "text": "Trim", "state": &"warn" if computer.is_trim_degraded() else &"on" })

	return items


# The active pair only, same rules as Cockpit._show_hardpoint.
func _read_hardpoints() -> Array[Dictionary]:
	var keys: Array[Dictionary] = []

	for i in hardpoints.get_slot_count():
		if not hardpoints.is_slot_active(i):
			continue

		var weapon := hardpoints.get_weapon(i)
		var key := {
			"key": _hard_key_texts[i] if i < _hard_key_texts.size() else "?",
			"name": "Empty",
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
				key["name"] = "No ammo"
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
		return "Pair %d of %d · %s" % [hardpoints.active_pair + 1, hardpoints.get_pair_count(), get_key_text(ShipHardpoints.SWITCH_ACTION)]

	return ""


func _read_aux() -> Array[Dictionary]:
	var keys: Array[Dictionary] = []

	for i in soft_points.get_mount_count():
		var module := soft_points.get_module(i)
		var key := {
			"key": _soft_key_texts[i] if i < _soft_key_texts.size() else "?",
			"state": &"empty",
		}

		if module != null:
			if module.get_part_health().is_broken():
				key["state"] = &"broken"
			elif module.is_engaged():
				key["state"] = &"engaged"
			else:
				key["state"] = &"ready"

		keys.append(key)

	return keys


# --- The built-in precision scanner


## Every ore, ice and gem cell in the rocks within assay_range, by material, and the richest
## rock's bearing (0° = up the screen), distance (m) and rough value (credits). Read on demand
## (the ship menu calls it when it opens): it walks every rock in reach.
func get_assay() -> Dictionary:
	var totals: Dictionary[int, int] = {}
	var best: Asteroid = null
	var best_value := 0.0
	var rocks := 0

	for rock in Asteroid.find_near(get_tree(), ship.global_position, assay_range):
		rocks += 1
		var value := 0.0

		if rock.has_ore_cells():
			var count := rock.get_ore_cell_count()
			totals[rock.ore_type] = totals.get(rock.ore_type, 0) + count
			value += count * CellMaterials.get_material(rock.ore_type).value

		if rock.has_gem_cells():
			var gem := rock.get_main_gem()
			var gem_cells := rock.get_gem_cell_count()
			totals[gem] = totals.get(gem, 0) + gem_cells
			value += gem_cells * CellMaterials.get_material(gem).value

		if rock.has_ice_cells():
			totals[CellMaterials.Id.WATER_ICE] = totals.get(CellMaterials.Id.WATER_ICE, 0) + rock.get_ice_cell_count()

		if value > best_value:
			best_value = value
			best = rock

	var assay := { "totals": totals, "rocks": rocks, "range_km": assay_range / pixels_per_meter / 1000.0 }

	if best != null:
		var offset := best.global_position - ship.global_position
		assay["best_type"] = best.ore_type if best.has_ore_cells() else best.get_main_gem()
		assay["best_bearing"] = fposmod(rad_to_deg(offset.angle()) + 90.0, 360.0)
		assay["best_distance"] = offset.length() / pixels_per_meter
		assay["best_value"] = best_value

	return assay

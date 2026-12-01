extends Cockpit

# MOCKUP (Halcyon Instruments cockpit proposals, nov. 2026). Not wired into the game: the capture
# tool (halcyon_capture.gd) swaps it in by hand. Once a direction is picked, it moves to
# UI/Cockpit/Halcyon/ with a proper class_name.
# Reads the ship into `view` every frame, like CdsCockpit, and adds what the Halcyon's built-in
# precision scanner knows: every cell of the rocks in range (`assay`), and of the rock under the
# mouse (`hover`). The Face node draws it all; each proposal is a different Face script.

const PALETTE := preload("res://_tools/halcyon/halcyon_palette.gd")

@export var spin_range: float = 90.0 # °/s at each end of the spin readouts
@export var scan_range: float = 1800.0 # px. The built-in scanner's reach
@export var assay_rate: float = 4.0 # Scans per second: walking every cell is not free

var view: Dictionary = {}
var pinned_rock: Asteroid # Capture tool only: stands in for the rock under the mouse

var _hard_key_texts: PackedStringArray = []
var _soft_key_texts: PackedStringArray = []
var _door_key_text: String = "?"
var _assay: Dictionary = {}
var _hover: Dictionary = {}
var _assay_timer: float = 0.0

@onready var face: Control = %Face
@onready var radar: HudRadar = %Radar
@onready var terminal: RichTextLabel = %Terminal


func _build() -> void:
	radar.ship = ship
	rooms.sounding_pulse.connect(radar.show_pulse)
	_uppercase = false


func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var fit := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)

	scale = Vector2(fit, fit)
	size = viewport_size / fit
	_base_position = Vector2.ZERO
	position = _base_position
	face.size = size
	face.call("place", self)

	if _key_hints != null:
		_key_hints.position = _get_key_hints_rect().position


func _get_key_hints_rect() -> Rect2:
	return face.call("get_key_hints_rect", size)


func get_contracts_position() -> Vector2:
	return face.call("get_contracts_position", self) * scale


func get_free_view_rect() -> Rect2:
	var rect: Rect2 = face.call("get_free_rect", size)
	return Rect2(rect.position * scale, rect.size * scale)


func get_contracts_style() -> Dictionary:
	return {
		"font": face.get("serif"),
		"title": "Commissions",
		"uppercase": false,
		"background": PALETTE.GLASS,
		"strip": PALETTE.CHAMPAGNE,
		"title_color": PALETTE.CHAMPAGNE,
		"text": PALETTE.IVORY,
		"done": PALETTE.CHAMPAGNE,
	}


func _style_key_hints(hints: HudKeyHints) -> void:
	hints.font = face.get("mono")
	hints.key_color = PALETTE.CHAMPAGNE
	hints.key_lit_color = PALETTE.IVORY
	hints.key_ink = PALETTE.INK
	hints.key_outline = Color.TRANSPARENT
	hints.title_color = PALETTE.CHAMPAGNE
	hints.text_color = PALETTE.IVORY
	hints.shadow_color = Color.TRANSPARENT


func _setup_disturbance() -> void:
	var lights: Array[CanvasItem] = []
	var screens: Array[CanvasItem] = [face, radar, terminal]
	disturbance.setup(lights, screens)


func _show_key_texts(hard_keys: PackedStringArray, soft_keys: PackedStringArray, door_key: String) -> void:
	_hard_key_texts = hard_keys
	_soft_key_texts = soft_keys
	_door_key_text = door_key


# --- Readouts


func _update_display(delta: float) -> void:
	_assay_timer -= delta

	if _assay_timer <= 0.0:
		_assay_timer = 1.0 / assay_rate
		_assay = _read_assay()
		_hover = _read_rock(_get_hovered_rock())

	view = _read_view()
	face.set("view", view)
	face.queue_redraw()
	_update_terminal(terminal, "")
	radar.interference = disturbance.level


func _read_view() -> Dictionary:
	var lethal := ship_damage.lethal_speed / pixels_per_meter

	return {
		"speed": _get_speed(),
		"lethal_speed": lethal,
		"heavy_speed": lethal * sqrt(ship_damage.heavy_hit_share),
		"tape_max": ceilf(lethal * 1.1 / 20.0) * 20.0,
		"overspeed_alert": _get_overspeed_alert(),
		"spin": _get_spin(),
		"spin_range": spin_range,
		"heading": fposmod(rad_to_deg(ship.global_rotation) + 90.0, 360.0),
		"hull": ship_damage.get_hull_ratio(),
		"warnings": [
			{ "text": "Impact", "state": _get_impact_warning() },
			{ "text": "Cargo", "state": _get_cargo_warning() },
			{ "text": "Low fuel", "state": _get_low_fuel_warning() },
		],
		"status": _read_status(),
		"radar_range": "%.1f km" % (radar.world_range / pixels_per_meter / 1000.0),
		"hardpoints": _read_hardpoints(),
		"pair_text": _read_pair_text(),
		"aux": _read_aux(),
		"door_text": _read_door_text(),
		"door_open": hangar.is_open,
		"fuel": _get_total_fuel_ratio(),
		"fuel_state": _get_low_fuel_warning(),
		"cargo": _get_cargo_ratio(),
		"cargo_state": _get_cargo_warning(),
		"assay": _assay,
		"hover": _hover,
		"ship_position": ship.global_position,
		"canvas": get_viewport().get_canvas_transform(),
	}


func _read_status() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	items.append({ "text": "Grinder", "state": &"on" if grinder.is_working else &"off" })
	items.append({ "text": "Smelter", "state": &"on" if _is_smelting() else &"off" })
	var door_state := &"off"

	if hangar.is_jammed():
		door_state = &"bad"
	elif hangar.is_open:
		door_state = &"on"

	items.append({ "text": "Doors", "state": door_state })

	if computer != null and computer.can_trim():
		items.append({ "text": "Trim", "state": &"warn" if computer.is_trim_degraded() else &"on" })

	return items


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
			"name": "",
			"state": &"empty",
		}

		if module != null:
			key["name"] = _label(module.get_type_name())

			if module.get_part_health().is_broken():
				key["state"] = &"broken"
			elif module.is_engaged():
				key["state"] = &"engaged"
			else:
				key["state"] = &"ready"

		keys.append(key)

	return keys


func _read_door_text() -> String:
	var state := "shut"

	if hangar.is_jammed():
		state = "jammed"
	elif hangar.is_open:
		state = "open"

	return "Doors %s · %s" % [state, _door_key_text]


# --- The precision scanner


func _get_hovered_rock() -> Asteroid:
	if computer != null and is_instance_valid(computer.hovered):
		return computer.hovered

	if is_instance_valid(pinned_rock):
		return pinned_rock

	return null


# Ore, ice and gem cells of every rock in range, by material, and the richest rock's bearing.
func _read_assay() -> Dictionary:
	var totals: Dictionary[int, int] = {}
	var best: Asteroid = null
	var best_value := 0.0
	var rocks := 0

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or rock.global_position.distance_to(ship.global_position) > scan_range:
			continue

		rocks += 1
		var value := 0.0

		if rock.has_ore_cells():
			var count := rock.get_ore_cell_count()
			totals[rock.ore_type] = totals.get(rock.ore_type, 0) + count
			value += count * CellMaterials.get_material(rock.ore_type).value

		if rock.has_ice_cells():
			totals[CellMaterials.Id.WATER_ICE] = totals.get(CellMaterials.Id.WATER_ICE, 0) + int(rock.get("_ice_count"))

		if rock.has_gem_cells():
			var gem := rock.get_main_gem()
			totals[gem] = totals.get(gem, 0) + rock.get_gem_cell_count()
			value += rock.get_gem_cell_count() * CellMaterials.get_material(gem).value

		if value > best_value:
			best_value = value
			best = rock

	var bearing := 0.0
	var distance := 0.0

	if best != null:
		var offset := best.global_position - ship.global_position
		bearing = fposmod(rad_to_deg(offset.angle()) + 90.0, 360.0)
		distance = offset.length() / pixels_per_meter

	return {
		"totals": totals,
		"rocks": rocks,
		"best": best,
		"best_type": best.ore_type if best != null else -1,
		"best_bearing": bearing,
		"best_distance": distance,
		"best_value": best_value,
	}


# Every cell of one rock, by material, with where each ore and gem cell sits.
func _read_rock(rock: Asteroid) -> Dictionary:
	if rock == null:
		return {}

	var counts: Dictionary[int, int] = {}
	var ore_cells: Array[Vector2] = []
	var ore_colors: Array[Color] = []
	var value := 0.0

	for cell: Vector2i in rock.cells:
		var id: int = rock.cells[cell]
		counts[id] = counts.get(id, 0) + 1

		if CellMaterials.is_valuable_ore(id) or CellMaterials.is_gem(id):
			ore_cells.append(rock.get_cell_global_position(cell))
			ore_colors.append(CellMaterials.get_material(id).color)
			value += CellMaterials.get_material(id).value

	var relative := (rock.linear_velocity - ship.linear_velocity).length() / pixels_per_meter

	return {
		"rock": rock,
		"center": rock.global_position,
		"radius": rock.get_bound_radius(),
		"cells": rock.cells.size(),
		"counts": counts,
		"ore_cells": ore_cells,
		"ore_colors": ore_colors,
		"value": value,
		"relative": relative,
		"distance": rock.global_position.distance_to(ship.global_position) / pixels_per_meter,
	}

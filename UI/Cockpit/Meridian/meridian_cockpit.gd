class_name MeridianCockpit
extends Cockpit

# The Meridian Lines cockpit: four slate pods in the corners of the screen, one job each, and the
# ship's blueprint between the two bottom ones.
# - Top left: speed and spin. The guild contracts hang under it.
# - Top right: the warnings, and the status lights (grinder, smelter, door, trim computer).
# - Bottom left: the hardpoint keys and the soft point (auxiliary) keys.
# - Bottom right: fuel and cargo, the radio log, the door switch, and the radar.
# - Bottom centre: the ship seen from above, with every key (MeridianLoadout).
# The pods stick to their corner of the screen (anchors), so a wide screen spreads them apart
# instead of leaving empty strips on the sides. Everything is sized on the 1280 x 720 design
# canvas and scaled by the same factor as Garrow's cockpit.

const KEY_GAP: float = 6.0 # Between two hardpoint keys or two auxiliary keys
const KEY_HINTS_HEIGHT: float = 48.0

@export var hardpoint_key_size: int = 11
@export var aux_key_size: int = 10
@export var max_key_height: float = 34.0 # Few keys: they don't stretch taller than this

var hardpoint_keys: Array[MeridianHardpointKey] = []
var aux_keys: Array[MeridianAuxKey] = []

@onready var speed_value: Label = %SpeedValue
@onready var spin_value: Label = %SpinValue
@onready var spin_unit: Label = %SpinUnit
@onready var impact_pill: MeridianPill = %ImpactPill
@onready var cargo_pill: MeridianPill = %CargoPill
@onready var low_fuel_pill: MeridianPill = %LowFuelPill
@onready var grind_pill: MeridianPill = %GrindPill
@onready var smelt_pill: MeridianPill = %SmeltPill
@onready var door_pill: MeridianPill = %DoorPill
@onready var trim_pill: MeridianPill = %TrimPill
@onready var pair_label: Label = %PairLabel
@onready var hardpoint_area: Control = %HardpointArea
@onready var aux_area: Control = %AuxArea
@onready var fuel_bar: MeridianBar = %FuelBar
@onready var fuel_value: Label = %FuelValue
@onready var cargo_bar: MeridianBar = %CargoBar
@onready var cargo_value: Label = %CargoValue
@onready var terminal: RichTextLabel = %Terminal
@onready var door_switch: MeridianDoorSwitch = %DoorSwitch
@onready var door_key: Label = %DoorKey
@onready var radar: HudRadar = %Radar
@onready var radar_range: Label = %RadarRange
@onready var loadout: MeridianLoadout = %Loadout
@onready var flight_pod: Control = %FlightPod
@onready var status_pod: Control = %StatusPod
@onready var controls_pod: Control = %ControlsPod
@onready var systems_pod: Control = %SystemsPod
@onready var blueprint_pod: Control = %BlueprintPod


func _init() -> void:
	_uppercase = false


func _build() -> void:
	radar.ship = ship
	radar_range.text = "%.1f km" % (radar.world_range / pixels_per_meter / 1000.0)
	loadout.setup(ship, soft_points, hardpoints, ship_damage)
	_add_hardpoint_keys()
	_add_aux_keys()
	rooms.sounding_pulse.connect(radar.show_pulse)


# One key per hardpoint slot, two per row (a pair per row: LMB on the left, RMB on the right).
func _add_hardpoint_keys() -> void:
	var count := hardpoints.get_slot_count()
	var cells := _grid(hardpoint_area.size, count, 2)

	for i in count:
		var key := MeridianHardpointKey.new()
		key.title_font = loadout.title_font
		key.key_font = loadout.title_font
		key.title_size = hardpoint_key_size
		key.key_size = hardpoint_key_size - 2
		key.position = cells[i].position
		key.size = cells[i].size
		hardpoint_area.add_child(key)
		hardpoint_keys.append(key)


# One key per soft point mount, two per row.
func _add_aux_keys() -> void:
	var count := soft_points.get_mount_count()
	var cells := _grid(aux_area.size, count, 2)

	for i in count:
		var key := MeridianAuxKey.new()
		key.font = loadout.title_font
		key.key_font = loadout.title_font
		key.font_size = aux_key_size
		key.key_size = aux_key_size
		key.position = cells[i].position
		key.size = cells[i].size
		aux_area.add_child(key)
		aux_keys.append(key)


# `count` cells filling `area`, `columns` per row, row by row. Rows share the height, up to
# max_key_height each; a short grid sits at the top of the area.
func _grid(area: Vector2, count: int, columns: int) -> Array[Rect2]:
	var cells: Array[Rect2] = []
	var rows := maxi(ceili(float(count) / columns), 1)
	var width := (area.x - KEY_GAP * (columns - 1)) / columns
	var height := minf((area.y - KEY_GAP * (rows - 1)) / rows, max_key_height)

	for i in count:
		var cell_position := Vector2(i % columns, floori(i / float(columns))) * Vector2(width + KEY_GAP, height + KEY_GAP)
		cells.append(Rect2(cell_position, Vector2(width, height)))

	return cells


func _show_key_texts(hard_keys: PackedStringArray, soft_keys: PackedStringArray, door_key_text: String) -> void:
	for i in mini(hard_keys.size(), hardpoint_keys.size()):
		hardpoint_keys[i].key_text = hard_keys[i]

	for i in mini(soft_keys.size(), aux_keys.size()):
		aux_keys[i].key_text = soft_keys[i]

	loadout.hard_key_texts = hard_keys
	loadout.soft_key_texts = soft_keys
	door_key.text = door_key_text


func _style_key_hints(hints: HudKeyHints) -> void:
	hints.font = loadout.title_font
	hints.key_color = MeridianPalette.SKY
	hints.key_lit_color = MeridianPalette.SKY_LIT
	hints.key_ink = MeridianPalette.INK
	hints.key_outline = Color.TRANSPARENT
	hints.title_color = MeridianPalette.SKY
	hints.text_color = MeridianPalette.TEXT
	hints.key_radius = 4.0


func get_contracts_style() -> Dictionary:
	return {
		"font": loadout.title_font,
		"title": "Contracts",
		"uppercase": false,
		"background": Color(MeridianPalette.GLASS, 0.75),
		"strip": MeridianPalette.SKY,
		"title_color": MeridianPalette.DIM,
		"text": MeridianPalette.TEXT,
		"done": MeridianPalette.GREEN,
	}


# --- Layout


# The cockpit covers the whole screen at the design scale: its size is the screen's size divided
# by the scale, and the pods' anchors pin them to its corners.
func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var fit := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)

	scale = Vector2(fit, fit)
	size = viewport_size / fit
	_base_position = Vector2.ZERO
	position = _base_position

	if _key_hints != null:
		_key_hints.position = _get_key_hints_rect().position


# Centred, just above the blueprint.
func _get_key_hints_rect() -> Rect2:
	var width := 800.0
	var top := size.y - blueprint_pod.size.y - KEY_HINTS_HEIGHT - 8.0
	return Rect2((size.x - width) / 2.0, top, width, KEY_HINTS_HEIGHT)


func get_contracts_position() -> Vector2:
	return Vector2(16.0, flight_pod.size.y + 12.0) * scale


# Between the top pods and the bottom ones. Uses the resting position, so it doesn't shake.
func get_free_view_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	var top := maxf(flight_pod.size.y, status_pod.size.y) * scale.y
	var bottom_height := maxf(maxf(controls_pod.size.y, systems_pod.size.y), blueprint_pod.size.y)
	var bottom := viewport_size.y - bottom_height * scale.y

	return Rect2(0.0, top, viewport_size.x, bottom - top)


# Lights flicker dimmer; screens drop out almost completely. The bars wobble instead.
func _setup_disturbance() -> void:
	var lights: Array[CanvasItem] = [impact_pill, cargo_pill, low_fuel_pill, grind_pill, smelt_pill, door_pill, trim_pill]

	for key in hardpoint_keys:
		lights.append(key)

	for key in aux_keys:
		lights.append(key)

	var screens: Array[CanvasItem] = [terminal, radar, loadout, speed_value, spin_value]
	disturbance.setup(lights, screens)


# --- Readouts


func _update_display(_delta: float) -> void:
	_update_flight()
	_update_warnings()

	for i in hardpoint_keys.size():
		_show_hardpoint(hardpoint_keys[i], i)

	_update_aux_keys()
	_update_status()
	_update_gauges()
	_update_terminal(terminal, "")
	radar.interference = disturbance.level
	fuel_bar.jitter = disturbance.level
	cargo_bar.jitter = disturbance.level


func _update_flight() -> void:
	speed_value.text = "%03d" % mini(roundi(_get_speed()), 999)
	speed_value.self_modulate = Color.WHITE.lerp(overspeed_tint, _get_overspeed_alert())
	spin_value.text = "%d" % absi(roundi(_get_spin()))
	var arrow := _get_spin_arrow()
	spin_unit.text = "°/s " + arrow if arrow != "" else "°/s"
	spin_unit.position.x = spin_value.position.x + spin_value.get_minimum_size().x + 4.0 # Right after the digits


func _update_warnings() -> void:
	impact_pill.state = _to_pill(_get_impact_warning())
	cargo_pill.state = _to_pill(_get_cargo_warning())
	low_fuel_pill.state = _to_pill(_get_low_fuel_warning())


static func _to_pill(warning: HudAnnunciator.State) -> MeridianPill.State:
	match warning:
		HudAnnunciator.State.CAUTION:
			return MeridianPill.State.CAUTION
		HudAnnunciator.State.ALARM:
			return MeridianPill.State.ALARM

	return MeridianPill.State.OFF


# Says which pair LMB and RMB fire, and how to switch.
func _on_active_pair_changed(pair: int) -> void:
	for i in hardpoint_keys.size():
		hardpoint_keys[i].selected = hardpoints.is_slot_active(i)

	if hardpoints.get_pair_count() > 1:
		pair_label.text = "Pair %d/%d · %s" % [pair + 1, hardpoints.get_pair_count(), get_key_text(ShipHardpoints.SWITCH_ACTION)]
	else:
		pair_label.text = ""


func _update_aux_keys() -> void:
	for i in aux_keys.size():
		var key := aux_keys[i]
		var module := soft_points.get_module(i)

		if module == null:
			key.state = MeridianAuxKey.State.EMPTY
			key.title = "Empty"
			key.has_guard = false
			continue

		key.title = _label(module.get_type_name())
		key.has_guard = module.can_jettison

		if module.get_part_health().is_broken():
			key.state = MeridianAuxKey.State.BROKEN
		elif module.is_engaged():
			key.state = MeridianAuxKey.State.ENGAGED
		else:
			key.state = MeridianAuxKey.State.READY


func _update_status() -> void:
	grind_pill.state = MeridianPill.State.ON if grinder.is_working else MeridianPill.State.OFF
	smelt_pill.state = MeridianPill.State.ON if _is_smelting() else MeridianPill.State.OFF

	if hangar.is_jammed():
		door_pill.state = MeridianPill.State.ALARM
	elif hangar.is_open:
		door_pill.state = MeridianPill.State.INFO
	else:
		door_pill.state = MeridianPill.State.OFF

	door_switch.open_amount = hangar.open_amount
	door_switch.is_jammed = hangar.is_jammed()

	# Every Meridian hull has its trim computer built in: lit while it's fitted, amber when the last
	# burn had to settle for an unbalanced one.
	if computer == null or not computer.can_trim():
		trim_pill.state = MeridianPill.State.OFF
	elif computer.is_trim_degraded():
		trim_pill.state = MeridianPill.State.CAUTION
	else:
		trim_pill.state = MeridianPill.State.INFO


func _update_gauges() -> void:
	fuel_bar.value = _get_room_fuel_ratio()
	fuel_bar.color = MeridianPalette.WARN if _get_low_fuel_warning() != HudAnnunciator.State.OFF else MeridianPalette.SKY

	if soft_points.get_fuel_capacity() > 0.0:
		fuel_value.text = "%d +%d" % [roundi(rooms.get_fuel()), roundi(soft_points.get_fuel())]
	else:
		fuel_value.text = "%d / %d" % [roundi(rooms.get_fuel()), roundi(rooms.get_fuel_capacity())]

	var cargo_ratio := _get_cargo_ratio()
	cargo_bar.value = cargo_ratio
	cargo_bar.color = MeridianPalette.WARN if _get_cargo_warning() != HudAnnunciator.State.OFF else MeridianPalette.SKY
	cargo_value.text = "%d%%" % roundi(cargo_ratio * 100.0)

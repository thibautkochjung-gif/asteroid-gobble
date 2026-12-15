class_name GarrowCockpit
extends Cockpit

# The Garrow Heavy Works cockpit (Bucket, Crab): a worn yellow dashboard along the bottom.
# Laid out on a 1280 x 720 design canvas (the mockups' size), scaled to fit the window and kept at
# the bottom centre. The top corner panels (speed, warnings) stick to the top of the screen instead,
# so they don't float below it on screens taller than 16:9 (see _split_top_strip()).
# Art/cockpit_panels.png sits under the widgets, Art/cockpit_glass.png over them.

const FREE_VIEW_TOP: float = 66.0 # Design px. Under the top corner panels
const TOP_STRIP_HEIGHT: float = 72.0 # Design px. The top corner panels and the drop shadow under them (rows 66-71 of the art)
const FREE_VIEW_BOTTOM: float = 526.0 # Design px. Above the radar bezel, the dashboard's highest point
const CONTRACTS_TOP_LEFT := Vector2(16.0, 72.0) # Design px. Under the speed and spin readout (HudContracts)

var _top_nodes: Dictionary[Control, float] = {} # Parts of the top corner panels -> their design y

@onready var speed_value: Label = %SpeedValue
@onready var spin_value: Label = %SpinValue
@onready var spin_unit: Label = %SpinUnit
@onready var impact_tile: HudAnnunciator = %ImpactTile
@onready var cargo_tile: HudAnnunciator = %CargoTile
@onready var low_fuel_tile: HudAnnunciator = %LowFuelTile
@onready var hardpoint_buttons: Array[HudHardpointButton] = [%HardpointButton1, %HardpointButton2]
@onready var mounts: Array[Control] = [%Mount1, %Mount2, %Mount3, %Mount4]
@onready var grind_led: HudLed = %GrindLed
@onready var smelt_led: HudLed = %SmeltLed
@onready var door_led: HudLed = %DoorLed
@onready var impact_led: HudLed = %ImpactLed
@onready var terminal: RichTextLabel = %Terminal
@onready var fuel_needle: HudNeedle = %FuelNeedle
@onready var fuel_value: Label = %FuelValue
@onready var cargo_needle: HudNeedle = %CargoNeedle
@onready var cargo_value: Label = %CargoValue
@onready var door_lever: HudLever = %DoorLever
@onready var door_key: Label = %DoorKey
@onready var radar: HudRadar = %Radar
@onready var loadout: HudLoadout = %Loadout
@onready var hardpoints_title: Label = $HardpointsTitle
@onready var panel_art: TextureRect = $PanelArt
@onready var glass_art: TextureRect = $GlassArt


func _build() -> void:
	_split_top_strip()
	radar.ship = ship
	loadout.setup(ship, soft_points, hardpoints, ship_damage)
	_add_hardpoint_buttons()
	_add_mounts()
	rooms.sounding_pulse.connect(radar.show_pulse)


# The panel has two sockets. A ship with more hardpoints gets them split into a grid of short
# buttons, in slot order: row by row, left to right.
func _add_hardpoint_buttons() -> void:
	var count := hardpoints.get_slot_count()

	if count <= hardpoint_buttons.size():
		return

	var area := Rect2(hardpoint_buttons[0].position, Vector2.ZERO).merge(Rect2(hardpoint_buttons[-1].position, hardpoint_buttons[-1].size))
	var columns := hardpoint_buttons.size()
	var rows := ceili(float(count) / columns)
	var gap := 2.0
	var cell := Vector2((area.size.x - gap * (columns - 1)) / columns, (area.size.y - gap * (rows - 1)) / rows)

	while hardpoint_buttons.size() < count:
		var button := hardpoint_buttons[0].duplicate() as HudHardpointButton
		hardpoint_buttons[-1].add_sibling(button) # Right after the others: under the glass, like them
		hardpoint_buttons.append(button)

	for i in count:
		var button := hardpoint_buttons[i]
		button.position = area.position + Vector2(i % columns, floori(i / float(columns))) * (cell + Vector2(gap, gap))
		button.size = cell


# The panel has four mount sockets. A ship with more soft points gets all of them in the same strip,
# shrunk to fit, in mount order.
func _add_mounts() -> void:
	var count := soft_points.get_mount_count()

	if count <= mounts.size():
		return

	var area := Rect2(mounts[0].position, Vector2.ZERO).merge(Rect2(mounts[-1].position, mounts[-1].size))
	var pitch := mounts[1].position.x - mounts[0].position.x
	var shrink := area.size.x / (pitch * (count - 1) + mounts[0].size.x)

	while mounts.size() < count:
		var mount := mounts[0].duplicate() as Control
		mounts[-1].add_sibling(mount) # Right after the others, like the hardpoint buttons
		mounts.append(mount)

	for i in count:
		var mount := mounts[i]
		mount.scale = Vector2(shrink, shrink)
		mount.position = area.position + Vector2(i * pitch * shrink, area.size.y * (1.0 - shrink) * 0.5)


func _show_key_texts(hard_keys: PackedStringArray, soft_keys: PackedStringArray, door_key_text: String) -> void:
	for i in mini(hard_keys.size(), hardpoint_buttons.size()):
		hardpoint_buttons[i].key_text = hard_keys[i]

	for i in mini(soft_keys.size(), mounts.size()):
		(mounts[i].get_node(^"KeyLabel") as Label).text = soft_keys[i]

	loadout.hard_key_texts = hard_keys
	loadout.soft_key_texts = soft_keys
	door_key.text = door_key_text.to_upper()


func _update_display(_delta: float) -> void:
	_update_flight()
	_update_warnings()
	_update_hardpoints()
	_update_soft_points()
	_update_status()
	_update_gauges()
	_update_terminal(terminal)
	radar.interference = disturbance.level
	fuel_needle.jitter = disturbance.level
	cargo_needle.jitter = disturbance.level


# --- Layout


func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var fit := minf(viewport_size.x / DESIGN_SIZE.x, viewport_size.y / DESIGN_SIZE.y)

	size = DESIGN_SIZE
	scale = Vector2(fit, fit)
	_base_position = Vector2((viewport_size.x - DESIGN_SIZE.x * fit) / 2.0, viewport_size.y - DESIGN_SIZE.y * fit)
	position = _base_position

	# On screens taller than 16:9 there's a gap above the cockpit: lift the top panels across it.
	var lift := _base_position.y / fit

	for node in _top_nodes:
		node.position.y = _top_nodes[node] - lift


# The top corner panels must move on their own (see _fit_to_viewport()). The panel and glass art are
# one picture each, so each is cut in two at TOP_STRIP_HEIGHT: the top strip moves with the panels.
# The cut is under the panels' drop shadow, not at their edge (FREE_VIEW_TOP): cut at the edge, the
# shadow stayed behind on the lower piece and showed as two dark lines across the view.
# Everything else lying entirely above FREE_VIEW_TOP is a part of the top panels.
func _split_top_strip() -> void:
	for child in get_children():
		var control := child as Control

		if control != null and control.position.y + control.size.y <= FREE_VIEW_TOP:
			_top_nodes[control] = control.position.y

	for art: TextureRect in [panel_art, glass_art]:
		var texture := art.texture
		var top := TextureRect.new()
		top.name = art.name + "Top"
		top.texture = _cut(texture, Rect2(0.0, 0.0, DESIGN_SIZE.x, TOP_STRIP_HEIGHT))
		top.size = Vector2(DESIGN_SIZE.x, TOP_STRIP_HEIGHT)
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(top)
		move_child(top, art.get_index() + 1) # Same place in the drawing order
		_top_nodes[top] = 0.0

		art.texture = _cut(texture, Rect2(0.0, TOP_STRIP_HEIGHT, DESIGN_SIZE.x, DESIGN_SIZE.y - TOP_STRIP_HEIGHT))
		art.position.y = TOP_STRIP_HEIGHT
		art.size = Vector2(DESIGN_SIZE.x, DESIGN_SIZE.y - TOP_STRIP_HEIGHT)


static func _cut(texture: Texture2D, region: Rect2) -> AtlasTexture:
	var part := AtlasTexture.new()
	part.atlas = texture
	part.region = region
	return part


func get_contracts_position() -> Vector2:
	return Vector2(_base_position.x, 0.0) + CONTRACTS_TOP_LEFT * scale


# Uses the resting position, so it doesn't shake with the cockpit.
func get_free_view_rect() -> Rect2:
	var viewport_size := get_viewport_rect().size
	var top := FREE_VIEW_TOP * scale.y # The top panels stick to the top of the screen
	var bottom := _base_position.y + FREE_VIEW_BOTTOM * scale.y

	return Rect2(0.0, top, viewport_size.x, bottom - top)


# Lights flicker dimmer; screens drop out almost completely. Mechanical parts (switches, lever,
# needles) don't flicker: the needles shake instead.
func _setup_disturbance() -> void:
	var lights: Array[CanvasItem] = [impact_tile, cargo_tile, low_fuel_tile, grind_led, smelt_led, door_led, impact_led]

	for button in hardpoint_buttons:
		lights.append(button)

	for mount in mounts:
		lights.append(mount.get_node(^"Led"))

	var screens: Array[CanvasItem] = [terminal, radar, loadout, speed_value, spin_value]
	disturbance.setup(lights, screens)


# --- Readouts


func _update_flight() -> void:
	speed_value.text = "%03d" % mini(roundi(_get_speed()), 999)
	speed_value.self_modulate = Color.WHITE.lerp(overspeed_tint, _get_overspeed_alert())
	spin_value.text = "%d" % absi(roundi(_get_spin()))
	var arrow := _get_spin_arrow()
	spin_unit.text = "°/s " + arrow if arrow != "" else "°/s"


func _update_warnings() -> void:
	cargo_tile.state = _get_cargo_warning()
	low_fuel_tile.state = _get_low_fuel_warning()
	impact_tile.state = _get_impact_warning()


func _update_hardpoints() -> void:
	for i in hardpoint_buttons.size():
		_show_hardpoint(hardpoint_buttons[i], i)


# Lights the active pair's buttons, and says on the panel which pair it is and how to switch.
func _on_active_pair_changed(pair: int) -> void:
	for i in hardpoint_buttons.size():
		hardpoint_buttons[i].selected = hardpoints.is_slot_active(i)
		hardpoint_buttons[i].pair_marker = hardpoints.get_pair_count() > 1

	if hardpoints.get_pair_count() > 1:
		hardpoints_title.text = "HARDPOINTS %d/%d  %s" % [pair + 1, hardpoints.get_pair_count(), get_key_text(ShipHardpoints.SWITCH_ACTION)]
	else:
		hardpoints_title.text = "HARDPOINTS"


func _update_soft_points() -> void:
	for i in mounts.size():
		var mount := mounts[i]
		mount.visible = i < soft_points.get_mount_count()

		if not mount.visible:
			continue

		var led := mount.get_node(^"Led") as HudLed
		var toggle := mount.get_node(^"Toggle") as HudToggle
		var tape := mount.get_node(^"Tape") as HudTapeText
		var module := soft_points.get_module(i)

		toggle.is_empty = module == null

		if module == null:
			led.state = HudLed.State.OFF
			tape.text = "EMPTY"
			continue

		tape.text = module.get_type_name().to_upper()
		toggle.has_guard = module.can_jettison
		toggle.is_on = module.is_engaged()

		if module.get_part_health().is_broken():
			led.state = HudLed.State.ALARM
		elif toggle.is_on:
			led.state = HudLed.State.ACTIVE
		else:
			led.state = HudLed.State.READY


func _update_status() -> void:
	grind_led.state = HudLed.State.ACTIVE if grinder.is_working else HudLed.State.OFF
	smelt_led.state = HudLed.State.ACTIVE if _is_smelting() else HudLed.State.OFF
	impact_led.state = HudLed.State.ALARM if _is_impact_lit() else HudLed.State.OFF

	if hangar.is_jammed():
		door_led.state = HudLed.State.ALARM
	elif hangar.is_open:
		door_led.state = HudLed.State.ACTIVE
	else:
		door_led.state = HudLed.State.OFF

	door_lever.open_amount = hangar.open_amount


func _update_gauges() -> void:
	fuel_needle.value = _get_room_fuel_ratio()
	fuel_value.text = _get_fuel_text()
	var cargo_ratio := _get_cargo_ratio()
	cargo_needle.value = cargo_ratio
	cargo_value.text = "%d%%" % roundi(cargo_ratio * 100.0)

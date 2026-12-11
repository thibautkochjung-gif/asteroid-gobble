class_name Cockpit
extends Control

# What every ship's cockpit shares: it reads the ship's systems and keeps the radio log. Each brand
# has its own cockpit scene, with a script extending this one, which lays out the widgets and shows
# the readings (GarrowCockpit: cockpit.tscn, MeridianCockpit: Meridian/meridian_cockpit.tscn,
# KestrelCockpit: Kestrel/kestrel_cockpit.tscn, CdsCockpit: CDS/cds_cockpit.tscn).
# for_brand() picks the scene; GameState swaps it in before a run starts, like the hull.
# The widgets know nothing about the ship: the cockpit feeds them.

const DESIGN_SIZE := Vector2(1280.0, 720.0)
const MOUSE_BUTTON_NAMES := {
	MOUSE_BUTTON_LEFT: "LMB",
	MOUSE_BUTTON_RIGHT: "RMB",
	MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_XBUTTON1: "M4",
	MOUSE_BUTTON_XBUTTON2: "M5",
}
const HISTORY_LINES: int = 200 # Radio log lines kept for the ship menu
const GARBLE_CHARACTERS := "#%&@$*=+/|<>?"
const GARROW_SCENE_PATH := "res://UI/Cockpit/cockpit.tscn"
const MERIDIAN_SCENE_PATH := "res://UI/Cockpit/Meridian/meridian_cockpit.tscn"
const KESTREL_SCENE_PATH := "res://UI/Cockpit/Kestrel/kestrel_cockpit.tscn"
const CDS_SCENE_PATH := "res://UI/Cockpit/CDS/cds_cockpit.tscn"
const HALCYON_SCENE_PATH := "res://UI/Cockpit/Halcyon/halcyon_cockpit.tscn"

@export_group("Ship systems")
@export var ship: RigidBody2D
@export var rooms: ShipRooms
@export var hangar: Hangar
@export var grinder: Grinder
@export var soft_points: ShipSoftPoints
@export var hardpoints: ShipHardpoints
@export var ship_damage: ShipDamage
@export var computer: ShipComputer # Optional: its messages go to the terminal log
@export var dispatch: MothershipDispatch # Optional: its messages go to the terminal log
@export var speed_fx: SpeedFx # Optional: the speed readout flashes with its overspeed alerts

@export_group("Readouts")
@export var pixels_per_meter: float = 1.0 # Speeds show in m/s. Set the world's scale here once it's decided
@export_range(0.0, 1.0) var cargo_caution_ratio: float = 0.85 # CARGO warning turns amber when the fullest store passes this; red when it's full
@export var low_fuel_ratio: float = 0.2
@export var impact_flash_time: float = 1.5 # s. How long IMPACT stays lit after a hit
@export var overspeed_tint: Color = Color(1.25, 0.6, 0.45) # Speed readout at the peak of an overspeed alert
@export var log_lines: int = 3 # Messages kept on the terminal, under the status lines
@export var terminal_max_lines: int = 5 # Lines the terminal screen shows, wrapped lines included. Status lines come first; the newest message always shows
@export var log_dim_color: Color = Color("3f7a2a") # Older terminal lines; the newest uses the label's own colour

@export_group("Hits")
@export var hit_sensitivity: float = 2.5 # Disturbance = sqrt(share of hull lost above impact_min_share) x this
@export_range(0.0, 0.1) var impact_min_share: float = 0.0025 # Share of the hull a hit must take to rattle the cockpit, light IMPACT and log. Slow bumps stay quiet
@export var max_garble: float = 0.5 # Share of terminal characters scrambled at full disturbance

@export_group("Sound")
## Plays whenever a new line appears on the terminal log. None yet: the sound is still to be made.
@export var log_sound: AudioStream
@export var log_sound_volume_db: float = -8.0
@export var log_sound_min_gap: float = 0.12 # s. Lines arriving closer together share one blip

var _log: PackedStringArray = []
var _impact_time_left: float = 0.0
var _was_corroding: bool = false
var _last_hull: float = -1.0
var _was_grinding: bool = false
var _terminal_text: String = ""
var _history: Array[String] = [] # See get_history()
var _run_time: float = 0.0 # s since the cockpit appeared. Stops while the game is paused
var _base_position: Vector2 # Where the layout put us; the rattle shakes around it
var _key_hints: HudKeyHints
var _uppercase: bool = true # Garrow shouts its labels; other brands write them in sentence case (see _label())
var _log_player: AudioStreamPlayer
var _last_log_sound_time: float = -INF # _run_time of the last blip

@onready var disturbance: CockpitDisturbance = %Disturbance


## The cockpit scene of a ship brand (HullDefinition.brand). Brands without one get Garrow's.
static func scene_for_brand(brand: StringName) -> PackedScene:
	match brand:
		&"meridian":
			return load(MERIDIAN_SCENE_PATH)
		&"kestrel":
			return load(KESTREL_SCENE_PATH)
		&"cds":
			return load(CDS_SCENE_PATH)
		&"halcyon":
			return load(HALCYON_SCENE_PATH)

	return load(GARROW_SCENE_PATH)


## Puts the cockpit of `brand` in place of the field scene's cockpit, before the scene enters the
## tree. Every node pointing at the old cockpit (map markers, ship menu) is moved to the new one.
static func swap_in(field: Node, brand: StringName) -> void:
	var old_cockpit := _find_cockpit(field)

	if old_cockpit == null:
		push_warning("Cockpit: no cockpit in the field scene")
		return

	var scene := scene_for_brand(brand)

	if old_cockpit.scene_file_path == scene.resource_path:
		return

	var new_cockpit := scene.instantiate() as Cockpit

	# The ship systems it reads (only those: tuning values belong to each cockpit's own scene)
	for property in old_cockpit.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.usage & PROPERTY_USAGE_STORAGE:
			if old_cockpit.get(property.name) is Node and property.name in new_cockpit:
				new_cockpit.set(property.name, old_cockpit.get(property.name))

	var parent := old_cockpit.get_parent()
	var index := old_cockpit.get_index()
	var cockpit_name := old_cockpit.name
	old_cockpit.name = &"OldCockpit"
	new_cockpit.name = cockpit_name
	parent.add_child(new_cockpit)
	parent.move_child(new_cockpit, index)
	new_cockpit.owner = old_cockpit.owner

	for node in _get_all_nodes(field):
		if node == old_cockpit or old_cockpit.is_ancestor_of(node):
			continue

		for property in node.get_property_list():
			if not property.usage & PROPERTY_USAGE_STORAGE:
				continue

			var value: Variant = node.get(property.name)

			if value is Node and value == old_cockpit:
				node.set(property.name, new_cockpit)

	parent.remove_child(old_cockpit)
	old_cockpit.free()


static func _get_all_nodes(root: Node) -> Array[Node]:
	var out: Array[Node] = [root]

	for child in root.get_children():
		out.append_array(_get_all_nodes(child))

	return out


static func _find_cockpit(root: Node) -> Cockpit:
	for node in _get_all_nodes(root):
		if node is Cockpit:
			return node as Cockpit

	return null


func _ready() -> void:
	assert(ship != null and rooms != null and hangar != null, "Cockpit: assign the ship systems in the inspector")
	assert(grinder != null and soft_points != null and hardpoints != null and ship_damage != null, "Cockpit: assign the ship systems in the inspector")

	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_to_group(&"cockpit")
	_build()
	get_viewport().size_changed.connect(_fit_to_viewport)
	_fit_to_viewport()
	_add_key_hints()
	refresh_key_texts()
	Settings.keybinds_changed.connect(refresh_key_texts) # Rebound in the pause menu

	soft_points.message.connect(_on_soft_point_message)
	rooms.room_message.connect(_add_log)
	grinder.message.connect(_add_log)
	hardpoints.cooldown_blocked.connect(_on_cooldown_blocked)
	hardpoints.weapon_message.connect(_on_weapon_message)
	hardpoints.active_pair_changed.connect(_on_active_pair_changed)
	_on_active_pair_changed(hardpoints.active_pair)
	ship_damage.hull_changed.connect(_on_hull_changed)
	ship_damage.destroyed.connect(_on_destroyed)

	if computer != null:
		computer.message.connect(_add_log)

	if dispatch != null:
		dispatch.message.connect(_add_log)

	GameState.factory_message.connect(_add_log) # The station's factories, over the radio
	GameState.radio_message.connect(_add_log) # Other pilots (CommsChannel)

	_last_hull = ship_damage.hull
	_setup_disturbance()
	_setup_log_sound()


func _process(delta: float) -> void:
	_run_time += delta
	_impact_time_left = maxf(_impact_time_left - delta, 0.0)

	if ship_damage.is_corroding() and not _was_corroding:
		_add_log("Toxic gas: the hull is corroding")

	_was_corroding = ship_damage.is_corroding()

	if grinder.is_working and not _was_grinding:
		_add_log("Grinder: cutting")

	_was_grinding = grinder.is_working
	_update_key_hints()
	_update_display(delta)
	_update_shake()


# --- For each cockpit to fill in


## Sets up the widgets that depend on the ship (counts of hardpoints and mounts...). Called once,
## before the first layout.
func _build() -> void:
	pass


## Places the cockpit on the screen. Called at start and whenever the window changes size.
func _fit_to_viewport() -> void:
	pass


## Shows the current readings. Called every frame.
func _update_display(_delta: float) -> void:
	pass


## Gives the widgets the keys bound to the hardpoint triggers, the soft points and the hangar door.
func _show_key_texts(_hard_keys: PackedStringArray, _soft_keys: PackedStringArray, _door_key: String) -> void:
	pass


## The active hardpoint pair changed (or the cockpit just started).
func _on_active_pair_changed(_pair: int) -> void:
	pass


## Hands the lights and screens to the disturbance (CockpitDisturbance.setup).
func _setup_disturbance() -> void:
	pass


## Where the guild contracts go (HudContracts), in screen px.
func get_contracts_position() -> Vector2:
	return Vector2.ZERO


## The band of the screen no panel covers, in screen px. Map markers stay inside it.
func get_free_view_rect() -> Rect2:
	return get_viewport_rect()


## How HudContracts draws itself in this cockpit.
func get_contracts_style() -> Dictionary:
	return {
		"font": null,
		"title": "GUILD CONTRACTS",
		"uppercase": true,
		"background": Color(CockpitPalette.SHADOW, 0.7),
		"strip": CockpitPalette.YELLOW,
		"title_color": CockpitPalette.YELLOW_LIT,
		"text": CockpitPalette.CREAM,
		"done": CockpitPalette.SCOPE,
	}


## Gives the key hints this cockpit's look. Garrow's is the widget's default.
func _style_key_hints(_hints: HudKeyHints) -> void:
	pass


## Where the key hints (rock bolter keys) go, in the cockpit's own space.
func _get_key_hints_rect() -> Rect2:
	return Rect2(240.0, 474.0, 800.0, 48.0)


# --- Shared


# Key caps show the real bindings. Call again after the player remaps a key.
func refresh_key_texts() -> void:
	var hard_keys := PackedStringArray()

	for i in hardpoints.get_slot_count():
		hard_keys.append(get_key_text(hardpoints.get_trigger_action(i)))

	var soft_keys := PackedStringArray()

	for i in soft_points.get_mount_count():
		soft_keys.append(get_key_text(soft_points.get_action(i)))

	_show_key_texts(hard_keys, soft_keys, get_key_text(&"toggle_hangar"))


static func get_key_text(action: StringName) -> String:
	if action.is_empty() or not InputMap.has_action(action):
		return "?"

	for event in InputMap.action_get_events(action):
		var mouse_event := event as InputEventMouseButton

		if mouse_event != null:
			return MOUSE_BUTTON_NAMES.get(mouse_event.button_index, "M%d" % mouse_event.button_index)

		var key_event := event as InputEventKey

		if key_event != null:
			var keycode := key_event.physical_keycode if key_event.physical_keycode != KEY_NONE else key_event.keycode
			return OS.get_keycode_string(keycode)

	return "?"


## A label in the cockpit's lettering: all caps (Garrow) or sentence case.
func _label(text: String) -> String:
	if _uppercase:
		return text.to_upper()

	if text.is_empty():
		return text

	return text.substr(0, 1).to_upper() + text.substr(1).to_lower()


# Every terminal line of the run, with the run time, for the ship menu's radio log.
func get_history() -> Array[String]:
	return _history


func _update_shake() -> void:
	disturbance.set_hull_ratio(ship_damage.get_hull_ratio())
	position = _base_position + disturbance.get_shake_offset() * scale


# --- Readings


func _get_speed() -> float:
	return ship.linear_velocity.length() / pixels_per_meter


## 0 = normal, up to 1 at the peak of an overspeed alert.
func _get_overspeed_alert() -> float:
	return speed_fx.alert if speed_fx != null else 0.0


## Positive turns clockwise on screen.
func _get_spin() -> float:
	return rad_to_deg(ship.angular_velocity)


## The spin's direction as an arrow, or "" when the ship is (almost) still.
func _get_spin_arrow() -> String:
	var spin := _get_spin()

	if spin > 0.5:
		return "↻"

	if spin < -0.5:
		return "↺"

	return ""


# How full the fullest store is: ore bins or ingot holds, whichever is closer to full. That's
# the one that stops the work when it fills (the grinder or the smelter waits).
func _get_cargo_ratio() -> float:
	var ratio := 0.0

	if rooms.get_ore_bin_capacity() > 0:
		ratio = float(rooms.get_ore_bin_cells()) / rooms.get_ore_bin_capacity()

	if rooms.get_ingot_capacity() > 0.0:
		ratio = maxf(ratio, rooms.get_ingot_units() / rooms.get_ingot_capacity())

	return clampf(ratio, 0.0, 1.0)


## All the fuel aboard, drop tanks included.
func _get_total_fuel_ratio() -> float:
	var capacity := rooms.get_fuel_capacity() + soft_points.get_fuel_capacity()
	return (rooms.get_fuel() + soft_points.get_fuel()) / capacity if capacity > 0.0 else 0.0


## The fuel in the ship's own tanks.
func _get_room_fuel_ratio() -> float:
	var capacity := rooms.get_fuel_capacity()
	return rooms.get_fuel() / capacity if capacity > 0.0 else 0.0


func _get_fuel_text() -> String:
	if soft_points.get_fuel_capacity() > 0.0:
		return "%d +%d DROP" % [roundi(rooms.get_fuel()), roundi(soft_points.get_fuel())]

	return "%d / %d" % [roundi(rooms.get_fuel()), roundi(rooms.get_fuel_capacity())]


func _get_cargo_warning() -> HudAnnunciator.State:
	var ratio := _get_cargo_ratio()

	if ratio >= 1.0:
		return HudAnnunciator.State.ALARM

	if ratio >= cargo_caution_ratio:
		return HudAnnunciator.State.CAUTION

	return HudAnnunciator.State.OFF


func _get_low_fuel_warning() -> HudAnnunciator.State:
	var ratio := _get_total_fuel_ratio()

	if ratio <= 0.0:
		return HudAnnunciator.State.ALARM

	if ratio < low_fuel_ratio:
		return HudAnnunciator.State.CAUTION

	return HudAnnunciator.State.OFF


func _get_impact_warning() -> HudAnnunciator.State:
	var is_hit := ship_damage.is_destroyed or _impact_time_left > 0.0

	if not is_hit and ship_damage.is_corroding():
		return HudAnnunciator.State.CAUTION

	return HudAnnunciator.State.ALARM if is_hit else HudAnnunciator.State.OFF


func _is_impact_lit() -> bool:
	return _impact_time_left > 0.0


func _is_smelting() -> bool:
	return rooms.get_smelter_cells() > 0


## Shows hardpoint slot `i` on a button: its weapon, its state, its cooldown.
func _show_hardpoint(button: HudHardpointButton, i: int) -> void:
	button.visible = i < hardpoints.get_slot_count()

	if not button.visible:
		return

	var weapon := hardpoints.get_weapon(i)

	if weapon == null:
		button.state = HudHardpointButton.State.EMPTY
		return

	button.title = _label(weapon.get_button_title())
	button.cooldown = weapon.get_cooldown_ratio()

	if weapon.get_part_health().is_broken():
		button.state = HudHardpointButton.State.BROKEN
	elif weapon.is_out_of_ammo():
		button.title = _label("No ammo")
		button.cooldown = 1.0 # Dark, nothing refilling
		button.state = HudHardpointButton.State.COOLDOWN
	elif button.cooldown > 0.0:
		button.state = HudHardpointButton.State.COOLDOWN
	elif Input.is_action_pressed(hardpoints.get_fire_action(i)):
		button.state = HudHardpointButton.State.FIRING
	else:
		button.state = HudHardpointButton.State.READY


# --- Key hints


# Over everything else: it's a prompt, not a panel.
func _add_key_hints() -> void:
	var rect := _get_key_hints_rect()
	_key_hints = HudKeyHints.new()
	_key_hints.position = rect.position
	_key_hints.size = rect.size
	_style_key_hints(_key_hints)
	add_child(_key_hints)


# Shows the keys of the first bolted rock bolter: swing in, swing out, let go.
func _update_key_hints() -> void:
	var hints: Array[Dictionary] = []

	for i in soft_points.get_mount_count():
		var bolter := soft_points.get_module(i) as RockBolter

		if bolter == null or bolter.state != RockBolter.State.LOCKED:
			continue

		var swing_in := bolter.is_swinging and Input.is_action_pressed(RockBolter.SWING_IN_ACTION)
		var swing_out := bolter.is_swinging and Input.is_action_pressed(RockBolter.SWING_OUT_ACTION)
		hints.append({ "key": get_key_text(RockBolter.SWING_IN_ACTION), "text": _label("Nose in"), "lit": swing_in })
		hints.append({ "key": get_key_text(RockBolter.SWING_OUT_ACTION), "text": _label("Nose out"), "lit": swing_out })
		hints.append({ "key": get_key_text(soft_points.get_action(i)), "text": _label("+ LMB: let go"), "lit": false })
		_key_hints.title = _label("Rock bolter  swing %+d°" % roundi(bolter.swing))
		break

	_key_hints.hints = hints


# --- Terminal


## Fills a terminal screen: the status lines (stores, ammo, rooms working), then as many log
## messages as still fit, newest last. Long lines wrap; the newest message always shows, even if it
## has to push the oldest ones out. `prompt` starts each line.
func _update_terminal(terminal: RichTextLabel, prompt: String = "> ") -> void:
	var lines := PackedStringArray()
	var garble := disturbance.level * max_garble

	for line in _get_status_lines():
		lines.append(_dim(_garble(prompt + line, garble)))

	for line in _get_alert_lines():
		lines.append(_garble(prompt + line, garble))

	var messages := PackedStringArray()

	for i in _log.size():
		var line := _garble(prompt + _log[i], garble).replace("[", "[lb]")
		messages.append(line if i == _log.size() - 1 else _dim(line))

	var text := "\n".join(lines + messages)

	if text == _terminal_text:
		return

	_terminal_text = text
	terminal.text = text

	while messages.size() > 1 and terminal.get_line_count() > terminal_max_lines:
		messages.remove_at(0)
		terminal.text = "\n".join(lines + messages)


func _get_status_lines() -> PackedStringArray:
	var lines := PackedStringArray()

	if rooms.has_ore_bin():
		lines.append("BIN %d/%d" % [rooms.get_ore_bin_cells(), rooms.get_ore_bin_capacity()])

	if rooms.get_ingot_capacity() > 0.0:
		lines.append("INGOT %d/%d" % [roundi(rooms.get_ingot_units()), roundi(rooms.get_ingot_capacity())])

	if rooms.get_smelter_capacity() > 0:
		lines.append("SMELT %d/%d" % [rooms.get_smelter_cells(), rooms.get_smelter_capacity()])

	if hardpoints.get_magazine_capacity() > 0:
		lines.append("AMMO %d/%d +%d" % [hardpoints.get_loaded_ammo(), hardpoints.get_magazine_capacity(), hardpoints.get_ammo()])

	var room_lines := PackedStringArray() # Rooms that work on their own share one line

	for room in rooms.rooms:
		if room != null and room.get_terminal_line() != "":
			room_lines.append(room.get_terminal_line())

	if not room_lines.is_empty():
		lines.append(" · ".join(room_lines))

	return lines


func _get_alert_lines() -> PackedStringArray:
	var lines := PackedStringArray()

	if hangar.count_stuck_canisters() > 0: # A canister in the hold and no room for its cargo
		lines.append("NO ROOM FOR TYPE")

	if hangar.count_stranded_gems() > 0: # A gem chunk in the hold and nowhere to put it
		lines.append("SPECIMEN ROOM FULL" if rooms.has_specimen_room() else "NO SPECIMEN ROOM")

	if grinder.is_crushing_gems(): # No specimen room: gems go to the ore bin as grit
		lines.append("CRUSHING GEMS: VALUE LOST")

	if ship_damage.is_corroding(): # A toxic gas cloud, outside or in the open hold
		lines.append("TOXIC GAS: HULL CORRODING")

	var hold_gas := hangar.gas.get_units() if hangar.gas != null else 0.0

	if hold_gas >= 1.0:
		match hangar.gas.holdup:
			HangarGas.Holdup.OPEN:
				lines.append("HOLD GAS %d: SHUT DOORS TO STORE" % floori(hold_gas))
			HangarGas.Holdup.CHUNKS:
				lines.append("HOLD GAS %d: CLEAR HOLD TO STORE" % floori(hold_gas))
			HangarGas.Holdup.NO_BLADDER:
				lines.append("HOLD GAS %d: NO GAS BLADDER" % floori(hold_gas))
			HangarGas.Holdup.FULL:
				lines.append("HOLD GAS %d: BLADDERS FULL" % floori(hold_gas))

	return lines


# Scrambles a share of the characters, like a terminal losing sync. Spaces are left alone so the
# lines keep their shape.
func _garble(line: String, amount: float) -> String:
	if amount <= 0.0:
		return line

	var garbled := line

	for i in garbled.length():
		if garbled[i] != " " and randf() < amount:
			garbled[i] = GARBLE_CHARACTERS[randi() % GARBLE_CHARACTERS.length()]

	return garbled


func _dim(line: String) -> String:
	return "[color=#%s]%s[/color]" % [log_dim_color.to_html(false), line]


# Every line also goes to the feedback event trail (Feedback): it's what the player read.
func _add_log(text: String) -> void:
	Feedback.log_event("terminal", text)
	_log.append(text)
	var seconds := floori(_run_time)
	_history.append("%02d:%02d  %s" % [floori(_run_time / 60.0), seconds % 60, text])

	while _history.size() > HISTORY_LINES:
		_history.remove_at(0)

	while _log.size() > log_lines:
		_log.remove_at(0)

	_play_log_sound()


func _setup_log_sound() -> void:
	_log_player = AudioStreamPlayer.new()
	_log_player.bus = &"SFX"
	_log_player.volume_db = log_sound_volume_db
	add_child(_log_player)


# A new line on the log. Silent until log_sound is set.
func _play_log_sound() -> void:
	if log_sound == null or _log_player == null:
		return

	if _run_time - _last_log_sound_time < log_sound_min_gap:
		return

	_last_log_sound_time = _run_time
	_log_player.stream = log_sound
	_log_player.play()


# --- Signals


func _on_soft_point_message(mount_index: int, text: String) -> void:
	var prefix := "%d: " % [mount_index + 1] if mount_index >= 0 else ""
	_add_log(prefix + text)


# Clicking again during a cooldown updates the last line instead of filling the log.
func _on_cooldown_blocked(weapon_name: String, time_left: float) -> void:
	var prefix := "%s: cooldown" % weapon_name
	var text := "%s %.1f s" % [prefix, time_left]

	if not _log.is_empty() and _log[_log.size() - 1].begins_with(prefix):
		_log[_log.size() - 1] = text
		return

	_add_log(text)


func _on_weapon_message(weapon_name: String, text: String) -> void:
	_add_log("%s: %s" % [weapon_name, text])


func _on_hull_changed() -> void:
	var lost := _last_hull - ship_damage.hull
	_last_hull = ship_damage.hull

	if lost <= 0.0 or ship_damage.max_hull <= 0.0:
		return

	var share := lost / ship_damage.max_hull

	if share < impact_min_share and not ship_damage.is_destroyed:
		return # A nudge: the hull still loses it, the cockpit doesn't make a scene

	_impact_time_left = impact_flash_time
	disturbance.hit(clampf(sqrt(share - impact_min_share) * hit_sensitivity, 0.0, 1.0))
	_add_log("IMPACT  hull -%d%%" % maxi(roundi(share * 100.0), 1))


func _on_destroyed() -> void:
	disturbance.lose_power()
	_add_log("POWER FAILURE")

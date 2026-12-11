class_name Keybinds
extends RefCounted

# The actions the player can rebind, by section, and how their inputs read on screen.
# Each action has SLOTS bindings: its first event in the Input Map, then an alternate.
# A rebound key is stored by its physical position (the same key on AZERTY and QWERTY), and shown
# with the label the player's keyboard layout gives it.
# Escape is the pause key: it can't be bound, and cancels a rebinding instead.
# Settings saves the actions that differ from the project's Input Map (get_overrides()) and puts
# them back at start (apply_overrides()).

const SLOTS: int = 2

# [action, name shown]. Actions missing from the Input Map are skipped.
const SECTIONS := [
	{ "name": "Flight", "actions": [
		[&"forward_thrust", "Forward"],
		[&"backward_thrust", "Reverse"],
		[&"left_thrust", "Strafe left"],
		[&"right_thrust", "Strafe right"],
		[&"left_turn", "Turn left"],
		[&"right_turn", "Turn right"],
		[&"kill_momentum", "Stop"],
		[&"match_velocity", "Match rock speed"],
	] },
	{ "name": "Hardpoints", "actions": [
		[&"hardpoint_left", "Left hardpoint"],
		[&"hardpoint_right", "Right hardpoint"],
		[&"switch_hardpoint_pair", "Next pair"],
		[&"hardpoint_mode", "Tool alt mode"],
		[&"show_aim_preview", "Aim preview (hold)"],
		[&"tractor_release", "Release tractor"],
		[&"net_tow", "Tow net"],
		[&"net_release", "Release net"],
	] },
	{ "name": "Soft points and rooms", "actions": [
		[&"soft_point_1", "Soft point 1"],
		[&"soft_point_2", "Soft point 2"],
		[&"soft_point_3", "Soft point 3"],
		[&"soft_point_4", "Soft point 4"],
		[&"soft_point_5", "Soft point 5"],
		[&"soft_point_6", "Soft point 6"],
		[&"soft_point_7", "Soft point 7"],
		[&"soft_point_8", "Soft point 8"],
		[&"soft_point_9", "Soft point 9"],
		[&"bolter_swing_in", "Bolter: nose in"],
		[&"bolter_swing_out", "Bolter: nose out"],
		[&"drone_mode", "Drone mode"],
		[&"toggle_hangar", "Hangar doors"],
	] },
	{ "name": "Ship", "actions": [
		[&"call_mothership", "Call mothership"],
		[&"comms", "Comms (open, answer with 1-4)"],
		[&"ship_menu", "Ship menu"],
		[&"map", "Map"],
		[&"toggle_balance_view", "Balance view"],
	] },
	{ "name": "General", "actions": [
		[&"feedback", "Send feedback"],
	] },
]

const MOUSE_NAMES := {
	MOUSE_BUTTON_LEFT: "Left mouse",
	MOUSE_BUTTON_RIGHT: "Right mouse",
	MOUSE_BUTTON_MIDDLE: "Middle mouse",
	MOUSE_BUTTON_XBUTTON1: "Mouse 4",
	MOUSE_BUTTON_XBUTTON2: "Mouse 5",
}
const WHEEL_BUTTONS: Array[MouseButton] = [
	MOUSE_BUTTON_WHEEL_UP,
	MOUSE_BUTTON_WHEEL_DOWN,
	MOUSE_BUTTON_WHEEL_LEFT,
	MOUSE_BUTTON_WHEEL_RIGHT,
]

static var _defaults: Dictionary[StringName, Array] = {} # Action -> its events in the project's Input Map


# Call once, before any override is applied.
static func capture_defaults() -> void:
	_defaults.clear()

	for action in get_actions():
		var events: Array = []

		for event in InputMap.action_get_events(action):
			events.append(event.duplicate())

		_defaults[action] = events


static func get_actions() -> Array[StringName]:
	var result: Array[StringName] = []

	for section in SECTIONS:
		for entry in section.actions:
			if InputMap.has_action(entry[0]):
				result.append(entry[0])

	return result


static func get_action_name(action: StringName) -> String:
	for section in SECTIONS:
		for entry in section.actions:
			if entry[0] == action:
				return entry[1]

	return String(action)


# The action's binding in `slot`, or null.
static func get_event(action: StringName, slot: int) -> InputEvent:
	var events := _get_bindings(action)
	return events[slot] if slot < events.size() else null


# Replaces the binding in `slot` (null clears it). Slots stay in order: clearing the first one
# moves the alternate up.
static func set_event(action: StringName, slot: int, event: InputEvent) -> void:
	var events: Array = _get_bindings(action)

	while events.size() <= slot:
		events.append(null)

	events[slot] = event
	_set_bindings(action, events)


static func reset_all() -> void:
	for action in _defaults:
		_set_bindings(action, _defaults[action].duplicate())


# Other actions bound to the same input.
static func get_conflicts(action: StringName, event: InputEvent) -> Array[StringName]:
	var result: Array[StringName] = []

	if event == null:
		return result

	for other in get_actions():
		if other == action:
			continue

		for other_event in _get_bindings(other):
			if is_same_input(event, other_event):
				result.append(other)

	return result


static func is_same_input(a: InputEvent, b: InputEvent) -> bool:
	if a is InputEventKey and b is InputEventKey:
		return _resolve_key(a) == _resolve_key(b)

	if a is InputEventMouseButton and b is InputEventMouseButton:
		return a.button_index == b.button_index

	return false


# "W", "Left mouse"... "" for null.
static func get_event_text(event: InputEvent) -> String:
	var mouse := event as InputEventMouseButton

	if mouse != null:
		return MOUSE_NAMES.get(mouse.button_index, "Mouse %d" % mouse.button_index)

	var key := event as InputEventKey

	if key != null:
		return OS.get_keycode_string(_resolve_key(key))

	return ""


# The first binding's text, for hints: "?" when unbound.
static func get_action_text(action: StringName) -> String:
	var event := get_event(action, 0)
	return get_event_text(event) if event != null else "?"


# A binding from what the player pressed. Null for inputs that can't be bound (wheel, motion).
static func make_binding(pressed: InputEvent) -> InputEvent:
	var key := pressed as InputEventKey

	if key != null:
		var binding := InputEventKey.new()
		binding.physical_keycode = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		return binding

	var mouse := pressed as InputEventMouseButton

	if mouse != null and not WHEEL_BUTTONS.has(mouse.button_index):
		var binding := InputEventMouseButton.new()
		binding.button_index = mouse.button_index
		return binding

	return null


# --- Saving


# Action -> serialized bindings, for every action that differs from the project's Input Map.
static func get_overrides() -> Dictionary:
	var result := {}

	for action in _defaults:
		var current := _serialize_all(_get_bindings(action))

		if current != _serialize_all(_defaults[action]):
			result[action] = current

	return result


static func apply_overrides(overrides: Dictionary) -> void:
	for action in overrides:
		if not _defaults.has(StringName(action)):
			continue

		var events: Array = []

		for data in overrides[action]:
			var event := _deserialize(data)

			if event != null:
				events.append(event)

		_set_bindings(StringName(action), events)


static func _serialize_all(events: Array) -> Array:
	var result: Array = []

	for event in events:
		var data := _serialize(event)

		if not data.is_empty():
			result.append(data)

	return result


static func _serialize(event: InputEvent) -> Dictionary:
	var key := event as InputEventKey

	if key != null:
		return { "physical": key.physical_keycode } if key.physical_keycode != KEY_NONE else { "keycode": key.keycode }

	var mouse := event as InputEventMouseButton

	if mouse != null:
		return { "mouse": mouse.button_index }

	return {}


static func _deserialize(data: Dictionary) -> InputEvent:
	if data.has("physical"):
		var key := InputEventKey.new()
		key.physical_keycode = data.physical
		return key

	if data.has("keycode"):
		var key := InputEventKey.new()
		key.keycode = data.keycode
		return key

	if data.has("mouse"):
		var mouse := InputEventMouseButton.new()
		mouse.button_index = data.mouse
		return mouse

	return null


# --- Input Map


# The action's key and mouse bindings, in order (other events, such as gamepad ones, are left alone).
static func _get_bindings(action: StringName) -> Array:
	var result: Array = []

	for event in InputMap.action_get_events(action):
		if event is InputEventKey or event is InputEventMouseButton:
			result.append(event)

	return result


static func _set_bindings(action: StringName, events: Array) -> void:
	for event in InputMap.action_get_events(action):
		if event is InputEventKey or event is InputEventMouseButton:
			InputMap.action_erase_event(action, event)

	for event in events:
		if event != null:
			InputMap.action_add_event(action, event)


# The key as the player's layout labels it.
static func _resolve_key(key: InputEventKey) -> Key:
	if key.physical_keycode != KEY_NONE:
		return DisplayServer.keyboard_get_keycode_from_physical(key.physical_keycode)

	return key.keycode

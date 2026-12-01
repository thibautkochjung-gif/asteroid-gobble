class_name ModuleGuide
extends RefCounted

# What the mechanic says about each module: what it does, how to use it, and a tip.
# The texts name keys with placeholders ({use}, {mode}...), filled with the player's own bindings
# when shown (get_key_text): the same text works on any keyboard layout and for any slot.
# {use} is the module's own key: LMB or RMB for a hardpoint (whichever its slot gets), the
# mount's number key for a soft point.
# Thruster models keep their description in their .tres (ThrusterModel.description): only the
# use and the tip are here.

const MOUSE_NAMES := {
	MOUSE_BUTTON_LEFT: "LMB",
	MOUSE_BUTTON_RIGHT: "RMB",
	MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_XBUTTON1: "Mouse 4",
	MOUSE_BUTTON_XBUTTON2: "Mouse 5",
}

# Placeholder -> input action.
const KEYS := {
	"mode": &"hardpoint_mode",
	"tow": &"net_tow",
	"net_release": &"net_release",
	"tractor_release": &"tractor_release",
	"switch": &"switch_hardpoint_pair",
	"aim": &"show_aim_preview",
	"swing_in": &"bolter_swing_in",
	"swing_out": &"bolter_swing_out",
	"stop": &"kill_momentum",
	"match": &"match_velocity",
	"menu": &"ship_menu",
	"doors": &"toggle_hangar",
	"drones": &"drone_mode",
	"balance": &"toggle_balance_view",
	"forward": &"forward_thrust",
	"back": &"backward_thrust",
	"left": &"left_thrust",
	"right": &"right_thrust",
	"turn_left": &"left_turn",
	"turn_right": &"right_turn",
	"click": &"hardpoint_left", # Uses an armed soft point
}

const HARDPOINTS := {
	HardpointWeapon.Type.LASER: {
		"does": "Cuts a straight tunnel through rock. The longer you charge, the deeper it goes: about 60 cells of soft rock at full charge, a third of that in tough rock.",
		"use": "Hold {use} to charge, release to fire. Aim with the mouse.",
		"tip": "Two tunnels that meet cut a chunk loose. Plan the cut before you fire.",
	},
	HardpointWeapon.Type.DRILL: {
		"does": "A drill on an arm. It finds the nearest rock in reach and bites off chunks along the soft rock.",
		"use": "Press {use} to turn it on, again to turn it off. The arm aims itself.",
		"tip": "Tough rock takes longer per bite. A hole you leave keeps its damage for a while, so you can come back to it.",
	},
	HardpointWeapon.Type.PROJECTILE_LAUNCHER: {
		"does": "Fires shells that knock chunks off the surface. Eight shots, then a reload.",
		"use": "Hold {use} to aim (a line shows where it lands), release to fire.",
		"tip": "Shells keep the ship's drift. If you're sliding sideways, so are they.",
	},
	HardpointWeapon.Type.GRABBER: {
		"does": "A claw on an arm. It picks up small chunks near the ship and drops them in the hold.",
		"use": "Press {use} to turn it on. Open the doors ({doors}), or it waits with the chunk in its claw.",
		"tip": "Tell it what to ignore in the ship menu ({menu}), so it stops bringing in plain rock.",
	},
	HardpointWeapon.Type.PLASMA_GUN: {
		"does": "A beam that burns away rock, cell after cell. It can't burn gems.",
		"use": "Hold {use}. The beam warms up for a moment, then burns where you aim.",
		"tip": "The tool for gems: burn the rock off a stone without losing any of it.",
	},
	HardpointWeapon.Type.NET_LAUNCHER: {
		"does": "Throws a very wide net on a cable. It closes around whatever it touches, and you tow the bundle.",
		"use": "Hold {use} to aim, release to throw. Then hold {use} to reel in, tap to let go. {tow} puts the bundle in tow, {net_release} drops it.",
		"tip": "Bundles don't go in the hold. Open the net next to the doors and pick the rocks up from there.",
	},
	HardpointWeapon.Type.SCANNER: {
		"does": "Sees through rock. Ore shows as a blurry heat map, with a short list of what it might be.",
		"use": "Hold {use} and sweep the line across a rock with the mouse.",
		"tip": "\"No ore\" only shows once you've swept the whole rock.",
	},
	HardpointWeapon.Type.PRECISION_SCANNER: {
		"does": "Sees through rock and shows the exact ore cells, the ore type and what they're worth.",
		"use": "Hold {use} and sweep the line across a rock with the mouse.",
		"tip": "Scan before you cut: you'll know where to put the laser.",
	},
	HardpointWeapon.Type.HYDRAULIC_SPLITTER: {
		"does": "Drives a wedge into a rock and cracks it in two along its weakest seam. Works on any size.",
		"use": "Press {use} to turn it on, again to turn it off. The arm finds the rock.",
		"tip": "The ram pushes the ship back. Thrust against it, or bolt yourself to the rock.",
	},
	HardpointWeapon.Type.TRACTOR_BEAM: {
		"does": "A cone of force that pulls loose rocks toward you, or pushes them away.",
		"use": "Hold {use}. {mode} flips between pull and push. Aim with the ship.",
		"tip": "A rock heavier than you pulls you to it instead.",
	},
	HardpointWeapon.Type.HEAVY_TRACTOR_BEAM: {
		"does": "A stronger, longer tractor beam.",
		"use": "Hold {use}. {mode} flips between pull and push. Aim with the ship.",
		"tip": "Strong enough to drag fair-sized rocks. Big ones still win.",
	},
	HardpointWeapon.Type.SMART_TRACTOR_BEAM: {
		"does": "A tractor beam that keeps hold of what it caught and guides chunks into the hold by itself.",
		"use": "Sweep the cone over chunks with {use}. They stay caught after you let go. {tractor_release} drops everything.",
		"tip": "Keep the doors open ({doors}): with them shut, chunks wait in front.",
	},
	HardpointWeapon.Type.BREACHING_LANCE: {
		"does": "Fires a lance that digs into a big rock and breaks it into a few large pieces.",
		"use": "Hold {use} to aim, release to fire.",
		"tip": "The pieces are sized for a big hold. On a small ship, they're too big.",
	},
	HardpointWeapon.Type.DEFLECTOR_PROW: {
		"does": "An armoured plate held out in front. Rocks glance off it without hurting the ship.",
		"use": "Press {use} to deploy it, again to stow it.",
		"tip": "It covers the doors: stow it to load the hold.",
	},
}

const SOFT_POINTS := {
	SoftPoint.Type.DROP_TANK: {
		"does": "Extra fuel outside the hull. The engines burn it first.",
		"use": "Hold {use} to drop it.",
		"tip": "A full tank on one side pulls the ship off balance. Drop it once it's empty.",
	},
	SoftPoint.Type.ROCK_BOLTER: {
		"does": "Bolts the ship to a rock with a strut and two cables. Ship and rock become one object.",
		"use": "Next to a rock, press {use} then {click} to bolt on. {use} and {click} again to let go. {swing_in} and {swing_out} swing the ship around the strut.",
		"tip": "Match the rock's speed first ({match}), or the bolts bounce off.",
	},
	SoftPoint.Type.BEACON_RACK: {
		"does": "Drops beacons. They stay where you leave them, show on the map, and you can fly back to them on a later trip.",
		"use": "Press {use} (a line shows where it goes), then {click} to drop one.",
		"tip": "Five at most. Name them so you remember why you came.",
	},
	SoftPoint.Type.HARPOON: {
		"does": "Fires a harpoon on a cable. Reel the catch in, or pull yourself to it.",
		"use": "Press {use} to aim, {click} to fire. Hold {use} to reel in. {use} and {click} again to let go.",
		"tip": "Mounted on a side, a heavy catch also turns the ship.",
	},
	SoftPoint.Type.CHARGE_RACK: {
		"does": "Charges that stick to rock. Each one blows a crater; several in a row cut along the line between them.",
		"use": "Press {use} to aim, {click} to throw a charge. Hold {use} to set them all off.",
		"tip": "Throw one into a laser tunnel to blow the rock from the inside.",
	},
	SoftPoint.Type.MAGNETIC_CLAMP: {
		"does": "Two magnet pads that grip a rock. Quicker than the bolter, but weaker.",
		"use": "With a rock against the pads, press {use} then {click}. Same again to let go.",
		"tip": "It only grips rocks with ore inside. If it won't hold, the rock is barren.",
	},
	SoftPoint.Type.BALLAST: {
		"does": "A heavy block. It only adds weight, to balance a lopsided ship.",
		"use": "Set its weight here. Hold {use} in flight to drop it.",
		"tip": "Auto-balance picks the weight for you. The balance drifts as your cargo fills up.",
	},
	SoftPoint.Type.PROBE_RACK: {
		"does": "Launches survey probes that drift away and reveal the ore in the rocks they pass.",
		"use": "Press {use} to aim, {click} to launch one.",
		"tip": "Pick probes back up: they're recharged and ready again.",
	},
	SoftPoint.Type.FLARE_RACK: {
		"does": "Bright markers that burn for a short time. Six in a rack.",
		"use": "Press {use} to aim, {click} to fire one.",
		"tip": "Mark a rock you want to come back to in the next few minutes.",
	},
	SoftPoint.Type.CACHE_BUOY: {
		"does": "A buoy that holds chunks for you while you fly off.",
		"use": "Press {use}, then {click} to drop it. Back near it, {use} and {click} make it let go of its chunks.",
		"tip": "An empty buoy goes back on the rack when you touch it gently.",
	},
	SoftPoint.Type.INGOT_CANISTER: {
		"does": "A canister for liquid ore from the ingot holds.",
		"use": "Press {use}, then {click}: it fills from the holds and goes overboard. Touch it gently to take it back.",
		"tip": "Ore is heavy. Leave a load next to a beacon and come back for it.",
	},
	SoftPoint.Type.ORE_CANISTER: {
		"does": "A canister for raw cells from the ore bins.",
		"use": "Press {use}, then {click}: it fills from the bins and goes overboard. Touch it gently to take it back.",
		"tip": "The fastest way to lighten a full ship.",
	},
	SoftPoint.Type.AMMO_BOX: {
		"does": "Extra rounds outside the hull. The launcher reloads from it first.",
		"use": "Hold {use} to drop it.",
		"tip": "Its weight goes first, so the balance comes back as you shoot.",
	},
}

const ROOMS := {
	Room.Type.SMELTER: {
		"does": "Melts chunks from the hold, then refines the melt into ore for the ingot holds.",
		"use": "Works on its own. Choose what it smelts in the ship menu ({menu}).",
		"tip": "Melting is quick, refining is slow. Rock gives a little ore too, about a tenth.",
	},
	Room.Type.FLASH_SMELTER: {
		"does": "A smelter that works twice as fast, but gets half as much out of plain rock.",
		"use": "Works on its own. Choose what it smelts in the ship menu ({menu}).",
		"tip": "Good when you only bring in ore and the hold keeps backing up.",
	},
	Room.Type.RECLAIM_SMELTER: {
		"does": "A smelter that gets three times as much ore out of plain rock.",
		"use": "Works on its own. Choose what it smelts in the ship menu ({menu}).",
		"tip": "Worth it when the rock around the ore is rich in traces.",
	},
	Room.Type.INGOT_HOLD: {
		"does": "Stores smelted ore. It takes far less room than raw cells.",
		"use": "Fills on its own from the smelter.",
		"tip": "The liquid pools at the back when you thrust, and the ship's balance moves with it.",
	},
	Room.Type.FUEL_TANK: {
		"does": "Fuel for the engines. A bigger slot holds more.",
		"use": "Nothing to do: the engines draw from it.",
		"tip": "Refuel at undock. Watch the alerts at 50, 20 and 10 %.",
	},
	Room.Type.AMMO: {
		"does": "Racks of rounds for the projectile launcher.",
		"use": "Nothing to do: the launcher reloads from it.",
		"tip": "Restocked at undock, like fuel.",
	},
	Room.Type.ORE_BIN: {
		"does": "Stores raw cells, one by one, as the grinder breaks chunks down.",
		"use": "Fills on its own. Choose what the grinder keeps in the ship menu ({menu}).",
		"tip": "Raw ore sells for the same as smelted ore. It just takes far more room.",
	},
	Room.Type.GYRO: {
		"does": "A reaction wheel. It cancels the spin that lopsided thrust gives the ship.",
		"use": "Works on its own. It never turns the ship for you.",
		"tip": "A bigger room cancels more of the spin.",
	},
	Room.Type.FAB_SHOP: {
		"does": "Makes rounds, lances, charges and probes out of rock cells from the ore bins.",
		"use": "Pick what it keeps topped up in the ship menu ({menu}).",
		"tip": "Keep some plain rock in the bins: it's the shop's raw material.",
	},
	Room.Type.ICE_STILL: {
		"does": "Turns water ice into fuel, as long as the tanks aren't full.",
		"use": "Works on its own. Keep ice with the grinder's settings ({menu}).",
		"tip": "With a smelter aboard, untick ice there, or it gets smelted first.",
	},
	Room.Type.SOUNDING: {
		"does": "Sends out a pulse every few seconds. Rocks with ore in range show on the map, even ones you haven't seen.",
		"use": "Works on its own. A bigger room reaches farther.",
		"tip": "It says where to look, not what's there. Bring a scanner for that.",
	},
	Room.Type.REPAIR: {
		"does": "Repairs parts during a trip with rock cells from the ore bins: thrusters, modules, doors. Never the hull.",
		"use": "Set which parts come first in the ship menu ({menu}).",
		"tip": "It brings a broken part back to working order before polishing a scratched one.",
	},
	Room.Type.SPECIMEN: {
		"does": "Keeps chunks whole: gems, and core samples for contracts.",
		"use": "Works on its own: the grinder leaves gem chunks to it.",
		"tip": "Cut the rock off a stone first. It leaves room for more stones.",
	},
	Room.Type.CACHE_CHUTE: {
		"does": "Packs cargo into canisters and sends them out, to a beacon or next to the ship.",
		"use": "Send canisters from the ship menu ({menu}). Grab or tow them into the hold to unpack.",
		"tip": "Canisters left next to a beacon are still there on your next trip.",
	},
	Room.Type.MULE_BAY: {
		"does": "Houses small drones. They fetch loose chunks for you, or dig where you tell them.",
		"use": "Hold {drones} to mark cells for them to dig. Set what they fetch in the ship menu ({menu}).",
		"tip": "Mules wear out as they work. Replace them at undock.",
	},
}

const COMPUTERS := {
	ComputerModule.Type.BASIC: {
		"does": "The standard flight computer. It stops the ship for you and matches a rock's speed.",
		"use": "{stop}: stop all motion and spin. Mouse on a rock, {match}: match its speed.",
		"tip": "Any thrust key takes back control at once.",
	},
	ComputerModule.Type.TRIM: {
		"does": "Corrects for the ship's lopsided mass. Forward thrust goes straight, turning doesn't push you sideways.",
		"use": "Works on its own while you fly. {stop} and {match} as usual.",
		"tip": "It doesn't undo a drift you already have.",
	},
	ComputerModule.Type.TRAJECTORY: {
		"does": "Draws the path you'll coast on. It turns red when you're going to hit something and slows time just before.",
		"use": "Works on its own. {stop} and {match} as usual.",
		"tip": "Only hits that would do damage set off the alarm.",
	},
}

const THRUSTERS := {
	ThrusterModel.Type.STOCK: "Fine to start with. Swap it once you know how you fly.",
	ThrusterModel.Type.ECON: "It pays for itself if you drop far out and fly a lot.",
	ThrusterModel.Type.HAMMER: "The easy upgrade: a full hold handles a lot better.",
	ThrusterModel.Type.BREACHER: "Keep an eye on the fuel gauge, and don't burn with rock right behind you.",
	ThrusterModel.Type.ARIA: "The best push for the fuel, if you can afford it.",
	ThrusterModel.Type.ION: "Start braking early: it takes a long time to stop.",
	ThrusterModel.Type.VECTOR: "Turn while you burn to curve around a rock.",
	ThrusterModel.Type.BRAKEMAN: "Braking is at half push, so start early.",
	ThrusterModel.Type.PLATED: "For pilots who bump into things.",
	ThrusterModel.Type.KETTLE: "Tell the grinder to keep ice ({menu}) and the RCS runs on it.",
}


# { "does", "use", "tip" } for a module, with the keys filled in. `slot_index` decides {use}.
static func get_entry(kind: int, type: int, slot_index: int, hardpoints_per_ship: int = 0) -> Dictionary:
	var entry: Dictionary = {}

	match kind:
		ModuleCatalog.Kind.HARDPOINT:
			entry = HARDPOINTS.get(type, {}).duplicate()
		ModuleCatalog.Kind.SOFT_POINT:
			entry = SOFT_POINTS.get(type, {}).duplicate()
		ModuleCatalog.Kind.ROOM:
			entry = ROOMS.get(type, {}).duplicate()
		ModuleCatalog.Kind.COMPUTER:
			entry = COMPUTERS.get(type, {}).duplicate()
		ModuleCatalog.Kind.MAIN_THRUSTER, ModuleCatalog.Kind.RCS_THRUSTER:
			entry = _get_thruster_entry(kind, type)

	var keys := _get_key_texts(kind, slot_index)

	for part in entry:
		entry[part] = (entry[part] as String).format(keys)

	if kind == ModuleCatalog.Kind.HARDPOINT and hardpoints_per_ship > 2 and entry.has("use"):
		entry["use"] += " This slot fires with pair %d: %s switches pairs." % [floori(slot_index / 2.0) + 1, keys["switch"]]

	return entry


static func _get_thruster_entry(kind: int, type: int) -> Dictionary:
	var model := ThrusterModel.load_type(type)
	var keys := "{forward}, {back}, {left}, {right}, {turn_left}, {turn_right}"
	var use := "Your usual flight keys: %s." % keys if kind == ModuleCatalog.Kind.RCS_THRUSTER else "{forward} to burn."

	if type == ThrusterModel.Type.BRAKEMAN:
		use = "{forward} to burn, {back} turns the jet forward to brake."

	return {
		"does": model.description,
		"use": use,
		"tip": THRUSTERS.get(type, ""),
	}


static func _get_key_texts(kind: int, slot_index: int) -> Dictionary:
	var keys := {}

	for placeholder in KEYS:
		keys[placeholder] = get_key_text(KEYS[placeholder])

	match kind:
		ModuleCatalog.Kind.HARDPOINT:
			var action := ShipHardpoints.LEFT_ACTION if slot_index % 2 == 0 else ShipHardpoints.RIGHT_ACTION
			keys["use"] = get_key_text(action)
		ModuleCatalog.Kind.SOFT_POINT:
			keys["use"] = get_key_text(StringName("soft_point_%d" % [slot_index + 1]))

	return keys


# The keys bound to an action, as printed on this player's keyboard: "Z", "LMB", "Mouse 4 / Alt".
static func get_key_text(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"

	var names: PackedStringArray = []

	for event in InputMap.action_get_events(action):
		var text := _get_event_text(event)

		if not text.is_empty() and not names.has(text):
			names.append(text)

	return " / ".join(names) if not names.is_empty() else "(unbound)"


static func _get_event_text(event: InputEvent) -> String:
	var key := event as InputEventKey

	if key != null:
		var keycode := key.keycode

		if key.physical_keycode != KEY_NONE:
			keycode = DisplayServer.keyboard_get_keycode_from_physical(key.physical_keycode)

		return OS.get_keycode_string(keycode)

	var mouse := event as InputEventMouseButton

	if mouse != null:
		return MOUSE_NAMES.get(mouse.button_index, "Mouse %d" % mouse.button_index)

	return ""

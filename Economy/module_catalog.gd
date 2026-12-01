class_name ModuleCatalog
extends RefCounted

# Every kind of module a ship can be fitted with, and the types of each: names, the mechanic's
# groups, which ones are never sold. Static only. Prices and what's fitted live in GameState.

enum Kind { ROOM, HARDPOINT, SOFT_POINT, COMPUTER, MAIN_THRUSTER, RCS_THRUSTER } # Saves store them as numbers: new kinds go at the end

# Modules that only exist built into a hull: the mechanic never sells them.
const NATIVE_ONLY := {
	Kind.HARDPOINT: [HardpointWeapon.Type.DISCOMBOBULATOR, HardpointWeapon.Type.RAM_DOORS],
	Kind.SOFT_POINT: [SoftPoint.Type.MAGNETIC_PICKER],
}

# How the mechanic's lists group each kind's types. Saves store the type numbers, so moving a type
# between groups or renaming a group is safe. A type left out of every group shows under "Other".
const TYPE_GROUPS := {
	Kind.ROOM: [
		["Smelting", [Room.Type.SMELTER, Room.Type.FLASH_SMELTER, Room.Type.RECLAIM_SMELTER]],
		["Storage", [Room.Type.ORE_BIN, Room.Type.INGOT_HOLD, Room.Type.FUEL_TANK, Room.Type.AMMO]],
		["Transfer", [Room.Type.CACHE_CHUTE, Room.Type.MULE_BAY]],
		["Workshop", [Room.Type.FAB_SHOP, Room.Type.REPAIR, Room.Type.ICE_STILL]],
		["Survey", [Room.Type.SOUNDING, Room.Type.SPECIMEN]],
		["Navigation", [Room.Type.GYRO]],
	],
	Kind.HARDPOINT: [
		["Mining", [HardpointWeapon.Type.LASER, HardpointWeapon.Type.DRILL, HardpointWeapon.Type.GRABBER, HardpointWeapon.Type.HYDRAULIC_SPLITTER]],
		["Scanning", [HardpointWeapon.Type.SCANNER, HardpointWeapon.Type.PRECISION_SCANNER]],
		["Tractor beams", [HardpointWeapon.Type.TRACTOR_BEAM, HardpointWeapon.Type.HEAVY_TRACTOR_BEAM, HardpointWeapon.Type.SMART_TRACTOR_BEAM]],
		["Combat", [HardpointWeapon.Type.PROJECTILE_LAUNCHER, HardpointWeapon.Type.PLASMA_GUN, HardpointWeapon.Type.NET_LAUNCHER, HardpointWeapon.Type.BREACHING_LANCE, HardpointWeapon.Type.DEFLECTOR_PROW]],
	],
	Kind.SOFT_POINT: [
		["Cargo", [SoftPoint.Type.INGOT_CANISTER, SoftPoint.Type.ORE_CANISTER, SoftPoint.Type.CACHE_BUOY]],
		["Supplies", [SoftPoint.Type.DROP_TANK, SoftPoint.Type.AMMO_BOX, SoftPoint.Type.FLARE_RACK]],
		["Survey", [SoftPoint.Type.PROBE_RACK, SoftPoint.Type.BEACON_RACK]],
		["Tools", [SoftPoint.Type.ROCK_BOLTER, SoftPoint.Type.HARPOON, SoftPoint.Type.CHARGE_RACK, SoftPoint.Type.MAGNETIC_CLAMP]],
		["Ballast", [SoftPoint.Type.BALLAST]],
	],
	Kind.COMPUTER: [
		["Flight computer", [ComputerModule.Type.BASIC, ComputerModule.Type.TRIM, ComputerModule.Type.TRAJECTORY]],
	],
	Kind.MAIN_THRUSTER: [
		["Standard", [ThrusterModel.Type.STOCK, ThrusterModel.Type.ECON, ThrusterModel.Type.HAMMER, ThrusterModel.Type.BREACHER, ThrusterModel.Type.ARIA]],
		["Special", [ThrusterModel.Type.ION, ThrusterModel.Type.VECTOR, ThrusterModel.Type.BRAKEMAN]],
	],
	Kind.RCS_THRUSTER: [
		["Standard", [ThrusterModel.Type.STOCK, ThrusterModel.Type.ECON, ThrusterModel.Type.HAMMER, ThrusterModel.Type.BREACHER, ThrusterModel.Type.ARIA]],
		["Special", [ThrusterModel.Type.PLATED, ThrusterModel.Type.KETTLE]],
	],
}


# Main engines and RCS sets are bought for one hull and sold back when swapped, as rooms are:
# their price comes from the hull's own stock set.
static func is_thruster_kind(kind: Kind) -> bool:
	return kind == Kind.MAIN_THRUSTER or kind == Kind.RCS_THRUSTER


# Kinds whose old module is sold back when replaced, instead of going to the spares.
static func is_sold_back(kind: Kind) -> bool:
	return kind == Kind.ROOM or is_thruster_kind(kind)


# The groups of a kind, as [name, types] pairs, in display order.
static func get_type_groups(kind: Kind) -> Array:
	var all_types := get_types(kind)
	var groups := []
	var placed := []

	for group in TYPE_GROUPS.get(kind, []):
		var types := []

		for type in group[1]:
			if all_types.has(type):
				types.append(type)
				placed.append(type)

		groups.append([group[0], types])

	var rest := []

	for type in all_types:
		if not placed.has(type):
			rest.append(type)

	if not rest.is_empty():
		groups.append(["Other", rest])

	return groups


static func get_type_name(kind: Kind, type: int) -> String:
	match kind:
		Kind.ROOM:
			return Room.TYPE_NAMES.get(type, "?")
		Kind.HARDPOINT:
			return HardpointWeapon.TYPE_NAMES.get(type, "?")
		Kind.COMPUTER:
			return ComputerModule.load_type(type).display_name
		Kind.MAIN_THRUSTER, Kind.RCS_THRUSTER:
			return ThrusterModel.load_type(type).display_name

	return SoftPoint.TYPE_NAMES.get(type, "?")


# Every type of that kind, by number. Not always 0 to n - 1: a removed type leaves a gap (SoftPoint.Type).
static func get_types(kind: Kind) -> Array:
	match kind:
		Kind.ROOM:
			return Room.Type.values()
		Kind.HARDPOINT:
			return HardpointWeapon.Type.values()
		Kind.COMPUTER:
			return ComputerModule.Type.values()
		Kind.MAIN_THRUSTER:
			return ThrusterModel.get_types_for(true)
		Kind.RCS_THRUSTER:
			return ThrusterModel.get_types_for(false)

	return SoftPoint.Type.values()

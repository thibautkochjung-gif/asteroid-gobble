class_name GrinderModel
extends Resource

# A grinder model: how the hold's grinder (Grinder) works, as a change from the hull's own stock
# grinder. Hulls set their stock speeds and size in their scene (the Collier's is big and fast, the
# Harrier's tiny): a model multiplies those, so an upgrade helps every hull the same way.
# Every model beats the basic drum. The price is credits, and weight: each model adds a share of
# the empty hull's mass (ShipMass), so a better grinder wants better engines.
# Each model is listed in Type and TYPE_PATHS, so the mechanic can sell it and loadouts can save it.

enum Type { BASIC, HAMMERMILL, FINES_RECLAIMER, TEARDOWN_DRUM, TWIN_DRUM } # Saves store them as numbers: new models go at the end

const TYPE_PATHS := {
	Type.BASIC: "res://Ship/Modules/Grinders/basic_drum.tres",
	Type.HAMMERMILL: "res://Ship/Modules/Grinders/hammermill.tres",
	Type.FINES_RECLAIMER: "res://Ship/Modules/Grinders/fines_reclaimer.tres",
	Type.TEARDOWN_DRUM: "res://Ship/Modules/Grinders/teardown_drum.tres",
	Type.TWIN_DRUM: "res://Ship/Modules/Grinders/twin_drum.tres",
}
const BASE_SALVAGE_KEEP: float = 0.3 # Keep equal to WreckSalvage.GRIND_KEEP: the basic drum's

@export var model: Type = Type.BASIC # Must match this file's entry in TYPE_PATHS
@export var display_name: String = "Basic drum"
@export var speed: float = 1.0 # Cuts and milling this many times faster than the hull's stock grinder
@export var ore_yield: float = 1.0 # Ore cells stored per ore cell milled. Above 1: dust from the rock around it, added up into whole cells
@export var rock_trace_bonus: float = 0.0 # Extra ore from kept rock cells: 1 = twice the traces (a cell of its rock's ore every 10 rock cells)
@export var salvage_keep: float = BASE_SALVAGE_KEEP # Chance a wreck's salvage cell survives the drum (WreckSalvage.get_ground_material)
@export var gem_grit: float = 1.0 # Grit stored per gem cell crushed (no specimen room aboard)
@export var size_ratio: float = 1.0 # Biggest rock it takes, times the stock grinder's max_grind_cells
@export var mass_ratio: float = 0.0 # Mass added, as a share of the empty hull's mass


static func load_type(type: int) -> GrinderModel:
	return load(TYPE_PATHS.get(type, TYPE_PATHS[Type.BASIC]))


# One line for the mechanic: what it does better than the basic drum, and its weight.
func get_summary() -> String:
	var parts := PackedStringArray()

	if speed > 1.0:
		parts.append("speed ×%s" % _short(speed))

	if ore_yield > 1.0:
		parts.append("ore %d%%" % roundi(ore_yield * 100.0))

	if rock_trace_bonus > 0.0:
		parts.append("rock traces ×%s" % _short(1.0 + rock_trace_bonus))

	if salvage_keep > BASE_SALVAGE_KEEP:
		parts.append("salvage kept %d%%" % roundi(salvage_keep * 100.0))

	if gem_grit > 1.0:
		parts.append("gem grit ×%s" % _short(gem_grit))

	if size_ratio > 1.0:
		parts.append("rocks ×%s" % _short(size_ratio))

	if mass_ratio > 0.0:
		parts.append("+%d%% hull mass" % roundi(mass_ratio * 100.0))

	return " · ".join(parts) if not parts.is_empty() else "stock"


static func _short(value: float) -> String:
	return str(snappedf(value, 0.01)).trim_suffix(".0")

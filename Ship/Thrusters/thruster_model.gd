class_name ThrusterModel
extends Resource

# A thruster model sold by the mechanic. A ship has one main engine model (every nozzle with the
# forward_thrust role) and one RCS model (all the other nozzles): the mechanic swaps a whole set.
# Every number is a ratio of the hull's own stock nozzle (its thrust_force, fuel_per_second and
# toughness in the hull scene), so the same model gives more on a big ship than on a small one.
# The price is a ratio too, of the hull's stock set (GameState.get_module_price).
# Thruster.set_model() applies it to a nozzle, ThrusterFX.apply_model() to its flame, and
# HullArt draws the housing that goes with `look`.
# Each model is listed in Type and TYPE_PATHS, so the mechanic can sell it and loadouts can save it.

enum Type { STOCK, ECON, HAMMER, BREACHER, ARIA, ION, VECTOR, BRAKEMAN, PLATED, KETTLE }
enum Fits { BOTH, MAIN, RCS }

const TYPE_PATHS := {
	Type.STOCK: "res://Ship/Thrusters/Models/stock.tres",
	Type.ECON: "res://Ship/Thrusters/Models/econ.tres",
	Type.HAMMER: "res://Ship/Thrusters/Models/hammer.tres",
	Type.BREACHER: "res://Ship/Thrusters/Models/breacher.tres",
	Type.ARIA: "res://Ship/Thrusters/Models/aria.tres",
	Type.ION: "res://Ship/Thrusters/Models/ion.tres",
	Type.VECTOR: "res://Ship/Thrusters/Models/vector.tres",
	Type.BRAKEMAN: "res://Ship/Thrusters/Models/brakeman.tres",
	Type.PLATED: "res://Ship/Thrusters/Models/plated.tres",
	Type.KETTLE: "res://Ship/Thrusters/Models/kettle.tres",
}

@export var model: Type = Type.STOCK # Must match this file's entry in TYPE_PATHS. Also picks the housing HullArt draws
@export var display_name: String = "Stock"
@export var maker: String = "" # Shown in the mechanic's tooltip. Empty: the hull's own
@export var maker_short: String = "" # Same, in the options list
@export var fits: Fits = Fits.BOTH
@export_multiline var description: String = ""

@export_group("Stats")
@export var price_ratio: float = 1.0 # Times the hull's stock set
@export var thrust_ratio: float = 1.0
@export var fuel_ratio: float = 1.0 # Fuel per second at full thrust. Efficiency is thrust_ratio / fuel_ratio
@export var toughness_ratio: float = 1.0
@export var mass_per_kilothrust: float = 0.0 # Mass added (or taken off, below 0) per 1 000 of the stock nozzle's thrust

@export_group("Special")
@export var hot_exhaust: bool = true # The plume pushes what it hits and tears up rock (Thruster.apply_exhaust). RCS nozzles at Thruster.RCS_SHARE
@export var exhaust_push_ratio: float = 0.15 # Push on a body in the plume, as a share of the nozzle's thrust, at the nozzle
@export var exhaust_burn_rate: float = 0.2 # Cells of hardness 1 torn off per second at full thrust, at the nozzle (times Thruster.EXHAUST_BURN_SCALE)
@export_range(0.0, 45.0) var gimbal_degrees: float = 0.0 # Main engines only: the nozzle swivels this far to help turns
@export_range(0.0, 1.0) var reverse_ratio: float = 0.0 # Main engines only: backward push, as a share of the forward one
@export var burns_ice: bool = false # Runs on water ice from the ore bins, on fuel when there's none
@export var steam_per_ice_cell: float = 3.0 # Fuel units one ice cell stands in for

@export_group("Flame")
@export var flame_length: float = 1.0 # Times the hull's flame
@export var flame_width: float = 1.0
@export var recolor: bool = false # Off: the hull's own flame colours
@export var core_color: Color = Color(1.0, 0.97, 0.85)
@export var mid_color: Color = Color(1.0, 0.55, 0.15)
@export var outer_color: Color = Color(0.85, 0.12, 0.04)
@export var hot_mid_color: Color = Color(1.0, 0.88, 0.8) # At full burn (main engines)
@export var hot_outer_color: Color = Color(1.0, 0.4, 0.3)
@export var brightness: float = -1.0 # Below 0: keep the hull's
@export var flicker: float = -1.0
@export var distortion: float = -1.0
@export_range(0.0, 1.0) var shock_diamonds: float = 0.0 # Bright bands along the plume


static func load_type(type: int) -> ThrusterModel:
	return load(TYPE_PATHS.get(type, TYPE_PATHS[Type.STOCK]))


# The models that go on main engines (is_main) or on an RCS set, in Type order.
static func get_types_for(is_main: bool) -> Array:
	var types := []

	for type in Type.values():
		var fits_here := load_type(type).fits
		var wanted := Fits.MAIN if is_main else Fits.RCS

		if fits_here == Fits.BOTH or fits_here == wanted:
			types.append(type)

	return types


# Thrust per unit of fuel, against the stock nozzle. 1 = same.
func get_efficiency() -> float:
	return thrust_ratio / fuel_ratio if fuel_ratio > 0.0 else 0.0


# One short line for the mechanic's list: maker, thrust and efficiency against the stock set.
func get_summary() -> String:
	var parts: PackedStringArray = []

	if not maker_short.is_empty():
		parts.append(maker_short)

	parts.append("thrust ×%s" % String.num(thrust_ratio, 2))
	parts.append("eff. %d%%" % roundi(get_efficiency() * 100.0))

	if not is_equal_approx(toughness_ratio, 1.0):
		parts.append("tough ×%s" % String.num(toughness_ratio, 1))

	return " · ".join(parts)

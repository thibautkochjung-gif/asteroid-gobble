class_name FactoryRecipe
extends Resource

# One production line a station factory can run (Factories). Each cycle takes `inputs` from the
# player's bay and pays its staff, then, after cycle_time seconds of time out in the belt, puts
# output_amount of the product back in the bay.
# Inputs are keyed by CellMaterials.Id. SOFT_ROCK stands for any rock: the factory takes regolith
# first, then basalt.
# Numbers come from the "Recipes" tab of the Economy balance sheet on the Drive.

enum Archetype { RELATIVE_VALUE, ABSOLUTE_VALUE, FAST, CHEAP }

const ARCHETYPE_NAMES: Array[String] = ["Best value per input", "Biggest margin per cycle", "Fast", "Cheap to run"]

@export var id: StringName = &""
@export var output_id: CellMaterials.Id = CellMaterials.Id.STEEL_PLATE
@export var output_amount: int = 1
@export var inputs: Dictionary[int, int] = {}
@export var cycle_time: float = 60.0 # s of time out in the belt
@export var staff: int = 1 # Paid per cycle: staff × staff_wage_per_hour × cycle_time
@export var archetype: Archetype = Archetype.FAST
@export var guild_rank: int = 2 # Guild rank needed to pick this recipe


func get_display_name() -> String:
	return CellMaterials.get_material(output_id).display_name


func get_archetype_name() -> String:
	return ARCHETYPE_NAMES[archetype]


# What the staff costs for one cycle.
func get_staff_cost(wage_per_hour: float) -> int:
	return roundi(staff * wage_per_hour * cycle_time / 3600.0)


# "5 iron + 2 water ice"
func get_inputs_text() -> String:
	var parts: Array[String] = []

	for input_id in inputs:
		parts.append("%d %s" % [inputs[input_id], get_input_name(input_id).to_lower()])

	return " + ".join(parts)


static func get_input_name(input_id: int) -> String:
	if CellMaterials.is_rock(input_id):
		return "Rock"

	return CellMaterials.get_material(input_id).display_name

class_name Factory
extends RefCounted

# One factory the player leases at the station: the recipe it runs and where it is in its cycle.
# The rules live in Factories.

enum Status { IDLE, RETOOLING, RUNNING, STARVED, NO_FUNDS }

var recipe_id: StringName = &"" # Empty: no recipe picked yet
var progress: float = 0.0 # s into the current cycle
var in_cycle: bool = false # The cycle's inputs and staff are paid for
var retool_left: float = 0.0 # s of time in the belt before it can start a cycle after a recipe change
var status: Status = Status.IDLE
var missing_id: int = -1 # The input it ran out of, when STARVED


func to_dict() -> Dictionary:
	return {
		"recipe": String(recipe_id),
		"progress": progress,
		"in_cycle": in_cycle,
		"retool_left": retool_left,
	}


static func from_dict(data: Dictionary) -> Factory:
	var factory := Factory.new()
	factory.recipe_id = StringName(data.get("recipe", ""))
	factory.progress = float(data.get("progress", 0.0))
	factory.in_cycle = bool(data.get("in_cycle", false))
	factory.retool_left = float(data.get("retool_left", 0.0))
	return factory

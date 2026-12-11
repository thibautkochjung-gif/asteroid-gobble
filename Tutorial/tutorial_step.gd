class_name TutorialStep
extends RefCounted

# One line of a lesson, shown on the objective strip (TutorialStrip) by the TutorialDirector.
# `text` and `hint` may hold {action} placeholders: they become key caps with the player's own
# bindings (an input action's name, like {forward_thrust}).
# A step is done when the director's fact `check` reaches `goal`. A step done before its turn
# (the player drilled before matching speed) is skipped when its turn comes.
# An info step only tells something: it waits until its fact reaches the goal (Fact.NONE: right
# away), shows for show_time seconds, then moves on.

enum Fact {
	NONE,
	FORWARD, # 1 once the forward thrust key was pressed
	TURN, # 1 once a turn key was pressed
	STRAFE, # 1 once both strafe keys were pressed (not necessarily together)
	SETTLED, # 1 once the computer stopped the ship (kill key pressed, then still)
	NEAR_ROCK, # 1 once the ship got close to the marked rock
	MATCHED, # 1 once the ship matched a rock's drift
	MATCH_ORDERED, # 1 once the computer was told to match a rock (the match key, mouse on a rock)
	DRILL_ON, # 1 once the drill ran
	DRILL_CHUNK, # Chunks the drill broke off
	DUG, # Drill chunks plus laser shots: any cut into rock
	CHUNKS_IN, # Chunks that came into the hold
	GRINDER_CUT, # 1 once the grinder cut a chunk too big for the rooms
	GRINDER_DUMPED, # 1 once the grinder threw a whole chunk out (nothing in it is kept: plain rock, by default)
	LASER_FIRED, # Laser shots
	CHARGES_ARMED, # 1 once the charge rack was armed
	CHARGES_PLANTED, # Most charges planted at once
	CHARGES_SPLIT, # Rocks split by charges
	BOLTER_LOCKED, # 1 once the rock bolter bolted on
	BOLTER_SWING, # Widest swing while bolted, degrees
	BOLTER_RELEASED, # 1 once the bolter let go after bolting on
	ORE_UNITS, # Ore aboard, units
	HOLD_TAB, # 1 once the ship menu showed the Hold tab
	CALLED, # 1 once the pickup was called
	NEAR_SLOT, # 1 once the ship got close to its slot on the pickup
	DOCKED, # 1 once the docking started
}

enum Marker { NONE, ROCK, SLOT }

var id: StringName
var text: String
var hint: String = "" # Added under the text when the player is stuck on the step. Empty: none
var hint_delay: float = -1.0 # s on the step before the hint shows. Negative: the director's default
var check: Fact = Fact.NONE
var goal: float = 1.0
var marker: Marker = Marker.NONE # What the world brackets while the step shows
var is_info: bool = false
var show_time: float = 4.0 # s. Info steps only
var max_wait: float = 20.0 # s an info step waits for its fact before it's dropped
var counts_from_start: bool = false # Only what happens while the step shows counts toward the goal


static func task(step_id: StringName, step_text: String, step_check: Fact, step_goal: float, step_hint: String, step_marker: Marker = Marker.NONE) -> TutorialStep:
	var step := TutorialStep.new()
	step.id = step_id
	step.text = step_text
	step.check = step_check
	step.goal = step_goal
	step.hint = step_hint
	step.marker = step_marker
	return step


static func info(step_id: StringName, step_text: String, wait_for: Fact = Fact.NONE, seconds: float = 4.0, step_marker: Marker = Marker.NONE) -> TutorialStep:
	var step := TutorialStep.new()
	step.id = step_id
	step.text = step_text
	step.check = wait_for
	step.is_info = true
	step.show_time = seconds
	step.marker = step_marker
	return step


# The hint shows with the line, not only when the player is stuck.
func hint_at_once() -> TutorialStep:
	hint_delay = 0.0
	return self


# The goal counts from the moment the step shows: what the player did before doesn't tick it.
func from_now() -> TutorialStep:
	counts_from_start = true
	return self

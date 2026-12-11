class_name ShakedownLesson
extends RefCounted

# Every line of the shakedown run, in order (see the Tutorials and Help Menu doc on the Drive).
# The ship is a kitted Meridian Commuter: drill on LMB, laser on RMB, demolition charges on mount 1,
# a rock bolter on mount 3 (GameState.make_shakedown_ship). Keep the keys below in step with it.
# One verb per prompt, 12 words at most on the main line. Placeholders: see TutorialStep.
# hint_at_once(): the hint shows with the line, for what the player must know before trying.

const Fact := TutorialStep.Fact
const Marker := TutorialStep.Marker


static func get_steps() -> Array[TutorialStep]:
	var steps: Array[TutorialStep] = []

	# Flying
	steps.append(TutorialStep.task(&"clear", "Clamps away. Burn forward to clear the train. {forward_thrust}", Fact.FORWARD, 1.0,
			"Press {forward_thrust}. Nothing slows you down out here."))
	steps.append(TutorialStep.task(&"turn", "Turn her around. {left_turn} {right_turn}", Fact.TURN, 1.0,
			"Press {left_turn} or {right_turn}. She keeps turning until you turn the other way."))
	steps.append(TutorialStep.info(&"brand", "Meridian build: the trim computer keeps her flying straight."))
	steps.append(TutorialStep.task(&"strafe", "Slide sideways. {left_thrust} {right_thrust}", Fact.STRAFE, 1.0,
			"Use both keys. Each burn adds speed until you burn back."))
	steps.append(TutorialStep.task(&"stop", "Let the computer stop you. {kill_momentum}", Fact.SETTLED, 1.0,
			"Press {kill_momentum} once, then keep off the flight keys. Any burn cancels the stop."))

	# Getting to a rock
	steps.append(TutorialStep.task(&"approach", "Rock ahead, marked. Get close.", Fact.NEAR_ROCK, 1.0,
			"Burn toward the brackets, then {kill_momentum} to brake. Touch any flight key and the brake lets go.", Marker.ROCK).hint_at_once())

	# The drill and the hold
	steps.append(TutorialStep.task(&"drill", "Drill on. {hardpoint_left}", Fact.DRILL_ON, 1.0,
			"The arm only goes for rock within its reach. Park right next to it.", Marker.ROCK).hint_at_once())
	steps.append(TutorialStep.info(&"ore", "Coloured cells are ore. Plain rock is worth a tenth.", Fact.DRILL_CHUNK, 1.0, Marker.ROCK))
	steps.append(TutorialStep.task(&"match", "Chunks drift off. Mouse on one, then match it. {match_velocity}", Fact.MATCH_ORDERED, 1.0,
			"The computer keeps you moving with whatever the mouse was on.", Marker.ROCK))
	steps.append(TutorialStep.task(&"scoop", "Doors open. {toggle_hangar} Scoop the chunks.", Fact.CHUNKS_IN, 3.0,
			"Fly the open mouth slowly over the loose chunks."))

	# The laser
	steps.append(TutorialStep.task(&"laser", "Laser: hold {hardpoint_right} to charge, release to fire.", Fact.LASER_FIRED, 1.0,
			"Hold until the beam turns green, then let go.", Marker.ROCK))

	# Demolition charges
	steps.append(TutorialStep.task(&"charges_arm", "Arm the charges. {soft_point_1}", Fact.CHARGES_ARMED, 1.0,
			"Press {soft_point_1}: the throw line shows where a charge goes."))
	steps.append(TutorialStep.task(&"charges_throw", "Throw two at the same rock. {hardpoint_left}", Fact.CHARGES_PLANTED, 2.0,
			"Arm with {soft_point_1} before each throw. Both must stick to one rock.", Marker.ROCK))
	steps.append(TutorialStep.task(&"charges_blow", "Hold {soft_point_1} to blow them. The rock splits between.", Fact.CHARGES_SPLIT, 1.0,
			"Two charges on the same rock cut along the line between them."))

	# The rock bolter
	steps.append(TutorialStep.task(&"bolt", "Bolt onto a rock. {soft_point_3}, then {hardpoint_left}", Fact.BOLTER_LOCKED, 1.0,
			"Come in slow, right side to the rock. Too fast and the pitons bounce off.", Marker.ROCK))
	steps.append(TutorialStep.task(&"swing", "Swing the nose in. {bolter_swing_in} {bolter_swing_out}", Fact.BOLTER_SWING, 15.0,
			"Hold {bolter_swing_in}. The drill can then reach the face you're bolted to."))
	steps.append(TutorialStep.task(&"release", "Let go: {soft_point_3}, then {hardpoint_left}", Fact.BOLTER_RELEASED, 1.0,
			"Same keys as bolting on."))

	# Filling up and going home
	steps.append(TutorialStep.task(&"dig", "Ore only shows near the surface. Dig in.", Fact.DUG, 1.0,
			"Drill or fire the laser into a rock. The dark core hides more.").from_now())
	steps.append(TutorialStep.task(&"hold", "Look at what's in your hold. {ship_menu}", Fact.HOLD_TAB, 1.0,
			"Press {ship_menu}. The Hold tab lists what's aboard."))
	steps.append(TutorialStep.task(&"call", "Call the train home. {call_mothership}", Fact.CALLED, 1.0,
			"Press {call_mothership}, then confirm."))
	steps.append(TutorialStep.task(&"catch", "Catch it. Your slot is lit.", Fact.NEAR_SLOT, 1.0,
			"The train never turns toward you. Burn to meet it.", Marker.SLOT))
	steps.append(TutorialStep.task(&"dock", "Drift onto your slot, slowly.", Fact.DOCKED, 1.0,
			"Come in slow and line up with the lit slot.", Marker.SLOT))

	return steps


# Lines that cut in once, whenever their fact first happens, from the given step on. Each is an
# info step; the step that was showing comes back after it.
static func get_interjections() -> Array[TutorialStep]:
	var lines: Array[TutorialStep] = []
	lines.append(TutorialStep.info(&"grinder", "Too big? The grinder cuts it down.", Fact.GRINDER_CUT, 4.0))
	lines.append(TutorialStep.info(&"grinder_dump", "Plain rock, so the grinder dumped it. Pick what it keeps: {ship_menu}, Modules.", Fact.GRINDER_DUMPED, 7.0))
	return lines


# Step from which each interjection may fire (index in get_steps()): the grinder lines after the scoop.
static func get_interjection_start(interjection_id: StringName) -> StringName:
	match interjection_id:
		&"grinder", &"grinder_dump":
			return &"scoop"

	return &""

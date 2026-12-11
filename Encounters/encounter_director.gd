class_name EncounterDirector
extends Node2D

# Starts the random encounters (Encounter subclasses, KINDS) during a run.
#
# Decided per run, not per minute. When the run starts (_ready), each kind rolls once: its chance
# is ramp x the runs gone by since it was last met (GameState.get_encounter_runs, saved), at most 1.
# So right after a meeting it can't happen on the next run, and it gets likelier with each run
# without it. A ramp of 0.06 averages one meeting every 6 runs or so.
# A kind that rolled in comes up at a random time between first_check_delay and
# first_check_delay + arrival_spread seconds in space; if it can't start then (no rock to sit next
# to), it tries again every check_interval. Only a meeting that starts resets the count: a short
# run that ended before it doesn't.
# One encounter at a time.
#
# Also owns the radio (CommsChannel) and its HUD panel (CommsPanel), built in _ready().
# Keep this node at the scene's origin, untransformed: the encounters' ships are its children.

const GROUP: StringName = &"encounter_director"

# Kind -> [script, ramp]. Ramp: chance per run gone by since the last meeting (see the header).
const KINDS: Dictionary[StringName, Array] = {
	&"territorial_miner": [preload("res://Encounters/territorial_miner.gd"), 0.06],
}

@export var first_check_delay: float = 90.0 # s in space before an encounter can start
@export var arrival_spread: float = 240.0 # s after that: when a planned encounter comes up, at random
@export var check_interval: float = 20.0 # s between tries, once one is due

var comms: CommsChannel
var panel: CommsPanel
var active: Encounter
var count_this_run: int = 0

var _time_in_space: float = 0.0
var _check_timer: float = 0.0
var _planned: Dictionary[StringName, float] = {} # Kind rolled in for this run -> s in space when it's due
var _rolls := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group(GROUP)
	_rolls.randomize()
	_plan_run()

	comms = CommsChannel.new()
	comms.name = "CommsChannel"
	add_child(comms)

	panel = CommsPanel.new()
	panel.name = "CommsPanel"
	panel.comms = comms
	add_child(panel)


static func find(tree: SceneTree) -> EncounterDirector:
	return tree.get_first_node_in_group(GROUP) as EncounterDirector


static func find_player_damage(tree: SceneTree) -> ShipDamage:
	return tree.get_first_node_in_group(ShipDamage.GROUP) as ShipDamage


static func find_player_ship(tree: SceneTree) -> RigidBody2D:
	var damage := find_player_damage(tree)

	if damage == null or not is_instance_valid(damage.ship):
		return null

	return damage.ship


func _physics_process(delta: float) -> void:
	if not _is_in_space():
		return

	_time_in_space += delta

	if active != null or _planned.is_empty():
		return

	_check_timer -= delta

	if _check_timer > 0.0:
		return

	_check_timer = check_interval

	if not Edition.has_feature(Edition.Feature.ENCOUNTERS):
		return

	for kind in _planned:
		if _time_in_space >= _planned[kind]:
			start(kind)
			return


# Starts this kind of encounter now. False if one is already on, or it can't happen here.
func start(kind: StringName) -> bool:
	if active != null or not KINDS.has(kind):
		return false

	var damage := find_player_damage(get_tree())

	if damage == null or damage.is_destroyed:
		return false

	var encounter: Encounter = (KINDS[kind][0] as GDScript).new()
	encounter.name = String(kind).to_pascal_case()
	encounter.director = self
	encounter.comms = comms
	encounter.ship = damage.ship
	encounter.ship_damage = damage
	encounter.field = AsteroidField.find(get_tree())
	encounter.depth = _get_depth(encounter.field)
	encounter.rolls.randomize()
	add_child(encounter)

	if not encounter.begin():
		encounter.queue_free()
		return false

	active = encounter
	count_this_run += 1
	_planned.erase(kind)
	GameState.reset_encounter_runs(kind)
	encounter.finished.connect(_on_finished.bind(encounter))
	print("Encounter: %s" % encounter.get_title())
	Feedback.log_event("encounter_start", "%s, %.0f s into the run" % [encounter.get_title(), _time_in_space])
	return true


# Rolls each kind once for this run (see the header), then counts the run for it.
func _plan_run() -> void:
	if GameState.is_shakedown: # The first run teaches the basics: nobody turns up
		return

	for kind: StringName in KINDS:
		var ramp: float = KINDS[kind][1]
		var chance := minf(1.0, ramp * GameState.get_encounter_runs(kind))

		if _rolls.randf() < chance:
			_planned[kind] = first_check_delay + _rolls.randf() * arrival_spread

		GameState.count_encounter_run(kind)


func _is_in_space() -> bool:
	var damage := find_player_damage(get_tree())

	if damage == null or damage.is_destroyed:
		return false

	var field := AsteroidField.find(get_tree())
	return field != null and field.is_loaded()


func _get_depth(field: AsteroidField) -> float:
	if field == null or field.belt == null:
		return 0.3

	return clampf(field.drop_km.x / field.belt.depth_km, 0.0, 1.0)


func _on_finished(encounter: Encounter) -> void:
	Feedback.log_event("encounter_end", encounter.get_title())

	if active == encounter:
		active = null

	encounter.queue_free()

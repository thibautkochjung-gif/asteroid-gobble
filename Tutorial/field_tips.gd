class_name FieldTips
extends Node

# One-off tips in the field, each shown once per save (GameState.tutorial_seen) and only with tips
# on (Settings.tips). Each watches something that already happens in the game and hands its line to
# the director, which shows it on the objective strip when the strip is free.
# Also the line about a hull on its first sortie: what its brand bends (Ship brands doc).
# Not used during the shakedown run: the lesson covers the basics there.
# Child of the TutorialDirector, which sets `director` before add_child().

const CHECK_INTERVAL: float = 0.5 # s between two checks
const ROCK_CHECK_INTERVAL: float = 2.0 # s between two looks at the rocks on screen
const SETTLE_TIME: float = 1.5 # s of play before hull and parts are taken as the run's starting point
const HULL_LINE_DELAY: float = 4.0 # s of play before the hull's line
const HIT_SHARE: float = 0.002 # Share of the hull a hit must take to count
const BALANCE_SHIFT: float = 6.0 # px the centre of mass must move
const VENT_DISTANCE: float = 700.0 # px from the ship to a puff of vented gas
const TRAIN_WARNING_TIME: float = 60.0 # s left before the pickup leaves
const OVERSPEED_ALERT: float = 0.05 # SpeedFx.alert above this: the overspeed alert is on

const TEXTS := {
	"tip.fuel_half": "Half a tank. Getting back to the train costs fuel too.",
	"tip.first_hit": "Hits cost hull by speed squared. Slow down near rocks.",
	"tip.part_down": "%s is down. Repairs at the mechanic, or a repair room.",
	"tip.bin_full": "Bin full. Dump rock in the Hold tab {ship_menu}, or call the train {call_mothership}.",
	"tip.grinder_discard": "The grinder throws out what you unticked. Set it in Modules {ship_menu}.",
	"tip.charted": "Rocks you've seen stay on the map. {map}",
	"tip.balance": "Heavy hold, new balance. See it with {toggle_balance_view}.",
	"tip.gem": "A gem. Cut it out in one piece and bring it home in a specimen room for its full value. The grinder crushes most of it away.",
	"tip.train_leaving": "The train's leaving soon. Calling again costs another fee.",
	"tip.overspeed": "Too fast to survive a hit. {kill_momentum} to stop.",
	"tip.factory_out": "%s. It waits for your next haul.",
	"tip.gas_hiss": "That hiss is a gas pocket. Scan it or tap it.",
	"tip.gas_vent": "Gas is escaping. Fly the open hold through it.",
	"tip.gas_doors": "Shut the doors with the hold empty to store the gas.",
	"tip.vitriol": "Vitriol eats the hull. Get clear of the cloud.",
}

# What each brand bends, said on a hull's first sortie. By brand id (HullDefinition.brand).
const HULL_LINES := {
	&"garrow": "Garrow build: she pulls to one side. They all do.",
	&"meridian": "Meridian build: the trim computer keeps her flying straight.",
	&"kestrel": "Kestrel build: big engines, light hull, a small hold.",
	&"cds": "Old CDS armour shrugs off slow bumps. She turns like a barge.",
	&"halcyon": "Halcyon build: fine instruments, costly repairs. Go gently.",
}

var director: TutorialDirector # Set before add_child()

var _check_timer: float = 0.0
var _rock_timer: float = 0.0
var _is_settled: bool = false
var _start_hull: float = 0.0
var _part_ratios: Dictionary[int, float] = {} # Part instance id -> its ratio at the start, or as last seen
var _start_center := Vector2.ZERO
var _hull_said: bool = false


func _ready() -> void:
	GameState.factory_message.connect(_on_factory_message)


func _process(delta: float) -> void:
	var play_time := director.get_play_time()

	if not _is_settled:
		if play_time >= SETTLE_TIME:
			_settle()

		return

	if not _hull_said and play_time >= HULL_LINE_DELAY:
		_hull_said = true
		_say_hull_line()

	_check_timer -= delta
	_rock_timer -= delta

	if _check_timer <= 0.0:
		_check_timer = CHECK_INTERVAL
		_check_ship()
		_check_train()
		_check_gas()
		_check_drilled_gem()

	if _rock_timer <= 0.0:
		_rock_timer = ROCK_CHECK_INTERVAL
		_check_rocks_on_screen()


# The run's starting point: hits and worn parts count from here, not from the condition the ship
# came in with.
func _settle() -> void:
	_is_settled = true
	_start_hull = director.damage.hull

	for part in director.damage.get_parts():
		_part_ratios[part.get_instance_id()] = _get_part_ratio(part)

	if director.ship_mass != null:
		_start_center = director.ship_mass.get_center_of_mass()


func _say_hull_line() -> void:
	var hull := GameState.get_hull()

	if hull == null or not HULL_LINES.has(hull.brand):
		return

	var id := "hull.%s" % hull.id
	director.queue_tip(id, HULL_LINES[hull.brand])


func _check_ship() -> void:
	var fuel := _get_fuel_ratio()

	if fuel >= 0.0 and fuel <= 0.5:
		_tip("tip.fuel_half")

	var damage := director.damage

	if not damage.is_destroyed and damage.hull < _start_hull - damage.max_hull * HIT_SHARE:
		_tip("tip.first_hit")

	if damage.corrosion_time > 0.0:
		_tip("tip.vitriol")

	for part in damage.get_parts():
		var id := part.get_instance_id()
		var ratio := _get_part_ratio(part)
		var before: float = _part_ratios.get(id, 1.0)
		_part_ratios[id] = ratio

		if before >= PartHealth.BROKEN_RATIO and ratio < PartHealth.BROKEN_RATIO and part.has_method(&"get_part_name"):
			director.queue_tip("tip.part_down", TEXTS["tip.part_down"] % part.call(&"get_part_name"))

	var rooms := director.rooms

	if rooms.has_ore_bin() and rooms.get_free_ore_bin_cells() <= 0:
		_tip("tip.bin_full")

	if director.grinder != null and director.grinder.mode == Grinder.Mode.DISCARDING:
		_tip("tip.grinder_discard")

	if director.ship_mass != null and director.ship_mass.get_center_of_mass().distance_to(_start_center) > BALANCE_SHIFT:
		_tip("tip.balance")

	if director.speed_fx != null and director.speed_fx.alert > OVERSPEED_ALERT:
		_tip("tip.overspeed")


func _check_train() -> void:
	var pickup := director.dispatch.get_pickup()

	if pickup != null and pickup.state == Mothership.State.WAITING and pickup.time_left < TRAIN_WARNING_TIME:
		_tip("tip.train_leaving")


func _check_gas() -> void:
	var hangar := director.hangar

	if hangar != null and hangar.is_open and hangar.gas != null and hangar.gas.get_units() > GameState.DUST:
		_tip("tip.gas_doors")

	var gas_field := get_tree().get_first_node_in_group(GasField.GROUP) as GasField

	if gas_field == null:
		return

	for puff in gas_field.puffs:
		if not puff.is_hiss and puff.position.distance_to(director.ship.global_position) < VENT_DISTANCE:
			_tip("tip.gas_vent")
			return


# A mining tool (drill, laser...) just cut into a rock with a gem in sight: how to keep the stone's value.
func _check_drilled_gem() -> void:
	if director.hardpoints == null:
		return

	for weapon in director.hardpoints.weapons:
		if weapon == null or not weapon.has_cut_within(CHECK_INTERVAL * 2.0):
			continue

		for rock in weapon.last_cuts:
			if is_instance_valid(rock) and not rock.get_revealed_gem_cells().is_empty():
				_tip("tip.gem")
				return


# Rocks in view: ore the player has seen (it stays charted once off screen) and hissing pockets.
func _check_rocks_on_screen() -> void:
	var viewport := get_viewport()
	var view := viewport.get_canvas_transform().affine_inverse() * viewport.get_visible_rect()
	var wide_view := view.grow(view.size.x * 0.5)

	for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
		var rock := node as Asteroid

		if rock == null or rock.cells.is_empty():
			continue

		var center := rock.get_global_center()

		if not wide_view.has_point(center):
			continue

		var is_on_screen := view.has_point(center)

		if not is_on_screen and rock.charted and rock.get_revealed_ore_count() > 0:
			_tip("tip.charted")

		if not is_on_screen:
			continue

		if not rock.gas_fizz.is_empty():
			_tip("tip.gas_hiss")


func _tip(id: String) -> void:
	director.queue_tip(id, TEXTS[id])


func _get_part_ratio(part: Node) -> float:
	if not part.has_method(&"get_part_health"):
		return 1.0

	var health := part.call(&"get_part_health") as PartHealth
	return health.get_ratio() if health != null else 1.0


func _get_fuel_ratio() -> float:
	var rooms := director.rooms
	var capacity := rooms.get_fuel_capacity()
	var fuel := rooms.get_fuel()

	if director.soft_points != null:
		capacity += director.soft_points.get_fuel_capacity()
		fuel += director.soft_points.get_fuel()

	if capacity <= 0.0:
		return -1.0

	return fuel / capacity


func _on_factory_message(text: String) -> void:
	director.queue_tip("tip.factory_out", TEXTS["tip.factory_out"] % text.trim_suffix("."))

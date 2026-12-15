class_name ContractTracker
extends Node

# Follows the player's guild contracts during a run, and shows them in the cockpit (HudContracts).
# RunLink makes it and calls finish() on docking; GameState then pays what's done (Guild.settle_run).
#
# - Speed trial: the best speed this run, counted only while the ship is loaded (fullest store at
#   least EconomyConfig.speed_trial_min_cargo full: ShipRooms.get_cargo_ratio).
# - Survey: field rocks the ship's scanners (hardpoint scanners, the Sparrowhawk's side-scan array)
#   have fully scanned this run, each counted once (chunks have no field id). Giants for a giant survey;
#   for an ore survey, the cells of that ore in the rocks, as many as the rock held at its most.
# - Specimen tow: the biggest uncut field rock within tow_range of the ship, right now.
# - Claim markers: beacons in space, each within claim_range of a different rock that holds ore, right now.
# - Core sample: the most seen cells of its ore in one chunk in the specimen rooms, right now. At
#   docking (finish), the guild takes the samples of the done ones.
# - Deliveries: the ore aboard, for the readout only. They're handed in on docking.

signal message(text: String) # For the cockpit terminal. RunLink sends it through the dispatch

@export var update_interval: float = 0.25 # s between two checks of the slow contracts
@export var tow_range: float = 450.0 # px from the ship to a specimen's centre
@export var claim_range: float = 350.0 # px from a beacon to a rock's surface (roughly: a circle around the rock)

var ship: RigidBody2D
var hardpoints: ShipHardpoints
var ship_rooms: ShipRooms

var _contracts: Array[Contract] = []
var _giants: Dictionary[int, bool] = {} # Field ids of the giants fully scanned this run
var _ore_scanned: Dictionary[int, Vector2i] = {} # Field id -> (ore, its cells) of the rocks fully scanned this run
var _announced: Dictionary[Contract, bool] = {} # Field contracts already reported done this run
var _time_left: float = 0.0
var _hud: HudContracts


func setup(new_ship: RigidBody2D, new_hardpoints: ShipHardpoints, new_ship_rooms: ShipRooms) -> void:
	ship = new_ship
	hardpoints = new_hardpoints
	ship_rooms = new_ship_rooms


func _ready() -> void:
	_contracts = GameState.guild.active.duplicate()

	for contract in GameState.guild.get_field_contracts():
		contract.progress = 0.0 # Also done by Guild.begin_run(), but test runs (F6) don't call it

	var layer := CanvasLayer.new()
	layer.layer = 2 # Over the cockpit
	add_child(layer)
	_hud = HudContracts.new()
	_hud.contracts = _contracts
	layer.add_child(_hud)
	_hud.visible = not _contracts.is_empty()


func _physics_process(delta: float) -> void:
	if _contracts.is_empty() or ship == null:
		return

	# A frozen ship is carried (the mothership pulling it into its slot, then its jump): that speed
	# isn't the pilot's
	if not ship.freeze and _is_loaded():
		var speed := ship.linear_velocity.length() # 1 px = 1 m (Cockpit.pixels_per_meter)

		for contract in _contracts:
			if contract.type == Contract.Type.SPEED_TRIAL:
				contract.progress = maxf(contract.progress, speed)

	_time_left -= delta

	if _time_left <= 0.0:
		_time_left = update_interval
		_update_slow_contracts()

	_announce_done()


# Last check before docking settles the run. The guild takes its samples now, so they aren't
# also counted as cargo.
func finish() -> void:
	_update_slow_contracts()

	if ship_rooms != null:
		ship_rooms.hand_in_samples(_contracts)


# The recovery tug: the cargo stays behind, so contracts that count what the ship brings home
# (specimen tows, core samples) get nothing this run. Surveys and claims still count.
func finish_without_cargo() -> void:
	_update_slow_contracts()

	for contract in _contracts:
		if contract.type == Contract.Type.SPECIMEN_TOW or contract.type == Contract.Type.CORE_SAMPLE:
			contract.progress = 0.0


func _update_slow_contracts() -> void:
	if _has_survey():
		_record_scans()

	for contract in _contracts:
		match contract.type:
			Contract.Type.SURVEY:
				contract.progress = _count_surveyed(contract)
			Contract.Type.SPECIMEN_TOW:
				contract.progress = _get_biggest_specimen()
			Contract.Type.CLAIM_MARKERS:
				contract.progress = _count_claims()
			Contract.Type.CORE_SAMPLE:
				contract.progress = ship_rooms.get_best_sample(contract.ore_id) if ship_rooms != null else 0
			Contract.Type.DELIVERY, Contract.Type.RUSH_DELIVERY:
				pass

	_hud.aboard = ship_rooms.get_ore_aboard() if ship_rooms != null else {}
	_hud.queue_redraw()


func _is_loaded() -> bool:
	return ship_rooms != null and ship_rooms.get_cargo_ratio() >= GameState.ECONOMY.speed_trial_min_cargo - GameState.DUST


func _has_survey() -> bool:
	for contract in _contracts:
		if contract.type == Contract.Type.SURVEY:
			return true

	return false


# Rocks the scanners are showing, fully scanned: giants, and the ore cells each holds.
func _record_scans() -> void:
	for scanner in _get_scanners():
		var rocks: Dictionary[Asteroid, float] = scanner.get(&"readout_rocks")

		for rock in rocks:
			if not is_instance_valid(rock) or rock.field_id < 0 or not scanner.call(&"is_fully_scanned", rock):
				continue

			if rock.is_giant:
				_giants[rock.field_id] = true

			var before: Vector2i = _ore_scanned.get(rock.field_id, Vector2i(rock.ore_type, 0))
			_ore_scanned[rock.field_id] = Vector2i(rock.ore_type, maxi(before.y, rock.get_ore_cell_count()))


# The hardpoint scanners, and the side-scan array if the hull has one.
func _get_scanners() -> Array[Node]:
	var scanners: Array[Node] = []

	for weapon in hardpoints.weapons:
		if weapon is Scanner:
			scanners.append(weapon)

	if ship != null:
		for child in ship.get_children():
			if child is SideScanArray:
				scanners.append(child)

	return scanners


func _count_surveyed(contract: Contract) -> int:
	if contract.is_giant_survey():
		return _giants.size()

	var cells := 0

	for field_id in _ore_scanned:
		var found := _ore_scanned[field_id]

		if found.x == contract.ore_id:
			cells += found.y

	return cells


func _get_biggest_specimen() -> int:
	var biggest := 0

	for rock in Asteroid.find_near(get_tree(), ship.global_position, tow_range):
		if rock.field_id >= 0 and not rock.was_cut:
			biggest = maxi(biggest, rock.cells.size())

	return biggest


func _count_claims() -> int:
	var claimed: Dictionary[Asteroid, bool] = {}

	for node in get_tree().get_nodes_in_group(SpaceProp.GROUP):
		var beacon := node as Beacon

		if beacon == null or not beacon.is_inside_tree():
			continue

		for rock in Asteroid.find_near(get_tree(), beacon.global_position, claim_range):
			if rock.has_ore_cells() and not claimed.has(rock):
				claimed[rock] = true
				break

	return claimed.size()


func _announce_done() -> void:
	for contract in _contracts:
		if contract.is_delivery() or _announced.has(contract):
			continue

		if contract.is_done() and (contract.type == Contract.Type.SPEED_TRIAL or contract.type == Contract.Type.SURVEY or contract.type == Contract.Type.CORE_SAMPLE):
			_announced[contract] = true
			message.emit("Guild: %s done. Paid when you dock" % contract.get_title().to_lower())

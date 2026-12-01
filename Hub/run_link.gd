class_name RunLink
extends Node

# Connects a run in the field (main.tscn) to the station (GameState).
# At the start: fits the ship with the player's loadout, sets the field to the drop point (belt,
# seed), the drop heading and the pickup fee,
# and puts the ship back in the state it was left in (fuel, ammo, beacons, hull). At the end: reports
# the ore aboard on docking, or the loss.
# A run to a beacon loads the beacon's own field (its seeds and drop point) with what the player
# changed there, and the mothership drops the ship off near the beacon. BeaconKeeper looks after
# beacons during the run and saves the field when the run ends.
#
# With no run started (main.tscn launched on its own, F6), this is a test run: full ship, the field
# set in the scene, and docking still takes the ore to the station.
# Keep this node first in the scene tree: its _ready() must run before the ship's and the field's,
# to set the ship's starting layouts and the field's belt before they read them.
# The ship (Player) is an instance of a hull scene, swapped for the player's hull before the scene
# starts (GameState.start_run(), FieldShip).

const NET_TRACE_YIELD: float = 0.1 # Nets sold at docking, on a hull without a hangar: ore units per rock cell (Hangar.rock_trace_yield)

@export var ship_rooms: ShipRooms
@export var hardpoints: ShipHardpoints
@export var ship_damage: ShipDamage
@export var dispatch: MothershipDispatch
@export var field: AsteroidField
@export var use_loadout_in_test_runs: bool = true # false: F6 runs use the layout saved in the hull scene
@export var loss_delay: float = 4.0 # s to watch the wreck before the report

var _pickup_fees: int = 0
var _is_ending: bool = false
var _contracts: ContractTracker
var _beacons: BeaconKeeper # Null in test runs
var _soft_points: ShipSoftPoints


func _ready() -> void:
	assert(ship_rooms != null and hardpoints != null and ship_damage != null and dispatch != null, "RunLink: assign the ship's nodes and the dispatch in the inspector")

	if GameState.is_run_active or use_loadout_in_test_runs:
		_fit_ship()

	_soft_points = ship_rooms.get_parent().get_node_or_null("SoftPoints") as ShipSoftPoints

	if GameState.is_run_active:
		var drop := GameState.run_drop
		var beacon := GameState.run_beacon

		# The field's origin is the drop point: the belt around it sets the rocks (BeltSampler).
		# Its rocks come from the run seed and the drop point. The starter cluster is for test runs.
		# A beacon's field keeps the seeds and drop point of the run it was dropped on.
		if field != null:
			if beacon != null:
				field.run_seed = beacon.run_seed
				field.drop_km = beacon.drop_km
				field.world_seed = beacon.world_seed
			else:
				field.run_seed = GameState.run_seed
				field.drop_km = drop.point
				field.world_seed = hash([GameState.run_seed, roundi(drop.point.x * 10.0), roundi(drop.point.y * 10.0)])

			field.starter_cluster = null
			field.leads = GameState.prospecting.get_active_real(GameState.run_count)
			GameState.run_field_seed = field.world_seed

			# Before the field's _ready(): it puts the rocks back as they were left
			var changes := FieldChanges.load_field(field.world_seed)
			field.saved = changes
			_beacons = BeaconKeeper.new()
			_beacons.setup(field, ship_rooms.get_parent() as RigidBody2D, changes)
			add_child(_beacons)

		if beacon != null:
			# Any heading: the route doesn't matter, the mothership goes to the beacon.
			dispatch.drop_off_heading = randf_range(-180.0, 180.0)
			dispatch.has_drop_off_target = true
			dispatch.drop_off_target = field.to_global(beacon.field_position) if field != null else beacon.field_position
		else:
			# The ship leaves the mothership where the route passed nearest: heading along that leg.
			dispatch.drop_off_heading = rad_to_deg(drop.hop.heading.angle())

		dispatch.call_fee = GameState.get_pickup_fee()
		var hull := GameState.get_hull()
		dispatch.intercept = hull != null and hull.iff_pickup
		_apply_condition.call_deferred()

	dispatch.fee_charged.connect(_on_fee_charged)
	dispatch.returned_to_hub.connect(_on_docked)
	dispatch.docking_started.connect(_on_docking_started)
	ship_damage.destroyed.connect(_on_destroyed)

	# Guild contracts: followed during the run, settled by GameState when it ends.
	_contracts = ContractTracker.new()
	_contracts.setup(ship_rooms.get_parent() as RigidBody2D, hardpoints, ship_rooms)
	_contracts.message.connect(dispatch.message.emit) # Guild news comes over the dispatch radio
	add_child(_contracts)


# The ship isn't ready yet (it comes after this node): its systems will install what the loadout says.
func _fit_ship() -> void:
	var ship := ship_rooms.get_parent()

	# GameState.start_run() swapped in the right hull (FieldShip). A test run (F6) keeps the Bucket
	# from main.tscn: then only a Bucket loadout fits it.
	if ship.scene_file_path != GameState.get_hull().scene_path:
		push_warning("RunLink: test run with the scene's ship, not the %s" % GameState.get_hull().display_name)
		return

	GameState.loadout.apply(ship)


# Deferred: the rooms, weapons and hull fill themselves in their own _ready().
func _apply_condition() -> void:
	ship_rooms.draw_fuel(GameState.fuel_missing)
	hardpoints.draw_ammo(GameState.ammo_missing)

	if _soft_points != null:
		_soft_points.remove_beacons(GameState.get_beacons_missing())

	ship_rooms.remove_canisters(GameState.get_canisters_missing())
	ship_rooms.remove_drones(GameState.get_drones_missing())
	var rig := _get_cutter_rig()

	if rig != null:
		rig.set_wears(GameState.loadout.cutter_wear)

	ship_damage.hull = ship_damage.max_hull * GameState.hull_ratio
	ship_damage.hull_changed.emit()


func _on_fee_charged(amount: int) -> void:
	_pickup_fees += amount
	GameState.charge(amount)


func _on_docked() -> void:
	if _is_ending:
		return

	_is_ending = true
	_contracts.finish() # Specimens and claims count as they are at the moment of docking
	var ore := get_ore_aboard()
	var stones := ship_rooms.get_stones()
	var hangar := ship_rooms.get_parent().get_node_or_null(^"Hangar") as Hangar

	# A hull that sells its hold (the Collier): the chunks still on the deck go with the cargo
	if hangar != null and hangar.sells_hold_at_docking:
		var hold: Dictionary[int, float] = hangar.get_hold_ore_value()

		for ore_id in hold:
			ore[ore_id] = ore.get(ore_id, 0.0) + hold[ore_id]

		stones.append_array(hangar.get_hold_stones())

	# Nets in tow or on the winch: their rocks sell whole, gems as whole stones (same rule as above)
	var net_rocks := _get_net_rocks()

	if not net_rocks.is_empty():
		var trace_yield := hangar.rock_trace_yield if hangar != null else NET_TRACE_YIELD
		var net_ore := Hangar.get_rocks_ore_value(net_rocks, trace_yield)

		for ore_id in net_ore:
			ore[ore_id] = ore.get(ore_id, 0.0) + net_ore[ore_id]

		stones.append_array(Hangar.get_rocks_stones(net_rocks))

	var fuel_missing := ship_rooms.get_fuel_capacity() - ship_rooms.get_fuel()
	var ammo_missing := hardpoints.get_ammo_capacity() - hardpoints.get_ammo()
	var beacons_missing := 0

	if _soft_points != null:
		beacons_missing = _soft_points.get_beacon_capacity() - _soft_points.get_beacon_count()

	var hull := ship_damage.get_hull_ratio()

	if _beacons != null:
		_beacons.save_field()

	_save_cutter_wear() # Before the jump: the drones still out are counted as they are
	await dispatch.warp_finished # The mothership's jump (MothershipWarp)
	GameState.loadout.canisters_missing = ship_rooms.get_canister_capacity() - ship_rooms.get_canister_count()
	GameState.loadout.drones_missing = ship_rooms.get_drone_capacity() - ship_rooms.get_drone_count()
	GameState.end_run_docked(ore, stones, fuel_missing, ammo_missing, beacons_missing, hull, _pickup_fees)


# The mothership starts pulling the ship in: the nets it tows are lashed on, to be sold.
func _on_docking_started() -> void:
	var bundle_count := 0

	for launcher in _get_net_launchers():
		bundle_count += launcher.secure_for_docking()

	var rock_count := _get_net_rocks().size()

	if bundle_count > 0:
		dispatch.message.emit("Net%s secured: %d rock%s go to the exchange" % ["s" if bundle_count > 1 else "", rock_count, "" if rock_count == 1 else "s"])


func _get_net_launchers() -> Array[NetLauncher]:
	var launchers: Array[NetLauncher] = []

	for weapon in hardpoints.weapons:
		if weapon is NetLauncher:
			launchers.append(weapon)

	return launchers


func _get_net_rocks() -> Array[Asteroid]:
	var rocks: Array[Asteroid] = []

	for launcher in _get_net_launchers():
		for bundle in launcher.get_bundles():
			for rock in bundle.rocks:
				if is_instance_valid(rock):
					rocks.append(rock)

	return rocks


func _on_destroyed() -> void:
	if _is_ending:
		return

	_is_ending = true
	_save_cutter_wear()

	if _beacons != null:
		_beacons.save_field()

	await get_tree().create_timer(loss_delay).timeout
	GameState.end_run_lost(_pickup_fees)


# The player quit the run from the pause menu. Nothing to pay: the mothership takes the ship back
# as it is, but the cargo stays in the field. Contracts settle as on docking, with nothing to hand in.
# Synchronous up to the save, so the game can quit right after.
func abandon() -> void:
	if _is_ending or not GameState.is_run_active:
		return

	_is_ending = true
	_contracts.finish()
	var fuel_missing := ship_rooms.get_fuel_capacity() - ship_rooms.get_fuel()
	var ammo_missing := hardpoints.get_ammo_capacity() - hardpoints.get_ammo()
	var beacons_missing := 0

	if _soft_points != null:
		beacons_missing = _soft_points.get_beacon_capacity() - _soft_points.get_beacon_count()

	if _beacons != null:
		_beacons.save_field()

	GameState.loadout.canisters_missing = ship_rooms.get_canister_capacity() - ship_rooms.get_canister_count()
	GameState.loadout.drones_missing = ship_rooms.get_drone_capacity() - ship_rooms.get_drone_count()
	_save_cutter_wear()
	var no_ore: Dictionary[int, float] = {}
	var no_stones: Array[Vector2i] = []
	GameState.end_run_docked(no_ore, no_stones, fuel_missing, ammo_missing, beacons_missing, ship_damage.get_hull_ratio(), _pickup_fees, true)


# Docking or loss under way: the scene is about to change.
func is_ending() -> bool:
	return _is_ending


# Total units aboard, for the pause menu.
func get_ore_units() -> float:
	var total := 0.0

	for units in get_ore_aboard().values():
		total += units

	return total


func get_soft_points() -> ShipSoftPoints:
	return _soft_points


# Developer menu (res://_dev/dev_menu.gd).
func refill_for_testing() -> void:
	ship_rooms.refuel()

	if _soft_points != null:
		_soft_points.restock()

	hardpoints.restock_ammo() # After the soft points' restock: see restock_ammo()


# Ingots, raw cells in the ore bins, and what the chunks still in the smelters would give.
# Chunks waiting in the hold or held by the arm aren't counted yet.
func get_ore_aboard() -> Dictionary[int, float]:
	return ship_rooms.get_ore_aboard()


# The Lyre's cutter drones (CutterRig), if the ship has them.
func _get_cutter_rig() -> CutterRig:
	return ship_rooms.get_parent().get_node_or_null(^"CutterRig") as CutterRig


func _save_cutter_wear() -> void:
	var rig := _get_cutter_rig()

	if rig != null:
		GameState.loadout.cutter_wear = rig.get_wears()

extends Node

# Test run for the fuel alert banners (FuelAlert, in main.tscn's HUD).
# Run this scene on its own ("Run Specific Scene", or F6 with it open). It changes nothing in
# main.tscn or in how the game normally starts.
#
# It builds main.tscn as a plain test run, adds a FuelDrain node to it, and hands over to it
# (change_scene_to_node). FuelDrain empties the ship's tanks from full over DRAIN_TIME seconds,
# so the 50 %, 20 % and 10 % banners show one after the other without flying around for ten minutes.
# Drop tanks go first, like in flight, and the ship ends up dry: the TANKS DRY banner then stays up.

const MAIN_SCENE: String = "res://main.tscn"


func _ready() -> void:
	var main: Node = load(MAIN_SCENE).instantiate()
	var drain := FuelDrain.new()
	drain.rooms = main.get_node("Player/Rooms") as ShipRooms
	drain.soft_points = main.get_node_or_null("Player/SoftPoints") as ShipSoftPoints
	main.add_child(drain)
	get_tree().change_scene_to_node.call_deferred(main)


class FuelDrain:
	extends Node

	const START_DELAY: float = 2.0 # s before the drain starts, so the run settles first
	const DRAIN_TIME: float = 24.0 # s from full tanks to empty

	var rooms: ShipRooms
	var soft_points: ShipSoftPoints # Optional: drop tanks
	var _delay: float = START_DELAY


	func _process(delta: float) -> void:
		if _delay > 0.0:
			_delay -= delta
			return

		var capacity := rooms.get_fuel_capacity()

		if soft_points != null:
			capacity += soft_points.get_fuel_capacity()

		var amount := capacity / DRAIN_TIME * delta

		if soft_points != null:
			amount -= soft_points.draw_fuel(amount)

		if amount > 0.0:
			rooms.draw_fuel(amount)

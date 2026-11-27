extends Node

# Test run for the fuel alert banners (FuelAlert, in main.tscn's HUD).
# Run this scene on its own ("Run Specific Scene", or F6 with it open). It changes nothing in
# main.tscn or in how the game normally starts.
#
# It builds main.tscn as a plain test run, adds a FuelDrain node to it, and hands over to it
# (change_scene_to_node). FuelDrain empties the ship's tanks from full over DRAIN_TIME seconds,
# so the 50 %, 20 % and 10 % banners show one after the other without flying around for ten minutes.

const MAIN_SCENE: String = "res://main.tscn"


func _ready() -> void:
	var main: Node = load(MAIN_SCENE).instantiate()
	var drain := FuelDrain.new()
	drain.rooms = main.get_node("Player/Rooms") as ShipRooms
	main.add_child(drain)
	get_tree().change_scene_to_node.call_deferred(main)


class FuelDrain:
	extends Node

	const START_DELAY: float = 2.0 # s before the drain starts, so the run settles first
	const DRAIN_TIME: float = 24.0 # s from full tanks to empty

	var rooms: ShipRooms
	var _delay: float = START_DELAY


	func _process(delta: float) -> void:
		if _delay > 0.0:
			_delay -= delta
			return

		rooms.draw_fuel(rooms.get_fuel_capacity() / DRAIN_TIME * delta)

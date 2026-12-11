extends Node

# Throwaway: fakes the end of a shakedown run (docked with some iron) on an in-memory game, then
# goes to the station. Nothing is saved (no berth).


func _ready() -> void:
	_start.call_deferred()


func _start() -> void:
	GameState.berth = -1
	GameState.new_game()
	GameState.ships.append(GameState.make_shakedown_ship())
	GameState.active_ship = GameState.ships.size() - 1
	GameState.is_shakedown = true
	GameState.is_run_active = true
	GameState.run_drop = DropQuote.new()
	GameState.run_drop.point = GameState.SHAKEDOWN_DROP_KM
	GameState.run_drop.depth = GameState.SHAKEDOWN_DROP_KM.x
	GameState.run_count = 1
	var ore: Dictionary[int, float] = { CellMaterials.Id.IRON: 34.0 }
	var stones: Array[Vector2i] = []
	GameState.end_run_docked(ore, stones, 0.0, 0, 0, 0.92, 0)

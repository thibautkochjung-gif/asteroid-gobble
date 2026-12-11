extends Node

# Throwaway: starts the shakedown run on an in-memory game (no berth: nothing is saved).


func _ready() -> void:
	_start.call_deferred()


func _start() -> void:
	GameState.berth = -1
	GameState.new_game()
	GameState.start_shakedown()

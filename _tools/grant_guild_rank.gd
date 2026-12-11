extends Node

# Developer tool, not part of the game. Raises the save's completed guild contracts to the count
# that gives rank II, so the fabrication deck can be tried without playing the contracts.
# The save is copied to user://save_before_rank.json first.

const BACKUP_PATH: String = "user://save_before_rank.json"


func _ready() -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(GameState.get_save_path()), ProjectSettings.globalize_path(BACKUP_PATH))
	var needed := GameState.ECONOMY.rank_contracts[GameState.ECONOMY.factory_rank]
	GameState.guild.completed_count = maxi(GameState.guild.completed_count, needed)
	GameState.save_game()
	print("RANK TOOL: completed contracts %d, rank %d, credits %d" % [GameState.guild.completed_count, GameState.get_guild_rank(), GameState.credits])

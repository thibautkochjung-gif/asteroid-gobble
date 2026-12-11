extends Control

# Developer check for the station factories (Factories). Not part of the game.
# Backs up the save, gives the player guild rank II, money and ore, leases two factories, runs
# ten minutes of belt time and prints what happened. Then puts the save file back as it was and
# shows the fabrication deck panel with the test state (look only: clicking would save it).

const BACKUP_PATH: String = "user://save_factory_test_backup.json"


func _ready() -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(GameState.get_save_path()), ProjectSettings.globalize_path(BACKUP_PATH))
	_run_checks()
	DirAccess.copy_absolute(ProjectSettings.globalize_path(BACKUP_PATH), ProjectSettings.globalize_path(GameState.get_save_path()))
	print("FACTORY TEST: save restored")
	_show_panel()


func _run_checks() -> void:
	GameState.guild.completed_count = 3
	GameState.credits = 100000
	GameState.factories = Factories.new()
	GameState.storage = { CellMaterials.Id.IRON: 40.0, CellMaterials.Id.WATER_ICE: 20.0, CellMaterials.Id.COBALT: 10.0, CellMaterials.Id.PLATINUM: 4.0, CellMaterials.Id.SOFT_ROCK: 30.0, CellMaterials.Id.GOLD: 5.0 }
	print("FACTORY TEST: rank %d, next lease %d" % [GameState.get_guild_rank(), GameState.factories.get_next_lease_price()])

	print("FACTORY TEST: lease 1 ", GameState.lease_factory(), " credits ", GameState.credits)
	print("FACTORY TEST: lease 2 ", GameState.lease_factory(), " credits ", GameState.credits)
	var first := GameState.factories.list[0]
	var second := GameState.factories.list[1]
	print("FACTORY TEST: first recipe free ", GameState.change_factory_recipe(first, &"steel_plate"), " credits ", GameState.credits)
	print("FACTORY TEST: second recipe ", GameState.change_factory_recipe(second, &"platinum_catalyst"), " credits ", GameState.credits)
	print("FACTORY TEST: switch second ", GameState.change_factory_recipe(second, &"cobalt_alloy"), " credits ", GameState.credits, " retool ", second.retool_left)
	print("FACTORY TEST: sell-all keeps ", GameState.factories.get_inputs_in_use(), " would sell ", GameState._get_sell_all_ids())

	GameState.factories.begin_run()
	var wages := 0

	for second_index in 600:
		var result := GameState.factories.advance(1.0, GameState.storage, GameState.credits - wages)
		wages += result.wages

		for text: String in result.messages:
			print("FACTORY TEST: t=%d s  %s" % [second_index, text])

	print("FACTORY TEST: wages ", wages, " log ", GameState.factories.run_log)
	print("FACTORY TEST: bay after ", GameState.storage)
	print("FACTORY TEST: status ", GameState.factories.describe(first, GameState.storage, GameState.credits, true), " / ", GameState.factories.describe(second, GameState.storage, GameState.credits, true))
	print("FACTORY TEST: steel plate history ", GameState.market.history.get(CellMaterials.Id.STEEL_PLATE, []).size(), " price ", GameState.get_price(CellMaterials.Id.STEEL_PLATE))
	print("FACTORY TEST: save round trip ", Factories.from_dict(GameState.factories.to_dict()).to_dict() == GameState.factories.to_dict())


func _show_panel() -> void:
	var panel := FactoryPanel.new()
	add_child(panel)
	panel.set_max_body_height(600.0)
	panel.position = Vector2(100.0, 20.0)

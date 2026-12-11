extends Node

# Dev tool: loads every script touched by the salvage rework and prints the ones that fail to compile.

const PATHS: Array[String] = [
	"res://Hub/market_panel.gd", "res://Hub/report_panel.gd", "res://Hub/mechanic_panel.gd", "res://Hub/run_link.gd",
	"res://UI/ShipMenu/Tabs/hold_tab.gd", "res://UI/ShipMenu/Tabs/modules_tab.gd", "res://UI/rock_readout.gd",
	"res://Ship/Modules/specimen_room.gd", "res://Ship/Modules/grinder.gd", "res://Ship/Modules/hangar.gd",
	"res://Ship/Modules/ship_rooms.gd", "res://Ship/Modules/room.gd", "res://Ship/Modules/ore_bin_room.gd",
	"res://Ship/Modules/ammo_room.gd", "res://Ship/Modules/smelter_room.gd", "res://Ship/Modules/gas_bladder_room.gd",
	"res://Ship/Computer/ship_computer.gd", "res://Ship/Damage/ship_damage.gd", "res://Ship/Damage/part_health.gd",
	"res://Ship/Weapons/PartingBeam/parting_beam.gd", "res://Ship/Weapons/Appraisal/appraisal_scanner.gd",
	"res://Ship/Weapons/Appraisal/appraisal_overlay.gd", "res://Asteroids/Wrecks/wreck_salvage.gd",
	"res://Asteroids/Gas/gas_field.gd", "res://Ship/thruster.gd", "res://Ship/FX/plume_impact_fx.gd",
	"res://Hub/ModuleGuide/module_demos.gd", "res://Hub/ModuleGuide/module_guide.gd", "res://Ship/ship_loadout.gd",
]


func _ready() -> void:
	var failed := 0

	for path in PATHS:
		var script := load(path) as GDScript

		if script == null or not script.can_instantiate():
			print("PARSE FAIL: " + path)
			failed += 1

	print("salvage_parse_check: %d of %d failed" % [failed, PATHS.size()])
	get_tree().quit()

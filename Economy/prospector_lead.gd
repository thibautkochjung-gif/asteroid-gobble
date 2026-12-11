class_name ProspectorLead
extends RefCounted

# A tip from a prospector, sold at the office (Prospecting): an ore or a gem find somewhere in the belt.
# A gem tip names one gem and no ore; its rocks are big (gems are buried below the visible band).
# A wreck tip names a hull: a real one puts that wreck at the spot (AsteroidField, WreckSalvage).
# Before buying, the player sees what the tip says (ores, rocks, depth band) and how much the
# prospector can be trusted. Buying reveals the spot: a marker on the drop map, for a few runs.
# A real lead is a formation pinned at that spot in every field that reaches it
# (AsteroidField.lead_pins). A false one is nothing at all.

enum Size { SMALL_ROCKS, BIG_ROCKS, GIANT }

const DEPTH_BANDS: int = 8
const GEM_CHANCE_BIG_ROCKS: float = 0.85 # Chance each rock of a real gem tip holds the gem

var id: int = 0
var prospector: int = 0 # Index in Prospecting.prospectors
var km := Vector2.ZERO # The spot, in belt km
var ores: Array[int] = [] # The main ore first. The tip may mention a second one. Empty for a gem tip
var gem: int = -1 # A gem tip: the gem it's about. -1: an ore tip
var size: Size = Size.SMALL_ROCKS
var is_real: bool = true # Hidden from the player
var price: int = 0
var big_rock_count: int = 2 # What the tip says, for BIG_ROCKS
var expires_after_run: int = -1 # Bought: the last run count it can be used for. -1 while on offer
var wreck_hull: StringName = &"" # A wreck tip: the hull of the wreck (HullDefinition.id). Empty otherwise
var core_source: String = "" # Read from a wreck's data core (DataCore), not bought: that wreck's hull name. Always real, no prospector. Empty otherwise


static func get_depth_band(depth: float) -> int:
	var depth_km := GameState.ECONOMY.belt.depth_km
	return clampi(ceili(depth / depth_km * DEPTH_BANDS), 1, DEPTH_BANDS)


func get_depth() -> float:
	return maxf(km.x, 0.0)


func get_band() -> int:
	return get_depth_band(get_depth())


func is_gem_tip() -> bool:
	return gem >= 0


func is_wreck_tip() -> bool:
	return wreck_hull != &""


func is_from_core() -> bool:
	return not core_source.is_empty()


# What the tip is about: the gem, or the main ore. A wreck tip: its most valuable salvage, for prices and swatches.
func get_find() -> int:
	if is_wreck_tip():
		return CellMaterials.Id.NAV_CORE

	return gem if is_gem_tip() else ores[0]


func get_wreck_name() -> String:
	var hull := GameState.ECONOMY.get_hull(wreck_hull)
	var hull_name := hull.display_name if hull != null else String(wreck_hull)
	return hull_name.trim_prefix("The ") # "a Keg", not "a The Keg"


func get_title() -> String:
	if is_wreck_tip():
		return "Wreck of a %s" % get_wreck_name()

	var main := CellMaterials.get_material(get_find()).display_name

	if is_gem_tip():
		if size == Size.GIANT:
			return "%s inside a giant" % main

		return "%s in %d big rocks" % [main, big_rock_count]

	match size:
		Size.SMALL_ROCKS:
			return "Small %s rocks, easy pickings" % main.to_lower()
		Size.BIG_ROCKS:
			return "%s pocket, %d big rocks" % [main, big_rock_count]

	return "%s seam inside a giant" % main


# The formation a real lead puts in the field.
func make_formation() -> AsteroidFormation:
	var formation := AsteroidFormation.new()
	formation.name = "Lead %d" % id
	formation.min_ore_types = ores.size()
	formation.max_ore_types = ores.size()
	formation.valuable_chance = 0.85
	formation.max_drift = 0.8

	if is_gem_tip():
		formation.forced_gem = gem
		formation.forced_gem_chance = 1.0 if size == Size.GIANT else GEM_CHANCE_BIG_ROCKS

	match size:
		Size.SMALL_ROCKS:
			formation.min_area_radius = 350.0
			formation.max_area_radius = 600.0
			formation.min_count = 14
			formation.max_count = 22
			formation.min_rock_radius = 3.0
			formation.max_rock_radius = 10.0
			formation.size_skew = 1.2
			formation.min_ore_ratio = 0.1
			formation.max_ore_ratio = 0.18
		Size.BIG_ROCKS:
			formation.min_area_radius = 300.0
			formation.max_area_radius = 450.0
			formation.min_count = big_rock_count
			formation.max_count = big_rock_count
			formation.min_rock_radius = 22.0
			formation.max_rock_radius = 34.0
			formation.size_skew = 1.0
			formation.min_ore_ratio = 0.1
			formation.max_ore_ratio = 0.16
		Size.GIANT:
			formation.min_area_radius = 1000.0
			formation.max_area_radius = 1150.0
			formation.min_count = 4
			formation.max_count = 8
			formation.min_rock_radius = 2.0
			formation.max_rock_radius = 10.0
			formation.min_core_radius = 80.0
			formation.max_core_radius = 120.0
			formation.valuable_chance = 0.95
			formation.min_ore_ratio = 0.08
			formation.max_ore_ratio = 0.12

	return formation


func to_dict() -> Dictionary:
	return {
		"id": id,
		"prospector": prospector,
		"km": [km.x, km.y],
		"ores": ores,
		"gem": gem,
		"size": size,
		"real": is_real,
		"price": price,
		"big_rocks": big_rock_count,
		"expires": expires_after_run,
		"wreck": String(wreck_hull),
		"core": core_source,
	}


static func from_dict(data: Dictionary) -> ProspectorLead:
	var lead := ProspectorLead.new()
	lead.id = int(data.id)
	lead.prospector = int(data.prospector)
	lead.km = Vector2(float(data.km[0]), float(data.km[1]))

	for ore_id in data.ores:
		lead.ores.append(int(ore_id))

	lead.gem = int(data.get("gem", -1))
	lead.size = int(data.size) as Size
	lead.is_real = bool(data.real)
	lead.price = int(data.price)
	lead.big_rock_count = int(data.get("big_rocks", 2))
	lead.expires_after_run = int(data.expires)
	lead.wreck_hull = StringName(data.get("wreck", ""))
	lead.core_source = str(data.get("core", ""))
	return lead

class_name Prospecting
extends RefCounted

# The prospectors who sell tips at the office (ProspectorLead), and the tips themselves.
# Each prospector has a hidden reliability: the chance that one of their tips is real. The player
# sees their record instead (real tips out of their last ones), which follows the reliability, and
# grows each time one of their tips is settled (expired, or left unsold).
# New offers come after every run; the ones not bought are gone. A bought tip lasts
# EconomyConfig.lead_lifetime_runs runs.

const OFFERS_PER_RUN: int = 3
const RECORD_LENGTH: int = 12 # Settled tips counted in a record
const CONFIDENCE_NAMES: Array[String] = ["Doubtful", "Shaky", "Fair", "Good", "Sure"]
const STARTING_PROSPECTORS: Array[Dictionary] = [
	{ "name": "H. Okafor", "reliability": 0.95 },
	{ "name": "\"Tin\" Marsh", "reliability": 0.65 },
	{ "name": "L. Brandt", "reliability": 0.8 },
	{ "name": "Ada Kerr", "reliability": 0.9 },
	{ "name": "Ruiz & Daughter", "reliability": 0.7 },
] # Averages 0.8: a tip has to be worth the money
const MIN_TIP_ORE: int = CellMaterials.Id.GOLD # Ore tips only talk about ores worth at least this much
const GEM_TIP_CHANCE: float = 0.2 # Share of the offers that are about a gem
const WRECK_TIP_CHANCE: float = 0.15 # Share of the offers that are about a wreck
const CORE_LEAD_SPREAD_KM: float = 12.0 # A data core's lead lands from this much shallower to twice this much deeper than the wreck it came from

# Prices (_get_price): a tip costs this share of what a real one is expected to bring home, times
# the trust in its prospector. With 80% of tips real on average, buying pays back, and a fake still stings.
const LEAD_VALUE_SHARE: float = 0.2
const CARRY_CAP_CELLS: float = 300.0 # Ore cells a player brings home from a tip over its life (about three Bucket holds). Ore past this isn't priced
const GEM_CELLS_RANGE: Vector2i = Vector2i(3, 8) # Keep equal to AsteroidBlueprint.min_gem_cells and max_gem_cells
# Average salvage of a wreck at richness 1, intact parts at base price (_tools/wreck_value_check.tscn,
# 40 wrecks per hull, dec. 2026). Run the tool again after changing a wreck template or salvage values.
const WRECK_SALVAGE_VALUES: Dictionary[StringName, float] = {
	&"bucket": 6100.0,
	&"keg": 11200.0,
	&"commuter": 18700.0,
	&"crab": 14100.0,
	&"harvester": 55900.0,
	&"sparrowhawk": 9300.0,
	&"harrier": 8800.0,
	&"bulwark": 11900.0,
	&"collier": 15000.0,
	&"lyre": 9900.0,
}
const WRECK_FALLBACK_SHARE: float = 0.4 # A hull missing from WRECK_SALVAGE_VALUES: its salvage guessed as this share of its price

var prospectors: Array[Dictionary] = [] # { name, reliability, history: Array of bool, oldest first }
var offers: Array[ProspectorLead] = []
var owned: Array[ProspectorLead] = [] # Bought, still usable
var next_id: int = 1

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


# A first set of prospectors, each with a made-up past that matches their reliability.
static func create() -> Prospecting:
	var prospecting := Prospecting.new()

	for template in STARTING_PROSPECTORS:
		var history: Array[bool] = []

		for i in prospecting._rng.randi_range(6, 10):
			history.append(prospecting._rng.randf() < template.reliability)

		prospecting.prospectors.append({ "name": template.name, "reliability": template.reliability, "history": history })

	return prospecting


func get_name(lead: ProspectorLead) -> String:
	if lead.is_from_core():
		return "the data core of a %s" % lead.core_source

	return prospectors[lead.prospector].name


func get_record(prospector: int) -> Vector2i:
	var history: Array = prospectors[prospector].history
	return Vector2i(history.count(true), history.size())


# 1 to 5, from the prospector's record.
func get_confidence(lead: ProspectorLead) -> int:
	var record := get_record(lead.prospector)

	if record.y == 0:
		return 3

	return clampi(roundi(float(record.x) / record.y * 5.0), 1, 5)


func get_confidence_name(lead: ProspectorLead) -> String:
	return CONFIDENCE_NAMES[get_confidence(lead) - 1]


# The prospector's own words. Unsure prospectors hedge.
func get_note(lead: ProspectorLead) -> String:
	var main := CellMaterials.get_material(lead.get_find()).display_name.to_lower()
	var note := ""

	if lead.is_from_core():
		return "Last contact in the log: a %s, holding station. Transponder dead since." % lead.get_wreck_name()

	if lead.is_wreck_tip():
		note = "Drifting hulk, a %s by the look of it. No answer on any channel." % lead.get_wreck_name()

		if get_confidence(lead) <= 2:
			note = "Could have been a big rock with a funny shape. " + note

		return note

	if lead.is_gem_tip():
		if lead.size == ProspectorLead.Size.GIANT:
			note = "One giant. My probe hit %s deep in the middle of it. Bring something that cuts deep." % main
		else:
			note = "%d rocks, each about %d of your ships long. Probe says %s, buried deep in at least one of them." % [lead.big_rock_count, 3 + lead.id % 3, main]

		if get_confidence(lead) <= 2:
			note = "Picked up a strong reading once, then lost it. " + note

		return note

	match lead.size:
		ProspectorLead.Size.SMALL_ROCKS:
			note = "A swarm of small rocks, easy to grab. %s on %s." % [main.capitalize(), _get_ore_rock_words(lead)]
		ProspectorLead.Size.BIG_ROCKS:
			note = "%d rocks, each about %d of your ships long. %s shows on the faces of %s." % [lead.big_rock_count, 3 + lead.id % 3, main.capitalize(), _get_ore_rock_words(lead)]
		ProspectorLead.Size.GIANT:
			note = "One giant with %s running through it. Bring something that cuts deep." % main

	if lead.ores.size() > 1:
		note += " Maybe some %s underneath." % CellMaterials.get_material(lead.ores[1]).display_name.to_lower()

	if get_confidence(lead) <= 2:
		note = "Picked up a strong reading once, then lost it. " + note

	return note


# Called after each run (and for a new game): settles the old offers and the bought tips that ran
# out, then puts up new offers.
func refresh(run_count: int) -> void:
	for lead in offers:
		_settle(lead)

	offers.clear()

	for lead in owned.duplicate():
		if run_count >= lead.expires_after_run:
			owned.erase(lead)
			_settle(lead)

	for i in OFFERS_PER_RUN:
		offers.append(_make_lead())


# A lead read from a wreck's data core (DataCore): another wreck somewhere near `from_depth` (km),
# real, free, usable for the next EconomyConfig.lead_lifetime_runs runs. Null if no hull can be a
# wreck there. `source`: the read wreck's hull name.
func add_core_lead(source: String, from_depth: float, run_count: int) -> ProspectorLead:
	var belt := GameState.ECONOMY.belt
	var max_depth := Edition.get_max_depth_km(belt)
	var depth := clampf(from_depth + _rng.randf_range(-CORE_LEAD_SPREAD_KM, CORE_LEAD_SPREAD_KM * 2.0), 3.0, max_depth - 3.0)
	var hull := WreckSalvage.pick_hull(depth / belt.depth_km, _rng)

	if hull == &"":
		return null

	var half_width := belt.width_km * 0.5 - 4.0
	var lead := ProspectorLead.new()
	lead.id = next_id
	next_id += 1
	lead.km = Vector2(depth, _rng.randf_range(-half_width, half_width))
	lead.wreck_hull = hull
	lead.core_source = source
	lead.is_real = true
	lead.expires_after_run = run_count + GameState.ECONOMY.lead_lifetime_runs
	owned.append(lead)
	return lead


# Takes the offer off the shelf and keeps it. The caller pays.
func buy(lead: ProspectorLead, run_count: int) -> void:
	offers.erase(lead)
	lead.expires_after_run = run_count + GameState.ECONOMY.lead_lifetime_runs
	owned.append(lead)


# Bought tips still usable during this run, real or not: the field marks all of them (a missing
# marker would give a fake away).
func get_active(run_count: int) -> Array[ProspectorLead]:
	var active: Array[ProspectorLead] = []

	for lead in owned:
		if run_count <= lead.expires_after_run:
			active.append(lead)

	return active


# Bought tips the field should hold during a run (real ones only).
func get_active_real(run_count: int) -> Array[ProspectorLead]:
	var real: Array[ProspectorLead] = []

	for lead in get_active(run_count):
		if lead.is_real:
			real.append(lead)

	return real


func _settle(lead: ProspectorLead) -> void:
	if lead.is_from_core():
		return # No prospector to judge

	var history: Array = prospectors[lead.prospector].history
	history.append(lead.is_real)

	while history.size() > RECORD_LENGTH:
		history.pop_front()


func _make_lead() -> ProspectorLead:
	var belt := GameState.ECONOMY.belt
	var lead := ProspectorLead.new()
	lead.id = next_id
	next_id += 1
	lead.prospector = _rng.randi() % prospectors.size()
	lead.is_real = _rng.randf() < prospectors[lead.prospector].reliability

	var depth := 3.0 + pow(_rng.randf(), 0.8) * (Edition.get_max_depth_km(belt) - 6.0)
	var half_width := belt.width_km * 0.5 - 4.0
	lead.km = Vector2(depth, _rng.randf_range(-half_width, half_width))
	lead.big_rock_count = _rng.randi_range(2, 4)

	# A wreck: its hull from the depth, like the wrecks the fields hold (WreckSalvage.pick_hull).
	if _rng.randf() < WRECK_TIP_CHANCE and Edition.has_feature(Edition.Feature.WRECKS):
		lead.wreck_hull = WreckSalvage.pick_hull(depth / belt.depth_km, _rng)

		if lead.wreck_hull != &"":
			lead.price = _get_price(lead)
			return lead

	# A gem: big rocks or a giant only, small ones can't bury a stone. Rubies as often as the depth gives them.
	if _rng.randf() < GEM_TIP_CHANCE:
		lead.gem = CellMaterials.Id.RUBY if _rng.randf() < belt.get_ruby_share(depth) else CellMaterials.Id.TANZANITE
		var gem_sizes := PackedFloat32Array([0.0, 3.0, 0.5 + depth / belt.depth_km * 2.0])
		lead.size = _rng.rand_weighted(gem_sizes) as ProspectorLead.Size
		lead.price = _get_price(lead)
		return lead

	# The ores this deep, rare ones a little more likely than in the field: tips are about finds.
	var weights := belt.get_ore_weights(depth)
	var picks := PackedFloat32Array()

	var min_value := CellMaterials.get_material(MIN_TIP_ORE).value

	for i in CellMaterials.ORES.size():
		var value := CellMaterials.get_material(CellMaterials.ORES[i]).value
		picks.append(weights[i] * sqrt(value) if value >= min_value else 0.0)

	var main_index := _rng.rand_weighted(picks)
	lead.ores.append(CellMaterials.ORES[main_index])
	picks[main_index] = 0.0

	if _rng.randf() < 0.4:
		var total := 0.0

		for weight in picks:
			total += weight

		if total > 0.0:
			lead.ores.append(CellMaterials.ORES[_rng.rand_weighted(picks)])

	var size_weights := PackedFloat32Array([4.0, 3.0, 0.5 + depth / belt.depth_km * 2.0])
	lead.size = _rng.rand_weighted(size_weights) as ProspectorLead.Size
	lead.price = _get_price(lead)
	return lead


# A share (LEAD_VALUE_SHARE) of what the tip is expected to be worth, times the trust in its
# prospector. The drop fare stays out: the player already pays it to fly there. Rounded to 50 cr.
func _get_price(lead: ProspectorLead) -> int:
	var value := 0.0

	if lead.is_wreck_tip():
		value = _get_expected_wreck_value(lead)
	elif lead.is_gem_tip():
		value = _get_expected_gem_value(lead)
	else:
		value = _get_expected_ore_value(lead)

	var trust := 0.6 + 0.8 * get_confidence(lead) / 5.0
	var price := value * LEAD_VALUE_SHARE * trust
	return maxi(roundi(price / 50.0) * 50, 100)


# The ore a real tip puts in the field, at base price: the formation's rocks, at the belt's odds and
# ore ratio for the tip's depth (as AsteroidSectorPlanner rolls them), capped at what one can carry home.
func _get_expected_ore_value(lead: ProspectorLead) -> float:
	var belt := GameState.ECONOMY.belt
	var depth := lead.get_depth()
	var formation := lead.make_formation()
	var rock_count := (formation.min_count + formation.max_count) * 0.5
	var area := rock_count * PI * _get_mean_square(formation.min_rock_radius, formation.max_rock_radius)

	if formation.has_core():
		area += PI * _get_mean_square(formation.min_core_radius, formation.max_core_radius)

	var valuable := _get_ore_rock_share(lead)
	var ore_ratio := (formation.min_ore_ratio + formation.max_ore_ratio) * 0.5 * belt.get_ore_ratio_factor(depth)
	var cells := minf(area * valuable * ore_ratio, CARRY_CAP_CELLS)
	var cell_value := CellMaterials.get_material(lead.ores[0]).value

	# A second ore takes the rocks the main one leaves.
	if lead.ores.size() > 1:
		var main_share := AsteroidSectorPlanner.FORCED_MAIN_SHARE
		cell_value = cell_value * main_share + CellMaterials.get_material(lead.ores[1]).value * (1.0 - main_share)

	return cells * cell_value


# The stones a real gem tip holds: each big rock holds one with ProspectorLead.GEM_CHANCE_BIG_ROCKS,
# a giant's core one for sure. Stone sizes as the blueprint rolls them at this depth.
func _get_expected_gem_value(lead: ProspectorLead) -> float:
	var size_scale := GameState.ECONOMY.belt.get_gem_size_factor(lead.get_depth())
	var stone_value := 0.0

	for cells in range(GEM_CELLS_RANGE.x, GEM_CELLS_RANGE.y + 1):
		stone_value += CellMaterials.get_gem_value(lead.gem, maxi(1, roundi(cells * size_scale)))

	stone_value /= GEM_CELLS_RANGE.y - GEM_CELLS_RANGE.x + 1
	var stones := 1.0 if lead.size == ProspectorLead.Size.GIANT else lead.big_rock_count * ProspectorLead.GEM_CHANCE_BIG_ROCKS
	return stones * stone_value


# The wreck's salvage (WRECK_SALVAGE_VALUES), richer deeper as WreckSalvage.spawn makes it.
func _get_expected_wreck_value(lead: ProspectorLead) -> float:
	var economy := GameState.ECONOMY
	var richness := lerpf(0.8, 1.4, economy.belt.get_depth_ratio(lead.get_depth()))
	var value: float = WRECK_SALVAGE_VALUES.get(lead.wreck_hull, -1.0)

	if value < 0.0:
		var hull := economy.get_hull(lead.wreck_hull)
		value = hull.price * WRECK_FALLBACK_SHARE if hull != null else 0.0

	return value * richness


# The share of an ore tip's rocks that hold ore: the formation's odds times the belt's at the tip's
# depth, as AsteroidSectorPlanner rolls them. About a third near the surface, nearly all deep down.
func _get_ore_rock_share(lead: ProspectorLead) -> float:
	var depth_factor := GameState.ECONOMY.belt.get_valuable_factor(lead.get_depth())
	return minf(lead.make_formation().valuable_chance * depth_factor, AsteroidSectorPlanner.MAX_VALUABLE_CHANCE)


# How many of the rocks show the ore, in the prospector's words (get_note).
func _get_ore_rock_words(lead: ProspectorLead) -> String:
	var share := _get_ore_rock_share(lead)

	if share < 0.4:
		return "a few of them"

	if share < 0.75:
		return "about half of them"

	return "most of them"


# The mean of r² for r spread evenly between low and high.
static func _get_mean_square(low: float, high: float) -> float:
	return (low * low + low * high + high * high) / 3.0


func to_dict() -> Dictionary:
	return {
		"prospectors": prospectors,
		"offers": offers.map(func(lead: ProspectorLead) -> Dictionary: return lead.to_dict()),
		"owned": owned.map(func(lead: ProspectorLead) -> Dictionary: return lead.to_dict()),
		"next_id": next_id,
	}


static func from_dict(data: Dictionary) -> Prospecting:
	var prospecting := Prospecting.new()

	for item in data.get("prospectors", []):
		var history: Array[bool] = []

		for result in item.get("history", []):
			history.append(bool(result))

		prospecting.prospectors.append({ "name": str(item.name), "reliability": _get_template_reliability(str(item.name), float(item.reliability)), "history": history })

	if prospecting.prospectors.is_empty():
		return create()

	for item in data.get("offers", []):
		var lead := ProspectorLead.from_dict(item)

		if _is_worth_a_tip(lead):
			prospecting.offers.append(lead)

	for item in data.get("owned", []):
		prospecting.owned.append(ProspectorLead.from_dict(item))

	prospecting.next_id = int(data.get("next_id", 1))
	return prospecting


# Saved prospectors follow the current tuning of their template, if they have one.
static func _get_template_reliability(prospector_name: String, saved: float) -> float:
	for template in STARTING_PROSPECTORS:
		if template.name == prospector_name:
			return template.reliability

	return saved


# Gems always are. Ores from MIN_TIP_ORE up.
static func _is_worth_a_tip(lead: ProspectorLead) -> bool:
	if lead.is_gem_tip():
		return true

	return CellMaterials.get_material(lead.get_find()).value >= CellMaterials.get_material(MIN_TIP_ORE).value

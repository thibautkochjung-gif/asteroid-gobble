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
const GEM_PRICE_FACTOR: float = 2.5 # A gem tip costs this many times an ore tip of the same value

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
			note = "A swarm of small rocks, easy to grab. %s on most of them." % main.capitalize()
		ProspectorLead.Size.BIG_ROCKS:
			note = "%d rocks, each about %d of your ships long. %s shows on the faces." % [lead.big_rock_count, 3 + lead.id % 3, main.capitalize()]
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


# Takes the offer off the shelf and keeps it. The caller pays.
func buy(lead: ProspectorLead, run_count: int) -> void:
	offers.erase(lead)
	lead.expires_after_run = run_count + GameState.ECONOMY.lead_lifetime_runs
	owned.append(lead)


# Bought tips the field should hold during a run (real ones only).
func get_active_real(run_count: int) -> Array[ProspectorLead]:
	var active: Array[ProspectorLead] = []

	for lead in owned:
		if lead.is_real and run_count <= lead.expires_after_run:
			active.append(lead)

	return active


func _settle(lead: ProspectorLead) -> void:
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

	var depth := 3.0 + pow(_rng.randf(), 0.8) * (belt.depth_km - 6.0)
	var half_width := belt.width_km * 0.5 - 4.0
	lead.km = Vector2(depth, _rng.randf_range(-half_width, half_width))
	lead.big_rock_count = _rng.randi_range(2, 4)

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


# Deeper, richer, bigger and more trusted tips cost more, and gem tips much more. Rounded to 50 cr.
func _get_price(lead: ProspectorLead) -> int:
	var value := CellMaterials.get_material(lead.get_find()).value
	var size_factor: float = [0.8, 1.2, 1.6][lead.size]
	var trust := 0.6 + 0.8 * get_confidence(lead) / 5.0
	var price := (250.0 + DropQuote.get_fare(lead.get_depth()) * 0.6) * (0.6 + value / 40.0) * size_factor * trust
	if lead.is_gem_tip():
		price *= GEM_PRICE_FACTOR

	return maxi(roundi(price / 50.0) * 50, 100)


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

class_name Newsletter
extends RefCounted

# The Belt Ledger, a market newsletter the player subscribes to at the office. Each issue calls,
# for some ores, whether the market will go up, down or stay flat after the next run.
# The calls are read from the market's plan (Market.plan_next()), so the newsletter knows what will
# happen, then some calls are spoiled on purpose: right with a chance set by the tier.
# Tiers (EconomyConfig.newsletter_*): 1 Digest (3 ores, up or down), 2 Analyst (every ore, with the
# size of the move), 3 Insider (same, plus surges and slumps one run before they start).
#
# Billing: subscribing pays for the issue at hand. Each undock pays for the next one, read on the
# way back. The issue covers the market's move at the end of the next run, not the player's own
# sales (Market.pressure).
# Its record (right or wrong, per forecast) is kept, so the player can judge it.

const TIER_NAMES: Array[String] = ["None", "Digest", "Analyst", "Insider"]
const DIGEST_ORES: int = 3
const FLAT_BAND: float = 0.03 # A move smaller than this share is "flat"
const SIZE_STEPS: Array[float] = [0.08, 0.18] # Moves under 8 % are small, under 18 % medium, above big
const RECORD_LENGTH: int = 20

var tier: int = 0 # 0: not subscribed
var paid_run: int = -1 # The run count whose issue is paid for: readable while GameState.run_count is this
var issue: Dictionary = {} # { run, tier, calls: [{ ore, dir, size, swing }] }
var record: Array[bool] = [] # Was each forecast right, oldest first

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


static func get_price(for_tier: int) -> int:
	return GameState.ECONOMY.newsletter_prices[for_tier]


static func get_accuracy(for_tier: int) -> float:
	return GameState.ECONOMY.newsletter_accuracy[for_tier]


func has_issue(run_count: int) -> bool:
	return paid_run == run_count and not issue.is_empty() and issue.run == run_count


# Writes this run's issue from the market's plan.
func write_issue(market: Market, run_count: int, for_tier: int) -> void:
	market.plan_next(run_count + 1)
	var ores: Array[int] = CellMaterials.ORES.duplicate()

	if for_tier == 1:
		ores.shuffle()
		ores = ores.slice(0, DIGEST_ORES)
		ores.sort()

	var calls: Array[Dictionary] = []
	var accuracy := get_accuracy(for_tier)

	for ore_id in ores:
		var change := market.get_planned_level(ore_id) / market.get_level(ore_id) - 1.0
		var forecast := { "ore": ore_id, "dir": get_direction(change), "size": get_size(change), "swing": 0 }

		if _rng.randf() >= accuracy:
			var others: Array[int] = [-1, 0, 1]
			others.erase(forecast.dir)
			forecast.dir = others[_rng.randi() % others.size()]
			forecast.size = _rng.randi() % 3

		if for_tier == 3:
			forecast.swing = market.get_planned_swing(ore_id)

			if forecast.swing != 0 and _rng.randf() >= accuracy:
				forecast.swing = 0

		calls.append(forecast)

	issue = { "run": run_count, "tier": for_tier, "calls": calls }


# After the run: how each forecast of the issue turned out. `before` and `after`: market levels by ore.
func score(before: Dictionary, after: Dictionary) -> Dictionary:
	if issue.is_empty():
		return {}

	var right := 0

	for forecast in issue.calls:
		var change: float = after.get(forecast.ore, 1.0) / before.get(forecast.ore, 1.0) - 1.0
		var is_right: bool = get_direction(change) == forecast.dir
		record.append(is_right)

		if is_right:
			right += 1

	while record.size() > RECORD_LENGTH:
		record.pop_front()

	var result := { "right": right, "calls": issue.calls.size() }
	issue = {}
	return result


func get_record_hits() -> int:
	return record.count(true)


static func get_direction(change: float) -> int:
	if change > FLAT_BAND:
		return 1

	if change < -FLAT_BAND:
		return -1

	return 0


static func get_size(change: float) -> int:
	var amount := absf(change)

	for i in SIZE_STEPS.size():
		if amount < SIZE_STEPS[i]:
			return i

	return SIZE_STEPS.size()


func to_dict() -> Dictionary:
	return { "tier": tier, "paid_run": paid_run, "issue": issue, "record": record }


static func from_dict(data: Dictionary) -> Newsletter:
	var newsletter := Newsletter.new()
	newsletter.tier = int(data.get("tier", 0))
	newsletter.paid_run = int(data.get("paid_run", -1))
	var issue_data: Dictionary = data.get("issue", {})

	if not issue_data.is_empty():
		var calls: Array[Dictionary] = []

		for forecast in issue_data.calls:
			calls.append({ "ore": int(forecast.ore), "dir": int(forecast.dir), "size": int(forecast.size), "swing": int(forecast.swing) })

		newsletter.issue = { "run": int(issue_data.run), "tier": int(issue_data.tier), "calls": calls }

	for item in data.get("record", []):
		newsletter.record.append(bool(item))

	return newsletter

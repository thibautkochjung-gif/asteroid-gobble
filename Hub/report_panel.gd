class_name ReportPanel
extends HubPanel

# Shown once when the player gets back to the station: what came back, what it cost.
# Reads GameState.last_report, then clears it.

var _report: Dictionary


func _init(report: Dictionary) -> void:
	super(_get_title(report), "Berth 6 · run report")
	_report = report


static func _get_title(report: Dictionary) -> String:
	match report.get("outcome"):
		"docked":
			return "BACK ABOARD"
		"recovered":
			return "TOWED HOME"

	return "SHIP LOST"


func _build() -> void:
	body.add_child(HubStyle.label(_report.get("field", ""), HubStyle.BODY_SIZE, HubStyle.DIM))

	if _report.get("outcome") == "docked":
		var ore: Dictionary = _report.get("ore", {})
		var any := false

		# Everything the exchange buys: ores, then gem grit (gems the grinder crushed into the ore
		# bins), then gas, salvage and factory goods
		for ore_id in CellMaterials.EXCHANGE:
			var units: float = ore.get(ore_id, 0.0)

			if units >= 0.5:
				any = true
				var value: int = GameState.get_sale_quote(ore_id, units).revenue
				var ore_name := CellMaterials.get_material(ore_id).display_name

				if CellMaterials.is_gem(ore_id):
					ore_name += " grit"

				body.add_child(HubStyle.label("%s   %d u   about %s" % [ore_name, roundi(units), HubStyle.format_credits(value)], HubStyle.SUBHEAD_SIZE))

		var rock := 0.0

		for rock_id in CellMaterials.ROCKS:
			rock += ore.get(rock_id, 0.0)

		if rock >= 0.5:
			any = true
			body.add_child(HubStyle.label("Rock   %d u   for the factories" % roundi(rock), HubStyle.SUBHEAD_SIZE))

		var stones: Array = _report.get("stones", [])

		for stone: Vector2i in stones:
			any = true
			var gem_name := CellMaterials.get_material(stone.x).display_name
			body.add_child(HubStyle.label("%s, %d cells   about %s" % [gem_name, stone.y, HubStyle.format_credits(GameState.get_gem_quote(stone.x, stone.y))], HubStyle.SUBHEAD_SIZE))

		var modules: Array = _report.get("modules", [])

		for module: Dictionary in modules:
			any = true
			body.add_child(HubStyle.label(_describe_module(module), HubStyle.SUBHEAD_SIZE))

		if not any:
			body.add_child(HubStyle.label("Empty hold.", HubStyle.SUBHEAD_SIZE))

		body.add_child(HubStyle.label("Ore goes to your bay at the station. Sell it at the exchange.", HubStyle.SMALL_SIZE, HubStyle.DIM))
		_build_hull()
	elif _report.get("outcome") == "recovered":
		body.add_child(HubStyle.label("Tanks dry. The recovery tug brought the ship back.", HubStyle.SUBHEAD_SIZE))
		body.add_child(HubStyle.label("The cargo is gone: the salvage crew kept it.", HubStyle.SUBHEAD_SIZE, HubStyle.BAD))
		_build_hull()
	else:
		body.add_child(HubStyle.label("The cargo is gone.", HubStyle.SUBHEAD_SIZE, HubStyle.BAD))
		var payout: int = _report.get("payout", 0)
		body.add_child(HubStyle.label("Insurance paid %s." % HubStyle.format_credits(payout) if payout > 0 else "No insurance payout.", HubStyle.SUBHEAD_SIZE))
		body.add_child(HubStyle.label("%s lost with its modules." % _report.get("ship", "The ship"), HubStyle.BODY_SIZE))

		if _report.get("replaced", false):
			body.add_child(HubStyle.label("It was your last ship: the Union lends you a Bucket.", HubStyle.SMALL_SIZE, HubStyle.DIM))

	_build_contracts()
	_build_factories()

	body.add_child(HubStyle.label("Fees this run: %s" % HubStyle.format_credits(_report.get("fees", 0)), HubStyle.SUBHEAD_SIZE))

	var ok := HubStyle.primary("OK")
	ok.pressed.connect(close_panel)
	add_footer(ok)


func _build_hull() -> void:
	var hull: float = _report.get("hull", 1.0)
	var hull_after: float = _report.get("hull_after", hull)
	var hull_color := HubStyle.BAD if hull_after < GameState.ECONOMY.repair_reminder_threshold else HubStyle.TEXT
	body.add_child(HubStyle.label("Hull %d%%" % roundi(hull * 100.0), HubStyle.SUBHEAD_SIZE, hull_color))

	if hull_after > hull:
		body.add_child(HubStyle.label("The insurer's mechanics repaired it to %d%%, free." % roundi(hull_after * 100.0), HubStyle.BODY_SIZE, HubStyle.GOOD))
	elif _report.get("repair_floor", 1.0) < 1.0:
		var floor_text := "%d%%" % roundi(_report.repair_floor * 100.0)
		body.add_child(HubStyle.label("Too damaged for free repairs. Pay the mechanic up to %s, the insurer covers the rest." % floor_text, HubStyle.SMALL_SIZE, HubStyle.DIM))


# What the guild paid, what was handed in, and the rush deliveries that ran out.
func _build_contracts() -> void:
	var contracts: Dictionary = _report.get("contracts", {})
	var delivered: Dictionary = _report.get("delivered", {})

	for ore_id in delivered:
		if delivered[ore_id] >= 0.5:
			body.add_child(HubStyle.label("Handed to the guild: %d u %s" % [roundi(delivered[ore_id]), CellMaterials.get_material(ore_id).display_name], HubStyle.BODY_SIZE))

	for paid in contracts.get("paid", []):
		body.add_child(HubStyle.label("Guild paid %s: %s" % [HubStyle.format_credits(paid.reward), paid.title], HubStyle.SUBHEAD_SIZE, HubStyle.GOOD))

	for title in contracts.get("expired", []):
		body.add_child(HubStyle.label("%s ran out." % title, HubStyle.BODY_SIZE, HubStyle.BAD))


# What the station's factories made while the player was out, what they paid their staff, and
# when they ran out of something.
func _build_factories() -> void:
	if not _report.has("factories"):
		return

	var log_data: Dictionary = _report.factories
	var produced: Dictionary = log_data.get("produced", {})
	var parts: Array[String] = []

	for product_id in produced:
		parts.append("%d %s" % [produced[product_id], CellMaterials.get_material(product_id).display_name.to_lower()])

	var made := "Factories made %s" % ", ".join(parts) if not parts.is_empty() else "Factories made nothing this run"
	var wages: int = log_data.get("wages", 0)

	if wages > 0:
		made += " · staff %s" % HubStyle.format_credits(wages)

	body.add_child(HubStyle.label(made + ".", HubStyle.BODY_SIZE, HubStyle.GOOD if not parts.is_empty() else HubStyle.TEXT))

	for event: Dictionary in log_data.get("events", []):
		body.add_child(HubStyle.label("%s after %d min." % [event.text, event.minute], HubStyle.SMALL_SIZE, HubStyle.BAD))


# "Drill, 72%   to your spares", "Hammer main engine, 40%   to the salvage locker",
# "Drill, cells missing   taken apart, parts to storage".
func _describe_module(module: Dictionary) -> String:
	var condition := roundi(float(module.get("condition", 1.0)) * 100.0)
	var where := "to the salvage locker"

	match String(module.get("went", "")):
		"spares":
			where = "to your spares"
		"equipment":
			where = "to your room equipment (%d units)" % int(module.get("units", 0))

	if String(module.get("went", "")) == "parts" or not bool(module.get("complete", false)):
		return "%s, cells missing   taken apart, parts to storage" % module.get("name", "Module")

	return "%s, %d%%   %s" % [module.get("name", "Module"), condition, where]


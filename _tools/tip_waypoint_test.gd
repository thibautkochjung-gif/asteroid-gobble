extends Node

# Checks the prospector tips' waypoints (AsteroidField.get_tip_markers): a real tip points at the
# rocks it mentioned, a false one at its spot. Run this scene (F6); results go to the output.
# Doesn't touch the save.


func _ready() -> void:
	var drop_km := Vector2(50.0, 0.0)
	var field := AsteroidField.new()
	field.profile = load("res://Asteroids/Field/belt_default.tres")
	field.drop_km = drop_km
	var leads: Array[ProspectorLead] = []

	for size in ProspectorLead.Size.values():
		var lead := ProspectorLead.new()
		lead.id = 900 + size
		lead.size = size
		lead.ores.assign([CellMaterials.Id.GOLD])
		lead.km = drop_km + Vector2(2.0, -5.0 + size * 5.0)
		leads.append(lead)

	var fake := ProspectorLead.new()
	fake.id = 990
	fake.is_real = false
	fake.ores.assign([CellMaterials.Id.GOLD])
	fake.km = drop_km + Vector2(5.0, 0.0)

	field.leads = leads
	field.tip_markers.assign(leads + [fake])
	add_child(field)
	await get_tree().process_frame

	for lead: ProspectorLead in leads + [fake]:
		var spot := (lead.km - drop_km) * BeltSettings.PX_PER_KM
		var far := field.get_tip_markers(spot + Vector2(6000.0, 0.0)).filter(func(m: Dictionary) -> bool: return m.at.distance_to(spot) < 3000.0)
		var near := field.get_tip_markers(spot + Vector2(500.0, 0.0)).filter(func(m: Dictionary) -> bool: return m.at.distance_to(spot) < 3000.0)
		var offsets := PackedStringArray()

		for marker in near:
			offsets.append("%d px%s" % [roundi(marker.at.distance_to(spot)), " (quiet)" if marker.get("quiet", false) else ""])

		print("tip %d (%s): far %d marker(s), near %d: %s" % [lead.id, "real" if lead.is_real else "false", far.size(), near.size(), ", ".join(offsets)])

	get_tree().quit()

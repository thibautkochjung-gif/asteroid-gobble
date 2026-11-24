class_name BeaconRecord
extends RefCounted

# An active beacon, kept between runs (GameState.beacons). It points at the field it was dropped in:
# the run seed and the drop point give back the same rocks (AsteroidField.world_seed), and the
# changes the player made there are kept in a file of their own (FieldChanges).
# Several beacons can share a field: they were dropped during the same run.

var id: int = 0
var name: String = ""
var run_seed: int = 0 # Seeds the field's belt richness
var drop_km := Vector2.ZERO # Belt point (km) at the field's origin
var world_seed: int = 0 # Seeds the field's rocks. Also the key of its saved changes
var field_position := Vector2.ZERO # px, in the field's space. Updated when the run ends
var run_number: int = 0 # The run it was dropped on
var survey: Dictionary[int, int] = {} # Ore id -> ore cells scanned near the beacon (BeaconKeeper.SURVEY_RADIUS). Updated when the run ends


# Where the beacon is in the belt, in km.
func get_km() -> Vector2:
	return drop_km + field_position / BeltSettings.PX_PER_KM


func get_depth() -> float:
	return maxf(get_km().x, 0.0)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name": name,
		"run_seed": run_seed,
		"drop_km": [drop_km.x, drop_km.y],
		"world_seed": world_seed,
		"field_position": [field_position.x, field_position.y],
		"run_number": run_number,
		"survey": _survey_to_strings(),
	}


static func from_dict(data: Dictionary) -> BeaconRecord:
	var record := BeaconRecord.new()
	record.id = int(data.get("id", 0))
	record.name = str(data.get("name", "Beacon"))
	record.run_seed = int(data.get("run_seed", 0))
	record.drop_km = _vector(data.get("drop_km", [0.0, 0.0]))
	record.world_seed = int(data.get("world_seed", 0))
	record.field_position = _vector(data.get("field_position", [0.0, 0.0]))
	record.run_number = int(data.get("run_number", 0))
	var saved_survey: Dictionary = data.get("survey", {})

	for key in saved_survey: # JSON keys are strings
		record.survey[int(key)] = int(saved_survey[key])

	return record


# The survey, ore with the most cells first: [[ore id, cells], ...].
func get_survey_sorted() -> Array[Array]:
	var out: Array[Array] = []

	for ore in survey:
		out.append([ore, survey[ore]])

	out.sort_custom(func(a: Array, b: Array) -> bool: return a[1] > b[1])
	return out


func _survey_to_strings() -> Dictionary:
	var out := {}

	for ore in survey:
		out[str(ore)] = survey[ore]

	return out


static func _vector(values: Array) -> Vector2:
	return Vector2(float(values[0]), float(values[1]))

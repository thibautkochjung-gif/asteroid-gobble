extends Node2D

# Dev tool: the Collier's drill works a wreck at rest in front of it. Logs, each second, how many cells
# the wreck lost, its speed, the ship's speed and which of the ship's shapes touch the wreck, to
# drill_wreck_test.log, then quits.

const HULL: PackedScene = preload("res://Ship/Hulls/collier.tscn")
const WRECK_ID: StringName = &"crab"

var _log_lines := PackedStringArray()
var _ship: RigidBody2D
var _wreck: Asteroid
var _touches: Dictionary[String, int] = {}


func _ready() -> void:
	_ship = HULL.instantiate()
	add_child(_ship)
	_ship.get_node("Camera2D").enabled = false
	_ship.body_shape_entered.connect(_on_shape_entered)
	var hardpoints: ShipHardpoints = _ship.get_node("Hardpoints")
	hardpoints.install_weapon(0, HardpointWeapon.Type.DRILL)

	for _i in 10:
		await get_tree().physics_frame

	var drill := hardpoints.get_weapon(0) as Drill
	_wreck = WreckSalvage.spawn(self, Vector2(362, -40), WRECK_ID, 3, 0.5)
	_wreck.rotation = 0.0
	_wreck.angular_velocity = 0.0
	_wreck.linear_velocity = Vector2.ZERO
	_write("condition %s, bodies at start %d" % [WreckSalvage.CONDITION_NAMES[_wreck.salvage.condition], get_tree().get_nodes_in_group(Asteroid.GROUP).size()])
	_write("wreck %s: %d cells, mass %.1f, ship mass %.1f" % [WRECK_ID, _wreck.cells.size(), _wreck.mass, _ship.mass])
	drill.is_running = true
	var last_cells := _wreck.cells.size()

	for second in 20:
		var touching := 0
		var gaps := PackedFloat32Array()
		var materials: Dictionary[String, int] = {}

		for _i in 60:
			await get_tree().physics_frame
			var forward := drill.arm.get_direction()
			var rocks := Asteroid.find_near(get_tree(), drill.global_position, 400.0)
			var hits := Asteroid.find_hits_on_ray_among(rocks, drill.global_position, drill.global_position + forward * drill.arm.max_reach, 1)

			if hits.is_empty():
				gaps.append(-1.0)
				continue

			var gap: float = hits[0]["distance"] - drill.arm.tip_distance
			gaps.append(gap)

			if gap <= drill.contact_tolerance:
				touching += 1
				var rock: Asteroid = hits[0]["asteroid"]
				var name_text := CellMaterials.get_material(rock.cells[hits[0]["cell"]]).display_name
				materials[name_text] = materials.get(name_text, 0) + 1

		var cells := _wreck.cells.size() if is_instance_valid(_wreck) else 0
		var cell_id := -1
		var target_text := "none"

		if is_instance_valid(drill.target):
			target_text = "wreck" if drill.target == _wreck else "other(%d)" % drill.target.cells.size()

		_write("  touching %d/60 materials %s gaps %s" % [touching, materials, [gaps[0], gaps[15], gaps[30], gaps[45]]])
		_write("t+%d: lost %d cells, wreck v %.1f w %.3f at %s | ship v %.1f | target %s tip %.0f | touches %s" % [second + 1, last_cells - cells, _wreck.linear_velocity.length(), _wreck.angular_velocity, _ship.to_local(_wreck.global_position).round(), _ship.linear_velocity.length(), target_text, drill.arm.tip_distance, _touches])
		if second == 3 or second == 5:
			var bodies := PackedStringArray()

			for node in get_tree().get_nodes_in_group(Asteroid.GROUP):
				var rock := node as Asteroid

				if rock != _wreck:
					bodies.append("%s %dc v%.0f d%.0f" % [rock.name, rock.cells.size(), rock.linear_velocity.length(), rock.get_global_center().distance_to(drill.global_position)])

			_write("  bodies: " + ", ".join(bodies))

		_touches.clear()
		last_cells = cells

	var file := FileAccess.open("res://_tools/drill_wreck_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")
	file.close()
	get_tree().quit()


func _on_shape_entered(_rid: RID, body: Node, _body_shape: int, local_shape: int) -> void:
	var owner_id := _ship.shape_find_owner(local_shape)
	var owner_node := _ship.shape_owner_get_owner(owner_id) as Node
	var key := "%s->%s" % [owner_node.name if owner_node else "?", "wreck" if body == _wreck else body.name]
	_touches[key] = _touches.get(key, 0) + 1


func _write(line: String) -> void:
	print(line)
	_log_lines.append(line)

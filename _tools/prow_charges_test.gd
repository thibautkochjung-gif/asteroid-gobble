extends Node

# Dev tool: runs main.tscn and checks the Dec. 7 changes: the deflector prow as a soft point
# (stowed flat, deploys, stows), demolition charges splitting a rock along their line, the Bucket's
# LMB/RMB sides, and a territorial miner working its rock with real drills.
# Logs to _tools/prow_charges_test.log, screenshots to _tools/prow_*.png, then quits.

const MAIN_SCENE: PackedScene = preload("res://main.tscn")
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")

var _main: Node2D
var _player: RigidBody2D
var _soft_points: ShipSoftPoints
var _camera: Camera2D
var _log_lines := PackedStringArray()


func _ready() -> void:
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	_player = _main.get_node("Player")
	_soft_points = _player.get_node("SoftPoints")
	_camera = Camera2D.new()
	_main.add_child(_camera)
	_camera.make_current()

	var waited := 0.0

	while _player.freeze and waited < 40.0:
		await _seconds(0.5)
		waited += 0.5

	_write("ship free after %.1f s, freeze %s" % [waited, _player.freeze])
	await _seconds(6.0) # The drop loader fades out
	_player.global_position += Vector2(-20000.0, 0.0)
	_player.linear_velocity = Vector2.ZERO
	_player.angular_velocity = 0.0
	await _frames(5)

	_test_triggers()
	await _test_prow()
	await _test_charges()
	await _test_miner()
	_write("DONE")
	get_tree().quit()


func _test_triggers() -> void:
	_write("== Hardpoint triggers")
	var hardpoints := _player.get_node("Hardpoints") as ShipHardpoints

	for i in hardpoints.slots.size():
		_write("  slot %d at y %.0f -> %s" % [i, hardpoints.slots[i].position.y, hardpoints.get_trigger_action(i)])


func _test_prow() -> void:
	_write("== Deflector prow")
	_soft_points.install(0, SoftPoint.Type.DEFLECTOR_PROW)
	var prow := _soft_points.get_module(0) as DeflectorProw
	_write("  installed: %s" % [prow != null])

	if prow == null:
		return

	await _seconds(3.0)
	_write("  stowed: %s, status %s, reach %.0f" % [prow.arm.is_at_rest(), prow.get_status_text(), prow.arm.max_reach])
	await _shot("prow_stowed", _player.global_position, 2.5)
	prow._on_tap()
	await _seconds(5.0)
	_write("  after tap: %s" % prow.get_status_text())
	await _shot("prow_deployed", _player.global_position + _player.global_transform.x * 150.0, 1.6)
	prow._on_tap()
	await _seconds(6.0)
	_write("  after second tap: %s, at rest %s" % [prow.get_status_text(), prow.arm.is_at_rest()])
	await _shot("prow_restowed", _player.global_position, 2.5)
	_soft_points.clear_mount(0)


func _test_charges() -> void:
	_write("== Charges")
	_soft_points.install(1, SoftPoint.Type.CHARGE_RACK)
	var rack := _soft_points.get_module(1) as ChargeRack
	rack.restock()
	var rock: Asteroid = ROCK_SCENE.instantiate()
	rock.radius_in_cells = 22
	rock.generation_seed = 41
	rock.valuable_chance = 0.0
	_main.add_child(rock)
	rock.global_position = _player.global_position + Vector2(0.0, -1500.0)
	await _frames(3)
	rock.global_position += _player.global_position + Vector2(0.0, -1500.0) - rock.get_global_center()
	rock.linear_velocity = Vector2.ZERO
	rock.angular_velocity = 0.0
	await _frames(2)
	var center := rock.get_global_center()

	for side: float in [-1.0, 1.0]:
		var charge := rack._make_item() as DemolitionCharge
		_main.add_child(charge)
		charge.global_position = center + Vector2(side * (rock.get_bound_radius() + 20.0), side * 15.0)
		charge.linear_velocity = Vector2(-side * 60.0, 0.0)
		rack.launched.append(charge)

	await _seconds(2.0)
	var planted := rack._get_planted()
	_write("  planted %d, on rock: %s" % [planted.size(), planted.all(func(c: DemolitionCharge) -> bool: return c.get_rock() == rock)])
	await _shot("prow_charges_before", center, 1.5)
	var cells := rock.cells.size()
	var before := _count_rocks_near(center, 400.0)
	rack.detonate()
	await _seconds(2.0)
	_write("  rock cells %d -> %d, rocks near %d -> %d" % [cells, rock.cells.size() if is_instance_valid(rock) else 0, before, _count_rocks_near(center, 400.0)])
	await _shot("prow_charges_after", center, 1.5)


func _test_miner() -> void:
	_write("== Territorial miner")
	var director := EncounterDirector.find(get_tree())

	if director == null:
		_write("  no director")
		return

	var started := director.start(&"territorial_miner")
	_write("  started: %s" % started)

	if not started:
		return

	var pilot := director.active.pilot
	_write("  tools: %d" % pilot.tools.size())
	var rock: Asteroid = pilot.mining_rock
	var cells := rock.cells.size()
	await _seconds(15.0)
	var running := pilot.tools.filter(func(d: Drill) -> bool: return d.is_running).size()
	_write("  after 15 s: drills running %d, rock cells %d -> %d, pilot to rock %.0f px" % [running, cells, rock.cells.size() if is_instance_valid(rock) else 0, pilot.get_center().distance_to(rock.get_closest_point(pilot.get_center()))])
	await _shot("prow_miner", pilot.get_center(), 1.0)


func _count_rocks_near(point: Vector2, distance: float) -> int:
	return Asteroid.find_near(get_tree(), point, distance).filter(func(a: Asteroid) -> bool: return a.cells.size() >= 4).size()


func _frames(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame


func _seconds(duration: float) -> void:
	var elapsed := 0.0

	while elapsed < duration:
		await get_tree().physics_frame
		elapsed += get_physics_process_delta_time()


func _shot(file_name: String, at: Vector2, zoom: float) -> void:
	_camera.global_position = at
	_camera.zoom = Vector2.ONE * zoom
	await _frames(2)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://_tools/%s.png" % file_name)


func _write(line: String) -> void:
	print("TEST ", line)
	_log_lines.append(line)
	var file := FileAccess.open("res://_tools/prow_charges_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")

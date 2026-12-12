extends Node2D

# Dev tool: the laser's aim in and out of dust. A rock, a laser charging at it, far from the world
# origin. Keys switch what's shown:
#   1: clear space, aim on the rock (only the dot)     2: a dust cloud between laser and rock
#   3: grazing angle on the rock (stretched dot)       4: aiming past the rock (nothing at all)
#   5: through a methane puff (gas scatters too)       6: fire, then aim back through the shot's own dust
#   7: a dust bank's worth of thin dust along the whole beam
#   8: zoomed out, with an AsteroidField (no rocks): the field's dust banks

const FAR := Vector2(60000.0, -40000.0)
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
const LASER_SCENE: PackedScene = preload("res://Ship/Weapons/laser.tscn")

var _camera: Camera2D
var _rock: Asteroid
var _slot: Node2D
var _laser: Laser


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color(0.05, 0.067, 0.09))
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.make_current()
	_camera.position = FAR + Vector2(-160.0, 0.0)
	_camera.zoom = Vector2(4.0, 4.0)

	_rock = ROCK_SCENE.instantiate()
	_rock.cells = DemoDirector.make_cells(Vector2i(24, 24), CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK)
	add_child(_rock)
	_rock.freeze = true
	_rock.global_position += FAR - _rock.get_global_center()

	_slot = Node2D.new()
	add_child(_slot)
	_slot.global_position = FAR + Vector2(-300.0, 0.0)

	_laser = LASER_SCENE.instantiate()
	_laser.fire_action = &"hardpoint_left"
	_laser.aim_arc_degrees = 0.0 # Aimed by hand here
	_slot.add_child(_laser)

	await get_tree().physics_frame
	_show(1)


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey

	if key != null and key.pressed and not key.echo and key.keycode >= KEY_1 and key.keycode <= KEY_7:
		_camera.zoom = Vector2(4.0, 4.0)
		_show(key.keycode - KEY_0)
	elif key != null and key.pressed and not key.echo and key.keycode == KEY_8:
		_show_banks()


# A real field around the view, with its rocks and its dust banks (DustField).
func _show_banks() -> void:
	if AsteroidField.find(get_tree()) == null:
		var field := AsteroidField.new()
		field.profile = load("res://Asteroids/Field/belt_default.tres")
		field.world_seed = 3
		field.clear_center = FAR
		add_child(field)

	_camera.zoom = Vector2(0.35, 0.35)

	for i in 10:
		await get_tree().process_frame

	var dust := DustField.get_for(self)
	var banks := 0
	var puffs := 0

	for bank: Array in dust._banks.values():
		if not bank.is_empty():
			banks += 1
			puffs += bank.size()

	print("laser_dust_test: %d squares, %d banks, %d bank puffs" % [dust._banks.size(), banks, puffs])


func _show(scenario: int) -> void:
	_clear_clouds()
	_slot.rotation = 0.0
	_charge()

	match scenario:
		3:
			_slot.global_position = FAR + Vector2(-250.0, -120.0)
			_slot.rotation = deg_to_rad(18.0)
		4:
			_slot.global_position = FAR + Vector2(-300.0, 0.0)
			_slot.rotation = deg_to_rad(-25.0)
		_:
			_slot.global_position = FAR + Vector2(-300.0, 0.0)

	match scenario:
		2:
			DustField.get_for(self).kick_up(PackedVector2Array([FAR + Vector2(-170.0, 6.0)]), Color(0.55, 0.5, 0.45), Vector2.ZERO, Vector2.ZERO, 30)
		5:
			var gas := GasField.get_for(self)
			await get_tree().process_frame

			for i in 4:
				var puff := GasField.Puff.new()
				puff.position = FAR + Vector2(-200.0 + i * 22.0, randf_range(-12.0, 12.0))
				puff.radius = 30.0
				puff.units = 0.35
				puff.gas = CellMaterials.Id.METHANE
				gas.puffs.append(puff)
		6:
			_laser.charge_time = _laser.windup_time + _laser.full_charge_time
			_laser._fire()
			await get_tree().create_timer(_laser.fire_duration + 0.1).timeout
			_laser.cooldown_timer.stop()
			await get_tree().create_timer(1.0).timeout # The plume drifts out of the cut
			_slot.rotation = deg_to_rad(-3.0)
			_charge()
		7:
			var dust := DustField.get_for(self)

			for i in 8:
				dust.kick_up(PackedVector2Array([FAR + Vector2(-260.0 + i * 30.0, randf_range(-30.0, 30.0))]), Color(0.5, 0.47, 0.44), Vector2.ZERO, Vector2.ZERO, 3)

	print("laser_dust_test: scenario %d" % scenario)

	for i in 5:
		await get_tree().process_frame

	var density := LightScatter.sample(get_viewport(), _laser.muzzle.global_position, _laser.get_forward(), 300.0)
	var peak := 0.0

	for value in density:
		peak = maxf(peak, value)

	var line: Line2D = _laser._scatter_core
	print("  dust puffs=%d  density peak=%.2f  line visible=%s  stops=%d  max alpha=%.2f" % [DustField.get_for(self).puffs.size(), peak, line.visible, line.gradient.get_point_count(), _max_alpha(line.gradient)])


func _max_alpha(gradient: Gradient) -> float:
	var best := 0.0

	for color in gradient.colors:
		best = maxf(best, color.a)

	return best


func _charge() -> void:
	_laser.state = Laser.State.CHARGING
	_laser.charge_time = _laser.windup_time + _laser.full_charge_time * 0.5


func _clear_clouds() -> void:
	DustField.get_for(self).puffs.clear()
	GasField.get_for(self).puffs.clear()

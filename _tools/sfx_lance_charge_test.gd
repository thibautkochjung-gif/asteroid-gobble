extends "res://_tools/soft_points_test.gd"

# Dev tool: checks the breaching lance and demolition charge sounds are wired as the SFX Style
# Guide asks. Runs main.tscn, logs to _tools/sfx_lance_charge_test.log, then quits.
# - Lance: the hit (Outside) plays where it sticks, the cockpit fuse starts, the blast (Outside)
#   plays once, and every outside sound frees itself when done.
# - Charges: holding beeps first and only detonates after SIGNAL_DELAY; two charges make one blast
#   sound; holding with nothing planted doesn't beep.
# - Takes: an outside sound never picks the same take twice in a row.

const ASTEROID: PackedScene = preload("res://Asteroids/asteroid.tscn")
const LANCE: PackedScene = preload("res://Ship/Weapons/Lance/breaching_lance.tscn")


func _ready() -> void:
	_main = MAIN_SCENE.instantiate()
	add_child(_main)
	_player = _main.get_node("Player")
	_soft_points = _player.get_node("SoftPoints")
	_rooms = _player.get_node("Rooms")

	_camera = Camera2D.new()
	_main.add_child(_camera)
	_camera.make_current()

	await _frames(10)
	var waited := 0.0

	while get_tree().paused and waited < 30.0: # The drop loader pauses the run until it's done
		await get_tree().process_frame
		waited += get_process_delta_time()

	_write("waited %.1f s for the drop loader, paused now: %s" % [waited, get_tree().paused])
	_test_takes()
	await _test_lance()
	await _test_charges_sound()

	_write("")
	_write("DONE: %d checks passed, %d failed" % [_checks_passed, _checks_failed])
	get_tree().quit()


func _test_takes() -> void:
	_write("== Takes")
	var repeats := 0
	var last := -1

	for _i in 200:
		var index := SfxOutside._pick_index(ChargeRack.BLAST_STREAMS)

		if index == last:
			repeats += 1

		last = index

	_check(repeats == 0, "200 charge blasts in a row: never the same take twice")


func _test_lance() -> void:
	await _clear_area()
	_write("")
	_write("== Breaching lance")
	var rock := _spawn_rock(Vector2(0, -400))
	await _frames(5)

	var weapon: BreachingLance = LANCE.instantiate()
	_main.add_child(weapon)
	weapon.set_process(false) # No input: the test drives it
	_check(weapon._fire_sound != null and weapon._fire_sound.takes.size() == 4, "the launcher has its 4 firing takes")
	weapon._fire_sound.play_take()
	_check(weapon._fire_sound.playing, "a firing take plays")

	var before := _count_outside()
	var lance := LanceRound.new()
	lance.weapon = weapon
	lance.lifetime = 2.0
	_main.add_child(lance)
	lance.global_position = rock.get_global_center() + Vector2(0, 300)
	lance.velocity = Vector2(0, -900)
	var waited := 0.0

	while lance.state != LanceRound.State.ARMED and waited < 1.0:
		await get_tree().physics_frame
		waited += get_physics_process_delta_time()

	_write("  rock valid %s, cells %d, centre %s, ship %s, lance at %s (age %.2f)" % [
		is_instance_valid(rock), rock.cells.size() if is_instance_valid(rock) else -1,
		rock.get_global_center() if is_instance_valid(rock) else Vector2.ZERO, _player.global_position,
		lance.global_position if is_instance_valid(lance) else Vector2.ZERO, waited,
	])
	_check(is_instance_valid(lance) and lance.state == LanceRound.State.ARMED, "the lance stuck in the rock")
	_check(_count_outside() == before + 1, "one hit sound where it stuck")
	await _seconds(0.2)
	_check(is_instance_valid(lance) and lance._fuse_sound != null and lance._fuse_sound.playing, "the cockpit fuse is ticking")

	await _seconds(weapon.fuse_time)
	var blasts := _find_outside(LanceRound.BLAST_STREAMS)
	_check(blasts == 1, "one blast sound (found %d)" % blasts)
	await _seconds(1.6)
	_check(_count_outside() == before, "every outside sound freed itself after playing")
	weapon.queue_free()


func _test_charges_sound() -> void:
	await _clear_area()
	_write("")
	_write("== Demolition charges")
	var rack := _install(0, SoftPoint.Type.CHARGE_RACK) as ChargeRack
	await _frames(3)

	rack._on_hold_started()
	await _frames(2)
	_check(rack._signal_sound == null or not rack._signal_sound.playing, "nothing planted: no beep")

	var rock := _spawn_rock(Vector2(0, -700))
	await _frames(5)

	for side: float in [-1.0, 1.0]:
		var charge := rack._make_item() as DemolitionCharge
		_main.add_child(charge)
		charge.global_position = rock.get_global_center() + Vector2(side * (rock.radius_in_cells * rock.cell_size + 40.0), 0.0)
		charge.linear_velocity = Vector2(-side * 60.0, 0.0)
		rack.launched.append(charge)

	await _seconds(2.0)
	for item in rack.get_launched():
		_write("  charge at %s, stuck %s" % [item.global_position, (item as DemolitionCharge).is_stuck()])

	_write("  rock valid %s, centre %s" % [is_instance_valid(rock), rock.get_global_center() if is_instance_valid(rock) else Vector2.ZERO])
	_check(rack._get_planted().size() == 2, "2 charges planted")
	var before := _find_outside(ChargeRack.BLAST_STREAMS)

	rack._on_hold_started()
	await _frames(2)
	_check(rack._signal_sound != null and rack._signal_sound.playing, "the hold beeps")
	_check(rack._get_planted().size() == 2, "the charges wait for the beep")
	_check(_find_outside(ChargeRack.BLAST_STREAMS) == before, "no blast during the beep")

	await _seconds(ChargeRack.SIGNAL_DELAY + 0.05)
	_check(rack._get_planted().is_empty(), "the charges went off after the beep")
	var blasts := _find_outside(ChargeRack.BLAST_STREAMS) - before
	_check(blasts == 1, "2 charges, one blast sound (found %d)" % blasts)


# --- Helpers


func _spawn_rock(offset: Vector2) -> Asteroid:
	var rock: Asteroid = ASTEROID.instantiate()
	rock.radius_in_cells = 30
	_main.add_child(rock)
	_teleport(rock, _player.global_position + offset)
	return rock


func _count_outside() -> int:
	return _outside_sounds().size()


# Outside sounds alive now that play one of these takes.
func _find_outside(takes: Array[AudioStream]) -> int:
	var count := 0

	for sound in _outside_sounds():
		if takes.has(sound.stream):
			count += 1

	return count


func _outside_sounds() -> Array[SfxOutside]:
	var found: Array[SfxOutside] = []
	var stack: Array[Node] = [get_tree().root]

	while not stack.is_empty():
		var node: Node = stack.pop_back()

		if node is SfxOutside and not node.is_queued_for_deletion():
			found.append(node)

		stack.append_array(node.get_children())

	return found


func _write(line: String) -> void:
	print("TEST ", line)
	_log_lines.append(line)
	var file := FileAccess.open("res://_tools/sfx_lance_charge_test.log", FileAccess.WRITE)
	file.store_string("\n".join(_log_lines) + "\n")

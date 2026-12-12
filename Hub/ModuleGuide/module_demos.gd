class_name ModuleDemos
extends RefCounted

# The scripts the mechanic's previews play (ModuleDemo): one short scene per module, showing how
# it's used. Each script is a coroutine that drives a DemoDirector: it spawns what the module
# needs (a rock, a few chunks), presses the keys a player would press, and captions what's going on
# with the keys this player actually has (ModuleGuide.get_key_text).
# Positions are in the ship's space: x ahead, y to the right. The ship starts still, facing right.
# fit() builds the demo ship: the shown module in its slot, plus what it needs to show anything
# (a smelter for an ingot hold, an ore bin for the rooms that eat rock...).


# --- Building the demo ship


# The slot the demo uses: the one picked, unless the module can't go there (a hatch room in an
# inner slot, a prow away from the bow). Then the first slot that takes it, if there is one.
static func pick_slot(kind: int, slot_index: int, type: int) -> int:
	if GameState.can_fit_in_slot(kind, slot_index, type):
		return slot_index

	for i in GameState.get_slots(kind).size():
		if GameState.can_fit_in_slot(kind, i, type):
			return i

	return slot_index


static func fit(loadout: ShipLoadout, kind: int, slot_index: int, type: int) -> void:
	match kind:
		ModuleCatalog.Kind.ROOM:
			loadout.rooms[slot_index] = type
			_add_room_helpers(loadout, slot_index, type)
		ModuleCatalog.Kind.HARDPOINT:
			loadout.hardpoints[slot_index] = type

			if type in [HardpointWeapon.Type.GAS_STRAW, HardpointWeapon.Type.PUMP_STRAW, HardpointWeapon.Type.SIPHON_HARPOON, HardpointWeapon.Type.TAPROOT_SIPHON]:
				_ensure_room(loadout, Room.Type.GAS_BLADDER, -1)
		ModuleCatalog.Kind.SOFT_POINT:
			loadout.soft_points[slot_index] = type

			if type == SoftPoint.Type.ORE_CANISTER:
				_ensure_room(loadout, Room.Type.ORE_BIN, -1)
			elif type == SoftPoint.Type.INGOT_CANISTER:
				_ensure_room(loadout, Room.Type.INGOT_HOLD, -1)
		ModuleCatalog.Kind.COMPUTER:
			loadout.computers[0] = type
		ModuleCatalog.Kind.GRINDER:
			loadout.grinders[0] = type
			_ensure_room(loadout, Room.Type.ORE_BIN, -1)
		ModuleCatalog.Kind.MAIN_THRUSTER:
			loadout.main_thrusters[0] = type
		ModuleCatalog.Kind.RCS_THRUSTER:
			loadout.rcs_thrusters[0] = type

			if type == ThrusterModel.Type.KETTLE:
				_ensure_room(loadout, Room.Type.ORE_BIN, -1)


static func _add_room_helpers(loadout: ShipLoadout, slot_index: int, type: int) -> void:
	match type:
		Room.Type.INGOT_HOLD:
			_ensure_room(loadout, Room.Type.SMELTER, slot_index)
		Room.Type.FAB_SHOP, Room.Type.REPAIR, Room.Type.CACHE_CHUTE:
			_ensure_room(loadout, Room.Type.ORE_BIN, slot_index)


# Puts `wanted` in some other free-to-change room slot, unless the ship already has one.
# A one-room ship can't: the demo then shows the room on its own.
static func _ensure_room(loadout: ShipLoadout, wanted: int, keep_slot: int) -> void:
	if loadout.rooms.has(wanted) or wanted == Room.Type.SMELTER and _has_smelter(loadout):
		return

	var fixed: Array[bool] = GameState.get_hull_layout(loadout.hull_id).fixed_rooms

	for i in loadout.rooms.size():
		if i != keep_slot and not (i < fixed.size() and fixed[i]):
			loadout.rooms[i] = wanted
			return


static func _has_smelter(loadout: ShipLoadout) -> bool:
	for room_type in [Room.Type.SMELTER, Room.Type.FLASH_SMELTER, Room.Type.RECLAIM_SMELTER]:
		if loadout.rooms.has(room_type):
			return true

	return false


# --- Playing


static func play(d: DemoDirector) -> void:
	await d.wait(0.4) # Let the ship and the rocks settle in

	if d.kind != ModuleCatalog.Kind.ROOM:
		_fill_smelter_tanks(d) # The room demos show the tank filling up

	match d.kind:
		ModuleCatalog.Kind.HARDPOINT:
			await _play_hardpoint(d)
		ModuleCatalog.Kind.SOFT_POINT:
			await _play_soft_point(d)
		ModuleCatalog.Kind.ROOM:
			await _play_room(d)
		ModuleCatalog.Kind.COMPUTER:
			await _play_computer(d)
		ModuleCatalog.Kind.GRINDER:
			await _play_grinder(d)
		ModuleCatalog.Kind.MAIN_THRUSTER:
			await _play_main_engine(d)
		ModuleCatalog.Kind.RCS_THRUSTER:
			await _play_rcs(d)


static func _key(action: StringName) -> String:
	return ModuleGuide.get_key_text(action)


# The key or button that uses the shown module, as the player knows it.
static func _use_key(d: DemoDirector) -> String:
	if d.kind == ModuleCatalog.Kind.HARDPOINT:
		return _key(d.get_hardpoints().get_trigger_action(d.slot_index))

	return _key(d.get_use_action())


# --- Hardpoints


static func _play_hardpoint(d: DemoDirector) -> void:
	var fire := d.get_use_action()
	var button := _use_key(d)
	var ahead := d.get_slot_point()

	match d.type:
		HardpointWeapon.Type.LASER, HardpointWeapon.Type.FOCUSED_LASER:
			var rock := d.spawn_rock(Vector2(ahead.x + 230.0, ahead.y), 20)
			var laser := d.get_weapon() as Laser
			d.aim_at(rock)
			d.say("Hold %s to charge: green, then orange at full charge" % button)
			await d.hold(fire, laser.windup_time + laser.full_charge_time * 0.8) # 4 s on the basic laser
			d.say("Release to fire")
			await d.wait(1.5)
			d.say("It needs %d s to cool down" % roundi((d.get_weapon() as Laser).cooldown_time))
			await d.wait(3.0)
			d.aim_at_point(rock.get_global_center() + d.ship.global_transform.y * 24.0)
			d.say("A short charge cuts less deep")
			await d.hold(fire, 1.6)
			await d.wait(2.0)

		HardpointWeapon.Type.DRILL, HardpointWeapon.Type.BORE_DRILL, HardpointWeapon.Type.HYDRAULIC_SPLITTER:
			d.spawn_rock(Vector2(ahead.x + 110.0, ahead.y), 16)
			d.say("Press %s: the arm finds the rock by itself" % button)
			await d.tap(fire)
			await d.wait(7.0)
			d.say("Press %s again to stop" % button)
			await d.tap(fire)
			await d.wait(2.0)

		HardpointWeapon.Type.GRABBER:
			_open_doors(d)

			for i in 3:
				var chunk := d.spawn_chunk(DemoDirector.make_cells(Vector2i(3, 3), CellMaterials.Id.IRON), Vector2(ahead.x + 90.0 + i * 22.0, ahead.y - 30.0 + i * 30.0))
				d.track(chunk)

			d.say("Doors open, press %s: it picks up small chunks" % button)
			await d.tap(fire)
			await d.wait(10.0)
			await d.tap(fire)

		HardpointWeapon.Type.PLASMA_GUN:
			var rock := d.spawn_rock(Vector2(ahead.x + 220.0, ahead.y), 18)
			d.aim_at(rock)
			d.say("Hold %s: it warms up, then burns" % button)
			await d.hold(fire, 4.5)
			d.say("Gems don't burn: it cleans rock off a stone")
			await d.wait(2.0)

		HardpointWeapon.Type.PROJECTILE_LAUNCHER:
			var rock := d.spawn_rock(Vector2(ahead.x + 280.0, ahead.y), 18)
			d.aim_at(rock)
			d.say("Hold %s to aim, release to fire" % button)

			for i in 4:
				await d.hold(fire, 0.4)
				await d.wait(0.35)

			d.say("8 shots, then it reloads")
			await d.wait(2.0)

		HardpointWeapon.Type.NET_LAUNCHER:
			var middle := Vector2(ahead.x + 260.0, ahead.y)

			for i in 4:
				var chunk := d.spawn_chunk(DemoDirector.make_cells(Vector2i(4, 4), CellMaterials.Id.COBALT), middle + Vector2(i % 2 * 40.0, (i - 1.5) * 45.0))
				d.track(chunk)

			d.aim_at_point(d.ship.to_global(middle))
			d.say("Hold %s to aim, release to throw the net" % button)
			await d.hold(fire, 0.8)
			await d.wait(2.5)
			d.say("Hold %s to reel the catch in" % button)
			await d.hold(fire, 3.0)
			d.say("Tap %s to open the net and let go" % button)
			await d.wait(0.6)
			await d.tap(fire)
			await d.wait(2.0)

		HardpointWeapon.Type.SCANNER, HardpointWeapon.Type.PRECISION_SCANNER:
			var rock := d.spawn_rock(Vector2(ahead.x + 300.0, ahead.y), 24)
			var across := d.ship.global_transform.y.normalized() * rock.get_bound_radius()
			d.aim_at_point(rock.get_global_center() - across)
			d.say("Hold %s and sweep the rock with the mouse" % button)
			d.press(fire)

			for i in 13: # Down across the rock and back up
				var t := pingpong(i / 6.0, 1.0)
				d.aim_at_point(rock.get_global_center() + across * lerpf(-1.0, 1.0, t))
				await d.wait(0.45)

			d.release(fire)
			d.say("What it found stays found")
			await d.wait(2.5)

		HardpointWeapon.Type.TRACTOR_BEAM, HardpointWeapon.Type.HEAVY_TRACTOR_BEAM:
			var chunk := d.spawn_chunk(DemoDirector.make_cells(Vector2i(6, 5), CellMaterials.Id.IRON), Vector2(ahead.x + 280.0, ahead.y))
			d.track(chunk)
			d.say("Hold %s: the cone pulls what's in it" % button)
			await d.hold(fire, 3.0)
			await d.wait(0.8)
			d.say("%s flips to push" % _key(HardpointWeapon.MODE_ACTION))
			await d.tap(HardpointWeapon.MODE_ACTION)
			await d.hold(fire, 2.0)
			await d.tap(HardpointWeapon.MODE_ACTION) # Back to pull, as the player left it
			d.say("")
			await d.wait(1.5)

		HardpointWeapon.Type.SMART_TRACTOR_BEAM:
			_open_doors(d)

			for i in 2:
				var chunk := d.spawn_chunk(DemoDirector.make_cells(Vector2i(3, 3), CellMaterials.Id.GOLD), Vector2(ahead.x + 240.0 + i * 50.0, ahead.y - 25.0 + i * 50.0))
				d.track(chunk)

			d.say("Sweep %s over chunks: it keeps hold of them" % button)
			await d.hold(fire, 1.5)
			d.say("Doors open: they're guided into the hold")
			await d.wait(6.0)
			d.say("%s lets go of everything" % _key(&"tractor_release"))
			await d.wait(1.5)

		HardpointWeapon.Type.BREACHING_LANCE:
			var rock := d.spawn_rock(Vector2(ahead.x + 330.0, ahead.y), 32)
			d.aim_at(rock)
			d.say("Hold %s to aim, release to fire" % button)
			await d.hold(fire, 0.6)
			d.say("It digs in, then breaks the rock up")
			await d.wait(5.0)

		HardpointWeapon.Type.GAS_STRAW, HardpointWeapon.Type.PUMP_STRAW:
			var rock := await d.spawn_rock_at_gap(ahead, Vector2.RIGHT, 30.0, 30, 7, false, true)
			d.say("Press %s: the arm finds the shallowest known pocket" % button)
			await d.tap(fire)
			await d.wait(3.0)
			d.say("The needle bores in, and the rock is held to the nozzle")
			await d.wait(7.0)
			d.say("Press %s again to stop" % button)
			await d.tap(fire)
			await d.wait(2.0)

		HardpointWeapon.Type.APPRAISAL_SCANNER:
			var wreck := _spawn_demo_wreck(d, Vector2(ahead.x + 220.0, ahead.y))

			if wreck != null:
				d.aim_at(wreck)

			d.say("Hold %s: the line reads the wreck" % button)
			await d.hold(fire, 2.5)
			d.say("Each module outlined by condition. Black: cells missing")
			await d.wait(3.5)

		HardpointWeapon.Type.PARTING_BEAM:
			var wreck := _spawn_demo_wreck(d, Vector2(ahead.x + 150.0, ahead.y))

			if wreck != null:
				d.aim_at(wreck)

			d.say("Hold %s on a module. Red cells block its way out" % button)
			await d.hold(fire, 5.0)
			await d.wait(2.0)

		_:
			d.say("Press %s" % button)
			await d.hold(fire, 2.0)
			await d.wait(2.0)


# A small wreck for the salvage demos, still in front of the ship. Null if no template is baked.
static func _spawn_demo_wreck(d: DemoDirector, ship_point: Vector2) -> Asteroid:
	var spot := d.ship.to_global(ship_point)
	var wreck := WreckSalvage.spawn(d.space, spot, &"bucket", 11, 0.3)

	if wreck == null:
		return null

	wreck.global_position += spot - wreck.get_global_center()
	wreck.linear_velocity = d.ship.linear_velocity
	wreck.angular_velocity = 0.0
	return wreck


static func _open_doors(d: DemoDirector) -> void:
	var hangar := d.ship.get_node_or_null("Hangar") as Hangar

	if hangar != null:
		hangar.is_open = true


# --- Soft points


static func _play_soft_point(d: DemoDirector) -> void:
	var use := d.get_use_action()
	var key := _use_key(d)
	var mount := d.get_soft_points().mounts[d.slot_index]
	var out := d.ship.global_transform.basis_xform_inv(mount.global_transform.x).normalized() # Away from the hull, ship space
	var at := d.get_slot_point()

	match d.type:
		SoftPoint.Type.DROP_TANK, SoftPoint.Type.AMMO_BOX:
			var what := "fuel" if d.type == SoftPoint.Type.DROP_TANK else "rounds"
			d.say("Its %s is used before the ship's own" % what)
			await d.hold(&"forward_thrust", 1.5)
			await d.wait(0.5)
			d.say("Hold %s to drop it" % key)
			await d.hold(use, 0.8)
			await d.wait(2.5)

		SoftPoint.Type.BALLAST:
			d.say("Dead weight: it shifts the balance to its side")
			await d.hold(&"forward_thrust", 1.5)
			await d.wait(0.6)
			d.say("Hold %s to drop it" % key)
			await d.hold(use, 0.8)
			await d.wait(2.5)

		SoftPoint.Type.ROCK_BOLTER:
			await d.spawn_rock_at_gap(at, out, 28.0, 18, 5, false)
			d.say("Next to a rock, %s then click to bolt on" % key)
			await d.wait(0.5)
			await d.use_soft_point(use)
			await d.wait(2.0)
			d.say("Ship and rock move as one")
			await d.hold(&"forward_thrust", 1.5)
			d.say("%s / %s swing around the strut" % [_key(&"bolter_swing_in"), _key(&"bolter_swing_out")])
			await d.hold(&"bolter_swing_in", 1.5)
			d.say("%s and click again to let go" % key)
			await d.use_soft_point(use)
			await d.wait(2.5)

		SoftPoint.Type.HARPOON:
			await d.spawn_rock_at_gap(at, out, 130.0, 16, 9, false)
			d.say("%s to aim, click to fire the harpoon" % key)
			await d.use_soft_point(use)
			await d.wait(1.5)
			d.say("Hold %s to reel in" % key)
			await d.hold(use, 3.0)
			d.say("%s and click to let go" % key)
			await d.use_soft_point(use)
			await d.wait(2.0)

		SoftPoint.Type.DEFLECTOR_PROW:
			d.say("Tap %s: the arm unfolds the prow in front of the bow" % key)
			await d.tap(use)
			await d.wait(2.5)
			var rock := d.spawn_rock(Vector2(380.0, 10.0), 12, 11, false)
			rock.linear_velocity = d.ship.global_transform.x * -90.0
			d.say("Rocks glance off it: no damage")
			await d.wait(5.0)
			d.say("Tap %s again: it folds flat along the hull" % key)
			await d.tap(use)
			await d.wait(2.5)

		SoftPoint.Type.CHARGE_RACK:
			await d.spawn_rock_at_gap(at, out, 50.0, 22, 4, false)
			d.say("%s to aim, click to throw a charge. It sticks" % key)
			await d.use_soft_point(use)
			await d.wait(0.8)
			await d.hold(&"forward_thrust", 0.5)
			await d.wait(0.6)
			await d.use_soft_point(use)
			await d.wait(0.8)
			await d.hold(&"backward_thrust", 0.5)
			d.say("Two charges on one rock draw the cut line")
			await d.wait(1.0)
			d.say("Hold %s to set them off" % key)
			await d.hold(use, 0.8)
			await d.wait(3.0)

		SoftPoint.Type.MAGNETIC_CLAMP:
			await d.spawn_rock_at_gap(at, out, 6.0, 12, 3, true)
			d.say("Rock against the pads, %s then click" % key)
			await d.wait(0.8)
			await d.use_soft_point(use)
			await d.wait(1.0)
			d.say("Only rocks with ore inside: a quick ore check")
			await d.hold(&"forward_thrust", 1.2)
			await d.wait(1.0)
			d.say("%s and click to let go" % key)
			await d.use_soft_point(use)
			await d.wait(2.0)

		SoftPoint.Type.PROBE_RACK:
			for i in 3:
				d.spawn_rock(at + out * (200.0 + i * 90.0) + Vector2(i * 60.0 - 60.0, 0.0), 10 + i * 3, 20 + i, true)

			d.say("%s to aim, click to launch a probe" % key)
			await d.use_soft_point(use)
			d.say("It pings the rocks it drifts past")
			await d.wait(5.0)

		SoftPoint.Type.FACET_FINDER:
			d.spawn_gem_rock(Vector2(420.0, -260.0), 14, 31)
			d.say("A rock up ahead holds a gem: listen")
			await d.wait(4.0)
			d.say("Closer, it beeps faster")
			await d.hold(&"forward_thrust", 1.5)
			await d.wait(3.0)
			d.say("Tap %s to switch it off" % key)
			await d.tap(use)
			await d.wait(2.0)

		SoftPoint.Type.FLARE_RACK:
			d.say("%s to aim, click to fire a flare" % key)
			await d.use_soft_point(use)
			await d.wait(1.2)
			await d.hold(&"right_turn", 0.5)
			await d.use_soft_point(use)
			d.say("A bright marker, short-lived")
			await d.wait(3.0)

		SoftPoint.Type.BEACON_RACK:
			d.say("%s then click to drop a beacon" % key)
			await d.use_soft_point(use)
			await d.wait(1.0)
			d.say("It stays put and shows on the map")
			await d.hold(&"forward_thrust", 1.2)
			await d.wait(2.0)

		SoftPoint.Type.CACHE_BUOY:
			d.say("%s then click to drop the buoy" % key)
			await d.use_soft_point(use)
			await d.wait(1.0)
			await d.hold(&"forward_thrust", 1.0)
			await d.wait(1.0)
			d.say("Back near it, %s and click free what it holds" % key)
			await d.wait(1.5)

		SoftPoint.Type.ORE_CANISTER, SoftPoint.Type.INGOT_CANISTER:
			_fill_cargo(d, d.type == SoftPoint.Type.INGOT_CANISTER)
			d.say("%s then click: it fills from the hold and goes overboard" % key)
			await d.wait(0.6)
			await d.use_soft_point(use)
			await d.wait(1.5)
			d.say("Touch it gently to take it back")
			await d.wait(2.0)

		_:
			d.say("%s, then click" % key)
			await d.use_soft_point(use)
			await d.wait(3.0)


# Puts some cargo aboard: raw cells in the ore bins, or liquid ore in the ingot holds.
static func _fill_cargo(d: DemoDirector, is_ingots: bool) -> void:
	var rooms := d.get_rooms()

	if is_ingots:
		rooms.store_ingots(CellMaterials.Id.COBALT, 30.0)
		return

	for i in 40:
		rooms.store_ore_cell(CellMaterials.Id.IRON if i % 3 == 0 else CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.IRON)


# --- Rooms


# Water for every smelter aboard: without it, nothing in a demo would ever melt.
static func _fill_smelter_tanks(d: DemoDirector) -> void:
	var rooms := d.get_rooms()

	if rooms == null:
		return

	for room in rooms.rooms:
		if room is SmelterRoom:
			(room as SmelterRoom).fill_water()


static func _play_room(d: DemoDirector) -> void:
	var room := d.get_room()

	match d.type:
		Room.Type.SMELTER, Room.Type.FLASH_SMELTER, Room.Type.RECLAIM_SMELTER, Room.Type.INGOT_HOLD:
			if d.type == Room.Type.INGOT_HOLD:
				_fill_smelter_tanks(d)
			else:
				d.say("Ice fills the water tank. The furnace needs it")
				d.drop_in_hold(Vector2i(2, 2), CellMaterials.Id.WATER_ICE)
				await d.wait(2.0)

			d.say("Chunks in the hold go to the smelter")
			d.drop_in_hold(Vector2i(5, 5), CellMaterials.Id.COBALT)
			await d.wait(3.0)
			d.say("Melting is quick. Refining takes a while" if d.type != Room.Type.INGOT_HOLD else "The refined ore ends up in the ingot hold")
			await d.wait(9.0)

		Room.Type.ORE_BIN:
			d.say("The grinder breaks chunks into cells for the bin")
			d.drop_in_hold(Vector2i(5, 4), CellMaterials.Id.IRON)
			await d.wait(9.0)

		Room.Type.SPECIMEN:
			d.say("A chunk with a gem is kept whole")
			d.drop_in_hold(Vector2i(4, 4), CellMaterials.Id.RUBY)
			await d.wait(8.0)

		Room.Type.ICE_STILL:
			d.get_rooms().draw_fuel(d.get_rooms().get_fuel_capacity() * 0.5)
			d.say("Ice from the hold turns into fuel")

			for i in 3:
				d.drop_in_hold(Vector2i.ONE, CellMaterials.Id.WATER_ICE)
				await d.wait(1.5)

			await d.wait(5.0)

		Room.Type.FAB_SHOP:
			_fill_cargo(d, false)
			d.say("It turns rock from the ore bin into supplies")
			await d.wait(9.0)

		Room.Type.REPAIR:
			_fill_cargo(d, false)
			_damage_parts(d)
			d.say("It fixes parts with rock from the ore bin, not the hull")
			await d.wait(9.0)

		Room.Type.FUEL_TANK:
			d.say("Fuel for the thrusters. Bigger slot, more fuel")
			await d.hold(&"forward_thrust", 2.0)
			await d.hold(&"right_turn", 1.0)
			await d.wait(2.0)

		Room.Type.AMMO:
			d.say("Rounds for the projectile launcher")
			await d.wait(4.0)

		Room.Type.GYRO:
			d.say("Side thrust without the spin")
			await d.hold(&"left_thrust", 2.0)
			await d.wait(0.5)
			await d.hold(&"right_thrust", 2.0)
			await d.wait(1.5)

		Room.Type.SOUNDING:
			d.say("Every few seconds, a pulse marks rocks with ore on the map")

			for i in 2:
				room.set(&"_since_pulse", 0.0) # The ring only: there's no field here to sound
				await d.wait(3.0)

		Room.Type.MULE_BAY:
			for i in 3:
				var chunk := d.spawn_chunk(DemoDirector.make_cells(Vector2i(3, 3), CellMaterials.Id.IRON), Vector2(180.0 + i * 40.0, -120.0 + i * 120.0))
				d.track(chunk)

			_open_doors(d)
			d.say("Mules fetch chunks for you, or dig where you mark")
			await d.wait(12.0)

		Room.Type.CACHE_CHUTE:
			_fill_cargo(d, false)
			d.say("Packs cargo into canisters you pick up later")
			await d.wait(4.0)

		_:
			await d.wait(4.0)


# Knocks a few parts down, so the weld shop has work.
static func _damage_parts(d: DemoDirector) -> void:
	for node in d.ship.get_node("Thrusters").get_children():
		if node.has_method(&"get_part_health"):
			var health: PartHealth = node.call(&"get_part_health")
			health.take_damage(health.max_points * 0.5)


# --- Computers


static func _play_grinder(d: DemoDirector) -> void:
	d.say("Chunks too big for the rooms get cut and milled")
	d.drop_in_hold(Vector2i(6, 5), CellMaterials.Id.COBALT)
	await d.wait(4.0)

	if d.type == GrinderModel.Type.TEARDOWN_DRUM or d.type == GrinderModel.Type.TWIN_DRUM:
		d.say("Wreck salvage and gems lose less in the drum")
	elif d.type == GrinderModel.Type.FINES_RECLAIMER:
		d.say("More ore comes out than went in")
	else:
		d.say("Cells go to the ore bin")

	await d.wait(6.0)


static func _play_computer(d: DemoDirector) -> void:
	var stop := &"kill_momentum"
	var match_key := &"match_velocity"

	match d.type:
		ComputerModule.Type.TRIM:
			d.say("Thrust without the lopsided spin")
			await d.hold(&"left_thrust", 1.5)
			await d.wait(0.5)
			await d.hold(&"forward_thrust", 1.5)
			await d.wait(0.5)
			d.say("%s: all stop" % _key(stop))
			await d.tap(stop)
			await d.wait(3.0)

		ComputerModule.Type.TRAJECTORY:
			d.spawn_rock(Vector2(420.0, 20.0), 20, 13, false)
			d.say("It draws where you'll coast")
			await d.hold(&"forward_thrust", 1.2)
			d.say("Red: you'll hit something. It slows time before impact")
			await d.wait(2.5)
			d.say("%s: all stop" % _key(stop))
			await d.tap(stop)
			await d.wait(3.0)

		_:
			d.say("Drifting and spinning...")
			await d.hold(&"forward_thrust", 0.8)
			await d.hold(&"right_turn", 0.5)
			await d.wait(0.8)
			d.say("%s: all stop, with the thrusters" % _key(stop))
			await d.tap(stop)
			await d.wait(3.0)
			var rock := d.spawn_rock(Vector2(260.0, -160.0), 14, 17, false)
			rock.linear_velocity = d.ship.global_transform.basis_xform(Vector2(30.0, 25.0))
			d.aim_at(rock)
			d.say("Mouse on a rock, %s: match its speed" % _key(match_key))
			await d.wait(1.0)
			await d.tap(match_key)
			await d.wait(4.0)


# --- Engines


static func _play_main_engine(d: DemoDirector) -> void:
	var forward := _key(&"forward_thrust")
	_spawn_exhaust_target(d)

	match d.type:
		ThrusterModel.Type.BRAKEMAN:
			d.say("%s: full burn" % forward)
			await d.hold(&"forward_thrust", 2.0)
			d.say("%s: the buckets turn the jet forward to brake" % _key(&"backward_thrust"))
			await d.hold(&"backward_thrust", 2.0)
			await d.wait(1.5)

		ThrusterModel.Type.VECTOR:
			d.say("The nozzle swivels: it turns while it burns")
			d.press(&"forward_thrust")
			await d.hold(&"left_turn", 1.2)
			await d.hold(&"right_turn", 1.2)
			d.release(&"forward_thrust")
			await d.wait(1.0)
			await d.tap(&"kill_momentum")
			await d.wait(2.5)

		_:
			d.say("%s: main engine" % forward)
			await d.hold(&"forward_thrust", 2.5)
			d.say("Turn around and burn to slow down")
			await d.hold(&"left_turn", 0.9)
			await d.wait(0.8)
			await d.tap(&"kill_momentum")
			await d.wait(2.5)


# A small rock behind the ship: hot exhaust pushes it and tears it up.
static func _spawn_exhaust_target(d: DemoDirector) -> void:
	if d.type == ThrusterModel.Type.ION:
		return

	d.spawn_chunk(DemoDirector.make_cells(Vector2i(4, 4), CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK), Vector2(-150.0, 0.0)) # Not tracked: the camera stays on the ship once it's blown away


static func _play_rcs(d: DemoDirector) -> void:
	if d.type == ThrusterModel.Type.KETTLE:
		var rooms := d.get_rooms()

		for i in 30:
			rooms.store_ore_cell(CellMaterials.Id.WATER_ICE, CellMaterials.Id.IRON)

		d.say("It burns ice from the ore bins, then fuel")
	else:
		d.say("Strafe")

	await d.hold(&"left_thrust", 1.0)
	await d.hold(&"right_thrust", 1.0)
	d.say("Turn")
	await d.hold(&"left_turn", 0.8)
	await d.hold(&"right_turn", 0.8)
	d.say("Reverse")
	await d.hold(&"backward_thrust", 1.0)
	await d.tap(&"kill_momentum")
	await d.wait(2.5)

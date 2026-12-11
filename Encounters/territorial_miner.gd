class_name TerritorialMinerEncounter
extends Encounter

# Another miner working a rock wants the player gone: "that's my spot".
# - Waits, mining, until the player sees them (on screen), then claims the spot over the radio.
# - The player can pay them off (more expensive deeper in the belt): they leave.
# - Or leave themselves: out of the territory (get_territory_radius, TERRITORY_SCALE of
#   get_leave_distance). The miner signs off politely if the player went at once, smugly if it took
#   warnings, and goes back to its rock (AWAY). Coming back in, the player is hailed again ("I told
#   you...") and the countdown picks up where it stopped. A player who went back in after the
#   miner opened fire gets REENTRY_GRACE seconds before it does again. The encounter ends once the
#   player is far off (FAR_SCALE of get_leave_distance): the miner then vanishes out of sight.
# - The miner works its rock with two real drills (NpcPilot.fit_mining_tools) whenever it isn't
#   fighting, holding station a little off the rock's surface (HOLD_GAP past its nose).
# - Hanging around: warnings (WARN_TIMES), then the miner turns hostile, circles and shoots. Time
#   doesn't count while the player is clearly flying away.
# - Hurting the miner turns them hostile at once.
# - Beaten (NpcPilot.give_up_health) they flee. The player can still chase them: at
#   NpcPilot.EJECT_HEALTH the pilot punches out and the hull is a wreck to salvage.

enum State { WAITING, CLAIMING, HOSTILE, AWAY, LEAVING }

const WARN_TIMES: Array[float] = [20.0, 40.0] # s of loitering before each warning
const HOSTILE_TIME: float = 55.0 # s of loitering before the miner opens fire
const RECEDING_SPEED: float = 25.0 # px/s away from the miner: the player is leaving, the clock stops
const WAIT_TIMEOUT: float = 300.0 # s: the player never came. The miner keeps mining, the encounter ends
const NEAR_FOR_BLAME: float = 1400.0 # px. Damage while the player is closer than this is the player's doing
const MIN_ROCK_CELLS: int = 150
const ORBIT_RADIUS: float = 360.0
const TERRITORY_SCALE: float = 0.49 # Of Encounter.get_leave_distance()
const REENTRY_SCALE: float = 0.95 # Of the territory: back this far in counts as coming back (no flicker at the edge)
const FAR_SCALE: float = 1.5 # Of Encounter.get_leave_distance(): the player is gone for good, the encounter ends
const REENTRY_GRACE: float = 12.0 # s before the miner opens fire again on a player who comes back after a fight
const HOLD_GAP: float = 30.0 # px between the miner's nose and the rock's surface while it works
const SURFACE_REFRESH: float = 0.5 # s between looks for where the rock's surface is

const CLAIM_LINES: Array[String] = ["That's my spot. Find your own rock.", "Hey, this cluster's taken. Move along.", "You're on my claim, friend. Turn around.", "I was here first. That's my spot."]
const AGREED_LINES: Array[String] = ["Good.", "Smart choice.", "Appreciated. Off you go."]
const WARN_LINES: Array[Array] = [["I mean it. Clear off.", "Still here? I won't ask nicely again.", "Did you hear me? This is my rock."], ["Final warning. Leave or I open fire.", "I'm warming up the gun. Go.", "Last chance. Turn around."]]
const HOSTILE_LINES: Array[String] = ["Right. You asked for it.", "Have it your way!", "Okay. Weapons free."]
const SHOT_FIRST_LINES: Array[String] = ["Hey! You want a fight? You've got one!", "You're shooting at me? Big mistake."]
const POLITE_LINES: Array[String] = ["Thank you for your good etiquette.", "Appreciate it. Good hunting out there.", "Much obliged. Fly safe.", "See you around.", "No hard feelings. See you around."]
const SMUG_LINES: Array[String] = ["That's what I thought.", "Yeah, keep going.", "And don't come back.", "Don't come back, you hear?"]
const STAY_OUT_LINES: Array[String] = ["And stay out!", "Don't let me see you round here again."]
const PAID_LINES: Array[String] = ["Okay, I'll find another.", "Pleasure doing business. It's all yours.", "Fair enough. Plenty of rocks out here."]
const GIVE_UP_LINES: Array[String] = ["Okay, fine, I'll leave!", "Alright, alright! It's yours!", "Enough! I'm out of here."]
const CHASED_LINES: Array[String] = ["I said I'm leaving!", "Stop shooting! I give up!", "What more do you want?"]
const EJECT_LINES: Array[String] = ["I'm punching out!", "Mayday, mayday, ejecting!"]
const WIN_LINES: Array[String] = ["Should've left when I told you."]
const REENTRY_LINES: Array[String] = ["I told you to get out of here.", "You again? I told you to get lost.", "Back already? I said this is my spot.", "Didn't I tell you to clear off?"]

var state: State = State.WAITING
var price: int = 0
var rock: Asteroid

var _hold_direction: Vector2 = Vector2.RIGHT # From the rock's centre, in the rock's frame: the side the miner works
var _hold_point: Vector2 = Vector2.ZERO # Global, refreshed every SURFACE_REFRESH s
var _surface_timer: float = 0.0
var _loiter: float = 0.0
var _warnings: int = 0
var _agreed: bool = false
var _wait_time: float = 0.0
var _chased_cooldown: float = 0.0
var _has_fought: bool = false # The miner opened fire once: coming back only gets REENTRY_GRACE


func get_title() -> String:
	return "Territorial miner"


func begin() -> bool:
	if field == null:
		return false

	rock = _pick_rock()

	if rock == null:
		return false

	var hull := pick_miner_hull()

	if hull == &"":
		return false

	var rock_center := rock.get_global_center()
	var toward_player := (ship.global_position - rock_center).normalized().rotated(rolls.randf_range(-0.7, 0.7))
	var spot := rock_center + toward_player * (rock.get_bound_radius() + 110.0)
	spot = field.find_clear_spot(spot, 90.0)
	pilot = NpcPilot.spawn(director, field, spot, (rock_center - spot).angle(), hull, rolls.randi())

	if pilot == null:
		return false

	pilot.callsign = make_callsign()
	pilot.fit_mining_tools()
	pilot.set_mode(NpcPilot.Mode.HOLD, spot)
	pilot.mining_rock = rock
	pilot.face_point = rock_center
	_hold_direction = (spot - rock_center).normalized().rotated(-rock.rotation)

	var gun := NpcGun.new()
	gun.name = "Gun"
	gun.pilot = pilot
	gun.target = ship
	pilot.add_child(gun)
	pilot.gun = gun

	pilot.gave_up.connect(_on_gave_up)
	pilot.ejected.connect(_on_ejected)
	pilot.hurt.connect(_on_hurt)
	price = get_depth_price(250.0, 3000.0)
	return true


func _physics_process(delta: float) -> void:
	if is_finished():
		return

	if not is_instance_valid(pilot):
		finish() # Despawned far away
		return

	if not is_player_alive():
		if state == State.HOSTILE:
			say(pick(WIN_LINES))

		finish()
		return

	_chased_cooldown -= delta
	_keep_station(delta)

	match state:
		State.WAITING:
			_update_waiting(delta)
		State.CLAIMING:
			_update_claiming(delta)
		State.HOSTILE:
			_update_hostile()
		State.AWAY:
			_update_away()


# While holding: the spot moves and turns with the rock, and follows its surface in as the drills
# eat it, so they stay in reach.
func _keep_station(delta: float) -> void:
	if pilot.mode != NpcPilot.Mode.HOLD or not is_instance_valid(rock) or rock.cells.is_empty():
		return

	var rock_center := rock.get_global_center()
	var direction := _hold_direction.rotated(rock.rotation)
	_surface_timer -= delta

	if _surface_timer <= 0.0:
		_surface_timer = SURFACE_REFRESH
		var outside := rock_center + direction * (rock.get_bound_radius() + 200.0)
		var surface := rock.get_closest_point(outside)
		_hold_point = rock.to_local(surface + direction * (pilot.get_nose_length() + HOLD_GAP))

	pilot.target_point = rock.to_global(_hold_point)
	pilot.face_point = rock_center


func _update_waiting(delta: float) -> void:
	_wait_time += delta

	if Encounter.is_on_screen(ship.get_viewport(), pilot.get_center(), -pilot.get_size_radius()):
		_open_claim()
		return

	if _wait_time > WAIT_TIMEOUT:
		finish()


func _open_claim() -> void:
	state = State.CLAIMING
	contact = comms.open_contact(pilot.callsign, pilot.body)
	say(pick(CLAIM_LINES))
	_offer_replies()


func _offer_replies() -> void:
	var replies: Array[CommsChannel.Reply] = []
	var can_pay := GameState.can_afford(price)
	var pay_text := "I'll pay you %s to move on." % MenuSkin.format_credits(price)
	replies.append(CommsChannel.make_reply(pay_text, _on_paid, can_pay, "Not enough credits"))

	if not _agreed:
		replies.append(CommsChannel.make_reply("Fine, I'm going.", _on_agreed))

	replies.append(CommsChannel.make_reply("Make me.", _turn_hostile.bind(pick(HOSTILE_LINES))))
	comms.set_replies(contact, replies)


func _update_claiming(delta: float) -> void:
	var center := pilot.get_center()

	if get_player_distance(center) > get_territory_radius():
		_go_away(pick(POLITE_LINES) if _warnings == 0 else pick(SMUG_LINES))
		return

	if get_receding_speed(center) > RECEDING_SPEED:
		return # Leaving: the clock waits

	_loiter += delta

	if _warnings < WARN_TIMES.size() and _loiter >= WARN_TIMES[_warnings]:
		var lines: Array = WARN_LINES[_warnings]
		_warnings += 1
		say(pick(lines))
		_offer_replies()
	elif _loiter >= HOSTILE_TIME:
		_turn_hostile(pick(HOSTILE_LINES))


func _turn_hostile(line: String) -> void:
	if state == State.HOSTILE or state == State.LEAVING:
		return

	if contact == null:
		contact = comms.open_contact(pilot.callsign, pilot.body)

	state = State.HOSTILE
	Feedback.log_event("encounter", "Territorial miner: hostile")
	_has_fought = true
	say(line)
	comms.clear_replies(contact)
	contact.is_hostile = true
	pilot.is_hostile = true
	pilot.orbit_radius = ORBIT_RADIUS
	pilot.set_mode(NpcPilot.Mode.ORBIT, Vector2.ZERO, ship)
	pilot.gun.is_firing = true


func _update_hostile() -> void:
	if get_player_distance(pilot.get_center()) <= get_territory_radius():
		return

	# The player ran far enough: back to the rock.
	_go_away(pick(STAY_OUT_LINES))


# The player left the territory: the miner goes back to work and keeps an eye out.
func _go_away(line: String) -> void:
	Feedback.log_event("encounter", "Territorial miner: back to its rock")
	say(line)
	state = State.AWAY
	comms.clear_replies(contact)
	contact.is_hostile = false
	pilot.is_hostile = false
	pilot.gun.is_firing = false
	pilot.set_mode(NpcPilot.Mode.HOLD, pilot.get_center())
	pilot.mining_rock = rock
	_surface_timer = 0.0


func _update_away() -> void:
	var distance := get_player_distance(pilot.get_center())

	if distance > get_leave_distance() * FAR_SCALE:
		finish()
		return

	if distance > get_territory_radius() * REENTRY_SCALE:
		return

	# Back in: the countdown picks up where it stopped. After a fight, a short grace first.
	if _has_fought or _loiter > HOSTILE_TIME - REENTRY_GRACE:
		_loiter = HOSTILE_TIME - REENTRY_GRACE
		_warnings = WARN_TIMES.size()

	state = State.CLAIMING
	say(pick(REENTRY_LINES))
	_offer_replies()


func get_territory_radius() -> float:
	return get_leave_distance() * TERRITORY_SCALE


func _on_paid() -> void:
	Feedback.log_event("encounter", "Territorial miner: paid %d cr" % price)
	GameState.charge(price)
	say(pick(PAID_LINES))
	_leave()


func _on_agreed() -> void:
	Feedback.log_event("encounter", "Territorial miner: player agreed to leave")
	_agreed = true
	say(pick(AGREED_LINES))
	_offer_replies()


func _on_gave_up() -> void:
	if state != State.HOSTILE:
		return

	Feedback.log_event("encounter", "Territorial miner: gave up")
	say(pick(GIVE_UP_LINES))
	_leave()


# Flies off. The encounter stays on until the ship is gone or wrecked, for the lines.
func _leave() -> void:
	state = State.LEAVING
	comms.clear_replies(contact)
	contact.is_hostile = false
	pilot.is_hostile = false
	pilot.gun.is_firing = false
	pilot.set_mode(NpcPilot.Mode.FLEE, Vector2.ZERO, ship)
	pilot.despawn_distance = get_leave_distance() * 1.2


func _on_hurt() -> void:
	if not is_player_alive() or get_player_distance(pilot.get_center()) > NEAR_FOR_BLAME:
		return

	match state:
		State.WAITING, State.CLAIMING, State.AWAY:
			_turn_hostile(pick(SHOT_FIRST_LINES))
		State.LEAVING:
			if _chased_cooldown <= 0.0 and contact != null:
				_chased_cooldown = 6.0
				say(pick(CHASED_LINES))


func _on_ejected() -> void:
	Feedback.log_event("encounter", "Territorial miner: ship destroyed, pilot ejected")

	if contact != null:
		say(pick(EJECT_LINES))

	finish()


func _pick_rock() -> Asteroid:
	var view := Encounter.get_view_rect(ship.get_viewport())
	var width := maxf(view.size.x, view.size.y)
	var from := ship.global_position
	var heading := ship.linear_velocity.normalized() if ship.linear_velocity.length() > 20.0 else Vector2.from_angle(ship.rotation)
	var picks: Array[Asteroid] = []
	var weights := PackedFloat32Array()

	for candidate in Asteroid.find_near(ship.get_tree(), from, width * 2.0):
		if candidate.salvage != null or candidate.cells.size() < MIN_ROCK_CELLS or NpcPilot.of(candidate) != null:
			continue

		if candidate.get_parent() != field:
			continue # Netted, bolted, carried: not a rock to sit next to

		var center := candidate.get_global_center()
		var distance := center.distance_to(from)

		if distance < width * 0.9 or distance > width * 2.0:
			continue

		if view.grow(candidate.get_bound_radius() + 200.0).has_point(center):
			continue

		picks.append(candidate)
		weights.append(1.0 + maxf(0.0, heading.dot((center - from).normalized())) * 3.0)

	if picks.is_empty():
		return null

	return picks[rolls.rand_weighted(weights)]

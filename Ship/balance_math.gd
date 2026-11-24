extends RefCounted

# The balance of a ship, as its thrusters see it. Each input (forward, backward, strafe left, strafe
# right) should push the ship through its centre of mass: then it never turns.
# The lever arm of an input is how far its line of push misses the centre of mass (px). A lever of
# 0 is balanced. Positive turns clockwise on screen, negative counterclockwise.
# Auto-balance picks the ballast weight that makes these levers as small as possible.
# Loaded with preload() by the hub (no class_name): see Hub/ship_preview.gd.

const INPUT_ROLES: Array[StringName] = [&"forward_thrust", &"backward_thrust", &"left_thrust", &"right_thrust"]
const SEARCH_STEP: float = 0.1 # Mass steps tried by find_ballast_mass()


# The net push of each input role, and its torque about the ship's origin (ship space).
# { role: { "force": Vector2, "torque": float } }
static func get_role_pushes(ship: RigidBody2D, thrusters: Node2D) -> Dictionary:
	var pushes := {}

	for role in INPUT_ROLES:
		pushes[role] = { "force": Vector2.ZERO, "torque": 0.0 }

	for thruster in thrusters.get_children():
		if not thruster is Thruster:
			continue

		var at := ship.to_local(thruster.global_position)
		var push: Vector2 = ship.global_transform.basis_xform_inv(-thruster.global_transform.x).normalized() * thruster.thrust_force

		for role in INPUT_ROLES:
			if thruster.roles.has(role):
				pushes[role]["force"] += push
				pushes[role]["torque"] += at.cross(push)

	return pushes


# Lever arm of each input role when the centre of mass is at `center` (ship space). Torque about a
# point moves with it: torque about the centre = torque about the origin - centre x force.
static func get_levers(pushes: Dictionary, center: Vector2) -> Dictionary:
	var levers := {}

	for role in INPUT_ROLES:
		var force: Vector2 = pushes[role]["force"]

		if force.length() <= 0.0:
			levers[role] = 0.0
		else:
			levers[role] = (pushes[role]["torque"] - center.cross(force)) / force.length()

	return levers


# How far off balance the ship is with its centre of mass at `center`: the sum of every input's
# |torque|. 0 when no input turns the ship.
static func get_imbalance(pushes: Dictionary, center: Vector2) -> float:
	var total := 0.0

	for role in INPUT_ROLES:
		var force: Vector2 = pushes[role]["force"]
		total += absf(pushes[role]["torque"] - center.cross(force))

	return total


# The ballast mass, from min_mass to max_mass, that leaves the ship closest to balanced. The ballast
# sits at `mount_position` (ship space). `others_mass` and `others_moment` are everything else on the
# ship: its total mass, and the sum of each part's mass times its position (ship space).
# On a tie the lighter ballast wins.
static func find_ballast_mass(pushes: Dictionary, others_mass: float, others_moment: Vector2, mount_position: Vector2, min_mass: float, max_mass: float) -> float:
	var steps := ceili((max_mass - min_mass) / SEARCH_STEP)
	var best_mass := min_mass
	var best_score := INF

	for step in steps + 1:
		var mass := minf(min_mass + step * SEARCH_STEP, max_mass)
		var center := (others_moment + mount_position * mass) / (others_mass + mass)
		var score := get_imbalance(pushes, center)

		if score < best_score:
			best_score = score
			best_mass = mass

	return best_mass


# The lever arm furthest from balanced, in px.
static func get_largest_lever(levers: Dictionary) -> float:
	var largest := 0.0

	for role in INPUT_ROLES:
		largest = maxf(largest, absf(levers[role]))

	return largest

class_name HangarGas
extends Node2D

# Gas in the hold. The Hangar makes one of these at start (its child, so this node's space is the
# ship's space too).
# - Doors open: puffs drifting through the hold are taken in (GasField.take_in_hold), and the gas
#   already in it leaks out through the mouth (OPEN_LOSS_TIME). Nothing goes to the rooms.
# - Doors shut, no chunk in the hold: the gas is pumped into the gas bladders, quickly (TRANSFER_TIME).
#   With a chunk in the hold, it waits: the pumps can't run with rock rattling around. It never leaks
#   while the doors are shut.
# Toxic gas in an open hold eats at the hull, like a toxic cloud outside (ShipDamage.corrode).
# A popped chunk or a vent inside the hold puts its gas here straight away (GasField._release).

const GROUP: StringName = &"hangar_gas"
const OPEN_LOSS_TIME: float = 4.0 # s. Units × e^(-t / this) with the doors wide open
const TRANSFER_TIME: float = 2.0 # s to pump a hold's worth into the bladders, about
const MIN_TRANSFER_RATE: float = 3.0 # Units per second, whatever's left
const DUST: float = 0.01 # Less than this is nothing
const OPEN_THRESHOLD: float = 0.3 # open_amount from which puffs get in
const FULL_TOXIC_UNITS: float = 3.0 # Toxic gas in an open hold corrodes at the full rate from this much up

enum Holdup { NONE, CHUNKS, NO_BLADDER, FULL, OPEN }

var hangar: Hangar # Set by the Hangar before add_child()
var gas: Dictionary[int, float] = {} # CellMaterials.Id -> units
var holdup: Holdup = Holdup.NONE # Why the gas isn't going to the bladders, for the cockpit

var _ship_damage: ShipDamage


static func find_at(tree: SceneTree, global_point: Vector2) -> HangarGas:
	if tree == null:
		return null

	for node in tree.get_nodes_in_group(GROUP):
		var hold := node as HangarGas

		if hold != null and hold.contains(global_point):
			return hold

	return null


func _ready() -> void:
	add_to_group(GROUP)
	z_index = 1


func contains(global_point: Vector2) -> bool:
	return _get_behind_doors_rect().has_point(hangar.to_local(global_point))


func add_gas(id: int, units: float) -> void:
	if units <= 0.0:
		return

	gas[id] = gas.get(id, 0.0) + units
	queue_redraw()


func get_units() -> float:
	var total := 0.0

	for id in gas:
		total += gas[id]

	return total


func _physics_process(delta: float) -> void:
	var is_open := hangar.open_amount > OPEN_THRESHOLD

	if is_open:
		var to_hold := hangar.global_transform.affine_inverse()
		var taken := GasField.get_for(self).take_in_hold(to_hold, hangar.get_hold_rect(), delta)

		for id in taken:
			add_gas(id, taken[id])

	if gas.is_empty():
		holdup = Holdup.NONE
		return

	if hangar.open_amount > 0.01:
		holdup = Holdup.OPEN
		var keep := exp(-delta * hangar.open_amount / OPEN_LOSS_TIME)

		for id in gas:
			gas[id] *= keep

		_corrode(delta)
	elif not hangar.get_chunks_inside().is_empty():
		holdup = Holdup.CHUNKS
	else:
		_pump(delta)

	for id in gas.keys():
		if gas[id] < DUST:
			gas.erase(id)

	queue_redraw()


# Into the bladders, every gas at the same pace.
func _pump(delta: float) -> void:
	if not hangar.rooms.has_gas_bladder():
		holdup = Holdup.NO_BLADDER
		return

	var total := get_units()
	var budget := minf(maxf(total / TRANSFER_TIME, MIN_TRANSFER_RATE) * delta, total)
	holdup = Holdup.NONE

	for id in gas.keys():
		var asked := budget * gas[id] / total
		var stored := hangar.rooms.store_gas(id, asked)
		gas[id] -= stored

		if stored < asked - 0.0001:
			holdup = Holdup.FULL

	if holdup == Holdup.FULL:
		return

	# The last crumbs: not worth leaving behind
	if get_units() < MIN_TRANSFER_RATE * delta:
		for id in gas.keys():
			gas[id] -= hangar.rooms.store_gas(id, gas[id])


func _corrode(delta: float) -> void:
	var toxic := 0.0

	for id in gas:
		if CellMaterials.get_material(id).is_toxic:
			toxic += gas[id]

	if toxic < GasField.TOXIC_MIN_UNITS:
		return

	if _ship_damage == null:
		for node in get_tree().get_nodes_in_group(ShipDamage.GROUP):
			if (node as ShipDamage).ship == hangar.ship:
				_ship_damage = node

	# Full rate from FULL_TOXIC_UNITS up: the last wisps leaking out hurt less
	if _ship_damage != null:
		_ship_damage.corrode(GasField.TOXIC_HULL_SHARE * delta * minf(toxic / FULL_TOXIC_UNITS, 1.0))


# The hold, cut at the door line (Hangar's own rule for what's inside).
func _get_behind_doors_rect() -> Rect2:
	var hold := hangar.get_hold_rect()

	if hold.end.x > hangar.door_line_x:
		hold.size.x = maxf(hangar.door_line_x - hold.position.x, 0.0)

	return hold


# A haze over the hold, the colour of what's in it, thicker the more there is.
func _draw() -> void:
	var total := get_units()

	if total < DUST:
		return

	var color := Color(0.0, 0.0, 0.0, 0.0)
	var is_toxic := false

	for id in gas:
		var cell_material := CellMaterials.get_material(id)
		color += cell_material.gas_color * (gas[id] / total)
		is_toxic = is_toxic or cell_material.is_toxic and gas[id] > GasField.TOXIC_MIN_UNITS

	var hold := _get_behind_doors_rect()
	color.a = clampf(0.12 + total * 0.03, 0.0, 0.5)
	draw_rect(hold, color)
	color.a *= 0.8
	draw_rect(hold.grow(-hold.size.y * 0.2), color)

	if is_toxic and randf() < 0.5:
		var speck := hold.position + Vector2(randf() * hold.size.x, randf() * hold.size.y)
		draw_rect(Rect2(speck.floor(), Vector2(2.0, 2.0)), Color(0.95, 1.0, 0.4, 0.8))

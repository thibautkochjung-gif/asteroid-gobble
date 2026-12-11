class_name NpcShot
extends Node2D

# A slug from an NpcGun. Each physics frame it tests the segment it just flew against the rocks
# (Asteroid cells, the shooter's own hull excepted) and the player's ship (a physics ray), and stops
# at whichever comes first.

const LIFETIME: float = 2.2
const ROCK_CELLS: int = 2 # Cells it knocks out of a rock it hits

var velocity: Vector2 = Vector2.ZERO
var shooter: Asteroid
var gun: NpcGun

var _age: float = 0.0


static func fire(parent: Node, at: Vector2, start_velocity: Vector2, from_body: Asteroid, from_gun: NpcGun) -> NpcShot:
	var shot := NpcShot.new()
	shot.velocity = start_velocity
	shot.shooter = from_body
	shot.gun = from_gun
	parent.add_child(shot)
	shot.global_position = at
	shot.rotation = start_velocity.angle()
	shot.z_index = 2
	return shot


func _physics_process(delta: float) -> void:
	_age += delta

	if _age >= LIFETIME:
		queue_free()
		return

	var from := global_position
	var to := from + velocity * delta
	var rock_hit := _find_rock_hit(from, to)
	var ship_hit := _find_ship_hit(from, to)
	var rock_distance: float = rock_hit.get("distance", INF)
	var ship_distance: float = from.distance_to(ship_hit.position) if not ship_hit.is_empty() else INF

	if ship_distance < rock_distance:
		_hit_ship(ship_hit)
		queue_free()
		return

	if not rock_hit.is_empty():
		_hit_rock(rock_hit)
		queue_free()
		return

	global_position = to


func _find_rock_hit(from: Vector2, to: Vector2) -> Dictionary:
	for hit in Asteroid.find_hits_on_ray(get_tree(), from, to, 2):
		if hit["asteroid"] != shooter:
			return hit

	return {}


func _find_ship_hit(from: Vector2, to: Vector2) -> Dictionary:
	var ship := EncounterDirector.find_player_ship(get_tree())

	if ship == null:
		return {}

	var query := PhysicsRayQueryParameters2D.create(from, to)
	query.collide_with_areas = false

	if is_instance_valid(shooter):
		query.exclude = [shooter.get_rid()]

	var hit := get_world_2d().direct_space_state.intersect_ray(query)

	if hit.is_empty() or hit.collider != ship:
		return {}

	return hit


func _hit_ship(hit: Dictionary) -> void:
	var damage := EncounterDirector.find_player_damage(get_tree())
	var point: Vector2 = hit.position

	if damage != null:
		var hull_share := gun.hull_share if is_instance_valid(gun) else 0.025
		var part_damage := gun.part_damage if is_instance_valid(gun) else 12.0
		damage.take_blast(point, hull_share, part_damage)

	Fx.spawn_explosion(point, -velocity.normalized(), Color(0.95, 0.75, 0.45), (hit.collider as RigidBody2D).linear_velocity)
	Fx.shake(0.25, velocity.normalized())


func _hit_rock(hit: Dictionary) -> void:
	var rock: Asteroid = hit["asteroid"]
	var cell: Vector2i = hit["cell"]
	var points := PackedVector2Array()
	var color := rock.get_cell_color(cell)

	for each in rock.grow_part(cell, ROCK_CELLS, true):
		if CellMaterials.is_gem(rock.cells[each]):
			continue

		points.append(rock.get_cell_global_position(each))
		rock.remove_cell(each)

	if not points.is_empty():
		Fx.spawn_vaporize(points, velocity.normalized(), color, rock.get_velocity_at(points[0]))


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_line(Vector2(-10.0, 0.0), Vector2.ZERO, Color(1.0, 0.6, 0.25, 0.5), 3.0)
	draw_line(Vector2(-4.0, 0.0), Vector2(2.0, 0.0), Color(1.0, 0.95, 0.7), 3.0)

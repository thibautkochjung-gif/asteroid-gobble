class_name Thruster
extends Node2D

# One nozzle. ShipMovement asks it for thrust every physics frame, then applies it (apply_thrust).
# Its model (ThrusterModel, set by ShipLoadout.apply) scales the hull's stock numbers below, and
# can add a gimbal (gimbal_angle, set by ShipMovement), a reverser (request_reverse), steam (runs on
# ice, see ShipMovement) and a hot exhaust that pushes and burns what's in the plume (apply_exhaust).

const REVERSE_FX_PATH: String = "res://Ship/FX/rcs_thruster_fx.tscn" # Loaded when needed: GameState reads hull scenes at startup, before the field's classes
const REVERSE_FX_ANGLE: float = 2.5 # rad from the exhaust direction: the reversers blow forward and outward
const REVERSE_FX_SCALE: float = 1.4 # The reverser flames are RCS flames, a bit bigger
const DEFAULT_EXIT_HALF_WIDTH: float = 12.0 # For a hull that doesn't say how wide its engine mouth is
const EXHAUST_MAX_HITS: int = 16
const EXHAUST_FAR_SHARE: float = 0.3 # Push and burn at the plume's tip, as a share of what they are at the nozzle

@export var thrust_force: float = 400.0 # The hull's stock nozzle. A model scales it (set_model)
@export var fuel_per_second: float = 0.2 # Burned at full strength
@export var roles: Array[StringName] = []
@export var ship: RigidBody2D
@export var fx: ThrusterFX
@export var toughness: float = 1.2 # Times a standard part's points (PartHealth)

var current_strength: float = 0.0 # Highest strength requested this physics frame, in 0..1
var reverse_strength: float = 0.0 # Same, for the reverser (ThrusterModel.reverse_ratio)
var gimbal_angle: float = 0.0 # rad. Set by ShipMovement for a gimballed model
var model: ThrusterModel # Null: stock
var is_on_steam: bool = false # Set by ShipMovement for a steam model: false while it burns fuel instead

var _health: PartHealth
var _base_thrust: float = -1.0 # The hull's stock numbers, kept before a model scales them
var _base_fuel: float = 0.0
var _base_toughness: float = 0.0
var _reverse_fx: Array[ThrusterFX] = []
var _buckets: ReverserBuckets
var _fx_rotation: float = 0.0 # The flame's own rotation in the hull scene; the gimbal turns it from there
var _exhaust_shape := RectangleShape2D.new()
var _exhaust_query := PhysicsShapeQueryParameters2D.new()


func _ready() -> void:
	_exhaust_query.shape = _exhaust_shape

	if fx != null:
		_fx_rotation = fx.rotation

	if model != null:
		_apply_model_look()


func _process(delta: float) -> void:
	if fx == null:
		return

	fx.rotation = _fx_rotation + gimbal_angle
	fx.update_strength(current_strength, delta)

	if _buckets == null:
		return

	_buckets.update_closed(reverse_strength > 0.0, delta)
	var spill := reverse_strength if _buckets.is_shut() else 0.0

	for reverse_fx in _reverse_fx:
		reverse_fx.update_strength(spill, delta)


func reset_strength() -> void:
	current_strength = 0.0
	reverse_strength = 0.0


func is_main() -> bool:
	return roles.has(&"forward_thrust")


# Swaps the nozzle's model. Can run before _ready (ShipLoadout.apply builds the ship first).
func set_model(new_model: ThrusterModel) -> void:
	if _base_thrust < 0.0:
		_base_thrust = thrust_force
		_base_fuel = fuel_per_second
		_base_toughness = toughness

	model = new_model
	thrust_force = _base_thrust * model.thrust_ratio
	fuel_per_second = _base_fuel * model.fuel_ratio
	toughness = _base_toughness * model.toughness_ratio
	_health = null

	if is_inside_tree():
		_apply_model_look()


# The stock nozzle's push, before the model.
func get_base_thrust() -> float:
	return _base_thrust if _base_thrust >= 0.0 else thrust_force


# Mass the model adds to the ship (below 0: takes off). ShipMass counts it.
func get_extra_mass() -> float:
	if model == null:
		return 0.0

	return model.mass_per_kilothrust * get_base_thrust() / 1000.0


func is_gimballed() -> bool:
	return model != null and model.gimbal_degrees > 0.0 and is_main()


func has_reverser() -> bool:
	return model != null and model.reverse_ratio > 0.0 and is_main()


func burns_ice() -> bool:
	return model != null and model.burns_ice


func _apply_model_look() -> void:
	if fx != null:
		fx.apply_model(model, not burns_ice() or is_on_steam)

	if has_reverser() and _reverse_fx.is_empty():
		_add_reverse_fx()


# The clamshell buckets on the engine's mouth, and a flame at each bucket's lip that blows
# forward and outward once the buckets are shut (see ReverserBuckets).
func _add_reverse_fx() -> void:
	_buckets = ReverserBuckets.new()
	_buckets.exit_half_width = _get_exit_half_width()
	add_child(_buckets)

	for side: float in [-1.0, 1.0]:
		var reverse_fx := (load(REVERSE_FX_PATH) as PackedScene).instantiate() as ThrusterFX
		reverse_fx.position = _buckets.get_lip(side)
		reverse_fx.rotation = REVERSE_FX_ANGLE * side
		reverse_fx.scale = Vector2.ONE * REVERSE_FX_SCALE
		reverse_fx.material = reverse_fx.material.duplicate() # Its own, recoloured below
		add_child(reverse_fx)
		_reverse_fx.append(reverse_fx)
		_copy_flame_colors(reverse_fx)


# The reverser flames are the main engine's exhaust: same colours as its flame.
func _copy_flame_colors(target: ThrusterFX) -> void:
	var source := fx.material as ShaderMaterial if fx != null else null
	var destination := target.material as ShaderMaterial

	if source == null or destination == null:
		return

	for param: StringName in [&"core_color", &"mid_color", &"outer_color"]:
		var value: Variant = source.get_shader_parameter(param)

		if value != null:
			destination.set_shader_parameter(param, value)


# Half the engine bell's mouth, from the hull art. Every hull drawn in code has one.
func _get_exit_half_width() -> float:
	var hull := ship.get_node_or_null(^"Hull") if ship != null else null

	if hull == null:
		return DEFAULT_EXIT_HALF_WIDTH

	var half_width: Variant = hull.get(&"engine_exit_half_width")
	return float(half_width) if half_width != null else DEFAULT_EXIT_HALF_WIDTH


# Steam models: what they run on changes their flame (white steam, or the stock flame on fuel).
func set_on_steam(on_steam: bool) -> void:
	if on_steam == is_on_steam:
		return

	is_on_steam = on_steam

	if fx != null and model != null:
		fx.apply_model(model, on_steam)


# A damaged thruster gives less: weaker push, smaller flame, less fuel burned. Broken: nothing.
func request_thrust(strength: float) -> void:
	var performance := get_part_health().get_performance()
	current_strength = clampf(maxf(current_strength, strength * performance), 0.0, 1.0)


# The reverser: same rules as request_thrust.
func request_reverse(strength: float) -> void:
	if not has_reverser():
		return

	var performance := get_part_health().get_performance()
	reverse_strength = clampf(maxf(reverse_strength, strength * performance), 0.0, 1.0)


# --- Damage (see ShipDamage)


func get_part_health() -> PartHealth:
	if _health == null:
		_health = PartHealth.new(toughness)

	return _health


func get_part_name() -> String:
	return "%s thruster" % name


func get_hit_distance(global_point: Vector2) -> float:
	return global_position.distance_to(global_point)


# Where the wear marks go (DamageMarks), in global coordinates: on the nozzle housing, just inside the hull.
func get_damage_points() -> PackedVector2Array:
	return PackedVector2Array([to_global(Vector2(-6.0, 0.0))])


func get_fuel_needed(delta: float) -> float:
	var reverse_share := reverse_strength * model.reverse_ratio if has_reverser() else 0.0
	return (current_strength + reverse_share) * fuel_per_second * delta


# Used when the tanks can't cover every request: all thrusters weaken by the same ratio.
func scale_strength(ratio: float) -> void:
	current_strength *= clampf(ratio, 0.0, 1.0)
	reverse_strength *= clampf(ratio, 0.0, 1.0)


# Where the push goes, in global coordinates: opposite the exhaust, turned by the gimbal.
func get_push_direction() -> Vector2:
	return -global_transform.x.normalized().rotated(gimbal_angle)


# The push at full strength, in global coordinates, after damage. ShipComputer plans its burns with it.
func get_max_force() -> Vector2:
	return get_push_direction() * thrust_force * get_part_health().get_performance()


func apply_thrust() -> void:
	if ship == null:
		return

	var force := Vector2.ZERO

	if current_strength > 0.0:
		force += get_push_direction() * thrust_force * current_strength

	if reverse_strength > 0.0:
		force += global_transform.x.normalized() * thrust_force * model.reverse_ratio * reverse_strength # Toward the exhaust side: backward

	if force != Vector2.ZERO:
		ship.apply_force(force, global_position - ship.global_position)


# --- Hot exhaust


func has_hot_exhaust() -> bool:
	return model != null and model.hot_exhaust and is_main() and fx != null


# Main engines: everything in the plume gets pushed away, and the first rock cells on its axis
# slowly burn. The plume is the flame's own size (ThrusterFX.get_exhaust_length), so a bigger
# flame reaches further. Weaker towards the tip.
func apply_exhaust(delta: float) -> void:
	if current_strength <= 0.0 or not has_hot_exhaust() or ship == null:
		return

	var length := fx.get_exhaust_length(current_strength)
	var half_width := fx.get_exhaust_half_width()

	if length <= 1.0 or half_width <= 0.0:
		return

	var direction := -get_push_direction()
	var start := global_position
	_exhaust_shape.size = Vector2(length, half_width * 2.0)
	_exhaust_query.transform = Transform2D(direction.angle(), start + direction * length * 0.5)
	_exhaust_query.exclude = [ship.get_rid()]
	var hits := ship.get_world_2d().direct_space_state.intersect_shape(_exhaust_query, EXHAUST_MAX_HITS)
	var pushed := {}
	var rocks: Array[Asteroid] = []

	for hit in hits:
		var body := hit.collider as RigidBody2D

		if body == null or pushed.has(body) or body.freeze:
			continue

		pushed[body] = true
		var along := clampf((body.global_position - start).dot(direction) / length, 0.0, 1.0)
		var falloff := lerpf(1.0, EXHAUST_FAR_SHARE, along)
		body.apply_central_force(direction * thrust_force * model.exhaust_push_ratio * current_strength * falloff)

		if body is Asteroid:
			rocks.append(body)

	if not rocks.is_empty():
		_burn_first_cell(rocks, start, direction * length, delta)


func _burn_first_cell(rocks: Array[Asteroid], start: Vector2, reach: Vector2, delta: float) -> void:
	var cell_hits := Asteroid.find_hits_on_ray_among(rocks, start, start + reach, 1)

	if cell_hits.is_empty():
		return

	var rock: Asteroid = cell_hits[0]["asteroid"]
	var cell: Vector2i = cell_hits[0]["cell"]

	if CellMaterials.is_gem(rock.cells[cell]):
		return

	var point := rock.get_cell_global_position(cell)
	var along := clampf((point - start).length() / reach.length(), 0.0, 1.0)
	var burn := model.exhaust_burn_rate * current_strength * lerpf(1.0, EXHAUST_FAR_SHARE, along) * delta

	if not rock.add_damage(cell, burn / rock.get_hardness(cell)):
		return

	Fx.spawn_vaporize(PackedVector2Array([point]), reach.normalized(), rock.get_cell_color(cell), rock.get_velocity_at(point))
	rock.remove_cell(cell)

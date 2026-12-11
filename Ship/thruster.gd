class_name Thruster
extends Node2D

# One nozzle. ShipMovement asks it for thrust every physics frame, then applies it (apply_thrust).
# Its model (ThrusterModel, set by ShipLoadout.apply) scales the hull's stock numbers below, and
# can add a gimbal (gimbal_angle, set by ShipMovement), a reverser (request_reverse) and steam (runs on
# ice, see ShipMovement). Every flame pushes what's in its plume and tears up the rock it hits
# (apply_exhaust), unless the model has no hot exhaust (ion).

const REVERSE_FX_PATH: String = "res://Ship/FX/rcs_thruster_fx.tscn" # Loaded when needed: GameState reads hull scenes at startup, before the field's classes
const REVERSE_FX_ANGLE: float = 2.5 # rad from the exhaust direction: the reversers blow forward and outward
const REVERSE_FX_SCALE: float = 1.4 # The reverser flames are RCS flames, a bit bigger
const DEFAULT_EXIT_HALF_WIDTH: float = 12.0 # For a hull that doesn't say how wide its engine mouth is
const EXHAUST_MAX_HITS: int = 16
const EXHAUST_FAR_SHARE: float = 0.3 # Push and burn at the plume's tip, as a share of what they are at the nozzle
const EXHAUST_BURN_SCALE: float = 5.0 # On every model's exhaust_burn_rate: the plume is a weapon too (encounters). Was 1
const DEFAULT_PUSH_RATIO: float = 0.15 # A nozzle with no model: ThrusterModel's defaults
const DEFAULT_BURN_RATE: float = 0.2
const RCS_SHARE: float = 0.4 # An RCS plume pushes, tears and flings at this share of a main engine's
const PLUME_INTERVAL: float = 0.05 # s between two plume checks (shape query, rays)
const TEAR_LANES: Array[float] = [0.0, -0.6, 0.6] # Across the plume, as a share of its half width: where the tearing ray goes, in turn
const TEAR_CLUMP_MAX: int = 3 # Cells that come off together
const TEAR_BOOST: float = 3.0 # Tearing against the old burn rate: a stock engine close up tears a tough rock cell about every second, on each lane
const TEAR_SPEED: float = 260.0 # px/s a torn clump flies off at, down the plume (main engine, full thrust)
const TEAR_SPREAD: float = 0.45 # rad, either side of the plume's axis
const TEAR_SPIN: float = 6.0 # rad/s of tumble added to a torn clump
const STARVED_RATIO: float = 0.5 # The tanks gave less than this share of a burn: the nozzle counts as starved (MainThrusterSound sputters)
const GIMBAL_STREAMS: Array[AudioStream] = [
	preload("res://Ship/Sounds/eng_vector_gimbal_01.wav"),
	preload("res://Ship/Sounds/eng_vector_gimbal_02.wav"),
	preload("res://Ship/Sounds/eng_vector_gimbal_03.wav"),
]
const GIMBAL_VOLUME_DB: float = -9.0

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
var _plume_timer: float = 0.0
var _tear_lane: int = 0
var _impact_fx: PlumeImpactFX # Made the first time the flame hits rock
var _is_fuel_starved: bool = false # Set by scale_strength, this physics frame
var _gimbal_side: float = 0.0 # Which way the gimbal is heading: -1, 0 (straight) or 1
var _gimbal_sound: SfxShot # Made the first time a gimballed nozzle swivels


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
	_is_fuel_starved = false


# True if the tanks couldn't feed this frame's burn (ShipMovement._limit_by_fuel).
func is_fuel_starved() -> bool:
	return _is_fuel_starved


# ShipMovement gives the gimbal's target each frame. Each time it heads somewhere new (one side,
# the other, back to straight), the servo whirrs.
func set_gimbal_target(target: float) -> void:
	var side := signf(target)

	if side == _gimbal_side:
		return

	_gimbal_side = side

	if _gimbal_sound == null:
		_gimbal_sound = SfxShot.make(GIMBAL_STREAMS, GIMBAL_VOLUME_DB)
		add_child(_gimbal_sound)

	_gimbal_sound.play_take()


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
	if ratio < STARVED_RATIO and (current_strength > 0.0 or reverse_strength > 0.0):
		_is_fuel_starved = true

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


# --- Exhaust


# Every nozzle with a flame blows on what's in its plume. Hot exhaust only: an ion drive does nothing.
func has_hot_exhaust() -> bool:
	return fx != null and (model == null or model.hot_exhaust)


# Everything in the plume gets pushed away, and the rock it hits gets torn up: cells come off in
# small clumps and fly away down the plume (_tear_cell), fast enough that chasing them isn't worth
# it. Mining with the engines is a waste: the rock goes, the player keeps nothing.
# Main engines push and tear at their model's rates; RCS nozzles at a share of them. The plume is
# the flame's own size (ThrusterFX.get_exhaust_length), so a bigger flame reaches further. Weaker
# towards the tip. Checked PLUME_INTERVAL apart, not every physics step: pushes go as impulses
# for the time since the last check. Where the flame hits rock, PlumeImpactFX sprays sparks and dust.
func apply_exhaust(delta: float) -> void:
	_plume_timer += delta

	if current_strength <= 0.0 or not has_hot_exhaust() or ship == null:
		_plume_timer = minf(_plume_timer, PLUME_INTERVAL)
		return

	if _plume_timer < PLUME_INTERVAL:
		return

	var step := _plume_timer
	_plume_timer = 0.0
	var length := fx.get_exhaust_length(current_strength)
	var half_width := fx.get_exhaust_half_width()

	if length <= 1.0 or half_width <= 0.0:
		return

	var direction := -get_push_direction()
	var start := global_position
	var push_ratio := _get_push_ratio()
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
		body.apply_central_impulse(direction * thrust_force * push_ratio * current_strength * falloff * step)

		if body is Asteroid:
			rocks.append(body)

	if rocks.is_empty():
		return

	_hit_rocks(rocks, start, direction, length, half_width, step)


# The centre line finds where the flame splashes (for the look). The tearing moves across the
# plume's width, one line per check, so a wide flame chews a wide face.
func _hit_rocks(rocks: Array[Asteroid], start: Vector2, direction: Vector2, length: float, half_width: float, step: float) -> void:
	var reach := direction * length
	var center_hits := Asteroid.find_hits_on_ray_among(rocks, start, start + reach, 1)

	if not center_hits.is_empty():
		var rock: Asteroid = center_hits[0]["asteroid"]
		var point := rock.get_cell_global_position(center_hits[0]["cell"])
		var along := clampf((point - start).length() / length, 0.0, 1.0)
		_get_impact_fx().show_hit(rock, point, direction, rock.get_cell_color(center_hits[0]["cell"]), current_strength * lerpf(1.0, EXHAUST_FAR_SHARE, along), is_main())

	_tear_lane = (_tear_lane + 1) % TEAR_LANES.size()
	var side := direction.orthogonal() * half_width * TEAR_LANES[_tear_lane]
	var lane_hits := center_hits if is_zero_approx(TEAR_LANES[_tear_lane]) else Asteroid.find_hits_on_ray_among(rocks, start + side, start + side + reach, 1)

	if not lane_hits.is_empty():
		_tear_cell(lane_hits[0]["asteroid"], lane_hits[0]["cell"], start, direction, length, step)


# Wears the cell down; once it gives, a clump of up to TEAR_CLUMP_MAX cells around it comes off
# and flies away down the plume. Gems hold: the flame scours the rock off them but never takes them.
# Torn wreck plating mangles the salvage in it, like a drill would (Asteroid.detach_cells).
func _tear_cell(rock: Asteroid, cell: Vector2i, start: Vector2, direction: Vector2, length: float, step: float) -> void:
	if CellMaterials.is_gem(rock.cells[cell]):
		return

	var point := rock.get_cell_global_position(cell)
	var falloff := lerpf(1.0, EXHAUST_FAR_SHARE, clampf((point - start).length() / length, 0.0, 1.0))
	var tear := _get_tear_rate() * current_strength * falloff * step * TEAR_LANES.size() # Each lane only gets every third check

	if not rock.add_damage(cell, tear / rock.get_hardness(cell)):
		return

	var color := rock.get_cell_color(cell)
	var base_velocity := rock.get_velocity_at(point)
	var size := randi_range(1, TEAR_CLUMP_MAX)
	var part: Array[Vector2i] = []

	for torn in rock.grow_part(cell, size):
		if not CellMaterials.is_gem(rock.cells[torn]):
			part.append(torn)

	var speed := (TEAR_SPEED if is_main() else TEAR_SPEED * RCS_SHARE) * lerpf(0.7, 1.3, randf()) * lerpf(0.5, 1.0, current_strength * falloff)
	var fling := direction.rotated(randf_range(-TEAR_SPREAD, TEAR_SPREAD)) * speed
	var chunk := rock.detach_cells(part, base_velocity + fling, true)

	if chunk != null:
		chunk.angular_velocity += randf_range(-TEAR_SPIN, TEAR_SPIN)

	Fx.spawn_vaporize(PackedVector2Array([point]), direction, color, base_velocity)


func _get_push_ratio() -> float:
	var ratio := model.exhaust_push_ratio if model != null else DEFAULT_PUSH_RATIO
	return ratio if is_main() else ratio * RCS_SHARE


# Hardness-1 cells torn per second at full thrust, at the nozzle.
func _get_tear_rate() -> float:
	var rate := (model.exhaust_burn_rate if model != null else DEFAULT_BURN_RATE) * EXHAUST_BURN_SCALE * TEAR_BOOST
	return rate if is_main() else rate * RCS_SHARE


func _get_impact_fx() -> PlumeImpactFX:
	if _impact_fx == null:
		_impact_fx = PlumeImpactFX.new()
		_impact_fx.flame_color = _get_flame_color()
		add_child(_impact_fx)

	return _impact_fx


func _get_flame_color() -> Color:
	var flame := fx.material as ShaderMaterial if fx != null else null
	var value: Variant = flame.get_shader_parameter(&"mid_color") if flame != null else null
	return value if value is Color else Color(1.0, 0.55, 0.15)

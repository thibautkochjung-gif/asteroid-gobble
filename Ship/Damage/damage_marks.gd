class_name DamageMarks
extends Node2D

# Wear drawn on damaged parts: scorch marks, rust and cracks around each part's damage points
# (get_damage_points()), more of them as the part loses points. Cracks only show past the first
# couple of marks, so a scratched part looks dirty and a badly hit one looks cracked.
# Broken parts (PartHealth.is_broken()) also throw sparks.
# Pixel art like the hull: 2 px texels, flat colours, on the ship's texel grid.
# Sits at the ship's origin, last child of the ship, so it draws over the hull and the modules.
# Each part's marks come from a random generator seeded with the part: they stay put, and a new
# hit adds marks instead of reshuffling the old ones.
# Acid (ShipDamage.is_corroding: vitriol outside, or in the hold): the hull fizzes. Acid-yellow
# blisters come up on the hull, around the parts' damage points, and pop. Some leave a wisp of fume
# that drifts off the hull, a few fly off as sparks. Short-lived specks in the ship's space: they
# turn with the ship, but they're gone before it shows. Nothing stays: corrosion leaves no marks.

enum Mark { SCORCH, RUST, CRACK }
enum Speck { BLISTER, FUME, SPARK }

const TEXEL: float = 2.0
const FIRST_CRACK: int = 2 # Marks before this index are never cracks

@export var ship_damage: ShipDamage
@export var max_marks: int = 9 # Per damage point, once the part is at 0 points
@export var spread: float = 7.0 # px around a damage point
@export_range(0.0, 1.0) var spark_chance: float = 0.15 # Per damage point and frame, on broken parts

@export_group("Colors")
@export var scorch_color: Color = Color(0.09, 0.08, 0.08, 0.9)
@export var soot_color: Color = Color(0.16, 0.14, 0.13, 0.6)
@export var rust_color: Color = Color(0.58, 0.29, 0.12)
@export var rust_dark_color: Color = Color(0.37, 0.19, 0.1)
@export var crack_color: Color = Color(0.04, 0.035, 0.045)
@export var spark_colors: Array[Color] = [Color(1.0, 0.9, 0.5), Color(1.0, 0.6, 0.2), Color(1.0, 1.0, 0.9)]

@export_group("Corrosion")
@export var blister_rate: float = 30.0 # Blisters per second while the acid eats at the hull
@export var blister_life: float = 0.35 # s, popping included
@export_range(0.0, 1.0) var fume_chance: float = 0.5 # A popped blister leaves a wisp of fume
@export var fume_life: float = 0.8
@export var fume_speed: float = 12.0 # px/s, away from the ship's centre
@export_range(0.0, 1.0) var acid_spark_chance: float = 0.12 # Share of the specks that fly off as sparks instead
@export var acid_spark_life: float = 0.25
@export var acid_spark_speed: float = 60.0
@export var blister_color: Color = Color(0.8, 0.92, 0.25)
@export var pop_color: Color = Color(1.0, 1.0, 0.75)
@export var fume_color: Color = Color(0.6, 0.68, 0.38, 0.6)

var _rng := RandomNumberGenerator.new() # Reseeded for each part: same marks every frame
var _shape_rng := RandomNumberGenerator.new() # Reseeded for each mark: same shape every frame
var _spark_rng := RandomNumberGenerator.new() # Never reseeded: sparks flicker
var _specks: Array[AcidSpeck] = []
var _blister_debt: float = 0.0 # Blisters owed by blister_rate, below 1


class AcidSpeck:
	var kind: int # Speck
	var at: Vector2 # Ship space
	var velocity: Vector2
	var age: float = 0.0
	var life: float
	var color: Color


func _process(delta: float) -> void:
	_update_corrosion(delta)
	queue_redraw() # The arms move and the sparks flicker


func _draw() -> void:
	if ship_damage == null:
		return

	for part in ship_damage.get_parts():
		var health := ShipDamage.get_health(part)
		var wear := 1.0 - health.get_ratio()

		if wear <= 0.0:
			continue

		var points := ShipDamage.get_damage_points(part)

		for i in points.size():
			var center := _snap(to_local(points[i]))
			_rng.seed = part.get_instance_id() + i * 7919
			_draw_wear(center, ceili(sqrt(wear) * max_marks)) # sqrt: the first hits already show

			if health.is_broken() and _spark_rng.randf() < spark_chance:
				_draw_sparks(center)

	_draw_corrosion()


# Rolls every mark, drawn or not, so the rolls of mark N don't depend on how many are shown.
func _draw_wear(center: Vector2, count: int) -> void:
	for i in max_marks:
		var mark := _rng.randi_range(0, Mark.size() - 1)
		var offset := Vector2(_rng.randf_range(-spread, spread), _rng.randf_range(-spread, spread))
		var shape_seed := _rng.randi()

		if i >= count:
			continue

		if mark == Mark.CRACK and i < FIRST_CRACK:
			mark = Mark.SCORCH

		_shape_rng.seed = shape_seed
		var at := _snap(center + offset)

		match mark:
			Mark.SCORCH:
				_draw_scorch(at)
			Mark.RUST:
				_draw_rust(at)
			Mark.CRACK:
				_draw_crack(at)


# A dark burn with a ragged halo of soot.
func _draw_scorch(at: Vector2) -> void:
	for i in _shape_rng.randi_range(3, 6):
		_draw_texel(at + _random_step() * TEXEL, soot_color)

	_draw_texel(at, scorch_color)


# A short streak of rust, bright at its start.
func _draw_rust(at: Vector2) -> void:
	var cell := at
	_draw_texel(cell, rust_color)

	for i in _shape_rng.randi_range(1, 2):
		cell += _random_step() * TEXEL
		_draw_texel(cell, rust_dark_color)


# A jagged line: mostly one direction, with a kink now and then.
func _draw_crack(at: Vector2) -> void:
	var direction := _random_step()
	var cell := at
	_draw_texel(cell, soot_color)

	for i in _shape_rng.randi_range(3, 5):
		var step := direction

		if _shape_rng.randf() < 0.35:
			step = _random_step()

		cell += step * TEXEL
		_draw_texel(cell, crack_color)


func _draw_sparks(center: Vector2) -> void:
	for i in _spark_rng.randi_range(1, 3):
		var offset := Vector2(_spark_rng.randf_range(-spread, spread), _spark_rng.randf_range(-spread, spread)) * 0.6
		var color := spark_colors[_spark_rng.randi_range(0, spark_colors.size() - 1)]
		_draw_texel(_snap(center + offset), color)


# --- Corrosion


func _update_corrosion(delta: float) -> void:
	if ship_damage != null and ship_damage.is_corroding():
		_blister_debt += blister_rate * delta

		while _blister_debt >= 1.0:
			_blister_debt -= 1.0
			_spawn_speck()
	else:
		_blister_debt = 0.0

	for i in range(_specks.size() - 1, -1, -1):
		var speck := _specks[i]
		speck.age += delta
		speck.at += speck.velocity * delta

		if speck.age < speck.life:
			continue

		_specks.remove_at(i)

		if speck.kind == Speck.BLISTER and _spark_rng.randf() < fume_chance:
			_add_speck(Speck.FUME, speck.at, _get_outward(speck.at) * fume_speed, fume_life, fume_color)


# A blister on the hull, near one of the parts' damage points. Now and then a spark instead.
func _spawn_speck() -> void:
	var points := PackedVector2Array()

	for part in ship_damage.get_parts():
		points.append_array(ShipDamage.get_damage_points(part))

	if points.is_empty():
		return

	var point := to_local(points[_spark_rng.randi_range(0, points.size() - 1)])
	var at := point + Vector2(_spark_rng.randf_range(-spread, spread), _spark_rng.randf_range(-spread, spread))

	if _spark_rng.randf() < acid_spark_chance:
		var direction := _get_outward(at).rotated(_spark_rng.randf_range(-0.6, 0.6))
		var color := spark_colors[_spark_rng.randi_range(0, spark_colors.size() - 1)]
		_add_speck(Speck.SPARK, at, direction * acid_spark_speed, acid_spark_life, color)
		return

	_add_speck(Speck.BLISTER, at, Vector2.ZERO, blister_life * _spark_rng.randf_range(0.7, 1.3), blister_color)


func _add_speck(kind: Speck, at: Vector2, velocity: Vector2, life: float, color: Color) -> void:
	var speck := AcidSpeck.new()
	speck.kind = kind
	speck.at = at
	speck.velocity = velocity
	speck.life = life
	speck.color = color
	_specks.append(speck)


# Away from the ship's centre (this node sits at the ship's origin).
func _get_outward(at: Vector2) -> Vector2:
	return at.normalized() if at.length_squared() > 0.01 else Vector2.from_angle(_spark_rng.randf() * TAU)


func _draw_corrosion() -> void:
	for speck in _specks:
		var at := _snap(speck.at)
		var t := speck.age / speck.life

		match speck.kind:
			Speck.BLISTER:
				if t < 0.75:
					_draw_texel(at, speck.color)
				else:
					_draw_pop(at) # The last quarter of its life
			Speck.FUME:
				var color := speck.color
				color.a *= 1.0 - t
				_draw_texel(at, color)
			Speck.SPARK:
				var color := speck.color
				color.a = 1.0 - t * t
				_draw_texel(at, color)
				color.a *= 0.5
				_draw_texel(_snap(speck.at - speck.velocity.normalized() * TEXEL), color) # A short tail


# A popping blister: a bright centre and four specks around it.
func _draw_pop(at: Vector2) -> void:
	var faded := pop_color
	faded.a = 0.6
	_draw_texel(at, pop_color)

	for step: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_draw_texel(at + step * TEXEL, faded)


# One of the 8 neighbouring cells, as a unit grid step.
func _random_step() -> Vector2:
	var step := Vector2.ZERO

	while step == Vector2.ZERO:
		step = Vector2(_shape_rng.randi_range(-1, 1), _shape_rng.randi_range(-1, 1))

	return step


func _draw_texel(at: Vector2, color: Color) -> void:
	draw_rect(Rect2(at, Vector2(TEXEL, TEXEL)), color)


func _snap(point: Vector2) -> Vector2:
	return point.snapped(Vector2(TEXEL, TEXEL))

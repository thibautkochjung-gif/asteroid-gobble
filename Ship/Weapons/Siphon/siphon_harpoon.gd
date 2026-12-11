class_name SiphonHarpoon
extends HardpointWeapon

# A harpoon on a hose. Aimed like the breaching lance: hold to aim (a preview line shows where it
# would land), release to fire. It leaves with the ship's velocity at the muzzle (inertia).
# On a rock, it goes through it along its flight line and taps the gas pocket it meets (pierce_depth,
# within PIERCE_WIDTH cells of the line). No pocket on that line: it lets go and reels back.
# Tapped, it stays in the rock (BodyAnchor) and drains the pocket into the gas bladders down the
# hose, however the ship moves, as long as the hose isn't stretched past hose_length: then it lets
# go. While it drains, a circle around the harpoon shows how far the ship can go.
# The hose is a loose tether: slack up to hose_slack_share of its length, then it pulls ship and
# rock toward each other, gently (a rope SoftLink). Past hose_length it lets go.
# A drained pocket, a rock cut away under it, no bladder or full bladders: it lets go and reels back
# into its slot. Pressing the button while it's out lets go too.
# bores_all (the taproot siphon): it doesn't need to meet a pocket. Once in, it bores through the
# rock on its own, to each of the rock's pockets in turn, known or not, nearest first, and drains
# them all. A rock with no gas at all: it lets go.

enum State { READY, FLYING, TAPPED, RETURNING }

const TEXEL: float = 2.0
const PIERCE_WIDTH: float = 3.0 # Cells either side of the flight line where a pocket counts as met
const DASH: float = 10.0 # px, the range circle's dashes
const RETURN_SPEED: float = 700.0 # px/s, relative to the ship
const STOW_DISTANCE: float = 8.0 # px from the muzzle: back in its slot

@export var muzzle_speed: float = 650.0 # px/s, relative to the ship
@export var max_range: float = 450.0 # How far it flies. Also the preview length
@export var hose_length: float = 700.0 # px from the muzzle to the harpoon, at most
@export var flow_rate: float = 4.0 # Units per second
@export var pierce_depth: float = 240.0 # px into the rock along the flight line
@export var bores_all: bool = false # The taproot: bores to every pocket of the rock by itself
@export var bore_speed: float = 40.0 # px/s, bores_all only
@export_range(0.0, 1.0) var hose_slack_share: float = 0.85 # Share of hose_length the hose stays slack
@export var hose_stiffness: float = 0.6 # 1/s². See SoftLink. Low: a tug, not a leash
@export var hose_damping: float = 1.5 # 1/s, along the hose, once taut

@export_group("Look")
@export var preview_width: float = 2.0
@export var preview_color: Color = Color(0.4, 0.85, 0.95, 0.4)
@export var range_fade: float = 120.0
@export var hose_color: Color = Color(0.2, 0.2, 0.22)
@export var hose_highlight: Color = Color(0.36, 0.55, 0.6)
@export var head_color: Color = Color(0.84, 0.82, 0.77)
@export var body_color: Color = Color(0.25, 0.48, 0.55)
@export var tube_color: Color = Color(0.31, 0.3, 0.31)
@export var range_color: Color = Color(0.5, 0.9, 1.0, 0.45)
@export var stretch_color: Color = Color(1.0, 0.35, 0.2, 0.7)
@export var outline_color: Color = Color(0.06, 0.055, 0.07)

var state: State = State.READY
var is_aiming: bool = false

var _fire_queued: bool = false
var _position := Vector2.ZERO # The harpoon, in global space
var _velocity := Vector2.ZERO
var _heading: float = 0.0 # Global angle of the harpoon
var _age: float = 0.0
var _anchor: BodyAnchor
var _local_heading: float = 0.0 # Relative to the rock, once in
var _pocket_cell := Vector2i.ZERO # A cell of the pocket being drained (pockets keep their cells in chunks)
var _bored: float = 0.0 # px bored toward the pocket (bores_all). The others pierce at once
var _drained: float = 0.0 # Units out of the current pocket, for the message
var _flow_phase: float = 0.0

@onready var preview: Line2D = $Muzzle/Preview


func _ready() -> void:
	preview.visible = false
	preview.width = preview_width


func _process(delta: float) -> void:
	if Input.is_action_just_pressed(fire_action):
		_on_fire_pressed()

	if is_aiming:
		update_aim(delta)
		_update_preview()

		if Input.is_action_just_released(fire_action):
			_fire_queued = true

		if _fire_queued and is_on_target():
			_fire()
	elif state == State.READY:
		reset_aim(delta)

	queue_redraw()


func get_button_title() -> String:
	match state:
		State.FLYING:
			return "SIPHON OUT"
		State.TAPPED:
			return "SIPHONING"
		State.RETURNING:
			return "REELING IN"

	return get_part_name().to_upper()


func get_cooldown_ratio() -> float:
	return 1.0 if state == State.RETURNING else 0.0


func _on_fire_pressed() -> void:
	if state == State.TAPPED or state == State.FLYING:
		_let_go("let go")
		return

	if state != State.READY or is_aiming or get_performance() <= 0.0:
		return

	is_aiming = true
	preview.visible = true


func _update_preview() -> void:
	var from := muzzle.global_position
	var hits := Asteroid.find_hits_on_ray(get_tree(), from, from + get_forward() * max_range, 1)
	var length := max_range

	if not hits.is_empty():
		length = hits[0]["distance"]

	set_range_line(preview, length, preview_color, max_range, range_fade)


func _fire() -> void:
	is_aiming = false
	_fire_queued = false
	preview.visible = false
	state = State.FLYING
	_age = 0.0
	_position = muzzle.global_position
	_heading = get_forward().angle()
	_velocity = get_ship_velocity_at(_position) + get_forward() * muzzle_speed
	message.emit("siphon away")


func _physics_process(delta: float) -> void:
	match state:
		State.FLYING:
			_fly(delta)
		State.TAPPED:
			_siphon(delta)
		State.RETURNING:
			_reel_in(delta)


func _fly(delta: float) -> void:
	_age += delta
	var to := _position + _velocity * delta
	var hits := Asteroid.find_hits_on_ray(get_tree(), _position, to, 1)

	if hits.is_empty():
		_position = to

		if _age * muzzle_speed > max_range or _position.distance_to(muzzle.global_position) > hose_length:
			_let_go("")

		return

	var entry := _position + _velocity.normalized() * float(hits[0]["distance"])
	_hit(hits[0]["asteroid"], entry)


func _hit(rock: Asteroid, entry: Vector2) -> void:
	var direction := _velocity.normalized()
	var cell := Vector2i.ZERO
	var found := false

	if bores_all:
		found = _pick_nearest_pocket(rock, entry)
	else:
		var best := INF

		for pocket in rock.get_gas_pockets():
			for pocket_cell: Vector2i in pocket:
				var at := rock.get_cell_global_position(pocket_cell)
				var along := (at - entry).dot(direction)

				if along < -rock.cell_size or along > pierce_depth:
					continue

				var off_line := absf((at - entry).cross(direction))

				if off_line <= PIERCE_WIDTH * rock.cell_size and along < best:
					best = along
					cell = pocket_cell
					found = true

		_pocket_cell = cell

	Fx.spawn_vaporize(PackedVector2Array([entry]), -direction, rock.get_cell_color(rock.get_cell_near(entry)) if rock.cells.has(rock.get_cell_near(entry)) else Color.GRAY, rock.get_velocity_at(entry))

	if not found:
		_let_go("no gas there" if not bores_all else "no gas in that rock")
		return

	_anchor = BodyAnchor.on_body(rock, entry)

	if not _anchor.has_cell:
		_let_go("bounced off")
		return

	_local_heading = direction.angle() - rock.global_rotation
	_position = _anchor.get_global_position()
	_bored = 0.0 if bores_all else INF
	_drained = 0.0
	state = State.TAPPED
	message.emit("tapped: %s" % CellMaterials.get_material(rock.cells[_pocket_cell]).display_name.to_lower())


# The pocket whose nearest cell is closest to `from`, among all of the rock's. False if there's none.
func _pick_nearest_pocket(rock: Asteroid, from: Vector2) -> bool:
	var best := INF
	var found := false

	for pocket in rock.get_gas_pockets():
		for pocket_cell: Vector2i in pocket:
			var distance := from.distance_squared_to(rock.get_cell_global_position(pocket_cell))

			if distance < best:
				best = distance
				_pocket_cell = pocket_cell
				found = true

	return found


func _siphon(delta: float) -> void:
	if not _anchor.resolve(get_tree()):
		_let_go("its rock is gone")
		return

	var rock := _anchor.get_asteroid()
	_position = _anchor.get_global_position()
	_heading = rock.global_rotation + _local_heading

	if _position.distance_to(muzzle.global_position) > hose_length:
		_let_go("hose at full stretch, let go")
		return

	SoftLink.apply_spring(ship, muzzle.global_position, rock, _position, hose_length * hose_slack_share, hose_stiffness, hose_damping, true)

	var pocket := rock.get_pocket_at(_pocket_cell)

	if pocket.is_empty(): # Drained, or opened by a cut
		_next_pocket(rock)
		return

	if bores_all and _bored < _get_bore_length(rock):
		_bored += bore_speed * get_performance() * delta
		return

	var rooms := hangar.rooms if hangar != null else null

	if rooms == null or not rooms.has_gas_bladder():
		_let_go("no gas bladder aboard")
		return

	var room_left := rooms.get_free_gas_units()

	if room_left <= 0.0:
		_let_go("gas bladders full")
		return

	var gas := rock.get_pocket_gas(pocket)
	var taken := rock.drain_pocket(pocket, minf(flow_rate * get_performance() * delta, room_left))
	rooms.store_gas(gas, taken)
	_drained += taken
	_flow_phase += delta

	if not rock.cells.has(_pocket_cell):
		message.emit("pocket drained: %d %s" % [roundi(_drained), CellMaterials.get_material(gas).display_name.to_lower()])
		_drained = 0.0


func _next_pocket(rock: Asteroid) -> void:
	if bores_all and _pick_nearest_pocket(rock, _position):
		_bored = 0.0
		return

	_let_go("done" if bores_all else "")


func _get_bore_length(rock: Asteroid) -> float:
	return _position.distance_to(rock.get_cell_global_position(_pocket_cell))


func _let_go(text: String) -> void:
	if not text.is_empty():
		message.emit(text)

	_anchor = null
	is_aiming = false
	_fire_queued = false
	preview.visible = false
	state = State.RETURNING if state != State.READY else State.READY


func _reel_in(delta: float) -> void:
	var home := muzzle.global_position
	var to_home := home - _position

	if to_home.length() <= STOW_DISTANCE + RETURN_SPEED * delta:
		state = State.READY
		return

	_position += to_home.normalized() * RETURN_SPEED * delta + get_ship_velocity_at(home) * delta
	_heading = (-to_home).angle()


# --- Look


func _draw() -> void:
	_draw_launcher()

	if state == State.READY:
		return

	var to_here := global_transform.affine_inverse()
	var start := muzzle.position
	var end := to_here * _position
	draw_line(start, end, outline_color, 4.0)
	draw_line(start, end, hose_color, 2.0)

	if state == State.TAPPED:
		_draw_tapped(to_here, start, end)

	var head := Transform2D(_heading - global_rotation, end)
	draw_set_transform_matrix(head)
	draw_colored_polygon(PackedVector2Array([Vector2(TEXEL * 4.0, 0.0), Vector2(0.0, -TEXEL * 1.5), Vector2(0.0, TEXEL * 1.5)]), head_color)
	draw_rect(Rect2(-TEXEL * 3.0, -TEXEL, TEXEL * 3.0, TEXEL * 2.0), body_color)
	draw_set_transform_matrix(Transform2D.IDENTITY)


# The range circle around the harpoon, dashed, turning red as the hose nears full stretch. Gas runs
# down the hose, and the bore (bores_all) shows on its way to the pocket.
func _draw_tapped(to_here: Transform2D, start: Vector2, end: Vector2) -> void:
	var stretch := start.distance_to(end) / hose_length
	var color := range_color.lerp(stretch_color, smoothstep(0.75, 1.0, stretch))
	var dashes := maxi(12, roundi(TAU * hose_length / (DASH * 2.0)))

	for i in dashes:
		var from_angle := TAU * i / dashes
		draw_arc(end, hose_length, from_angle, from_angle + TAU / dashes * 0.5, 4, color, 1.5)

	var rock := _anchor.get_asteroid() if _anchor != null else null

	if rock == null or not rock.cells.has(_pocket_cell):
		return

	var gas := rock.cells[_pocket_cell]
	var gas_color: Color = CellMaterials.get_material(gas).gas_color
	var pocket_at := to_here * rock.get_cell_global_position(_pocket_cell)
	var bore_end := end.move_toward(pocket_at, _bored) if bores_all else pocket_at
	draw_line(end, bore_end, Color(head_color, 0.8), 1.0)

	if bores_all and _bored < end.distance_to(pocket_at):
		return

	var length := start.distance_to(end)
	var along := (start - end).normalized()
	var x := fposmod(_flow_phase * 60.0, 12.0)

	while x < length:
		draw_rect(Rect2(end + along * x - Vector2(1.0, 1.0), Vector2(2.0, 2.0)), gas_color)
		x += 12.0


# A squat tube, with a hose reel at the back.
func _draw_launcher() -> void:
	var tube := Rect2(-TEXEL * 2.0, -TEXEL * 2.0, muzzle.position.x + TEXEL * 2.0, TEXEL * 4.0)
	draw_rect(tube.grow(TEXEL * 0.5), outline_color)
	draw_rect(tube, tube_color)
	draw_circle(Vector2(-TEXEL, 0.0), TEXEL * 3.0, outline_color)
	draw_circle(Vector2(-TEXEL, 0.0), TEXEL * 2.5, body_color)
	draw_circle(Vector2(-TEXEL, 0.0), TEXEL, hose_highlight)

	if state == State.READY:
		var tip := muzzle.position
		draw_colored_polygon(PackedVector2Array([tip + Vector2(TEXEL * 2.0, 0.0), tip + Vector2(0.0, -TEXEL), tip + Vector2(0.0, TEXEL)]), head_color)

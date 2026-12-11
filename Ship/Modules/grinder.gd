class_name Grinder
extends Node2D

# Grinds down chunks in the hold (behind the hangar doors) that are too big for every room that
# takes chunks (Hangar.is_too_big), and throws out what the player doesn't want (triage).
# Each physics step it does one of these, in this order of priority:
# 0. Trim: a chunk it would work on (discard, mill or cut) that sticks out of the doors only loses
#    the part behind the door line, cut off in cut_time. The rest stays outside: the player cuts it
#    up with another tool or pushes it in another way. Then the piece inside is handled like any other.
# 1. Discard: a chunk made only of discarded materials (discarded_materials, set in the ship menu)
#    is blown out the back as dust, whole, in discard_time. No need to grind rock nobody wants.
# 2. Mill: with an ore bin aboard, a too-big chunk of mill_threshold cells or less is eaten one cell
#    at a time (mill_rate cells per second), from the end nearest the drum. Kept cells go where loose
#    cells go (ShipRooms.store_loose_cell: water ice to the smelters' tanks, then an ice still,
#    then the ore bins),
#    discarded ones go out as dust.
# 3. Cut: the largest too-big chunk is cut into two halves every cut_time seconds
#    (Asteroid.split_in_halves). It repeats as often as needed.
# A chunk can be too big because of what's in it: a smelter turns away chunks with a material the
# player unticked (SmelterRoom.skipped_materials). Cutting sorts it out: the clean pieces go back
# to the smelter, the others get cut or milled further.
# The grinder leaves alone a too-big chunk with no kept cell that could be stored aboard
# (ShipRooms.can_store_loose): cutting it up would only clutter the hold.
# The hangar hands every piece that fits to a room by itself, but never a piece the grinder will discard.
# Grinding opens the rock up: the chunk being worked on shows all its ore. Triage always goes by
# what the cells really are, seen or not.
# When the ore bins are full (and there's no smelter to feed), the grinder stops cutting and milling.
# It still throws out unwanted chunks.
# With no room taking chunks, nothing is too big, and the grinder stays idle.
# A wreck section waits for no one: if no specimen room can take it now, it's ground like rock when
# the triage keeps plating or salvage (_is_stranded_salvage), and thrown out when it keeps neither.
# Whole wreck modules (ship menu, "Keep whole modules", keeps_whole_modules): a chunk holding a
# module with no cell missing (WreckSalvage.holds_whole_module) is never cut, milled or thrown out.
# It waits in the hold for a specimen room, or for the player to clear the hold or tow it.
# Unless no specimen room aboard could ever take it (too big, or the wrong shape, even with its floor
# empty: ShipRooms.keeps_whole). Then it's ground like any stranded section, and the terminal says
# which module is lost (_warn_module_loss).
# A chunk with a gem in it is never discarded. With a specimen room aboard it's never cut or milled
# either: it waits for room there, or for the player to clear the hold (Hangar.clear_hold).
# Without one (ShipRooms.grinds_gems), it's ground like any other chunk and the gem cells go to the
# ore bin as grit, worth a fraction of the stone (OreBinRoom.gem_grit_yield). The terminal says what
# that costs, and the cockpit shows an alert while it happens (is_crushing_gems).
# A chunk only needs to be partly in the hold to get trimmed (step 0), but only what's behind the
# doors goes into the grinder. A chunk with no cell centre behind the door line is left alone.
# Rocks over max_grind_cells are ignored: a whole asteroid nudging the open doors isn't ground.
# Chunks secured to the deck (Hangar.stows_chunks, the Collier) are aboard: no size limit for them,
# no rollers (they don't move), and a piece cut off one is secured where it is.
# Feed rollers pull every chunk in the hold toward the back (feed_acceleration), so cut pieces and
# chunks waiting for a free room don't drift back out of the doors. The rollers are part of the
# ship, so the ship gets the opposite force: the pull alone doesn't move the ship.
# Visuals: a toothed drum on the back wall of the hold. Seen from above, each tooth comes out and
# goes back in as the drum turns. It only turns while grinding.
# Crusher rollers line both side walls too, teeth pointing into the hold, so it reads at a glance
# that anything in there gets ground. Purely visual: chunks still move freely in the whole hold.
# The chunk being ground shakes a little (Asteroid.draw_offset: visual only, the body doesn't move),
# more and more as the cut gets near.
# Model (GrinderModel, fitted at the mechanic): the hull's scene sets the stock grinder (cut_time,
# mill_rate, max_grind_cells); the model speeds it up and lets it take bigger rocks. It also stores
# more than it eats: ore_yield and rock traces add extra ore cells, gem_grit extra grit, all added up
# per material (_bonus) until they make a whole cell. And it keeps more of a wreck's salvage.
# Its extra weight is counted by ShipMass (get_extra_mass).
# This node sits at the ship's origin, so its local space is the ship's space.

signal message(text: String) # For the cockpit terminal

enum Mode { IDLE, TRIMMING, DISCARDING, MILLING, CUTTING, BIN_FULL }

const TEXEL: float = 2.0
const GEM_WARNING_REPEAT: float = 20.0 # Real s between two "crushing gems" lines in the terminal
const MODULE_WARNING_REPEAT: float = 20.0 # Real s between two "module too big" lines. Each cut hands the grinder a new piece
const BONUS_EPSILON: float = 0.0001 # Five 0.2 shares add up to 0.9999...: still a whole cell
const ROCK_TRACE_SHARE: float = 0.1 # Keep equal to OreBinRoom.rock_trace_yield: a kept rock cell is worth this much of its ore

@export var ship: RigidBody2D
@export var hangar: Hangar
@export var cut_time: float = 5.0 # Seconds of work per cut. The starter ship's grinder is small and slow
@export var mill_threshold: int = 12 # Chunks this small are milled cell by cell (with an ore bin aboard)
@export var mill_rate: float = 2.0 # Cells per second
@export var discard_time: float = 0.5 # Seconds to throw out an unwanted chunk, whatever its size
@export var separation_speed: float = 6.0 # px/s between the two halves
@export var max_grind_cells: int = 300 # Bigger rocks touching the hold are left alone
@export var feed_acceleration: float = 30.0 # px/s², toward the back of the hold
@export var discarded_materials: Array[int] = [CellMaterials.Id.SOFT_ROCK, CellMaterials.Id.TOUGH_ROCK] # CellMaterials.Id. Set from the ship's loadout (triage)
@export var keeps_whole_modules: bool = true # Set from the ship's loadout (ship menu): see the header

@export_group("Visuals")
@export var drum_depth: float = 4.0 # px, from the back wall of the hold
@export var tooth_pitch: float = 4.0 # px between two teeth, across the hold
@export var tooth_max_length: float = 8.0 # px, a tooth fully out
@export var spin_speed: float = 12.0 # rad/s of the drum
@export var shake_amplitude: float = 1.0 # px, the chunk's shake when a cut starts
@export var shake_build_up: float = 1.0 # px added by the time the cut is done
@export var drum_color: Color = Color(0.09, 0.09, 0.13)
@export var tooth_color: Color = Color(0.59, 0.59, 0.63)
@export var tooth_shade_color: Color = Color(0.36, 0.34, 0.31)
@export var tooth_tip_color: Color = Color(0.86, 0.86, 0.89)
@export var side_roller_depth: float = 4.0 # px, the rollers' housing along each side wall
@export var side_roller_length: float = 8.0 # px, one roller along the wall
@export var side_tooth_max_length: float = 4.0 # px, a side tooth fully out
@export var side_front_margin: float = 6.0 # px left free before the door line, so the doors stay clear
@export var roller_hub_color: Color = Color(0.86, 0.66, 0.16) # Hazard yellow on each roller's hub

var model: GrinderModel = null: # Null until fitted: the basic drum
	set(value):
		model = value
		_apply_model()

var mode: Mode = Mode.IDLE
var is_working: bool = false # True while the drum turns: discarding, milling or cutting
var progress: float = 0.0 # 0..1 toward the next cut, milled cell or discard

var _target: Asteroid # The chunk being worked on. Null when idle
var _shaken: Asteroid # The chunk whose draw_offset we moved, to put it back
var _drum_angle: float = 0.0
var _was_drawn_working: bool = false
var _rng := RandomNumberGenerator.new()
var _last_gem_warning: float = -INF # Real s, for GEM_WARNING_REPEAT
var _last_module_warning: float = -INF # Real s, for MODULE_WARNING_REPEAT
var _stock: Dictionary = {} # The hull's own cut_time, mill_rate and max_grind_cells, read before the first model
var _bonus: Dictionary[int, float] = {} # CellMaterials.Id -> extra cells owed by the model's yields, below 1


func _ready() -> void:
	if model == null:
		model = GrinderModel.load_type(GrinderModel.Type.BASIC)

	z_index = 1 # Over the chunks, which are drawn over the ship: the teeth bite into the rock
	hangar.grinder = self # So the hangar never hands a room a chunk we're about to throw out


func _physics_process(delta: float) -> void:
	_feed()

	var previous := _target
	var previous_mode := mode
	mode = _pick_work()
	is_working = mode == Mode.TRIMMING or mode == Mode.DISCARDING or mode == Mode.MILLING or mode == Mode.CUTTING

	if _target != previous or mode != previous_mode:
		progress = 0.0

		if _target != null:
			_reveal(_target)
			_warn_gem_loss(_target)

			if mode == Mode.TRIMMING or mode == Mode.MILLING or mode == Mode.CUTTING:
				_warn_module_loss(_target) # Not when it's thrown out: the triage keeps nothing in it

	if not is_working:
		return

	match mode:
		Mode.TRIMMING:
			progress += delta / cut_time

			if progress >= 1.0:
				progress = 0.0
				_trim(_target)
		Mode.DISCARDING:
			progress += delta / discard_time

			if progress >= 1.0:
				progress = 0.0
				_discard(_target)
		Mode.MILLING:
			progress += delta * mill_rate

			if progress >= 1.0:
				progress -= 1.0
				_mill(_target)
		Mode.CUTTING:
			progress += delta / cut_time

			if progress >= 1.0:
				progress = 0.0
				_cut(_target)


func _process(delta: float) -> void:
	_update_shake()

	if is_working:
		_drum_angle = wrapf(_drum_angle + spin_speed * delta, 0.0, TAU)
		queue_redraw()
	elif _was_drawn_working:
		queue_redraw() # One last time, so the teeth stop where they are

	_was_drawn_working = is_working


func _draw() -> void:
	if hangar == null:
		return

	var hold := hangar.get_hold_rect()

	if not hold.has_area():
		return

	_draw_drum(hold)
	_draw_side_rollers(hold, -1.0)
	_draw_side_rollers(hold, 1.0)


func get_status_text() -> String:
	if is_crushing_gems():
		return "crushing gems %d%% (value lost)" % roundi(progress * 100.0)

	match mode:
		Mode.TRIMMING:
			return "cutting at the doors %d%%" % roundi(progress * 100.0)
		Mode.DISCARDING:
			return "discarding"
		Mode.MILLING:
			return "milling %d%%" % roundi(progress * 100.0)
		Mode.CUTTING:
			return "grinding %d%%" % roundi(progress * 100.0)
		Mode.BIN_FULL:
			return "stopped, ore bins full"

	return "idle"


# True while the grinder works on a chunk with gem cells in it: value is being lost.
func is_crushing_gems() -> bool:
	return is_working and is_instance_valid(_target) and _target.has_gem_cells()


# The model's speed and size, on top of the hull's stock grinder. The scene's values are read once,
# the first time: they're set when the ship is instantiated, before anything can fit a model.
func _apply_model() -> void:
	if _stock.is_empty():
		_stock = { "cut_time": cut_time, "mill_rate": mill_rate, "max_grind_cells": max_grind_cells }

	var speed := model.speed if model != null else 1.0
	var size_ratio := model.size_ratio if model != null else 1.0
	cut_time = _stock.cut_time / speed
	mill_rate = _stock.mill_rate * speed
	max_grind_cells = roundi(_stock.max_grind_cells * size_ratio)


# Mass the model adds to a hull of this empty mass (ShipMass).
func get_extra_mass(hull_mass: float) -> float:
	return hull_mass * model.mass_ratio if model != null else 0.0


# Gems are never discarded: the triage has no gem chips, but its presets can list them.
# Water ice is kept while a smelter's tank wants it, whatever the triage says: the furnaces need it.
# Once the tanks are full (or not filling), the triage decides, and ice with nowhere else to go (no
# ice still, no ore bin: ShipRooms.has_other_water_use) is dust.
func is_discarded(material_id: int) -> bool:
	if material_id == CellMaterials.Id.WATER_ICE and hangar != null:
		if hangar.rooms.smelters_want_water():
			return false

		if not hangar.rooms.has_other_water_use():
			return true

	return discarded_materials.has(material_id) and not CellMaterials.is_gem(material_id)


# True if every cell of the chunk is a discarded material. Goes by what the cells really are.
func should_discard(chunk: Asteroid) -> bool:
	if chunk.has_gem_cells():
		return false

	for cell in chunk.cells:
		if not is_discarded(chunk.cells[cell]):
			return false

	return true


# Pulls the chunks in the hold toward the back wall. The hangar sits at the ship's origin,
# so its -x is the ship's backward direction.
# apply_central_force lasts one physics step, so this runs every frame.
func _feed() -> void:
	var inward := hangar.global_transform.basis_xform(Vector2.LEFT).normalized()

	for chunk in hangar.get_chunks_inside():
		if hangar.is_stowed(chunk) or not _is_in_reach(chunk) or hangar.is_ignored(chunk):
			continue

		var force := inward * feed_acceleration * chunk.mass
		chunk.apply_central_force(force)
		ship.apply_force(-force, chunk.get_global_center() - ship.global_position)


# Picks what to do this step, and the chunk to do it on (_target).
func _pick_work() -> Mode:
	var previous: Asteroid = _target if is_instance_valid(_target) else null # Freed if we just ate, dumped or stored it
	_target = null

	if not hangar.rooms.has_chunk_receivers():
		return Mode.IDLE

	var chunks: Array[Asteroid] = []
	chunks.assign(hangar.get_chunks_inside().filter(func(chunk: Asteroid) -> bool: return not hangar.is_ignored(chunk))) # Not the ones on their way out

	for chunk in chunks:
		if _is_in_reach(chunk) and should_discard(chunk) and hangar.has_cell_in_hold(chunk) and not is_kept_whole(chunk):
			_target = chunk
			return Mode.TRIMMING if _sticks_out(chunk) else Mode.DISCARDING

	var largest := _find_largest_too_big(chunks, previous)

	if largest == null:
		return Mode.IDLE

	_target = largest

	if _is_ore_bin_full():
		return Mode.BIN_FULL

	if _sticks_out(largest):
		return Mode.TRIMMING

	if hangar.rooms.has_ore_bin() and largest.cells.size() <= mill_threshold:
		return Mode.MILLING

	return Mode.CUTTING


# The largest too-big chunk in the hold worth grinding, or null.
# Rocks over max_grind_cells don't count.
# On a tie, the chunk already being worked on wins: two equal halves would otherwise swap places as
# the overlap order changes, and each swap resets the cut's progress, so it never finishes.
func _find_largest_too_big(chunks: Array[Asteroid], previous: Asteroid) -> Asteroid:
	var largest: Asteroid = null

	var grinds_gems := hangar.rooms.grinds_gems()

	for chunk in chunks:
		if not _is_in_reach(chunk) or chunk.has_gem_cells() and not grinds_gems or is_kept_whole(chunk):
			continue

		if not hangar.is_too_big(chunk) and not _is_stranded_salvage(chunk) or not _has_cell_to_keep(chunk):
			continue

		if not hangar.has_cell_in_hold(chunk):
			continue # Touching the intake, but nothing behind the door line to cut off

		if largest == null or chunk.cells.size() > largest.cells.size():
			largest = chunk
		elif chunk.cells.size() == largest.cells.size() and chunk == previous:
			largest = chunk

	return largest


# A wreck section the specimen rooms can't take right now (full, or no room for its shape). Unlike a
# gem, it doesn't wait for room: the grinder grinds it if the triage keeps plating or salvage
# (_has_cell_to_keep), with the usual loss (WreckSalvage.get_ground_material).
func _is_stranded_salvage(chunk: Asteroid) -> bool:
	return chunk.salvage != null and not chunk.has_gem_cells() and hangar.rooms.find_receiver_for(chunk) == null


# A whole wreck module the ship keeps whole: left alone (see the header).
func is_kept_whole(chunk: Asteroid) -> bool:
	return keeps_whole_modules and chunk.salvage != null and hangar.rooms.keeps_whole(chunk)


# Small enough to work on, or secured to the deck (then it's aboard, whatever its size).
func _is_in_reach(chunk: Asteroid) -> bool:
	return chunk.cells.size() <= max_grind_cells or hangar.is_stowed(chunk)


# True if part of the chunk is still outside the doors.
func _sticks_out(chunk: Asteroid) -> bool:
	if hangar.is_stowed(chunk):
		return false

	return hangar.get_cells_in_hold(chunk).size() < chunk.cells.size()


# True if at least one cell is kept by the triage and could be stored aboard as a loose cell.
func _has_cell_to_keep(chunk: Asteroid) -> bool:
	for cell in chunk.cells:
		var material_id: int = chunk.cells[cell]

		if not is_discarded(material_id) and hangar.rooms.can_store_loose(material_id):
			return true

	return false


# Full ore bins and no smelter: whatever we grind would have nowhere to go.
func _is_ore_bin_full() -> bool:
	var rooms := hangar.rooms
	return rooms.has_ore_bin() and rooms.get_free_ore_bin_cells() <= 0 and rooms.get_smelter_capacity() == 0


# When the grinder takes in a gem chunk: what the stones were worth whole, and what's left as grit.
# Cutting a stone up hands the grinder several gem pieces in a row: one line per GEM_WARNING_REPEAT.
func _warn_gem_loss(chunk: Asteroid) -> void:
	if not chunk.has_gem_cells():
		return

	var now := Time.get_ticks_msec() / 1000.0

	if now - _last_gem_warning < GEM_WARNING_REPEAT:
		return

	_last_gem_warning = now
	var whole := 0.0
	var grit := 0.0
	var grit_yield := _get_gem_grit_yield() * (model.gem_grit if model != null else 1.0)

	for stone in chunk.get_gem_stones():
		whole += CellMaterials.get_gem_value(stone.x, stone.y)
		grit += CellMaterials.get_material(stone.x).value * stone.y * grit_yield

	var lost := maxi(roundi((1.0 - grit / whole) * 100.0), 0) if whole > 0.0 else 0
	var gem_name := CellMaterials.get_material(chunk.get_main_gem()).display_name.to_lower()
	message.emit("Grinder: crushing %s, %d%% of its value lost. A specimen room keeps gems whole" % [gem_name, lost])


# When the grinder takes in a whole module the ship would keep, but that no specimen room can hold.
func _warn_module_loss(chunk: Asteroid) -> void:
	if not keeps_whole_modules or chunk.salvage == null or not WreckSalvage.holds_whole_module(chunk):
		return

	var now := Time.get_ticks_msec() / 1000.0

	if now - _last_module_warning < MODULE_WARNING_REPEAT:
		return

	_last_module_warning = now
	var section_name: String = chunk.salvage.describe_section(chunk).name
	message.emit("Grinder: %s is too big for the specimen room. Grinding it for salvage" % section_name)


func _get_gem_grit_yield() -> float:
	for room in hangar.rooms.rooms:
		if room is OreBinRoom:
			return (room as OreBinRoom).gem_grit_yield

	return 0.0


func _reveal(chunk: Asteroid) -> void:
	var all_cells: Array[Vector2i] = []
	all_cells.assign(chunk.cells.keys())
	chunk.reveal_ore_cells(all_cells)


func _discard(chunk: Asteroid) -> void:
	_puff(chunk.get_global_center(), chunk.get_cell_color(chunk.cells.keys()[0]), chunk.linear_velocity)
	chunk.remove_from_group(Asteroid.GROUP) # No more laser hits or capture this frame
	chunk.queue_free()


# Eats the cell nearest the drum. A kept cell is stored aboard (ShipRooms.store_loose_cell), the
# others go out as dust.
func _mill(chunk: Asteroid) -> void:
	var cell := _find_cell_nearest_drum(chunk)
	var material_id: int = chunk.cells[cell]

	if CellMaterials.is_gas(material_id):
		chunk.remove_cell(cell) # A pocket's cell: the pocket pops, and its gas fills the hold (HangarGas)
		return

	if chunk.salvage != null:
		var keep := model.salvage_keep if model != null else WreckSalvage.GRIND_KEEP
		material_id = chunk.salvage.get_ground_material(chunk, cell, keep) # Most salvage doesn't survive the drum

	if is_discarded(material_id):
		_puff(chunk.get_cell_global_position(cell), chunk.get_cell_color(cell), chunk.linear_velocity)
	elif not hangar.rooms.store_loose_cell(material_id, chunk.ore_type):
		return # Filled up since _pick_work(): try again next step
	else:
		_add_bonus(material_id, chunk.ore_type)

	chunk.remove_cell(cell)


# The model's extra yield for a cell just stored: ore dust (ore_yield), traces from kept rock
# (rock_trace_bonus, as cells of the rock's ore), gem grit (gem_grit). Owed in fractions, stored
# as whole cells. A full bin keeps the debt for later.
func _add_bonus(material_id: int, ore_type: int) -> void:
	if model == null:
		return

	var target := material_id
	var amount := 0.0

	if CellMaterials.is_gem(material_id):
		amount = model.gem_grit - 1.0
	elif CellMaterials.is_ore(material_id):
		amount = model.ore_yield - 1.0
	elif CellMaterials.is_rock(material_id) and CellMaterials.is_ore(ore_type):
		target = ore_type
		amount = model.rock_trace_bonus * ROCK_TRACE_SHARE

	if amount <= 0.0:
		return

	_bonus[target] = _bonus.get(target, 0.0) + amount

	while _bonus[target] >= 1.0 - BONUS_EPSILON and hangar.rooms.store_loose_cell(target, ore_type):
		_bonus[target] -= 1.0


# The cell with the smallest x in the ship's space (this node's space): the drum is at the back.
func _find_cell_nearest_drum(chunk: Asteroid) -> Vector2i:
	var nearest: Vector2i = chunk.cells.keys()[0]
	var best_x := INF

	for cell in chunk.cells:
		var x := to_local(chunk.get_cell_global_position(cell)).x

		if x < best_x:
			best_x = x
			nearest = cell

	return nearest


# Cuts off the part of the chunk behind the door line. That piece gets a little push toward the
# back of the hold; what's outside keeps its motion and stays where it is.
func _trim(chunk: Asteroid) -> void:
	var inside := hangar.get_cells_in_hold(chunk)

	if inside.is_empty() or inside.size() >= chunk.cells.size():
		return # Moved since _pick_work(): nothing to trim, the next step picks the right job

	var dust_color := chunk.get_cell_color(inside[0])
	var inward := global_transform.basis_xform(Vector2.LEFT).normalized()
	var piece := chunk.detach_cells(inside, chunk.linear_velocity + inward * separation_speed)

	if piece == null:
		return

	piece.angular_velocity = chunk.angular_velocity # No random extra spin
	piece._request_changes() # The part inside can be in several pieces: its deferred pass splits it

	# A puff of dust along the door line.
	var door_point := to_global(Vector2(hangar.door_line_x, to_local(piece.get_global_center()).y))
	var across := global_transform.basis_xform(Vector2.UP).normalized()
	Fx.spawn_vaporize(PackedVector2Array([door_point]), across, dust_color, chunk.linear_velocity)


func _cut(chunk: Asteroid) -> void:
	var dust_color := chunk.get_cell_color(chunk.cells.keys()[0])
	var half := chunk.split_in_halves(separation_speed)

	if half == null:
		return

	if hangar.is_stowed(chunk):
		hangar.stow(half, false) # Still aboard: its mass never left the ship

	# A puff of dust between the two halves.
	var between := (chunk.get_global_center() + half.get_global_center()) * 0.5
	var direction := (half.get_global_center() - chunk.get_global_center()).normalized()
	Fx.spawn_vaporize(PackedVector2Array([between]), direction.orthogonal(), dust_color, chunk.linear_velocity)


# Dust blown toward the back of the ship.
# A puff out the back, for cells the player dumps from the ship menu.
func puff_dust(dust_color: Color) -> void:
	_puff(global_position, dust_color, ship.linear_velocity if ship != null else Vector2.ZERO)


func _puff(global_point: Vector2, dust_color: Color, base_velocity: Vector2) -> void:
	var backward := global_transform.basis_xform(Vector2.LEFT).normalized()
	Fx.spawn_vaporize(PackedVector2Array([global_point]), backward, dust_color, base_velocity)


# --- Visuals


# Jitters the chunk being worked on, in whole pixels. Puts back the one we shook before
# when the target changes or the grinder stops.
func _update_shake() -> void:
	var target: Asteroid = _target if is_working and is_instance_valid(_target) else null

	if _shaken != target:
		if is_instance_valid(_shaken):
			_shaken.draw_offset = Vector2.ZERO

		_shaken = target

	if target == null:
		return

	var amplitude := (shake_amplitude + shake_build_up * progress)
	var offset := Vector2(_rng.randf_range(-amplitude, amplitude), _rng.randf_range(-amplitude, amplitude))
	target.draw_offset = offset.round()


# The drum against the back wall, and its row of teeth pointing out of the hold.
func _draw_drum(hold: Rect2) -> void:
	draw_rect(Rect2(hold.position, Vector2(drum_depth, hold.size.y)), drum_color)

	var front_x := hold.position.x + drum_depth
	var tooth_count := floori(hold.size.y / tooth_pitch)
	var first_y := hold.get_center().y - tooth_count * tooth_pitch * 0.5

	for i in tooth_count:
		# Neighbours are out of step, so the row ripples instead of pumping all at once.
		var reach := sin(_drum_angle + i * 2.3) * 0.5 + 0.5
		var length := snappedf(lerpf(TEXEL, tooth_max_length, reach), TEXEL)
		_draw_tooth(Vector2(front_x, first_y + i * tooth_pitch), length)


# Rollers along one side wall (side -1: the wall at the hold's top edge, +1: the bottom edge), teeth
# pointing inward. They ripple out and back like the drum's teeth while it turns.
func _draw_side_rollers(hold: Rect2, side: float) -> void:
	var start_x := hold.position.x + drum_depth
	var end_x := hold.end.x - side_front_margin
	var length := end_x - start_x

	if length < side_roller_length:
		return

	var wall_y := hold.position.y if side < 0.0 else hold.end.y - side_roller_depth
	draw_rect(Rect2(start_x, wall_y, length, side_roller_depth), drum_color)

	var roller_count := floori(length / side_roller_length)
	var inner_y := wall_y + side_roller_depth if side < 0.0 else wall_y

	for i in roller_count:
		var roller_x := start_x + i * side_roller_length
		var hub := Vector2(roller_x + snappedf((side_roller_length - TEXEL) * 0.5, TEXEL), wall_y + snappedf((side_roller_depth - TEXEL) * 0.5, TEXEL))
		draw_rect(Rect2(hub, Vector2(TEXEL, TEXEL)), roller_hub_color)

		# Two teeth per roller, out of step with each other and with the neighbours.
		for k in 2:
			var reach := sin(_drum_angle + i * 1.7 + k * PI + side) * 0.5 + 0.5
			var tooth_length := snappedf(lerpf(TEXEL, side_tooth_max_length, reach), TEXEL)
			var tooth_x := roller_x + k * side_roller_length * 0.5
			_draw_side_tooth(Vector2(tooth_x, inner_y), tooth_length, -side)


# A tooth pointing along y (direction +1: down, -1: up), from base: lit column ending in a bright
# tip, shaded column one texel shorter.
func _draw_side_tooth(base: Vector2, length: float, direction: float) -> void:
	var top := base.y if direction > 0.0 else base.y - length
	var shaft := length - TEXEL
	var shaft_top := top if direction > 0.0 else top + TEXEL
	draw_rect(Rect2(base.x, shaft_top, TEXEL, shaft), tooth_color)
	draw_rect(Rect2(base.x + TEXEL, shaft_top if direction > 0.0 else shaft_top + TEXEL, TEXEL, maxf(shaft - TEXEL, 0.0)), tooth_shade_color)
	var tip_y := top + length - TEXEL if direction > 0.0 else top
	draw_rect(Rect2(base.x, tip_y, TEXEL, TEXEL), tooth_tip_color)


# A sawtooth: lit top row ending in a bright tip, shaded bottom row one texel shorter.
func _draw_tooth(base: Vector2, length: float) -> void:
	draw_rect(Rect2(base.x, base.y + TEXEL, length - TEXEL, TEXEL), tooth_shade_color)
	draw_rect(Rect2(base.x, base.y, length - TEXEL, TEXEL), tooth_color)
	draw_rect(Rect2(base.x + length - TEXEL, base.y, TEXEL, TEXEL), tooth_tip_color)

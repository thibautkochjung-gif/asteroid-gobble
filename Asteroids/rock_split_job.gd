class_name RockSplitJob
extends RefCounted

# A big rock's split, worked out on a WorkerThreadPool thread (Asteroid._start_split_job).
#
# A cut through a giant leaves two halves of ~35 000 cells each. Finding the pieces, then setting
# each one up (band, textures, collision rectangles, counts) took more than half a second, all in
# one frame. Here it runs on a copy of the rock, taken once the cut itself is done (cells gone,
# band grown, textures patched). The rock stays one body meanwhile, with the cut showing.
# When the job is done, the rock takes the biggest piece's data as is, and the other pieces become
# chunks already set up (Asteroid.prepared): the main thread only swaps data and makes the nodes.
#
# The rock keeps changing while the job runs (a laser, a drill, another blast): the rock logs the
# cells it loses meanwhile and replays them on the pieces afterwards (Asteroid._finish_split_job).
# Cells only ever go away, so pieces found on the copy are still apart from each other.
#
# Only touches its own copies: nothing here may read the rock itself.

class Piece:
	var cells: Dictionary[Vector2i, int] = {}
	var band: Dictionary[Vector2i, bool] = {}
	var look: AsteroidLook # Images only: Asteroid._ready() makes its textures
	var rects: Array[Rect2i] = []
	var counts: Dictionary = {} # Asteroid.count_cells()
	var gas_cells: Array[Vector2i] = [] # For Asteroid._check_gas_after_setup(): no need to go through every cell


# In: copies made on the main thread when the job starts. The job owns them.
var cells: Dictionary[Vector2i, int] = {} # Becomes the rock's cells once the pieces are out
var band: Dictionary[Vector2i, bool] = {} # Same
var revealed: Dictionary[Vector2i, bool] = {}
var glowing: Dictionary[Vector2i, bool] = {}
var look: AsteroidLook # The rock's images and cells bytes (AsteroidLook.copy_for_thread). Its cells bytes become the rock's
var starts: Array[Vector2i] = [] # Cells next to the cut: where the search for pieces starts
var ore_type: int = 0
var min_chunk_cells: int = 1

# Out
var pieces: Array[Piece] = [] # The pieces that leave. Empty: the cut didn't break the rock
var owner: Dictionary[Vector2i, int] = {} # Cell that leaves -> its piece in `pieces`. -1: a crumb, too small to be a chunk
var crumb_gas: Dictionary[Vector2i, int] = {} # Gas cells of the crumbs -> gas id: they vent
var rects: Array[Rect2i] = [] # The rock's, once the pieces are out
var counts: Dictionary = {} # Same

var task: int = -1 # WorkerThreadPool task


func run() -> void:
	var parts := Asteroid.find_parts(cells, starts)

	if parts.is_empty():
		return

	var leaving: Array[Vector2i] = []

	for part: Array[Vector2i] in parts:
		var index := -1

		if part.size() >= min_chunk_cells:
			index = pieces.size()
			pieces.append(_build_piece(part))
		else:
			for cell in part:
				if CellMaterials.is_gas(cells[cell]):
					crumb_gas[cell] = cells[cell]

		for cell in part:
			owner[cell] = index

		leaving.append_array(part)

	# What stays: the cells, band and bytes of the copy, without the pieces
	for cell in leaving:
		cells.erase(cell)
		band.erase(cell)

	look.patch_cells(leaving, cells, band)
	rects = Asteroid.merge_cells(cells.keys())
	counts = Asteroid.count_cells(cells, ore_type, revealed, glowing)


# Same coordinates as the rock: its band and its texels still hold for the piece. The band only
# depends on open space, and no piece touches another (the cut runs between them).
func _build_piece(part: Array[Vector2i]) -> Piece:
	var piece := Piece.new()

	for cell in part:
		var id: int = cells[cell]
		piece.cells[cell] = id

		if band.has(cell):
			piece.band[cell] = true

		if CellMaterials.is_gas(id):
			piece.gas_cells.append(cell)

	piece.look = AsteroidLook.new(part, look.get_seed())
	piece.look.copy_from(look)
	piece.look.fill_cells(piece.cells, piece.band)
	piece.rects = Asteroid.merge_cells(part)
	piece.counts = Asteroid.count_cells(piece.cells, ore_type, revealed, glowing)
	return piece

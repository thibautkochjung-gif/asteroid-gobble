class_name AsteroidLook
extends RefCounted

# How an Asteroid looks, kept apart from how it behaves.
#
# Each 4 px cell is drawn as 2x2 texels of 2 px, the size of the ship's pixel art.
# Three textures feed asteroid.gdshader:
# - look: one pixel per texel. RGB = colour (material, flecks, facets, cracks). A = crater shade.
#   Painted once when the body is created (or copied from the parent, for a chunk), then only
#   touched where ore gets revealed.
# - cells: one pixel per cell. R = filled, G = in the core. Patched where cells changed: a giant
#   has ~72 000 cells, too many to loop over after every laser shot.
# - shine: one pixel per cell. R = how the cell catches the light (CellMaterial.shine): 0 none,
#   SHINE_METAL, SHINE_GEM. Painted with the look, from what the player sees (hidden ore doesn't shine).
#   SHINE_GLOW: a buried gem that glows through the rock (OreTraits.glows), once a cut came close.
# The shader works out holes, the outline, the darker inner edge and the darker core from them,
# on the GPU, so a laser shot never repaints thousands of texels.
#
# Texel colours only depend on the texel's coordinates and the seed. Chunks keep the cell
# coordinates of their parent, so a chunk looks exactly like the part of the rock it was.

const SHADER: Shader = preload("res://Asteroids/asteroid.gdshader")
const TEXELS_PER_CELL: int = 2 # Keep equal to the shader's
const FLECK_DARKEN: float = 0.18
const FLECK_LIGHTEN: float = 0.14
const FACET_LIGHTEN: float = 0.09
const CRACK_DARKEN: float = 0.45
const CRACK_WIDTH: float = 0.04 # Noise band drawn as a crack. Wider = more, thicker cracks
const FACET_THRESHOLD: float = 0.15 # Noise above this is a lighter facet. Lower = more facets
const SHINE_VALUES: Array[float] = [0.0, 0.5, 1.0] # CellMaterial.shine -> R of the shine texture. Keep in step with the shader
const SHINE_GLOW: float = 0.25 # A lit buried gem. Keep in step with the shader
const SHARED_MAX_PIXELS: int = 16 # Cells and shine textures this small (crumbs: one or two cells) are shared, see _get_shared_texture()
const SHARED_MAX_COUNT: int = 256 # Distinct shared textures kept. Past this, small looks get their own

# Small cells and shine textures, by content (format and bytes). A discombobulator pulse makes up
# to 32 one-cell crumbs at once: their cells textures are all the same, their shine textures one
# of a handful. Making each texture costs ~50 us; sharing them halves the cost of a crumb.
# Never written to: a look that must change a shared texture gets its own first (_push_look, _push_cells).
static var _shared_textures: Dictionary[String, ImageTexture] = {}

var material: ShaderMaterial
var wreck: WreckSalvage # Set for a wreck: its plating, and the salvage not seen yet, are drawn in the hull's own paint
var grid_origin: Vector2i # Cell under the grid's top-left pixel: one empty cell of margin, for the outline
var grid_size: Vector2i # In cells

var _seed: int
var _look_image: Image
var _look_texture: ImageTexture
var _cells_image: Image
var _cells_texture: ImageTexture
var _shine_image: Image
var _shine_texture: ImageTexture
var _cells_data := PackedByteArray() # The cells image's bytes, kept so a cut only patches a few of them
var _cells_shared: bool = false # _cells_texture is a shared one (_shared_textures): never update it
var _shine_shared: bool = false # Same for _shine_texture
var _facet_noise := FastNoiseLite.new()
var _crack_noise := FastNoiseLite.new()


# cell_list: every cell the body will ever have. A body only loses cells, so the grid is sized once.
# Only makes images: safe on a worker thread. Call create_gpu_resources() on the main thread
# before drawing.
func _init(cell_list: Array, look_seed: int) -> void:
	_seed = look_seed
	_facet_noise.seed = look_seed
	_facet_noise.frequency = 0.05
	_facet_noise.fractal_octaves = 2
	_crack_noise.seed = look_seed + 1
	_crack_noise.frequency = 0.09
	_crack_noise.fractal_octaves = 3

	var low: Vector2i = cell_list[0]
	var high: Vector2i = cell_list[0]

	for cell: Vector2i in cell_list:
		low = low.min(cell)
		high = high.max(cell)

	grid_origin = low - Vector2i.ONE
	grid_size = high - low + Vector2i(3, 3)

	_look_image = Image.create_empty(grid_size.x * TEXELS_PER_CELL, grid_size.y * TEXELS_PER_CELL, false, Image.FORMAT_RGBA8)
	_cells_data.resize(grid_size.x * grid_size.y * 2)
	_cells_data.fill(0)
	_shine_image = Image.create_empty(grid_size.x, grid_size.y, false, Image.FORMAT_R8)


# Textures and material, from the images as they are now. Main thread only.
func create_gpu_resources() -> void:
	_look_texture = ImageTexture.create_from_image(_look_image)
	_cells_image = Image.create_from_data(grid_size.x, grid_size.y, false, Image.FORMAT_RG8, _cells_data)
	_cells_texture = _get_shared_texture(_cells_image)
	_cells_shared = _cells_texture != null

	if not _cells_shared:
		_cells_texture = ImageTexture.create_from_image(_cells_image)

	_shine_texture = _get_shared_texture(_shine_image)
	_shine_shared = _shine_texture != null

	if not _shine_shared:
		_shine_texture = ImageTexture.create_from_image(_shine_image)

	material = ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("look", _look_texture)
	material.set_shader_parameter("cells", _cells_texture)
	material.set_shader_parameter("shine", _shine_texture)


func set_shades(outline_color: Color, core_shade: float, edge_shade: float) -> void:
	material.set_shader_parameter("outline_color", outline_color)
	material.set_shader_parameter("core_shade", core_shade)
	material.set_shader_parameter("edge_shade", edge_shade)


# Where the texture is drawn in the body's space (get_draw_rect): the shader needs it to place the
# sheen in world space, so it lines up across rocks and moves as a rock turns.
func set_draw_rect(rect: Rect2) -> void:
	material.set_shader_parameter("draw_rect", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))


func get_texture() -> Texture2D:
	return _look_texture


func get_look_image() -> Image:
	return _look_image


func get_seed() -> int:
	return _seed


func get_cells_data() -> PackedByteArray:
	return _cells_data


# A copy of the images and the cells bytes, for a worker thread (RockSplitJob): the rock goes on
# changing its own meanwhile. No textures: nothing done to the copy reaches the GPU.
func copy_for_thread() -> AsteroidLook:
	var copy := AsteroidLook.new([grid_origin + Vector2i.ONE], _seed)
	copy.wreck = wreck
	copy.grid_origin = grid_origin
	copy.grid_size = grid_size
	copy._look_image = _look_image.duplicate()
	copy._shine_image = _shine_image.duplicate()
	copy._cells_data = _cells_data.duplicate()
	return copy


# Takes cells bytes worked out on a copy (RockSplitJob). Same grid as this look.
func set_cells_data(data: PackedByteArray) -> void:
	_cells_data = data
	_push_cells()


# Where to draw the texture, in the body's space.
func get_draw_rect(cell_size: float) -> Rect2:
	return Rect2(Vector2(grid_origin) * cell_size, Vector2(grid_size) * cell_size)


# Paints every cell, then the craters. Craters are in texels: x, y = centre, z = radius.
func paint_all(materials: Dictionary[Vector2i, int], revealed: Dictionary[Vector2i, bool], craters: Array[Vector3], floor_shade: float, rim_shade: float, glowing: Dictionary[Vector2i, bool] = {}) -> void:
	for cell in materials:
		_paint_cell(cell, CellMaterials.get_display_id(materials[cell], revealed.has(cell)), false, glowing.has(cell))

	for crater in craters:
		_stamp_crater(crater, floor_shade, rim_shade)

	_push_look()


# For a chunk: takes the parent's texels instead of painting them again (same coordinates).
func copy_from(parent: AsteroidLook) -> void:
	var source_position := (grid_origin - parent.grid_origin) * TEXELS_PER_CELL
	_look_image.blit_rect(parent.get_look_image(), Rect2i(source_position, _look_image.get_size()), Vector2i.ZERO)
	_shine_image.blit_rect(parent._shine_image, Rect2i(grid_origin - parent.grid_origin, grid_size), Vector2i.ZERO)
	_push_look()


# Paints these cells again (their look changed: ore revealed, a buried gem lit). Keeps the crater shade.
func repaint(changed: Array[Vector2i], materials: Dictionary[Vector2i, int], revealed: Dictionary[Vector2i, bool], glowing: Dictionary[Vector2i, bool] = {}) -> void:
	if changed.is_empty():
		return

	for cell in changed:
		_paint_cell(cell, CellMaterials.get_display_id(materials[cell], revealed.has(cell)), true, glowing.has(cell))

	_push_look()


# Which cells are filled, and which of them are in the core (not in the band). Every cell.
func fill_cells(materials: Dictionary[Vector2i, int], band: Dictionary[Vector2i, bool]) -> void:
	_cells_data.fill(0)

	for cell in materials:
		_set_cell_bytes(cell, materials, band)

	_push_cells()


# Same, only for these cells: the ones a cut removed or brought into the band.
func patch_cells(changed: Array[Vector2i], materials: Dictionary[Vector2i, int], band: Dictionary[Vector2i, bool]) -> void:
	if changed.is_empty():
		return

	for cell in changed:
		_set_cell_bytes(cell, materials, band)

	_push_cells()


func _set_cell_bytes(cell: Vector2i, materials: Dictionary[Vector2i, int], band: Dictionary[Vector2i, bool]) -> void:
	var position := cell - grid_origin
	var index := (position.y * grid_size.x + position.x) * 2

	if not materials.has(cell):
		_cells_data[index] = 0
		_cells_data[index + 1] = 0
		return

	_cells_data[index] = 255
	_cells_data[index + 1] = 0 if band.has(cell) else 255


# Sends the images to their textures, once they exist (not yet on a worker thread).
func _push_look() -> void:
	if _look_texture == null:
		return

	_look_texture.update(_look_image)

	if _shine_shared:
		_shine_shared = false
		_shine_texture = ImageTexture.create_from_image(_shine_image)
		material.set_shader_parameter("shine", _shine_texture)
	else:
		_shine_texture.update(_shine_image)


func _push_cells() -> void:
	if _cells_texture == null:
		return

	_cells_image.set_data(grid_size.x, grid_size.y, false, Image.FORMAT_RG8, _cells_data)

	if _cells_shared:
		_cells_shared = false
		_cells_texture = ImageTexture.create_from_image(_cells_image)
		material.set_shader_parameter("cells", _cells_texture)
	else:
		_cells_texture.update(_cells_image)


# The shared texture holding exactly this image, made on first use. Null for an image too big to
# share (or once SHARED_MAX_COUNT are kept): the caller makes its own.
static func _get_shared_texture(image: Image) -> ImageTexture:
	if image.get_width() * image.get_height() > SHARED_MAX_PIXELS:
		return null

	var key := "%d:%dx%d:%s" % [image.get_format(), image.get_width(), image.get_height(), image.get_data().hex_encode()]
	var texture: ImageTexture = _shared_textures.get(key)

	if texture == null and _shared_textures.size() < SHARED_MAX_COUNT:
		texture = ImageTexture.create_from_image(image)
		_shared_textures[key] = texture

	return texture


func _paint_cell(cell: Vector2i, display_id: int, keep_shade: bool, is_glowing: bool = false) -> void:
	var first_pixel := (cell - grid_origin) * TEXELS_PER_CELL

	for y in TEXELS_PER_CELL:
		for x in TEXELS_PER_CELL:
			var offset := Vector2i(x, y)
			var pixel := first_pixel + offset
			var color := _get_texel_color(cell * TEXELS_PER_CELL + offset, display_id)

			if keep_shade:
				color.a = _look_image.get_pixelv(pixel).a

			_look_image.set_pixelv(pixel, color)

	var shine := SHINE_VALUES[CellMaterials.get_material(display_id).shine]

	if is_glowing and display_id == CellMaterials.HIDDEN_ORE_LOOK:
		shine = SHINE_GLOW

	_shine_image.set_pixelv(cell - grid_origin, Color(shine, 0.0, 0.0))


# texel: in the body's texel coordinates (cell * TEXELS_PER_CELL + position in the cell).
func _get_texel_color(texel: Vector2i, display_id: int) -> Color:
	var cell_material := CellMaterials.get_material(display_id)

	if wreck != null and (cell_material.draws_from_art or display_id == CellMaterials.HIDDEN_ORE_LOOK):
		return wreck.get_texel_color(texel)
	var roll := _get_roll(texel)

	if roll < cell_material.dark_chance:
		return cell_material.color.darkened(FLECK_DARKEN)

	if roll > 1.0 - cell_material.light_chance:
		return cell_material.color.lightened(FLECK_LIGHTEN)

	if cell_material.has_facets:
		if absf(_crack_noise.get_noise_2dv(Vector2(texel))) < CRACK_WIDTH:
			return cell_material.color.darkened(CRACK_DARKEN)

		if _facet_noise.get_noise_2dv(Vector2(texel)) > FACET_THRESHOLD:
			return cell_material.color.lightened(FACET_LIGHTEN)

	return cell_material.color


# A number from 0 to 1 that only depends on the texel and the seed.
func _get_roll(texel: Vector2i) -> float:
	return posmod(hash(Vector3i(texel.x, texel.y, _seed)), 10000) / 10000.0


# Darkens a disc of texels (the floor) and its edge (the rim), through the alpha channel.
# The shader only applies it in the core.
func _stamp_crater(crater: Vector3, floor_shade: float, rim_shade: float) -> void:
	var center := Vector2(crater.x, crater.y)
	var radius := crater.z
	var grid_texel := grid_origin * TEXELS_PER_CELL
	var image_size := _look_image.get_size()

	for y in range(floori(center.y - radius), ceili(center.y + radius) + 1):
		for x in range(floori(center.x - radius), ceili(center.x + radius) + 1):
			var pixel := Vector2i(x, y) - grid_texel

			if pixel.x < 0 or pixel.y < 0 or pixel.x >= image_size.x or pixel.y >= image_size.y:
				continue

			var distance := (Vector2(x, y) + Vector2(0.5, 0.5)).distance_to(center)
			var shade := 1.0

			if distance < radius - 1.0:
				shade = floor_shade
			elif distance < radius:
				shade = rim_shade
			else:
				continue

			var color := _look_image.get_pixelv(pixel)
			color.a = minf(color.a, shade)
			_look_image.set_pixelv(pixel, color)

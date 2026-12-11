class_name CellMaterial
extends Resource

# What one asteroid cell is made of. One .tres file per material, in this folder.
# Cells don't hold this resource: they hold an id (CellMaterials.Id), and CellMaterials maps ids to
# these files. Open a .tres in the inspector to tune it.

@export var display_name: String = ""
@export var color: Color = Color.GRAY
@export_range(1.0, 10.0) var hardness: float = 1.0 # 1 = soft rock. Laser budget per cell, drill time per cell, resistance to breaking off
@export var is_ore: bool = false
@export var value: float = 0.0 # Credits per refined unit. Not used yet: there's no market
@export var spawn_weight: float = 0.0 # Ores only: how often an asteroid carries this ore, relative to the other ores

@export_group("Gem")
# Gems are neither smelted nor ground: they sell whole, from a specimen room, and a bigger stone is
# worth far more (value per cell, doubled every gem_doubling_cells cells). Hidden when buried, like ore.
@export var is_gem: bool = false
@export var gem_doubling_cells: float = 8.0

@export_group("Salvage")
# Parts pulled out of a wreck (WreckSalvage). They are also is_ore: bins, smelters, the hold and the
# exchange handle them like ore. Hidden inside the hull until a cut exposes them, like buried ore.
@export var is_salvage: bool = false
## Smelted "for parts": what one unit comes back as, CellMaterials.Id of a metal -> share of this
## part's value. The shares are turned into metal units at base prices (CellMaterials.get_parts_yield).
@export var parts_metals: Dictionary[int, float] = {}
@export var is_volatile: bool = false # Plasma cells: may pop when a lit wreck loses one (WreckSalvage)
@export var draws_from_art: bool = false # Wreck hull plating: drawn with the wreck's own paint, not this colour

@export_group("Gas")
# Gas pockets (AsteroidGas): hollows in the rock filled with gas. A cell of gas is a cell of the
# pocket. It's sold by the unit at the exchange, like ore, from a gas bladder room. Hidden from sight
# until a scanner or a probe finds it: being near the surface doesn't show it, unlike ore.
@export var is_gas: bool = false
@export var is_toxic: bool = false # Eats at the hull of a ship sitting in a cloud of it (GasField)
@export var gas_color: Color = Color.WHITE # The cloud's colour, once vented. `color` is the pocket seen in the rock

@export_group("Texture")
# Each cell is drawn as 2×2 texels. These pick how often a texel is a darker or lighter fleck.
@export_range(0.0, 1.0) var dark_chance: float = 0.07
@export_range(0.0, 1.0) var light_chance: float = 0.0
@export var has_facets: bool = false # Lighter patches and thin cracks, for hard rock
## How the cell catches the light once seen (asteroid.gdshader): a metal sheen that sweeps over it
## as the rock turns, or a gem's sheen plus twinkling glints.
@export_enum("None", "Metal", "Gem") var shine: int = 0

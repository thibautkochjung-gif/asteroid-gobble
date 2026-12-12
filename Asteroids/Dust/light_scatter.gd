class_name LightScatter
extends RefCounted

# How much a beam lights up what it crosses. Space is empty: a beam can't be seen from the side,
# only where something hangs in its way and throws some of the light toward the camera. Here that's
# dust (DustField) and gas (GasField).
# sample() walks the beam in STEP px steps and adds up what every cloud holds at each step: a puff
# is densest at its middle and thins out to nothing at its rim. Laser turns that into how bright
# each stretch of the beam shows, and how much light still gets through to the far end (EXTINCTION).

const STEP: float = 6.0 # px between two samples along the beam
const GAS_SHARE: float = 0.6 # Gas scatters less than dust: it's mostly molecules, few grains
const EXTINCTION: float = 0.004 # Light lost per px, per unit of density. A thick bank dims the beam by about a third


# Density at each step along the beam, from `from` along `direction` (normalized) for `length` px.
# Sample i sits at i * STEP px. Only the clouds of `viewport`'s world count (the hub's demos run in
# their own).
static func sample(viewport: Viewport, from: Vector2, direction: Vector2, length: float) -> PackedFloat32Array:
	var density := PackedFloat32Array()
	density.resize(floori(maxf(length, 0.0) / STEP) + 1) # Zeros

	if viewport == null:
		return density

	var tree := viewport.get_tree()

	for node in tree.get_nodes_in_group(DustField.GROUP):
		var dust := node as DustField

		if dust != null and dust.get_viewport() == viewport:
			dust.add_scatter(from, direction, length, density, 1.0)

	for node in tree.get_nodes_in_group(GasField.GROUP):
		var gas := node as GasField

		if gas != null and gas.is_inside_tree() and gas.get_viewport() == viewport:
			gas.add_scatter(from, direction, length, density, GAS_SHARE)

	return density


# Adds one round puff (centre, radius in px, density at its middle) to the samples it covers.
# Profile: (1 - (r / radius)²)², soft all the way to the rim.
static func add_puff(density: PackedFloat32Array, from: Vector2, direction: Vector2, length: float, center: Vector2, radius: float, strength: float) -> void:
	if strength <= 0.0 or radius <= 0.0:
		return

	var offset := center - from
	var along := offset.dot(direction)

	if along < -radius or along > length + radius:
		return

	var across := offset.cross(direction)

	if absf(across) >= radius:
		return

	var half_chord := sqrt(radius * radius - across * across)
	var first := maxi(ceili((along - half_chord) / STEP), 0)
	var last := mini(floori((along + half_chord) / STEP), density.size() - 1)
	var inverse_square := 1.0 / (radius * radius)
	var across_square := across * across

	for i in range(first, last + 1):
		var d := i * STEP - along
		var share := (d * d + across_square) * inverse_square

		if share < 1.0:
			var falloff := 1.0 - share
			density[i] += strength * falloff * falloff

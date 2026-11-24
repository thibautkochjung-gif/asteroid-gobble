class_name HudContracts
extends Control

# The guild contracts, under the speed readout: one line each, with how far the player has got.
# Follows the cockpit's position and scale (Cockpit.get_contracts_position()), so it stays under the
# readout whatever the screen's shape.
# Field contracts light up green once done. Deliveries show the ore aboard against what's still owed.
# ContractTracker makes it, gives it the contracts and the ore aboard, and asks for redraws.

const LINE_HEIGHT: float = 17.0
const PADDING: float = 7.0
const WIDTH: float = 300.0
const TOP_LEFT := Vector2(16.0, 64.0) # Viewport px. Only used when there's no cockpit

@export var font_size: int = 13

var contracts: Array[Contract] = []
var aboard: Dictionary[int, float] = {} # Ore aboard, for deliveries

var _cockpit: Cockpit


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = TOP_LEFT


func _process(_delta: float) -> void:
	if _cockpit == null:
		_cockpit = get_tree().get_first_node_in_group(&"cockpit") as Cockpit

	if _cockpit != null:
		position = _cockpit.get_contracts_position()
		scale = _cockpit.scale

	queue_redraw() # Speed trials move every frame. The panel is a few lines: cheap


func _draw() -> void:
	if contracts.is_empty():
		return

	# The look comes from the cockpit (Cockpit.get_contracts_style()): Garrow's hazard tape by default.
	var style := _cockpit.get_contracts_style() if _cockpit != null else {}
	var style_font: Font = style.get("font", null)
	var font := style_font if style_font != null else get_theme_default_font()
	var is_uppercase: bool = style.get("uppercase", true)
	var height := PADDING * 2.0 + LINE_HEIGHT * (contracts.size() + 1)
	size = Vector2(WIDTH, height)
	draw_rect(Rect2(Vector2.ZERO, size), style.get("background", Color(CockpitPalette.SHADOW, 0.7)))
	draw_rect(Rect2(0.0, 0.0, 3.0, height), style.get("strip", CockpitPalette.YELLOW)) # A strip of hazard tape
	var baseline := PADDING + LINE_HEIGHT - 4.0
	var title: String = style.get("title", "GUILD CONTRACTS")
	draw_string(font, Vector2(PADDING + 4.0, baseline), title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, style.get("title_color", CockpitPalette.YELLOW_LIT))

	for contract in contracts:
		baseline += LINE_HEIGHT
		var done := contract.is_done()
		var contract_title := contract.get_title().to_upper() if is_uppercase else contract.get_title()
		var text := "%s  %s" % [contract_title, _get_status(contract, is_uppercase)]
		var color: Color = style.get("done", CockpitPalette.SCOPE) if done else style.get("text", CockpitPalette.CREAM)
		draw_string(font, Vector2(PADDING + 4.0, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, WIDTH - PADDING * 2.0, font_size, color)


func _get_status(contract: Contract, is_uppercase: bool) -> String:
	if contract.is_delivery():
		var owed := contract.target - contract.progress
		var held: float = aboard.get(contract.ore_id, 0.0)
		var ore_name := CellMaterials.get_material(contract.ore_id).display_name.to_lower()
		return "%d/%d u %s aboard" % [floori(held), roundi(owed), ore_name]

	if contract.is_done():
		return ("DONE · " if is_uppercase else "done · ") + contract.get_progress_text()

	return contract.get_progress_text()

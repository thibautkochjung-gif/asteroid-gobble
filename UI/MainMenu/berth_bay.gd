class_name BerthBay
extends Control

# One berth of the ring, seen from above, for the main menu's saves (BerthScreen): a deck plate
# framed in hazard stripes, the berth's number stencilled on it, lamps at the corners (green with
# a ship in, amber when free), and the save's ship parked there (ShipPreview, without markers).

const FLOOR := Color(0.075, 0.08, 0.085)
const PLATE_LINE := Color(1.0, 1.0, 1.0, 0.035)
const PLATE_SIZE: float = 24.0 # px between the deck plate seams
const STRIPE_WIDTH: float = 4.0
const DASH_LENGTH: float = 7.0 # Black dashes on the yellow frame
const DASH_STEP: float = 14.0
const LAMP_SIZE: float = 4.0
const STENCIL_SIZE: int = 13
const SHIP_MARGIN: float = 10.0 # px between the frame and the ship's preview

var _index: int = 0
var _loadout: ShipLoadout # Null: a free berth
var _preview: ShipPreview


func _init(index: int, loadout: ShipLoadout) -> void:
	_index = index
	_loadout = loadout
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	if loadout == null:
		return

	_preview = ShipPreview.new()
	_preview.has_markers = false
	_preview.max_fit_zoom = 1.6
	_preview.fit_margin = 6.0
	_preview.tooltip_text = ""
	_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, roundi(SHIP_MARGIN))
	add_child(_preview)


func _ready() -> void:
	if _preview != null:
		_preview.show_loadout(_loadout)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), FLOOR)

	var x := PLATE_SIZE

	while x < size.x:
		draw_line(Vector2(x, 0.0), Vector2(x, size.y), PLATE_LINE)
		x += PLATE_SIZE

	var y := PLATE_SIZE

	while y < size.y:
		draw_line(Vector2(0.0, y), Vector2(size.x, y), PLATE_LINE)
		y += PLATE_SIZE

	_draw_hazard_frame()

	var stencil_color := Color(CockpitPalette.YELLOW, 0.5)
	var font := HubStyle.strong_font()
	draw_string(font, Vector2(STRIPE_WIDTH + 6.0, size.y - STRIPE_WIDTH - 6.0), "BERTH %02d" % (_index + 1), HORIZONTAL_ALIGNMENT_LEFT, -1.0, STENCIL_SIZE, stencil_color)

	if _loadout == null:
		draw_string(font, Vector2(0.0, size.y * 0.5 + 6.0), "FREE", HORIZONTAL_ALIGNMENT_CENTER, size.x, STENCIL_SIZE + 3, Color(stencil_color, 0.3))

	var lamp_color := HubStyle.GOOD if _loadout != null else HubStyle.WARN
	var inset := STRIPE_WIDTH + 3.0

	for corner in [Vector2(inset, inset), Vector2(size.x - inset - LAMP_SIZE, inset), Vector2(inset, size.y - inset - LAMP_SIZE - 18.0), Vector2(size.x - inset - LAMP_SIZE, size.y - inset - LAMP_SIZE)]:
		draw_rect(Rect2(corner, Vector2(LAMP_SIZE, LAMP_SIZE)), lamp_color)


# Yellow frame with black dashes, all around.
func _draw_hazard_frame() -> void:
	var half := STRIPE_WIDTH * 0.5
	draw_rect(Rect2(Vector2(half, half), size - Vector2(STRIPE_WIDTH, STRIPE_WIDTH)), CockpitPalette.YELLOW, false, STRIPE_WIDTH)
	var dash := CockpitPalette.OUTLINE
	var along := DASH_STEP * 0.5

	while along < size.x:
		draw_rect(Rect2(along, 0.0, DASH_LENGTH, STRIPE_WIDTH), dash)
		draw_rect(Rect2(along, size.y - STRIPE_WIDTH, DASH_LENGTH, STRIPE_WIDTH), dash)
		along += DASH_STEP

	along = DASH_STEP * 0.5

	while along < size.y:
		draw_rect(Rect2(0.0, along, STRIPE_WIDTH, DASH_LENGTH), dash)
		draw_rect(Rect2(size.x - STRIPE_WIDTH, along, STRIPE_WIDTH, DASH_LENGTH), dash)
		along += DASH_STEP

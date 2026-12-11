extends Node2D

# Emergency lights on a lit wreck (WreckSalvage.Condition.LIT): a few beacons along the hull that
# blink out of step, each with a soft glow. A light goes dark for good once its cell is cut away.
# Child of the wreck's body, drawn in its space; never copied to chunks.

const LIGHT_COLORS: Array[Color] = [Color(1.0, 0.18, 0.12), Color(1.0, 0.62, 0.1)]
const PERIOD: float = 1.4 # s, one blink cycle
const ON_SHARE: float = 0.35 # Part of the cycle a light is on
const GLOW_RADIUS: float = 9.0 # px
const DOT_SIZE: float = 2.0 # px, one texel

var _rock: Asteroid
var _time: float = 0.0


func _ready() -> void:
	_rock = get_parent() as Asteroid
	z_index = 1
	var glow := CanvasItemMaterial.new()
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = glow


func _process(delta: float) -> void:
	_time += delta

	if _rock == null or _rock.salvage == null:
		queue_free()
		return

	queue_redraw()


func _draw() -> void:
	var salvage := _rock.salvage
	var cell_size := _rock.cell_size

	for i in salvage.light_cells.size():
		var cell := salvage.light_cells[i]

		if not _rock.cells.has(cell):
			continue

		var phase := fmod(_time / PERIOD + i * 0.37, 1.0)

		if phase > ON_SHARE:
			continue

		var strength := sin(phase / ON_SHARE * PI)
		var color := LIGHT_COLORS[i % LIGHT_COLORS.size()]
		var center := (Vector2(cell) + Vector2(0.5, 0.5)) * cell_size + _rock.draw_offset
		draw_circle(center, GLOW_RADIUS, Color(color, 0.25 * strength))
		draw_circle(center, GLOW_RADIUS * 0.5, Color(color, 0.35 * strength))
		draw_rect(Rect2(center - Vector2.ONE * DOT_SIZE * 0.5, Vector2.ONE * DOT_SIZE), Color(1.0, 0.9, 0.8, strength))

class_name UiFit
extends RefCounted

# Keeps a window-like Control (a station panel, a menu frame) entirely on screen.
# Containers grow with their content, so a panel can end up bigger than the size it was designed
# at (a longer ship list, a new hull for sale). Rather than let it run off the edge, shrink_to_fit()
# shrinks it uniformly until it fits, and place_inside() slides it back inside the area.
# Shrinking is a safety net, not a layout tool: if a panel shows up smaller than usual, its layout
# should be made more compact. (No warning is printed: flow containers report a wrong size for a
# frame while they're laid out, which would trigger false alarms.)

const MARGIN: float = 12.0 # px kept clear between the control and the area's edges


# Shrinks `control` uniformly (never past `base_scale`) so it fits inside an area of `area_size`,
# minus the margins. Returns the size it's shown at.
static func shrink_to_fit(control: Control, area_size: Vector2, base_scale: float = 1.0) -> Vector2:
	var inner := area_size - Vector2(MARGIN, MARGIN) * 2.0

	if control.size.x <= 0.0 or control.size.y <= 0.0:
		return control.size

	var ratio := minf(base_scale, minf(inner.x / control.size.x, inner.y / control.size.y))
	control.scale = Vector2(ratio, ratio)
	return control.size * ratio


# Puts `control` at `wanted` (its top-left corner, in its parent's coordinates), slid back inside
# `area` if it would stick out. Call shrink_to_fit first so it can fit.
static func place_inside(control: Control, area: Rect2, wanted: Vector2) -> void:
	var inner := area.grow(-MARGIN)
	var shown := control.size * control.scale
	control.position = wanted.clamp(inner.position, inner.end - shown)


# For a control that a CenterContainer keeps centred: only the scale changes, around the
# control's centre, so the container's placement stays right.
static func shrink_centered(control: Control, area_size: Vector2, base_scale: float = 1.0) -> void:
	control.pivot_offset = control.size * 0.5
	shrink_to_fit(control, area_size, base_scale)

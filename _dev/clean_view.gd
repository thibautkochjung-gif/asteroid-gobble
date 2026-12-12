extends Node

# Developer tool: clean view, for screenshots and footage. Toggled from the DEV page (dev_menu.gd).
# Hides the HUD and every other screen-space overlay of the scene (cockpit, prompts, contract tracker,
# comms, scanner and net sights, tutorial...), including those that appear while it's on, and stops the
# camera leaning toward the mouse (ShipCamera.mouse_look_enabled).
# Also hides the trajectory computer's drawing (dotted path, impact ghost and warning label). Only its
# drawing: the node keeps running, so the slow motion before an impact still happens.
# Kept: the background (negative layers), the screen effects that are part of the picture (group
# SCREEN_FX_GROUP: speed blur, warp flash), the ship menu, which the player opens on purpose, and the
# autoloads' layers (pause menu, colour filter, demo watermark), which aren't in the scene.
# Lives under the scene it cleans: leaving the scene (docking, a loss) turns it off.

const NODE_NAME: StringName = &"DevCleanView"
const SCREEN_FX_GROUP: StringName = &"screen_fx"

var _hidden: Array = [] # The layers and trajectory displays this hid, to show again. Untyped: some may be freed by then
var _camera: ShipCamera


func _ready() -> void:
	_camera = get_viewport().get_camera_2d() as ShipCamera

	if _camera != null:
		_camera.mouse_look_enabled = false

	for layer in get_parent().find_children("*", "CanvasLayer", true, false):
		_hide(layer as CanvasLayer)

	for trajectory in get_parent().find_children("*", "TrajectoryComputer", true, false):
		_hide_trajectory(trajectory as TrajectoryComputer)

	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	get_tree().node_added.disconnect(_on_node_added)

	if is_instance_valid(_camera):
		_camera.mouse_look_enabled = true

	for item in _hidden:
		if is_instance_valid(item):
			item.visible = true

	_hidden.clear()


func _on_node_added(node: Node) -> void:
	if not get_parent().is_ancestor_of(node):
		return

	if node is CanvasLayer:
		_hide(node as CanvasLayer)
	elif node is TrajectoryComputer:
		_hide_trajectory(node as TrajectoryComputer)


func _hide(layer: CanvasLayer) -> void:
	if layer.layer < 0 or not layer.visible:
		return

	if layer is ShipMenu or layer.is_in_group(SCREEN_FX_GROUP):
		return

	layer.visible = false
	_hidden.append(layer)


# Hidden, not stopped: a hidden Node2D skips _draw() but still runs _physics_process().
func _hide_trajectory(trajectory: TrajectoryComputer) -> void:
	if not trajectory.visible:
		return

	trajectory.visible = false
	_hidden.append(trajectory)

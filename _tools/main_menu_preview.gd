extends Node

# Dev tool: renders the three main menu background proposals with a draft of the menu over them,
# saves "Claude outputs/main_menu_<a|b|d>.png", then quits. Run this scene on its own.
# A: a Bucket mining live in a belt field. B: Union Ring Four, the station. D: still key art.
# Reads the save for the Continue line, changes nothing in it.

const SHOT_SIZE := Vector2i(1600, 900)
const OUT_PATH: String = "res://Claude outputs/main_menu_%s.png"
const SKY_SCENE: PackedScene = preload("res://Background/sky_background.tscn")
const HUB_SCENE: PackedScene = preload("res://Hub/hub.tscn")
const ROCK_SCENE: PackedScene = preload("res://Asteroids/asteroid.tscn")
const BUCKET_PATH: String = "res://Ship/Hulls/bucket.tscn"
const BACKDROP_PATH: String = "res://UI/DropLoader/Backdrop/"
const BACKGROUND := Color(0.02, 0.024, 0.043)
const MENU_WIDTH: float = 300.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_window().size = SHOT_SIZE

	for _i in 10:
		await get_tree().process_frame

	await _shoot("a", _build_mining)
	await _shoot("b", _build_station)
	await _shoot("d", _build_key_art)

	get_tree().quit()


func _shoot(shot_name: String, build: Callable) -> void:
	var holder := Node.new()
	add_child(holder)
	await build.call(holder)
	_add_menu(holder)

	for _i in 20:
		await get_tree().process_frame

	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(OUT_PATH % shot_name)
	print("main_menu_preview: saved ", shot_name)

	holder.queue_free()

	for _i in 4:
		await get_tree().process_frame


# --- A: live mining


func _build_mining(holder: Node) -> void:
	holder.add_child(SKY_SCENE.instantiate())

	var camera := Camera2D.new()
	holder.add_child(camera)
	camera.make_current()

	var layer := CanvasLayer.new() # Out of the sky camera's transform
	holder.add_child(layer)
	var demo := MenuDemo.new()
	demo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(demo)

	var loadout := ShipLoadout.from_hull_scene(&"bucket", load(BUCKET_PATH))
	demo.play(loadout, ModuleCatalog.Kind.HARDPOINT, 0, HardpointWeapon.Type.DRILL)
	await get_tree().create_timer(5.0).timeout


class MenuDemo extends ModuleDemo:
	const ZOOM: float = 1.35
	const SHIP_ON_SCREEN := Vector2(0.55, 0.5) # Share of the view
	const DECOR: Array[Dictionary] = [
		{ "at": Vector2(-380.0, -170.0), "r": 12, "seed": 21, "ore": false },
		{ "at": Vector2(-250.0, 200.0), "r": 16, "seed": 4, "ore": false },
		{ "at": Vector2(330.0, -200.0), "r": 10, "seed": 9, "ore": true },
		{ "at": Vector2(320.0, 215.0), "r": 20, "seed": 3, "ore": false },
		{ "at": Vector2(-540.0, 40.0), "r": 8, "seed": 12, "ore": false },
		{ "at": Vector2(120.0, -250.0), "r": 6, "seed": 30, "ore": false },
		{ "at": Vector2(40.0, 240.0), "r": 7, "seed": 41, "ore": false },
	]

	var _anchor := Vector2.ZERO


	func _show_cue(_text: String) -> void:
		pass


	func _restart() -> void:
		super._restart()

		if _director == null or ship == null:
			return

		_anchor = ship.global_position

		for spec in DECOR:
			_director.spawn_rock(spec.at, spec.r, spec.seed, spec.ore)


	func _process(_delta: float) -> void:
		if ship == null or not is_instance_valid(ship):
			return

		_viewport.canvas_transform = Transform2D(0.0, Vector2(ZOOM, ZOOM), 0.0, size * SHIP_ON_SCREEN - _anchor * ZOOM)


# --- B: the station


func _build_station(holder: Node) -> void:
	var hub: Control = HUB_SCENE.instantiate()
	holder.add_child(hub)

	for _i in 3:
		await get_tree().process_frame

	hub.header.visible = false
	hub.areas.visible = false
	hub.callouts.visible = false
	hub.highlights.visible = false
	hub.panels.visible = false

	var view := get_viewport().get_visible_rect().size
	var stage_scale: float = hub.stage.scale.x * 0.92
	hub.stage.scale = Vector2(stage_scale, stage_scale)
	hub.stage.position = Vector2(view.x * 0.63 - 640.0 * stage_scale, view.y * 0.5 - 360.0 * stage_scale)


# --- D: key art


func _build_key_art(holder: Node) -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.add_child(root)

	var background := ColorRect.new()
	background.color = BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(background)

	for file in ["nebula.png", "stars_far.png", "belt_haze.png"]:
		var layer := TextureRect.new()
		layer.texture = load(BACKDROP_PATH + file) as Texture2D
		layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		root.add_child(layer)

	# Far: the mothership crossing, small and hazed
	var far := _add_world(root, Color(0.5, 0.53, 0.66))
	var train := Node2D.new()
	train.rotation = -0.22
	far.add_child(train)
	var ship := load(BUCKET_PATH).instantiate() as RigidBody2D
	ship.freeze = true
	ship.process_mode = Node.PROCESS_MODE_DISABLED
	var model := Mothership.new()
	model.ship = ship
	model.build()
	model.slot_light = MothershipArt.LIGHT_GREEN
	var art := MothershipArt.new()
	art.model = model
	train.add_child(art)
	var lights := MothershipLights.new()
	lights.model = model
	train.add_child(lights)
	_add_camera(far, Vector2(-2300.0, 1500.0), 0.14)

	# Middle: a few rocks, darker
	var middle := _add_world(root, Color(0.5, 0.52, 0.6))
	var middle_rocks: Array[Dictionary] = [
		{ "at": Vector2(-120.0, -260.0), "r": 22, "seed": 5 },
		{ "at": Vector2(520.0, 300.0), "r": 30, "seed": 14 },
		{ "at": Vector2(160.0, 330.0), "r": 10, "seed": 8 },
		{ "at": Vector2(700.0, -280.0), "r": 14, "seed": 27 },
	]

	for spec in middle_rocks:
		_add_rock(middle, spec.at, spec.r, spec.seed, false)

	_add_camera(middle, Vector2(220.0, 0.0), 0.75)

	# Near: the Bucket at work on a big ore-bearing rock
	var near := _add_world(root, Color.WHITE)
	_add_rock(near, Vector2(210.0, 40.0), 42, 7, true)
	_add_rock(near, Vector2(-150.0, -140.0), 5, 33, false)
	_add_rock(near, Vector2(-40.0, 170.0), 4, 18, false)
	var bucket := load(BUCKET_PATH).instantiate() as RigidBody2D
	ShipLoadout.from_hull_scene(&"bucket", load(BUCKET_PATH)).apply(bucket)
	bucket.freeze = true
	bucket.process_mode = Node.PROCESS_MODE_DISABLED
	bucket.position = Vector2(-60.0, 20.0)
	bucket.rotation = 0.08
	var bucket_camera := bucket.get_node_or_null(^"Camera2D") as Camera2D

	if bucket_camera != null:
		bucket_camera.enabled = false

	near.add_child(bucket)
	_add_camera(near, Vector2(-40.0, 10.0), 1.7)

	for _i in 4:
		await get_tree().process_frame


func _add_world(parent: Control, tint: Color) -> SubViewport:
	var holder := SubViewportContainer.new()
	holder.stretch = true
	holder.modulate = tint
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(holder)

	var viewport := SubViewport.new()
	viewport.transparent_bg = true
	viewport.disable_3d = true
	holder.add_child(viewport)
	return viewport


func _add_camera(viewport: SubViewport, at: Vector2, zoom: float) -> void:
	var camera := Camera2D.new()
	camera.position = at
	camera.zoom = Vector2(zoom, zoom)
	viewport.add_child(camera)
	camera.make_current()


func _add_rock(viewport: SubViewport, at: Vector2, radius_in_cells: int, rock_seed: int, has_ore: bool) -> void:
	var rock: Asteroid = ROCK_SCENE.instantiate()
	rock.radius_in_cells = radius_in_cells
	rock.generation_seed = rock_seed
	rock.force_valuable = has_ore
	rock.valuable_chance = 1.0 if has_ore else 0.0
	rock.position = at
	viewport.add_child(rock)
	rock.freeze = true


# --- The menu, drawn the same over every background


func _add_menu(holder: Node) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	holder.add_child(layer)
	var menu := Control.new()
	menu.theme = HubStyle.get_theme()
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(menu)

	var gradient := Gradient.new()
	gradient.set_color(0, Color(0.008, 0.014, 0.012, 0.88))
	gradient.set_color(1, Color(0.008, 0.014, 0.012, 0.0))
	var shade_texture := GradientTexture2D.new()
	shade_texture.gradient = gradient
	shade_texture.fill_from = Vector2(0.35, 0.0)
	shade_texture.fill_to = Vector2(1.0, 0.0)
	var shade := TextureRect.new()
	shade.texture = shade_texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.anchor_bottom = 1.0
	shade.anchor_right = 0.5
	menu.add_child(shade)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override(&"margin_left", 72)
	margin.add_theme_constant_override(&"margin_top", 28)
	margin.add_theme_constant_override(&"margin_bottom", 28)
	menu.add_child(margin)

	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.custom_minimum_size.x = MENU_WIDTH
	column.add_theme_constant_override(&"separation", 6)
	margin.add_child(column)

	column.add_child(_title_line("ASTEROID", HubStyle.TEXT))
	column.add_child(_title_line("GOBBLE", HubStyle.LINE))
	column.add_child(_gap(14.0))

	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 10))
	column.add_child(card)
	var card_column := VBoxContainer.new()
	card_column.add_theme_constant_override(&"separation", 6)
	card.add_child(card_column)
	card_column.add_child(HubStyle.primary("Continue"))
	var details := "%s · %s · run %d" % [GameState.get_hull().display_name, HubStyle.format_credits(GameState.credits), GameState.run_count]
	card_column.add_child(HubStyle.label(details, HubStyle.SMALL_SIZE, HubStyle.MUTED))
	card_column.add_child(HubStyle.caption("LAST PLAYED TODAY 10:12"))

	column.add_child(_gap(2.0))

	for text in ["New game", "Load game", "Settings", "Credits"]:
		column.add_child(_menu_button(HubStyle.button(text)))

	column.add_child(_gap(8.0))
	column.add_child(_menu_button(HubStyle.button("Join the Discord")))
	column.add_child(_menu_button(HubStyle.danger("Quit")))

	var version := HubStyle.caption("V0.4 · PROTOTYPE")
	version.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version.position -= Vector2(20.0, 14.0)
	menu.add_child(version)


func _title_line(text: String, color: Color) -> Label:
	var result := HubStyle.strong(text, 50, color)
	result.add_theme_color_override(&"font_shadow_color", Color.BLACK)
	result.add_theme_constant_override(&"shadow_offset_x", 4)
	result.add_theme_constant_override(&"shadow_offset_y", 4)
	result.add_theme_constant_override(&"line_spacing", -10)
	return result


func _menu_button(button: Button) -> Button:
	button.custom_minimum_size = Vector2(MENU_WIDTH, 32.0)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return button


func _gap(height: float) -> Control:
	var result := Control.new()
	result.custom_minimum_size.y = height
	return result

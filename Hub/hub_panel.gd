class_name HubPanel
extends HubFrame

# Base for the station's screens: the station's window (HubFrame) with a body that scrolls once
# it gets taller than the stage allows.
# Subclasses fill `body` in _build() and update it in refresh().

signal closed

const PANEL_WIDTH: float = HubStyle.NARROW_WIDTH # Subclasses widen it: see HubStyle's widths
const MAIN_BUTTON_WIDTH: float = 220.0 # px, at least, for a panel's main button (make_footer())
const CHROME_HEIGHT: float = 120.0 # px outside the body: caption, title, rule, margins. Tune on screen.

var body: VBoxContainer
var max_body_height: float = 0.0 # px. Past this the body scrolls instead of the panel growing (0: no limit)
# False for a panel with scroll boxes of its own (the mechanic): a scroll box inside another is
# awkward to use. Such a panel must be laid out to fit; if it doesn't, the hub shrinks it (UiFit).
var scrolls_body: bool = true

var _scroll: ScrollContainer


# `title` in capitals, as on the station map: it's shown in title case. `place`: where on the
# station this is, in a small caption over the title ("" for none).
func _init(title: String, place: String = "") -> void:
	super(title, place, true)
	close_requested.connect(close_panel)
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	size = Vector2(PANEL_WIDTH, 0)

	_scroll = HubStyle.scroll()
	content.add_child(_scroll)

	body = VBoxContainer.new()
	body.add_theme_constant_override(&"separation", 10)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(body)
	body.minimum_size_changed.connect(_fit_scroll)


func _ready() -> void:
	_build()
	refresh()


# Called by the hub before the panel is placed. Taller content scrolls past this height.
func set_max_body_height(height: float) -> void:
	max_body_height = height
	_fit_scroll()


# The scroll box is as tall as its content, up to max_body_height (unless the body never scrolls).
func _fit_scroll() -> void:
	var wanted := body.get_combined_minimum_size().y
	var is_capped := scrolls_body and max_body_height > 0.0
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if scrolls_body else ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.y = minf(wanted, max_body_height) if is_capped else wanted


# A card over the body, outside its scroll box: it stays in view when the body scrolls, and stays
# when a panel rebuilds its body (HubGuide's first-visit cards, the undock lesson).
func add_banner(banner: Control) -> void:
	content.add_child(banner)
	content.move_child(banner, _scroll.get_index())


func close_panel() -> void:
	closed.emit()
	queue_free()


func _build() -> void:
	pass


func refresh() -> void:
	pass


# A row at the bottom of a panel: a rule, then a line of text on the left and the panel's main
# button on the right. Returns the text, so the panel can update it.
func add_footer(main_button: Button) -> Label:
	body.add_child(HubStyle.rule())
	var line := make_footer(main_button)
	body.add_child(line)
	return line.get_child(0) as Label


# Where a panel's main button goes: at the bottom right of the panel, or of the column it acts on
# in a panel with columns. A line of text on the left (`text`, or an empty one to fill later),
# the button on the right, at least MAIN_BUTTON_WIDTH wide.
static func make_footer(main_button: Button, text: Label = null) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 16)

	if text == null:
		text = HubStyle.label("", HubStyle.BODY_SIZE, HubStyle.MUTED)

	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line.add_child(text)
	main_button.custom_minimum_size.x = maxf(main_button.custom_minimum_size.x, MAIN_BUTTON_WIDTH)
	main_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(main_button)
	return line

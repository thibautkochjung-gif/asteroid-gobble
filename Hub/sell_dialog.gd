class_name SellDialog
extends Control

# Second step of a sale at the exchange: how much to sell. The row's Sell button opens it; it
# covers the window it's added to (a scrim stops clicks reaching the rows behind) and shows a
# slider from one step to everything held, the amount and what it would pay. "Sell all" and
# "Sell half" sell at once; the main button sells what the slider says. Cancel or Esc closes it.
# The caller passes the amount held, the slider's step, and three callables: amount -> credits
# (quote), amount -> text (describe), amount -> sale (sell). Gem stones are whole: the slider counts
# stones then, with a step of 1.

signal finished # Sold or cancelled. The dialog frees itself right after

const WIDTH: float = 460.0

var _title: String = ""
var _max_amount: float = 0.0
var _step: float = 1.0
var _quote: Callable
var _describe: Callable
var _sell: Callable

var _slider: HSlider
var _amount_label: Label
var _revenue_label: Label
var _sell_button: Button


func setup(title: String, max_amount: float, step: float, quote: Callable, describe: Callable, sell: Callable) -> void:
	_title = title
	_max_amount = max_amount
	_step = step
	_quote = quote
	_describe = describe
	_sell = sell


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var scrim := ColorRect.new()
	scrim.color = HubStyle.SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var box := PanelContainer.new()
	var style := HubStyle.box(HubStyle.PANEL_BG, HubStyle.FRAME, 1, 18)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	style.shadow_size = 12
	box.add_theme_stylebox_override(&"panel", style)
	box.custom_minimum_size = Vector2(WIDTH, 0.0)
	center.add_child(box)

	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 12)
	box.add_child(column)

	column.add_child(HubStyle.strong(_title, HubStyle.HEADING_SIZE))
	column.add_child(HubStyle.caption("Held: %s" % _describe.call(_max_amount)))

	_slider = HSlider.new()
	_slider.min_value = _step
	_slider.max_value = _max_amount
	_slider.step = _step
	_slider.value = _max_amount
	_slider.custom_minimum_size = Vector2(0.0, 24.0)
	_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_slider.value_changed.connect(_on_slider_changed)
	column.add_child(_slider)

	var figures := HBoxContainer.new()
	column.add_child(figures)
	_amount_label = HubStyle.label("", HubStyle.BODY_SIZE)
	_amount_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	figures.add_child(_amount_label)
	_revenue_label = HubStyle.figure("", HubStyle.BODY_SIZE, HubStyle.GOOD)
	figures.add_child(_revenue_label)

	column.add_child(HubStyle.rule())

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override(&"separation", 8)
	column.add_child(buttons)
	var cancel := HubStyle.danger("Cancel")
	cancel.pressed.connect(_close)
	buttons.add_child(cancel)
	var half := HubStyle.button("Sell half")
	half.pressed.connect(_confirm.bind(_get_half()))
	buttons.add_child(half)
	var everything := HubStyle.button("Sell all")
	everything.pressed.connect(_confirm.bind(_max_amount))
	buttons.add_child(everything)
	_sell_button = HubStyle.primary("SELL")
	_sell_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sell_button.pressed.connect(func() -> void: _confirm(_get_amount()))
	buttons.add_child(_sell_button)

	_on_slider_changed(_slider.value)
	_slider.grab_focus.call_deferred()


# Esc cancels the dialog, not the whole window behind it.
func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


# The slider at its end means everything, fractions included (held ore isn't whole units).
func _get_amount() -> float:
	if _slider.value >= _max_amount - _step * 0.5:
		return _max_amount

	return _slider.value


func _get_half() -> float:
	if is_equal_approx(_step, 1.0):
		return maxf(floorf(_max_amount * 0.5), 1.0)

	return _max_amount * 0.5


func _on_slider_changed(_value: float) -> void:
	var amount := _get_amount()
	_amount_label.text = _describe.call(amount)
	var credits: int = _quote.call(amount)
	_revenue_label.text = HubStyle.format_credits(credits)
	_sell_button.text = "SELL · %s" % HubStyle.format_credits(credits)


func _confirm(amount: float) -> void:
	_sell.call(amount)
	_close()


func _close() -> void:
	finished.emit()
	queue_free()

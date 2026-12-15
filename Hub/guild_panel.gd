class_name GuildPanel
extends HubPanel

# Mining guild: the contract board on the left, the player's contracts on the right, and the
# guild rank underneath. Rules in Guild and Contract; money and ore in GameState.

const WIDTH: float = HubStyle.WIDE_WIDTH
const ROMAN: Array[String] = ["I", "II", "III", "IV"]

var _board: VBoxContainer
var _mine: VBoxContainer
var _mine_title: Label
var _rank: VBoxContainer


func _init() -> void:
	super("MINING GUILD", "Guild tower")
	custom_minimum_size = Vector2(WIDTH, 0)
	size = Vector2(WIDTH, 0)


func _build() -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 24)
	body.add_child(columns)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override(&"separation", 8)
	columns.add_child(left)
	var board_title := HBoxContainer.new()
	left.add_child(board_title)
	var board_caption := HubStyle.caption("Contract board")
	board_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_title.add_child(board_caption)
	board_title.add_child(HubStyle.label("new offers after every run", HubStyle.SMALL_SIZE, HubStyle.DIM))
	_board = VBoxContainer.new()
	_board.add_theme_constant_override(&"separation", 8)
	left.add_child(_board)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 8)
	columns.add_child(right)
	_mine_title = HubStyle.caption("")
	right.add_child(_mine_title)
	_mine = VBoxContainer.new()
	_mine.add_theme_constant_override(&"separation", 8)
	right.add_child(_mine)

	var note := HubStyle.label("Deliveries are handed in from your hold when you dock. Other contracts count during one run and pay when you dock; they start over if you don't make it back. Dropping a contract costs nothing.", HubStyle.SMALL_SIZE, HubStyle.DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(note)

	body.add_child(HubStyle.rule())
	_rank = VBoxContainer.new()
	_rank.add_theme_constant_override(&"separation", 6)
	body.add_child(_rank)

	GameState.guild_changed.connect(refresh)
	GameState.credits_changed.connect(refresh)
	GameState.storage_changed.connect(refresh)


func refresh() -> void:
	_clear(_board)
	_clear(_mine)
	_clear(_rank)
	var guild := GameState.guild

	for i in guild.offers.size():
		var offer := guild.offers[i]
		var card := _make_card(offer, false)
		var accept := HubStyle.button(_get_accept_text(offer), HubStyle.COMPACT_BUTTON_SIZE)
		accept.size_flags_horizontal = Control.SIZE_SHRINK_END
		accept.custom_minimum_size.x = 110.0
		accept.disabled = not guild.can_accept(offer)
		accept.pressed.connect(_on_accept.bind(i))
		card.get_child(0).add_child(accept)
		_board.add_child(card)

	if guild.offers.is_empty():
		_board.add_child(HubStyle.label("Nothing left on the board. Come back after your next run.", HubStyle.BODY_SIZE))

	_mine_title.text = "YOUR CONTRACTS · %d/%d · %d COMPLETED" % [guild.active.size(), Guild.MAX_ACTIVE, guild.completed_count]

	for contract in guild.active:
		var card := _make_card(contract, true)
		var buttons := HBoxContainer.new()
		buttons.add_theme_constant_override(&"separation", 8)

		if contract.is_delivery():
			var stored := GameState.get_stored(contract.ore_id)
			var hand_in := HubStyle.button("Hand in from storage · %d u held" % floori(stored), HubStyle.COMPACT_BUTTON_SIZE)
			hand_in.disabled = stored < 1.0 or contract.type == Contract.Type.RUSH_DELIVERY and stored < contract.target - contract.progress
			hand_in.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hand_in.pressed.connect(_on_hand_in.bind(contract))
			buttons.add_child(hand_in)

		var drop := HubStyle.danger("Drop", HubStyle.COMPACT_BUTTON_SIZE)
		drop.custom_minimum_size.x = 90
		drop.pressed.connect(_on_drop.bind(contract))
		buttons.add_child(drop)
		card.get_child(0).add_child(buttons)
		_mine.add_child(card)

	if guild.active.is_empty():
		_mine.add_child(HubStyle.label("None yet. Take one from the board.", HubStyle.BODY_SIZE))

	_build_rank()


func _make_card(contract: Contract, is_mine: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override(&"panel", HubStyle.card())
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 4)
	card.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var title := HubStyle.strong(contract.get_title(), HubStyle.SUBHEAD_SIZE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(HubStyle.figure(HubStyle.format_credits(contract.reward), HubStyle.BODY_SIZE, HubStyle.GOOD))

	var goal := HubStyle.label(contract.get_goal_text(), HubStyle.BODY_SIZE, HubStyle.MUTED)
	goal.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(goal)

	if not contract.get_needs_text().is_empty():
		column.add_child(HubStyle.label(contract.get_needs_text(), HubStyle.SMALL_SIZE, HubStyle.DIM))

	if is_mine and contract.is_delivery():
		column.add_child(HubStyle.label("Handed in: %s" % contract.get_progress_text(), HubStyle.SMALL_SIZE, HubStyle.TEXT))

	if is_mine and contract.runs_left > 0:
		column.add_child(HubStyle.label("Due by the end of your next run", HubStyle.SMALL_SIZE, HubStyle.BAD))

	return card


# The rank goes up on its own with completed contracts: bigger offers, rarer ores asked for.
func _build_rank() -> void:
	var rank := GameState.get_guild_rank()
	_rank.add_child(HubStyle.strong("Guild rank %s" % ROMAN[rank - 1], HubStyle.SUBHEAD_SIZE, HubStyle.ACCENT))

	var next := GameState.get_next_rank()

	if next.is_empty():
		_rank.add_child(HubStyle.label("Top rank: the guild offers you its biggest contracts.", HubStyle.SMALL_SIZE, HubStyle.DIM))
		return

	var text := HubStyle.label("Rank %s after %d completed contracts (you have %d). Higher ranks get bigger contracts." % [ROMAN[next.rank - 1], next.contracts, GameState.guild.completed_count], HubStyle.BODY_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rank.add_child(text)


func _clear(container: Container) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _get_accept_text(offer: Contract) -> String:
	var guild := GameState.guild

	if guild.can_accept(offer):
		return "Take it"

	if guild.active.size() >= Guild.MAX_ACTIVE:
		return "You have %d already" % Guild.MAX_ACTIVE

	return "One field contract at a time"


func _on_accept(offer_index: int) -> void:
	GameState.accept_contract(offer_index)


func _on_drop(contract: Contract) -> void:
	GameState.drop_contract(contract)


func _on_hand_in(contract: Contract) -> void:
	GameState.hand_in_from_storage(contract)

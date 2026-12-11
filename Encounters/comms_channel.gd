class_name CommsChannel
extends Node

# The radio: who's on the channel, what they said, and what the player can answer.
# Encounters open a contact, make it speak (say) and give it replies (set_replies). The
# CommsPanel shows the contact and its replies; the player answers with the number keys.
# Every line also goes to the cockpit terminal (GameState.radio_message), so the Comms tab's radio
# log keeps the whole conversation.
#
# While the panel is open, keys 1-4 answer instead of arming soft points: SoftPoint reads
# takes_number_keys before its own keys.

signal changed # A contact came, left or spoke, or its replies changed
signal hailed(contact: Contact) # A contact spoke

const GROUP: StringName = &"comms_channel"
const MAX_LINES: int = 12 # Kept per contact. The full log is the cockpit's
const RETIRE_LINGER: float = 20.0 # s a finished contact stays on the channel, so its last words show

static var takes_number_keys: bool = false # Set by CommsPanel while it's open


class Reply extends RefCounted:
	var text: String = ""
	var action: Callable
	var is_enabled: bool = true
	var refusal: String = "" # Why it's greyed out ("Not enough credits")


class Contact extends RefCounted:
	var callsign: String = ""
	var body: Node2D # Where the HAIL marker goes. Null: a voice only
	var lines: Array[String] = [] # Oldest first. The player's answers start with "> "
	var replies: Array[Reply] = []
	var is_hostile: bool = false
	var is_unread: bool = false # Spoke since the panel last showed it
	var is_retired: bool = false # Its encounter is over: no marker, no answers, closes soon
	var opened_at: int = 0 # Ticks (ms): the newest contact gets the panel

	func get_center() -> Vector2:
		if body is Asteroid:
			return (body as Asteroid).get_global_center()

		return body.global_position

	func has_body() -> bool:
		return is_instance_valid(body) and body.is_inside_tree()


var contacts: Array[Contact] = []


func _ready() -> void:
	add_to_group(GROUP)


func _exit_tree() -> void:
	takes_number_keys = false


static func find(tree: SceneTree) -> CommsChannel:
	return tree.get_first_node_in_group(GROUP) as CommsChannel


static func make_reply(text: String, action: Callable, is_enabled: bool = true, refusal: String = "") -> Reply:
	var reply := Reply.new()
	reply.text = text
	reply.action = action
	reply.is_enabled = is_enabled
	reply.refusal = refusal
	return reply


func open_contact(callsign: String, body: Node2D) -> Contact:
	var contact := Contact.new()
	contact.callsign = callsign
	contact.body = body
	contact.opened_at = Time.get_ticks_msec()
	contacts.append(contact)
	changed.emit()
	return contact


func close_contact(contact: Contact) -> void:
	if contact == null or not contacts.has(contact):
		return

	contacts.erase(contact)
	changed.emit()


# The encounter is over. The contact stays RETIRE_LINGER s so its last line ("Don't come back.")
# shows on the bar, then closes. Game time: the timer waits while the game is paused.
func retire_contact(contact: Contact) -> void:
	if contact == null or not contacts.has(contact) or contact.is_retired:
		return

	contact.is_retired = true
	contact.is_hostile = false
	contact.replies = [] as Array[Reply]
	changed.emit()
	get_tree().create_timer(RETIRE_LINGER, false).timeout.connect(close_contact.bind(contact))


func say(contact: Contact, text: String) -> void:
	if contact == null:
		return

	_add_line(contact, text)
	contact.is_unread = true
	contact.opened_at = Time.get_ticks_msec()
	GameState.radio_message.emit("%s: %s" % [contact.callsign, text])
	hailed.emit(contact)
	changed.emit()


func set_replies(contact: Contact, replies: Array[Reply]) -> void:
	if contact == null:
		return

	contact.replies = replies
	changed.emit()


func clear_replies(contact: Contact) -> void:
	set_replies(contact, [] as Array[Reply])


# The player picks reply `index` of the contact. Their words go on the log first, then the
# encounter reacts (the action usually makes the contact say something back).
func answer(contact: Contact, index: int) -> void:
	if contact == null or index < 0 or index >= contact.replies.size():
		return

	var reply := contact.replies[index]

	if not reply.is_enabled:
		return

	_add_line(contact, "> " + reply.text)
	GameState.radio_message.emit("You: %s" % reply.text)
	contact.replies = [] as Array[Reply]
	changed.emit()

	if reply.action.is_valid():
		reply.action.call()


# The contact the panel shows: the one that spoke last.
func get_focus() -> Contact:
	var best: Contact = null

	for contact in contacts:
		if best == null or contact.opened_at > best.opened_at:
			best = contact

	return best


func has_unread() -> bool:
	for contact in contacts:
		if contact.is_unread:
			return true

	return false


func _add_line(contact: Contact, text: String) -> void:
	contact.lines.append(text)

	while contact.lines.size() > MAX_LINES:
		contact.lines.remove_at(0)

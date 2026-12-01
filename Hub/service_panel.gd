class_name ServicePanel
extends HubPanel

# The station services that aren't built yet: placeholders with a line of text.
# Every service has its own screen now; this stays for the next ones.

const TEXTS := {}

var _service: StringName


func _init(service: StringName, title: String) -> void:
	super(title)
	_service = service


func _build() -> void:
	var text := HubStyle.label(TEXTS.get(_service, ""), HubStyle.BODY_SIZE)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(text)

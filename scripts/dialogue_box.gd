extends Control
## Reusable Undertale-style dialogue box with a typewriter effect.
## Call start(lines) where lines is an Array of {"speaker": String, "text": String}.

signal finished

const CHAR_DELAY := 0.028

@onready var text_label: Label = $Panel/Text
@onready var speaker_label: Label = $Panel/Speaker
@onready var hint: Label = $Panel/Hint

var is_active: bool = false

var _lines: Array = []
var _index: int = 0
var _typing: bool = false
var _time: float = 0.0
var _cooldown: float = 0.0


func _ready() -> void:
	visible = false
	set_process_input(false)


func start(lines: Array) -> void:
	_lines = lines
	_index = 0
	is_active = true
	visible = true
	_cooldown = 0.12
	_show_line(_lines[_index])
	set_process_input(true)


func _show_line(line: Dictionary) -> void:
	speaker_label.text = line.get("speaker", "")
	speaker_label.visible = speaker_label.text != ""
	text_label.text = line.get("text", "")
	text_label.visible_characters = 0
	_typing = true
	_time = 0.0
	hint.visible = false


func _process(delta: float) -> void:
	_cooldown = maxf(0.0, _cooldown - delta)
	if _typing:
		_time += delta
		var shown := int(_time / CHAR_DELAY)
		text_label.visible_characters = shown
		if shown >= text_label.text.length():
			_typing = false
			hint.visible = true
	hint.modulate.a = 0.4 + 0.6 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 200.0))


func _input(event: InputEvent) -> void:
	if not is_active or _cooldown > 0.0:
		return
	if event.is_action_pressed("confirm"):
		get_viewport().set_input_as_handled()
		advance()


func advance() -> void:
	if _typing:
		text_label.visible_characters = -1
		_typing = false
		hint.visible = true
		return
	_index += 1
	if _index >= _lines.size():
		_close()
	else:
		_show_line(_lines[_index])


func _close() -> void:
	is_active = false
	visible = false
	set_process_input(false)
	finished.emit()
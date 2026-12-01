extends Control
## Title screen: title text with a pulsing "press Z" hint.

signal start_game

@onready var hint: Label = $Center/VBox/Hint

var _ready_to_start: bool = false
var _t: float = 0.0


func _ready() -> void:
	await get_tree().create_timer(0.5).timeout
	_ready_to_start = true


func _process(delta: float) -> void:
	_t += delta
	hint.modulate.a = 0.35 + 0.65 * (0.5 + 0.5 * sin(_t * 4.0))


func _unhandled_input(event: InputEvent) -> void:
	if _ready_to_start and event.is_action_pressed("confirm"):
		hint.visible = false
		get_viewport().set_input_as_handled()
		start_game.emit()
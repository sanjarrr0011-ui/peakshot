extends Control
## Ending screen. Reads the battle result from GameState and shows different
## text for the peaceful, the cruel and the losing outcomes.

signal play_again

@onready var title: Label = $VBox/Title
@onready var body: Label = $VBox/Body
@onready var hint: Label = $Hint

var _can_restart: bool = false


func _ready() -> void:
	var result: String = GameState.get_flag("result", "neutral")
	match result:
		"spared":
			title.text = "МИРНЫЙ ФИНАЛ"
			body.text = "Ты пощадил Слайма.\nОн провожает тебя к выходу из Руин\nс широкой улыбкой.\n\nТы выбрал доброту.\nПуть пацифиста пройден."
		"killed":
			title.text = "ЖЕСТОКИЙ ФИНАЛ"
			body.text = "Ты победил Слайма.\nПыль медленно осела на каменный пол.\nПуть свободен...\n\nНо какой ценой?"
		"dead":
			title.text = "КОНЕЦ ИГРЫ"
			body.text = "Твоя душа разбита.\nСлайм смотрит на тебя\nи грустно вздыхает."
		_:
			title.text = "КОНЕЦ"
			body.text = "Путь завершён."
	await get_tree().create_timer(0.6).timeout
	hint.visible = true
	_can_restart = true


func _unhandled_input(event: InputEvent) -> void:
	if _can_restart and event.is_action_pressed("confirm"):
		get_viewport().set_input_as_handled()
		play_again.emit()
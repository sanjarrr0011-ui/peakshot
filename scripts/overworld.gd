extends Node2D
## The Ruins: a small top-down room with an NPC, a decorative slime and a
## battle trigger. Talking to NPCs uses the shared dialogue box.

signal request_battle

@onready var player = $Player
@onready var dialog = $DialogueBox
@onready var battle_trigger: Area2D = $BattleTrigger
@onready var ghost = $Ghost

var _battle_started: bool = false


func _ready() -> void:
	player.can_move = true
	ghost.lines = [
		{"speaker": "Призрак", "text": "Ой! Ты упал сюда сверху, да? Не бойся."},
		{"speaker": "Призрак", "text": "Я Призрак. Живу в Руинах очень давно."},
		{"speaker": "Призрак", "text": "Держи Монстр-конфету - она лечит 10 HP."},
		{"speaker": "Призрак", "text": "Стрелки - идти. Z - говорить и подтверждать."},
		{"speaker": "Призрак", "text": "Дальше на востоке сидит Слайм. Он не злой, просто одинокий."},
		{"speaker": "Призрак", "text": "Совет: в бою выбери ДЕЙСТВИЕ и похвали его."},
		{"speaker": "Призрак", "text": "Тогда ты сможешь его ПОЩАДИТЬ. Удачи!"},
	]
	dialog.finished.connect(_on_dialog_finished)
	battle_trigger.body_entered.connect(_on_trigger_entered)


func _unhandled_input(event: InputEvent) -> void:
	if dialog.is_active:
		return
	if event.is_action_pressed("confirm"):
		var npc = _nearby_npc()
		if npc != null:
			player.can_move = false
			dialog.start(npc.get_lines())


func _nearby_npc() -> Node:
	for n in get_tree().get_nodes_in_group("npc"):
		if n.player_nearby:
			return n
	return null


func _on_dialog_finished() -> void:
	player.can_move = true


func _on_trigger_entered(body: Node2D) -> void:
	if body != player or _battle_started:
		return
	_battle_started = true
	player.can_move = false
	dialog.finished.connect(_launch_battle, CONNECT_ONE_SHOT)
	dialog.start([
		{"speaker": "", "text": "* Слайм преграждает путь!"},
	])


func _launch_battle() -> void:
	request_battle.emit()
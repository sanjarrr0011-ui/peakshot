extends Node
## Root controller: swaps between the Title, Overworld, Battle and Ending scenes.

const TITLE_SCENE := preload("res://scenes/TitleScreen.tscn")
const OVERWORLD_SCENE := preload("res://scenes/Overworld.tscn")
const BATTLE_SCENE := preload("res://scenes/Battle.tscn")
const ENDING_SCENE := preload("res://scenes/EndingScreen.tscn")

var _current: Node = null


func _ready() -> void:
	_show_title()


func _swap(scene: PackedScene) -> Node:
	if is_instance_valid(_current):
		_current.queue_free()
	_current = scene.instantiate()
	add_child(_current)
	return _current


func _show_title() -> void:
	var t: Node = _swap(TITLE_SCENE)
	t.connect("start_game", _show_overworld)


func _show_overworld() -> void:
	var ow: Node = _swap(OVERWORLD_SCENE)
	ow.connect("request_battle", _show_battle)


func _show_battle() -> void:
	var b: Node = _swap(BATTLE_SCENE)
	b.connect("battle_finished", _show_ending)


func _show_ending(result: String) -> void:
	GameState.set_flag("result", result)
	var e: Node = _swap(ENDING_SCENE)
	e.connect("play_again", _show_title)
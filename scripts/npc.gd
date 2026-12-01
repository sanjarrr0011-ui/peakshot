extends Area2D
## Overworld NPC. Tracks whether the player is in range and exposes its dialogue.

var player_nearby: bool = false
## Array of {"speaker": String, "text": String}
var lines: Array = []


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func get_lines() -> Array:
	return lines


func _on_body_entered(body: Node2D) -> void:
	if body is CharacterBody2D:
		player_nearby = true


func _on_body_exited(body: Node2D) -> void:
	if body is CharacterBody2D:
		player_nearby = false
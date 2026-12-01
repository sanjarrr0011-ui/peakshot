extends CharacterBody2D
## Top-down overworld player: four-way movement with the arrow keys.

const SPEED := 95.0

var can_move: bool = true

@onready var sprite: Sprite2D = $Sprite


func _physics_process(_delta: float) -> void:
	if not can_move:
		velocity = Vector2.ZERO
		move_and_slide()
		return

	var dir := Vector2.ZERO
	if Input.is_action_pressed("ui_left"):
		dir.x -= 1.0
	if Input.is_action_pressed("ui_right"):
		dir.x += 1.0
	if Input.is_action_pressed("ui_up"):
		dir.y -= 1.0
	if Input.is_action_pressed("ui_down"):
		dir.y += 1.0
	dir = dir.normalized()

	velocity = dir * SPEED
	move_and_slide()

	if dir.x != 0.0:
		sprite.flip_h = dir.x < 0.0
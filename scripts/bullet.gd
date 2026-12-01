extends Node2D
## A single projectile fired during the enemy's turn. Moves in a straight line
## and draws itself as a small white ball.

var velocity: Vector2 = Vector2.ZERO
var radius: float = 4.0
var lifespan: float = 8.0


func _process(delta: float) -> void:
	position += velocity * delta
	lifespan -= delta
	if lifespan <= 0.0:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, Color(1, 1, 1, 1))
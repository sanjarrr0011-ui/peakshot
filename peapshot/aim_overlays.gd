extends RefCounted
class_name AimOverlays

## Build distinct non-sniper aiming reticles, attached above the normal HUD.
static func build_pistol(root: Control) -> Control:
	var aim := _new_layer(root, "PistolAim")
	aim.draw.connect(func() -> void:
		var center := aim.size * 0.5
		var white := Color(0.95, 0.98, 1.0, 0.98)
		var shadow := Color(0.02, 0.03, 0.04, 0.95)
		# Small iron-sight / red-dot style: outer ring with a precise center dot.
		aim.draw_arc(center, 13.0, 0.0, TAU, 32, shadow, 4.0, true)
		aim.draw_arc(center, 13.0, 0.0, TAU, 32, white, 1.6, true)
		aim.draw_circle(center, 2.6, shadow)
		aim.draw_circle(center, 1.4, Color(1.0, 0.22, 0.16, 1.0))
	)
	return aim


static func build_smg(root: Control) -> Control:
	var aim := _new_layer(root, "SMGAim")
	aim.draw.connect(func() -> void:
		var center := aim.size * 0.5
		var shadow := Color(0.015, 0.02, 0.025, 0.95)
		var color := Color(0.25, 0.95, 0.85, 1.0)
		# Compact open reflex chevron with four separated ticks; not a sniper cross.
		var points := PackedVector2Array([
			center + Vector2(0.0, -11.0), center + Vector2(8.0, -3.0),
			center + Vector2(5.0, 1.0), center + Vector2(0.0, -3.0),
			center + Vector2(-5.0, 1.0), center + Vector2(-8.0, -3.0),
			center + Vector2(0.0, -11.0)
		])
		aim.draw_polyline(points, shadow, 4.0, true)
		aim.draw_polyline(points, color, 1.7, true)
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			aim.draw_line(center + direction * 12.0, center + direction * 18.0, shadow, 4.0, true)
			aim.draw_line(center + direction * 12.0, center + direction * 18.0, color, 1.5, true)
	)
	return aim


static func build_shotgun(root: Control) -> Control:
	var aim := _new_layer(root, "ShotgunAim")
	aim.draw.connect(func() -> void:
		var center := aim.size * 0.5
		var outer := Color(0.02, 0.025, 0.03, 0.95)
		var inner := Color(1.0, 0.78, 0.24, 0.98)
		# Wide, four-corner spread indicator for a close-range pellet weapon.
		for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var start := center + direction * 14.0 + direction.orthogonal() * 9.0
			var finish := center + direction * 23.0 + direction.orthogonal() * 14.0
			aim.draw_line(start, finish, outer, 4.0, true)
			aim.draw_line(start, finish, inner, 1.7, true)
			aim.draw_circle(center, 2.0, inner)
	)
	return aim


static func _new_layer(root: Control, node_name: String) -> Control:
	var aim := Control.new()
	aim.name = node_name
	aim.set_anchors_preset(Control.PRESET_FULL_RECT)
	aim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	aim.visible = false
	root.add_child(aim)
	return aim

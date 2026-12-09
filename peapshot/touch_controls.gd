extends Control
## On-screen controls for touch screens (iPad / phones in the browser build).
## Bottom-left: a fixed D-pad / stick to walk (arrows, diagonals work).
## Right half (anywhere that is not a button): drag to look.
## Buttons: FIRE (hold), JUMP, DUCK (toggle), R, AIM, E (bomb), WEAPON (next gun),
## NADE (grenades), BUY, slots 1-4 and pause. The player reads this state.

static var _instance: Control

const PAD_R := 105.0              # D-pad radius
const DEADZONE := 0.18
const LOOK_GAIN := 0.8            # look speed (on top of the sensitivity setting): half a screen ≈ 115°
const LOOK_SPIKE := 160.0         # ignore single drags longer than this (touch glitches)

var move := Vector2.ZERO          # x right, y forward (-1..1)
var fire_held := false
var crouch_on := false
var use_held := false
var _look := Vector2.ZERO
var _just := {}                   # button name -> pressed this frame
var _pad_touch := -1
var _pad_center := Vector2.ZERO
var _pad_finger := Vector2.ZERO
var _look_touch := -1
var _look_last := Vector2.ZERO
var _held := {}                   # touch index -> button name
var _buttons := {}                # name -> [center, radius, label]
var _last_screen := Vector2.ZERO


## True when this device has a touch screen (the controls are only shown then).
static func wanted() -> bool:
	if OS.get_cmdline_user_args().has("--touch"):
		return true
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		if q != null and str(q).contains("touch"):
			return true
	return DisplayServer.is_touchscreen_available()


static func active() -> Control:
	return _instance if is_instance_valid(_instance) and _instance.visible else null


func _ready() -> void:
	_instance = self
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_layout)
	_layout()


func _screen() -> Vector2:
	return size if size.x > 10.0 else get_viewport_rect().size


func _layout() -> void:
	var s := _screen()
	_pad_center = Vector2(170, s.y - 165)
	_buttons = {
		"fire": [Vector2(s.x - 150, s.y - 205), 78.0, "FIRE"],
		"jump": [Vector2(s.x - 325, s.y - 95), 46.0, "JUMP"],
		"crouch": [Vector2(s.x - 55, s.y - 365), 40.0, "DUCK"],
		"reload": [Vector2(s.x - 170, s.y - 385), 36.0, "R"],
		"scope": [Vector2(s.x - 315, s.y - 255), 38.0, "AIM"],
		"use": [Vector2(s.x - 455, s.y - 105), 36.0, "E"],
		"weapon": [Vector2(s.x - 300, s.y - 410), 44.0, "GUN"],
		"nade": [Vector2(s.x - 440, s.y - 280), 36.0, "NADE"],
		"buy": [Vector2(60, 250), 34.0, "BUY"],
		"pause": [Vector2(s.x * 0.5, 34), 26.0, "II"],
		"slot1": [Vector2(s.x - 250, 104), 26.0, "1"],
		"slot2": [Vector2(s.x - 190, 104), 26.0, "2"],
		"slot3": [Vector2(s.x - 130, 104), 26.0, "3"],
		"slot4": [Vector2(s.x - 70, 104), 26.0, "4"],
	}
	queue_redraw()


## Look movement since the last call (screen pixels, like mouse motion).
func take_look() -> Vector2:
	var l := _look
	_look = Vector2.ZERO
	return l * LOOK_GAIN


func just(name: String) -> bool:
	return _just.get(name, false)


func _process(_delta: float) -> void:
	if _screen() != _last_screen:
		_last_screen = _screen()
		_layout()
	queue_redraw()


func _physics_process(_delta: float) -> void:
	# "Just pressed" lasts one physics frame, so the player never misses a tap.
	_just.clear()


func _button_at(p: Vector2) -> String:
	for n: String in _buttons:
		var b: Array = _buttons[n]
		if p.distance_to(b[0]) <= float(b[1]) + 10.0:
			return n
	return ""


func _set_pad(finger: Vector2) -> void:
	_pad_finger = finger
	var off := (finger - _pad_center) / PAD_R
	if off.length() > 1.0:
		off = off.normalized()
	if off.length() < DEADZONE:
		move = Vector2.ZERO
	else:
		move = Vector2(off.x, -off.y)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			var b := _button_at(t.position)
			if b != "":
				_held[t.index] = b
				_just[b] = true
				match b:
					"fire": fire_held = true
					"use": use_held = true
					"crouch": crouch_on = not crouch_on
			elif _pad_touch < 0 and (t.position.distance_to(_pad_center) < PAD_R * 1.5
					or (t.position.x < _screen().x * 0.35 and t.position.y > _screen().y * 0.45)):
				_pad_touch = t.index
				_set_pad(t.position)
			elif _look_touch < 0:
				_look_touch = t.index
				_look_last = t.position
		else:
			if _held.has(t.index):
				match _held[t.index]:
					"fire": fire_held = false
					"use": use_held = false
				_held.erase(t.index)
			if t.index == _pad_touch:
				_pad_touch = -1
				move = Vector2.ZERO
			if t.index == _look_touch:
				_look_touch = -1
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _pad_touch:
			_set_pad(d.position)
		elif d.index == _look_touch:
			# Use our own delta from the finger position: the browser's "relative"
			# value can jump when several fingers are down, which made the view jerk.
			var delta := d.position - _look_last
			_look_last = d.position
			if delta.length() < LOOK_SPIKE:
				_look += delta
		get_viewport().set_input_as_handled()


func _weapon_label() -> String:
	var root := get_tree().current_scene
	if root != null and root.get("player") != null and is_instance_valid(root.player):
		return str(root.player.weapon_name())
	return ""


func _draw() -> void:
	var font := ThemeDB.fallback_font
	# D-pad: ring, four arrows, and the thumb.
	draw_circle(_pad_center, PAD_R, Color(0.05, 0.08, 0.12, 0.35))
	draw_arc(_pad_center, PAD_R, 0.0, TAU, 48, Color(1, 1, 1, 0.55), 2.5)
	for dir: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var lit := move.length() > 0.0 and Vector2(move.x, -move.y).normalized().dot(dir) > 0.6
		var tip := _pad_center + dir * (PAD_R - 14.0)
		var side := Vector2(-dir.y, dir.x) * 16.0
		var base := tip - dir * 26.0
		draw_colored_polygon(PackedVector2Array([tip, base + side, base - side]),
			Color(1, 1, 1, 0.95 if lit else 0.5))
	var thumb := _pad_center + Vector2(move.x, -move.y) * PAD_R * 0.75 if _pad_touch >= 0 else _pad_center
	draw_circle(thumb, 30.0, Color(1, 1, 1, 0.45 if _pad_touch >= 0 else 0.2))
	# Buttons.
	for n: String in _buttons:
		var b: Array = _buttons[n]
		var on := _held.values().has(n) or (n == "crouch" and crouch_on)
		var c: Vector2 = b[0]
		var r: float = b[1]
		var col := Color(1.0, 0.3, 0.25) if n == "fire" else (Color(0.95, 0.6, 0.15) if n == "weapon" or n == "nade" else Color(0.15, 0.6, 0.85))
		draw_circle(c, r, Color(col.r, col.g, col.b, 0.78 if on else 0.45))
		draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.85), 2.5)
		var label: String = b[2]
		var fs := 22 if r > 50.0 else 16
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-w * 0.5, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 1.0))
	# Current gun under the WEAPON button.
	var wb: Array = _buttons.get("weapon", [])
	if not wb.is_empty():
		var wl := _weapon_label()
		var ww := font.get_string_size(wl, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_string(font, (wb[0] as Vector2) + Vector2(-ww * 0.5, float(wb[1]) + 18.0), wl, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 0.85, 0.5))

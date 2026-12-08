extends Control
## On-screen controls for touch screens (iPad / phones in the browser build).
## Left half: a floating joystick to walk. Right half: drag to look.
## Buttons: FIRE (hold), JUMP, CROUCH (toggle), RELOAD, SCOPE, E (bomb), BUY,
## slots 1-4 and pause. The player reads the state through TouchControls.state().

static var _instance: Control

const STICK_R := 80.0
const LOOK_GAIN := 1.5

var move := Vector2.ZERO          # joystick, x right, y forward (-1..1)
var fire_held := false
var crouch_on := false
var use_held := false
var _look := Vector2.ZERO
var _just := {}                   # button name -> pressed this frame
var _stick_touch := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _look_touch := -1
var _held := {}                   # touch index -> button name
var _buttons := {}                # name -> [center, radius, label]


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
	_buttons = {
		"fire": [Vector2(s.x - 150, s.y - 235), 72.0, "FIRE"],
		"jump": [Vector2(s.x - 315, s.y - 130), 44.0, "JUMP"],
		"crouch": [Vector2(s.x - 62, s.y - 390), 40.0, "DUCK"],
		"reload": [Vector2(s.x - 175, s.y - 400), 36.0, "R"],
		"scope": [Vector2(s.x - 300, s.y - 295), 36.0, "AIM"],
		"use": [Vector2(s.x - 440, s.y - 170), 36.0, "E"],
		"buy": [Vector2(60, 250), 34.0, "BUY"],
		"pause": [Vector2(s.x * 0.5, 34), 26.0, "II"],
		"slot1": [Vector2(s.x - 250, 104), 26.0, "1"],
		"slot2": [Vector2(s.x - 190, 104), 26.0, "2"],
		"slot3": [Vector2(s.x - 130, 104), 26.0, "3"],
		"slot4": [Vector2(s.x - 70, 104), 26.0, "4"],
	}

	queue_redraw()


## Look movement since the last call (in screen pixels, like mouse motion).
func take_look() -> Vector2:
	var l := _look
	_look = Vector2.ZERO
	return l * LOOK_GAIN


func just(name: String) -> bool:
	return _just.get(name, false)


var _last_screen := Vector2.ZERO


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
			elif t.position.x < _screen().x * 0.45 and _stick_touch < 0:
				_stick_touch = t.index
				_stick_origin = t.position
				_stick_pos = t.position
			elif _look_touch < 0:
				_look_touch = t.index
		else:
			if _held.has(t.index):
				match _held[t.index]:
					"fire": fire_held = false
					"use": use_held = false
				_held.erase(t.index)
			if t.index == _stick_touch:
				_stick_touch = -1
				move = Vector2.ZERO
			if t.index == _look_touch:
				_look_touch = -1
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _stick_touch:
			var off := (d.position - _stick_origin).limit_length(STICK_R)
			_stick_pos = _stick_origin + off
			move = Vector2(off.x, -off.y) / STICK_R
		elif d.index == _look_touch:
			_look += d.relative
		get_viewport().set_input_as_handled()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for n: String in _buttons:
		var b: Array = _buttons[n]
		var on := _held.values().has(n) or (n == "crouch" and crouch_on)
		var c: Vector2 = b[0]
		var r: float = b[1]
		var col := Color(1.0, 0.3, 0.25) if n == "fire" else Color(0.15, 0.6, 0.85)
		draw_circle(c, r, Color(col.r, col.g, col.b, 0.75 if on else 0.42))
		draw_arc(c, r, 0.0, TAU, 40, Color(1, 1, 1, 0.85), 2.5)
		var label: String = b[2]
		var fs := 22 if r > 50.0 else 16
		var w := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, c + Vector2(-w * 0.5, fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 1.0))
	if _stick_touch >= 0:
		draw_circle(_stick_origin, STICK_R, Color(1, 1, 1, 0.12))
		draw_arc(_stick_origin, STICK_R, 0.0, TAU, 48, Color(1, 1, 1, 0.4), 2.0)
		draw_circle(_stick_pos, 34.0, Color(1, 1, 1, 0.45))
	else:
		var hint := Vector2(150, _screen().y - 150)
		draw_arc(hint, STICK_R, 0.0, TAU, 48, Color(1, 1, 1, 0.15), 2.0)
		draw_string(font, hint + Vector2(-28, 6), "MOVE", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.3))

extends CanvasLayer

const AimOverlayBuilder = preload("res://peapshot/aim_overlays.gd")
## In-match heads-up display for PeakShot (all modes).
## Guaranteed centered high-visibility CS crosshair with black outlines,
## all 7 weapons clearly displayed in a loadout bar, responsive sniper scope,
## hitmarkers with audio, and 100 HP health bars.

const WEAPONS := [
	{"slot": 1, "name": "PRIMARY", "id": 0},
	{"slot": 2, "name": "PISTOL", "id": 1},
	{"slot": 3, "name": "KNIFE", "id": 2},
	{"slot": 4, "name": "GRENADE", "id": 3},
]
## Buy menu: [label, item id for Actor.buy(), price]. Grouped like CS.
const BUY_GROUPS := [
	["PISTOLS", [["Glock", "2", 200], ["Desert Eagle", "3", 700]]],
	["SMG / HEAVY", [["SMG", "4", 1250], ["Shotgun", "5", 1100]]],
	["RIFLES", [["AK", "7", 2700], ["M4", "8", 3100], ["Scout", "6", 1700], ["AWM", "0", 4750]]],
	["GEAR", [["Kevlar", "kevlar", 650], ["Kevlar + Helmet", "helmet", 1000]]],
	["GRENADES", [["HE grenade", "he", 300], ["Flashbang", "flash", 200], ["Smoke", "smoke", 300]]],
]

var _hp_bar: ProgressBar
var _hp_label: Label
var _enemy_bar: ProgressBar
var _enemy_label: Label
var _ammo_label: Label
var _weapon_label: Label
var _score_label: Label
var _center: Label
var _hint: Label
var _hitmarker: Control
var _nade_label: Label
var touch: Control   # on-screen controls (touch screens only)
var _money_label: Label
var _buy_hint: Label
var _buy_panel: PanelContainer
var _buy_money: Label
var _buy_buttons := {}       # item id -> Button
signal buy_pressed(item: String)
var _blind_rect: ColorRect
var _blind_t := 0.0
var _blind_dur := 1.0
var _blind_s := 0.0
var _hit_kill := false
var _hit_color := Color.WHITE
var _damage_overlay: ColorRect
var _crosshair: Control
var _scope: Control
var _scope_lines: Control
var _pistol_aim: Control
var _smg_aim: Control
var _shotgun_aim: Control
var _sub_label: Label
var _feed: VBoxContainer
var _progress_label: Label
var _progress_bar: ProgressBar
var _objective: Label
var _team_mode := false
var _weapon_slots: Array[PanelContainer] = []
var _weapon_slot_labels: Array[Label] = []

var _active_weapon_idx := 0
var _hitmarker_t := 0.0
var _damage_t := 0.0
var _recoil_bloom := 0.0


func _ready() -> void:
	layer = 1
	_build()


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Red damage overlay
	_damage_overlay = ColorRect.new()
	_damage_overlay.color = Color(0.9, 0.1, 0.1, 0.0)
	_damage_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_damage_overlay)

	# High-visibility centered crosshair
	_build_crosshair(root)

	# Weapon-specific aim overlays: sniper scope, pistol sight, SMG reflex sight.
	_build_scope(root)
	_build_pistol_aim(root)
	_build_smg_aim(root)
	_build_shotgun_aim(root)

	# Enemy HP (top centre)
	_enemy_label = _make_label(root, Vector2(440, 16), Vector2(400, 22), 16, HORIZONTAL_ALIGNMENT_CENTER)
	_enemy_label.text = "ENEMY"
	_enemy_bar = _make_bar(root, Vector2(490, 40), Vector2(300, 14), Color(0.95, 0.3, 0.35))
	_score_label = _make_label(root, Vector2(440, 62), Vector2(400, 34), 24, HORIZONTAL_ALIGNMENT_CENTER)
	_score_label.text = "YOU 0 - 0 BOT"

	# Player HP (bottom left)
	_hp_label = _make_label(root, Vector2(24, 650), Vector2(300, 30), 24, HORIZONTAL_ALIGNMENT_LEFT)
	_hp_label.text = "100 HP"
	_hp_bar = _make_bar(root, Vector2(24, 682), Vector2(260, 18), Color(0.25, 0.90, 0.50))

	# Weapon + ammo (bottom right)
	_weapon_label = _make_label(root, Vector2(956, 642), Vector2(300, 30), 24, HORIZONTAL_ALIGNMENT_RIGHT)
	_nade_label = _make_label(root, Vector2(956, 614), Vector2(300, 24), 15, HORIZONTAL_ALIGNMENT_RIGHT)
	_nade_label.text = "HE 1   FLASH 2   SMOKE 1"
	_money_label = _make_label(root, Vector2(24, 612), Vector2(260, 30), 24, HORIZONTAL_ALIGNMENT_LEFT)
	_money_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.5))
	_buy_hint = _make_label(root, Vector2(240, 150), Vector2(800, 26), 18, HORIZONTAL_ALIGNMENT_CENTER)
	_buy_hint.add_theme_color_override("font_color", Color(0.45, 1.0, 0.5))
	_build_buy_menu(root)
	var TouchScript := load("res://peapshot/touch_controls.gd")
	if TouchScript.wanted():
		touch = TouchScript.new()
		touch.visible = false
		root.add_child(touch)
	# Flashbang white-out, above everything else in the HUD.
	_blind_rect = ColorRect.new()
	_blind_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blind_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blind_rect.color = Color(1, 1, 1, 0)
	_blind_rect.z_index = 100
	root.add_child(_blind_rect)
	_weapon_label.text = "AWM"
	_ammo_label = _make_label(root, Vector2(956, 674), Vector2(300, 36), 30, HORIZONTAL_ALIGNMENT_RIGHT)
	_ammo_label.text = "5 / 25"

	# 7-Weapons Loadout Bar (bottom center)
	_build_weapon_bar(root)

	# Center match text (round won/lost/countdown)
	_center = _make_label(root, Vector2(240, 270), Vector2(800, 110), 64, HORIZONTAL_ALIGNMENT_CENTER)
	_center.text = ""

	# Mode info: timer / side / bomb status under the score.
	_sub_label = _make_label(root, Vector2(390, 96), Vector2(500, 26), 17, HORIZONTAL_ALIGNMENT_CENTER)
	_sub_label.text = ""

	# Kill feed (top right).
	_feed = VBoxContainer.new()
	_feed.position = Vector2(860, 14)
	_feed.size = Vector2(400, 200)
	_feed.add_theme_constant_override("separation", 2)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)

	# Plant / defuse progress (below the crosshair).
	_progress_label = _make_label(root, Vector2(440, 404), Vector2(400, 26), 18, HORIZONTAL_ALIGNMENT_CENTER)
	_progress_bar = _make_bar(root, Vector2(490, 432), Vector2(300, 14), Color(1.0, 0.75, 0.2))
	_progress_label.visible = false
	_progress_bar.visible = false

	# Objective prompt ("[E] PLANT THE BOMB", "YOU HAVE THE BOMB"...).
	_objective = _make_label(root, Vector2(240, 590), Vector2(800, 28), 18, HORIZONTAL_ALIGNMENT_CENTER)
	_objective.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
	_objective.text = ""

	_hint = _make_label(root, Vector2(240, 622), Vector2(800, 22), 13, HORIZONTAL_ALIGNMENT_CENTER)
	_hint.text = "WASD move  •  SHIFT walk  •  CTRL crouch  •  LMB shoot  •  RMB scope  •  1-4 slots  •  B buy  •  R reload  •  Q last weapon"
	_hint.visible = touch == null
	_hint.modulate = Color(1, 1, 1, 0.55)

	# Hitmarker: four diagonal ticks around the crosshair (white hit, gold headshot, red kill).
	_hitmarker = Control.new()
	_hitmarker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hitmarker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hitmarker.visible = false
	_hitmarker.draw.connect(func() -> void:
		var c := _hitmarker.size * 0.5
		var pop := 1.0 + clampf(_hitmarker_t / 0.25, 0.0, 1.0) * 0.35
		var inner := 7.0 * pop
		var outer := (17.0 if _hit_kill else 13.0) * pop
		var w := 3.0 if _hit_kill else 2.0
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n := d.normalized()
			_hitmarker.draw_line(c + n * inner, c + n * outer, Color(0, 0, 0, 0.9 * _hitmarker.modulate.a), w + 2.0)
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n := d.normalized()
			_hitmarker.draw_line(c + n * inner, c + n * outer, _hit_color, w)
	)
	root.add_child(_hitmarker)
	_build_extras(root)


# --- Damage direction, announcements, radar, scoreboard -----------------------

var _dmg_dirs: Array = []          # [angle, time_left]
var _dmg_layer: Control
var _announce: Label
var _announce_t := 0.0
var _radar: Control
var _radar_map: Dictionary = {}
var _radar_me := Vector3.ZERO
var _radar_yaw := 0.0
var _radar_points: Array = []      # [Vector3 pos, Color, String kind]
var _board: Panel
var _board_rows: VBoxContainer
var _board_title: Label

const RADAR_SIZE := 190.0
const RADAR_RANGE := 34.0          # metres from the centre to the edge


func _build_extras(root: Control) -> void:
	# Red arcs around the crosshair pointing at whoever hit you.
	_dmg_layer = Control.new()
	_dmg_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dmg_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dmg_layer.draw.connect(func() -> void:
		var c := _dmg_layer.size * 0.5
		for d: Array in _dmg_dirs:
			var a: float = d[0] - PI * 0.5   # 0 rad (ahead) points up on screen
			var alpha := clampf(float(d[1]) / 1.2, 0.0, 1.0)
			_dmg_layer.draw_arc(c, 120.0, a - 0.38, a + 0.38, 24, Color(0, 0, 0, 0.5 * alpha), 14.0)
			_dmg_layer.draw_arc(c, 120.0, a - 0.36, a + 0.36, 24, Color(1.0, 0.15, 0.12, 0.85 * alpha), 9.0)
			var tip := c + Vector2(cos(a), sin(a)) * 142.0
			var side := Vector2(-sin(a), cos(a)) * 10.0
			_dmg_layer.draw_colored_polygon(PackedVector2Array([tip, c + Vector2(cos(a), sin(a)) * 128.0 + side, c + Vector2(cos(a), sin(a)) * 128.0 - side]), Color(1.0, 0.15, 0.12, 0.9 * alpha))
	)
	root.add_child(_dmg_layer)

	# Multi-kill / ACE announcements.
	_announce = _make_label(root, Vector2(240, 210), Vector2(800, 60), 44, HORIZONTAL_ALIGNMENT_CENTER)
	_announce.text = ""

	# Radar (top left): map plan, team-mates, spotted enemies, bomb and sites.
	_radar = Control.new()
	_radar.position = Vector2(16, 16)
	_radar.size = Vector2(RADAR_SIZE, RADAR_SIZE)
	_radar.clip_contents = true
	_radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar.draw.connect(_draw_radar)
	root.add_child(_radar)

	# Scoreboard (hold TAB).
	_board = Panel.new()
	_board.position = Vector2(190, 90)
	_board.size = Vector2(900, 470)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.03, 0.05, 0.09, 0.9)
	st.border_color = Color(0.25, 0.4, 0.55)
	st.set_border_width_all(1)
	st.set_corner_radius_all(10)
	_board.add_theme_stylebox_override("panel", st)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.visible = false
	root.add_child(_board)
	_board_title = _make_label(_board, Vector2(0, 10), Vector2(900, 40), 26, HORIZONTAL_ALIGNMENT_CENTER)
	_board_rows = VBoxContainer.new()
	_board_rows.position = Vector2(30, 60)
	_board_rows.size = Vector2(840, 400)
	_board_rows.add_theme_constant_override("separation", 2)
	_board_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_child(_board_rows)


func show_damage_dir(angle: float) -> void:
	_dmg_dirs.append([angle, 1.2])
	while _dmg_dirs.size() > 6:
		_dmg_dirs.pop_front()


func announce(text: String, color: Color = Color(1.0, 0.8, 0.25)) -> void:
	_announce.text = text
	_announce.add_theme_color_override("font_color", color)
	_announce_t = 1.8
	_announce.scale = Vector2.ONE
	_announce.pivot_offset = _announce.size * 0.5
	var tw := _announce.create_tween()
	_announce.scale = Vector2(1.4, 1.4)
	tw.tween_property(_announce, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _tick_extras(delta: float) -> void:
	if not _dmg_dirs.is_empty():
		for d: Array in _dmg_dirs:
			d[1] = float(d[1]) - delta
		_dmg_dirs = _dmg_dirs.filter(func(d: Array) -> bool: return float(d[1]) > 0.0)
		_dmg_layer.queue_redraw()
	elif _dmg_layer != null:
		_dmg_layer.queue_redraw()
	if _announce_t > 0.0:
		_announce_t -= delta
		_announce.modulate.a = clampf(_announce_t / 0.5, 0.0, 1.0)
		if _announce_t <= 0.0:
			_announce.text = ""


## Map plan for the radar (boxes of the current map).
func set_radar_map(map: Dictionary) -> void:
	_radar_map = map


## me = player position, yaw = player rotation.y, points = [[pos, color, kind], ...]
func set_radar(me: Vector3, yaw: float, points: Array) -> void:
	_radar_me = me
	_radar_yaw = yaw
	_radar_points = points
	_radar.queue_redraw()


## World -> radar pixels, rotated so "forward" is up.
func _radar_px(p: Vector3) -> Vector2:
	var d := Vector2(p.x - _radar_me.x, p.z - _radar_me.z)
	var r := d.rotated(_radar_yaw)
	return Vector2(RADAR_SIZE, RADAR_SIZE) * 0.5 + r * (RADAR_SIZE * 0.5 / RADAR_RANGE)


func _draw_radar() -> void:
	var sz := Vector2(RADAR_SIZE, RADAR_SIZE)
	_radar.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.01, 0.02, 0.04, 0.94), true)
	if _radar_map.is_empty():
		return
	var bnd := float(_radar_map.get("bounds", 42.0))
	var corners := [Vector3(-bnd, 0, -bnd), Vector3(bnd, 0, -bnd), Vector3(bnd, 0, bnd), Vector3(-bnd, 0, bnd)]
	var floor_pts := PackedVector2Array()
	for c: Vector3 in corners:
		floor_pts.append(_radar_px(c))
	_radar.draw_colored_polygon(floor_pts, Color(0.20, 0.25, 0.32, 1.0))
	for b: Dictionary in _radar_map.get("boxes", []):
		var size3: Vector3 = b["size"]
		var pos3: Vector3 = b["pos"]
		var basis: Basis = b.get("basis", Basis.IDENTITY)
		var ax := basis.x * size3.x * 0.5
		var az := basis.z * size3.z * 0.5
		var pts := PackedVector2Array([_radar_px(pos3 - ax - az), _radar_px(pos3 + ax - az), _radar_px(pos3 + ax + az), _radar_px(pos3 - ax + az)])
		var tall := pos3.y + size3.y * 0.5
		var col := Color(0.95, 0.75, 0.3, 0.7) if b.has("basis") else Color(0.55, 0.62, 0.72, 0.85).darkened(clampf(0.4 - tall * 0.06, 0.0, 0.4))
		_radar.draw_colored_polygon(pts, col)
	var font := ThemeDB.fallback_font
	for p: Array in _radar_points:
		var at := _radar_px(p[0])
		var col: Color = p[1]
		var kind: String = p[2]
		at = at.clamp(Vector2(4, 4), sz - Vector2(4, 4))
		match kind:
			"site_A", "site_B":
				_radar.draw_string(font, at + Vector2(-6, 7), kind.right(1), HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)
			"bomb":
				_radar.draw_rect(Rect2(at - Vector2(4, 4), Vector2(8, 8)), col, true)
			"dead":
				_radar.draw_line(at - Vector2(4, 4), at + Vector2(4, 4), col, 2.0)
				_radar.draw_line(at - Vector2(4, -4), at + Vector2(4, -4), col, 2.0)
			_:
				_radar.draw_circle(at, 4.5, Color(0, 0, 0, 0.8))
				_radar.draw_circle(at, 3.5, col)
	# You: a white arrow pointing up (the radar rotates with you).
	var c := sz * 0.5
	_radar.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -8), c + Vector2(6, 6), c + Vector2(0, 3), c + Vector2(-6, 6)]), Color.WHITE)
	_radar.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.3, 0.5, 0.7, 0.8), false, 2.0)


## rows: [{name, kills, deaths, team, alive, me, extra}], sorted by the caller.
var _radio_panel: PanelContainer
const RADIO := ["Go go go!", "Need backup!", "Enemy spotted there!", "Fall back to me!", "Hold this position!"]


func is_radio_open() -> bool:
	return _radio_panel != null and _radio_panel.visible


func show_radio(on: bool) -> void:
	if _radio_panel == null:
		_radio_panel = PanelContainer.new()
		_radio_panel.position = Vector2(24, 250)
		_radio_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.02, 0.03, 0.06, 0.85)
		st.border_color = Color(0.45, 1.0, 0.5, 0.7)
		st.set_border_width_all(1)
		st.set_corner_radius_all(6)
		st.set_content_margin_all(12)
		_radio_panel.add_theme_stylebox_override("panel", st)
		var l := Label.new()
		var lines := ["RADIO  (Z to close)"]
		for i in RADIO.size():
			lines.append("%d.  %s" % [i + 1, RADIO[i]])
		l.text = "\n".join(lines)
		l.add_theme_font_size_override("font_size", 17)
		l.add_theme_color_override("font_color", Color(0.75, 1.0, 0.8))
		_radio_panel.add_child(l)
		get_child(0).add_child(_radio_panel)
	_radio_panel.visible = on


var _chat_box: VBoxContainer


## Team chat line (bot callouts, MVP...). Lines fade out after a few seconds.
func chat(text: String, color: Color = Color(0.85, 0.95, 1.0)) -> void:
	if _chat_box == null:
		_chat_box = VBoxContainer.new()
		_chat_box.position = Vector2(24, 470)
		_chat_box.size = Vector2(520, 130)
		_chat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chat_box.alignment = BoxContainer.ALIGNMENT_END
		get_child(0).add_child(_chat_box)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	_chat_box.add_child(l)
	while _chat_box.get_child_count() > 5:
		_chat_box.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


var _report_panel: PanelContainer
var _report_label: Label
var _report_t := 0.0


## Damage report / round summary box (left side), hidden after `secs`.
func show_report(text: String, secs: float) -> void:
	if _report_panel == null:
		_report_panel = PanelContainer.new()
		_report_panel.position = Vector2(24, 250)
		_report_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.02, 0.03, 0.06, 0.82)
		st.border_color = Color(1.0, 0.75, 0.3, 0.6)
		st.set_border_width_all(1)
		st.set_corner_radius_all(6)
		st.set_content_margin_all(12)
		_report_panel.add_theme_stylebox_override("panel", st)
		_report_label = Label.new()
		_report_label.add_theme_font_size_override("font_size", 16)
		_report_label.add_theme_color_override("font_color", Color(0.95, 0.93, 0.85))
		_report_panel.add_child(_report_label)
		get_child(0).add_child(_report_panel)
	_report_label.text = text
	_report_panel.reset_size()
	_report_panel.visible = true
	_report_t = secs


func show_scoreboard(on: bool, title: String = "", rows: Array = []) -> void:
	_board.visible = on
	if not on:
		return
	_board_title.text = title
	for c: Node in _board_rows.get_children():
		c.free()
	_board_rows.add_child(_board_line("PLAYER", ["K", "A", "D", "ADR", "HS%", "MVP"], Color(0.6, 0.68, 0.8), false))
	var last_team := -1
	for r: Dictionary in rows:
		if int(r["team"]) != last_team and last_team != -1:
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(0, 10)
			_board_rows.add_child(gap)
		last_team = int(r["team"])
		var col := Color(0.45, 0.8, 1.0) if last_team == 0 else Color(1.0, 0.45, 0.42)
		if not bool(r["alive"]):
			col = col.darkened(0.45)
		var nm := str(r["name"]) + ("   (dead)" if not bool(r["alive"]) else "") + str(r.get("extra", ""))
		var cells := [str(r["kills"]), str(r.get("assists", 0)), str(r["deaths"]), str(r.get("dmg", 0)),
			str(r.get("hs", 0)), "*".repeat(mini(int(r.get("mvp", 0)), 5)) if int(r.get("mvp", 0)) > 0 else ""]
		_board_rows.add_child(_board_line(nm, cells, col, bool(r["me"])))


func _board_line(n: String, cells: Array, col: Color, me: bool) -> Control:
	var row := Panel.new()
	row.custom_minimum_size = Vector2(840, 34)
	var st := StyleBoxFlat.new()
	st.bg_color = Color(1, 1, 1, 0.10) if me else Color(0, 0, 0, 0.0)
	st.set_corner_radius_all(4)
	row.add_theme_stylebox_override("panel", st)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cols := [[n, 20.0, 380.0, HORIZONTAL_ALIGNMENT_LEFT]]
	for i in cells.size():
		cols.append([cells[i], 400.0 + i * 72.0, 70.0, HORIZONTAL_ALIGNMENT_CENTER])
	for c: Array in cols:
		var l := _make_label(row, Vector2(float(c[1]), 2.0), Vector2(float(c[2]), 30.0), 19, c[3])
		l.text = str(c[0])
		l.add_theme_color_override("font_color", col)
	return row


## Dynamically drawn, mathematically centered crosshair with 1px black outline on all bars
func _build_crosshair(root: Control) -> void:
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_crosshair)

	# Custom draw lambda to guarantee it is always in the exact center of any screen
	_crosshair.draw.connect(func() -> void:
		# Snap to whole pixels so the lines stay crisp; the gap shows the real bullet cone.
		var c := (_crosshair.size * 0.5).floor()
		var gap := roundf(3.0 + minf(_spread_px_smooth, 70.0) + _recoil_bloom * 2.0)
		var length := 8.0
		var thick := 2.0
		var ot := thick + 2.0
		var col: Color = Meta.crosshair_color()  # from the settings (default CS neon green)
		if _hitmarker_t > 0.0 and _hit_kill:
			col = Color(1.0, 0.3, 0.3)
		var outline := Color(0.0, 0.0, 0.0, 0.85)
		var dot_sz := 2.0

		# 1. Black outlines (drawn first behind lines)
		_crosshair.draw_rect(Rect2(c.x - (dot_sz + 2.0) * 0.5, c.y - (dot_sz + 2.0) * 0.5, dot_sz + 2.0, dot_sz + 2.0), outline)
		_crosshair.draw_rect(Rect2(c.x - ot * 0.5, c.y - gap - length - 1.0, ot, length + 2.0), outline) # top
		_crosshair.draw_rect(Rect2(c.x - ot * 0.5, c.y + gap - 1.0, ot, length + 2.0), outline) # bottom
		_crosshair.draw_rect(Rect2(c.x - gap - length - 1.0, c.y - ot * 0.5, length + 2.0, ot), outline) # left
		_crosshair.draw_rect(Rect2(c.x + gap - 1.0, c.y - ot * 0.5, length + 2.0, ot), outline) # right

		# 2. Main bright green crosshair
		_crosshair.draw_rect(Rect2(c.x - dot_sz * 0.5, c.y - dot_sz * 0.5, dot_sz, dot_sz), Color(1.0, 1.0, 1.0, 0.95))
		_crosshair.draw_rect(Rect2(c.x - thick * 0.5, c.y - gap - length, thick, length), col)
		_crosshair.draw_rect(Rect2(c.x - thick * 0.5, c.y + gap, thick, length), col)
		_crosshair.draw_rect(Rect2(c.x - gap - length, c.y - thick * 0.5, length, thick), col)
		_crosshair.draw_rect(Rect2(c.x + gap, c.y - thick * 0.5, length, thick), col)
	)


## Loadout bar showing all 7 weapons side by side with current weapon highlighted
func _build_weapon_bar(root: Control) -> void:
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.offset_left = -300
	bar.offset_right = 300
	bar.offset_top = -68
	bar.offset_bottom = -22
	bar.add_theme_constant_override("separation", 6)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar)

	for w in WEAPONS:
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(142, 42)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.10, 0.14, 0.85)
		style.border_width_left = 1
		style.border_width_top = 1
		style.border_width_right = 1
		style.border_width_bottom = 1
		style.border_color = Color(0.25, 0.30, 0.40, 0.6)
		style.corner_radius_top_left = 4
		style.corner_radius_top_right = 4
		style.corner_radius_bottom_left = 4
		style.corner_radius_bottom_right = 4
		slot.add_theme_stylebox_override("panel", style)

		var lbl := Label.new()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
		lbl.text = "[%d] %s" % [w["slot"], w["name"]]
		slot.add_child(lbl)

		bar.add_child(slot)
		_weapon_slots.append(slot)
		_weapon_slot_labels.append(lbl)

	_update_weapon_bar(0)


func _update_weapon_bar(active_id: int) -> void:
	_active_weapon_idx = active_id
	for i in WEAPONS.size():
		var is_active := int(WEAPONS[i]["id"]) == active_id
		var slot: PanelContainer = _weapon_slots[i]
		var lbl: Label = _weapon_slot_labels[i]
		var style := StyleBoxFlat.new()
		style.corner_radius_top_left = 4
		style.corner_radius_top_right = 4
		style.corner_radius_bottom_left = 4
		style.corner_radius_bottom_right = 4

		if is_active:
			style.bg_color = Color(0.12, 0.28, 0.42, 0.95)
			style.border_width_left = 2
			style.border_width_top = 2
			style.border_width_right = 2
			style.border_width_bottom = 2
			style.border_color = Color(0.3, 0.9, 1.0, 1.0)
			lbl.add_theme_color_override("font_color", Color(0.35, 1.0, 0.9))
			lbl.add_theme_font_size_override("font_size", 13)
		else:
			style.bg_color = Color(0.06, 0.08, 0.11, 0.75)
			style.border_width_left = 1
			style.border_width_top = 1
			style.border_width_right = 1
			style.border_width_bottom = 1
			style.border_color = Color(0.20, 0.23, 0.28, 0.5)
			lbl.add_theme_color_override("font_color", Color(0.65, 0.70, 0.78))
			lbl.add_theme_font_size_override("font_size", 12)

		slot.add_theme_stylebox_override("panel", style)


## CS-style sniper scope: dynamic circular aperture with precision black crosshairs
func _build_scope(root: Control) -> void:
	_scope = Control.new()
	_scope.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope.visible = false
	root.add_child(_scope)

	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform float hole : hint_range(0.2, 0.6) = 0.44;
void fragment() {
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, 1.0);
	vec2 c = (UV - vec2(0.5)) * aspect;
	float a = smoothstep(hole, hole + 0.008, length(c));
	COLOR = vec4(0.01, 0.01, 0.02, a);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var vignette := ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.material = mat
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope.add_child(vignette)

	# Dynamic sniper crosshairs drawn at exact screen center
	_scope_lines = Control.new()
	_scope_lines.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scope_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scope_lines.draw.connect(func() -> void:
		var c := _scope_lines.size * 0.5
		var span := 340.0
		var col := Color(0.03, 0.03, 0.03, 0.95)
		# Horizontal and vertical crosshair lines
		_scope_lines.draw_line(Vector2(c.x - span, c.y), Vector2(c.x + span, c.y), col, 2.0)
		_scope_lines.draw_line(Vector2(c.x, c.y - span), Vector2(c.x, c.y + span), col, 2.0)
		# Range mil-dots
		for off: float in [30.0, 60.0, 90.0, 120.0]:
			_scope_lines.draw_line(Vector2(c.x + off, c.y - 7.0), Vector2(c.x + off, c.y + 7.0), col, 2.0)
			_scope_lines.draw_line(Vector2(c.x - off, c.y - 7.0), Vector2(c.x - off, c.y + 7.0), col, 2.0)
			_scope_lines.draw_line(Vector2(c.x - 7.0, c.y + off), Vector2(c.x + 7.0, c.y + off), col, 2.0)
			_scope_lines.draw_line(Vector2(c.x - 7.0, c.y - off), Vector2(c.x + 7.0, c.y - off), col, 2.0)
	)
	_scope.add_child(_scope_lines)


func _build_pistol_aim(_root: Control) -> void:
	_pistol_aim = AimOverlayBuilder.build_pistol(_root)


func _build_smg_aim(_root: Control) -> void:
	_smg_aim = AimOverlayBuilder.build_smg(_root)


func _build_shotgun_aim(_root: Control) -> void:
	_shotgun_aim = AimOverlayBuilder.build_shotgun(_root)


func _make_label(parent: Control, pos: Vector2, size: Vector2, font_size: int, align: HorizontalAlignment) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = size
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _make_bar(parent: Control, pos: Vector2, size: Vector2, color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.position = pos
	bar.size = size
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 100
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.corner_radius_top_left = 3
	fill.corner_radius_top_right = 3
	fill.corner_radius_bottom_left = 3
	fill.corner_radius_bottom_right = 3
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bar.add_theme_stylebox_override("background", bg)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	return bar


func set_zoom(level: int) -> void:
	var weapon_name := _weapon_label.text if _weapon_label != null else "AWM"
	var is_pistol_aim := level > 0 and (weapon_name == "GLOCK" or weapon_name == "DEAGLE")
	var is_smg_aim := level > 0 and weapon_name == "SMG"
	var is_shotgun_aim := level > 0 and weapon_name == "SHOTGUN"
	var is_sniper_aim := level > 0 and not is_pistol_aim and not is_smg_aim and not is_shotgun_aim
	if _scope != null:
		_scope.visible = is_sniper_aim
	if _pistol_aim != null:
		_pistol_aim.visible = is_pistol_aim
	if _smg_aim != null:
		_smg_aim.visible = is_smg_aim
	if _shotgun_aim != null:
		_shotgun_aim.visible = is_shotgun_aim
	if _crosshair != null:
		_crosshair.visible = level == 0


func _process(delta: float) -> void:
	_tick_extras(delta)
	if _report_t > 0.0:
		_report_t -= delta
		if _report_t <= 0.0 and _report_panel != null:
			_report_panel.visible = false
	if _blind_t > 0.0:
		_blind_t = maxf(_blind_t - delta, 0.0)
		# Fully white for most of it, then fades out quickly at the end.
		_blind_rect.color.a = clampf(_blind_t / (_blind_dur * 0.4), 0.0, 1.0) * clampf(_blind_s * 1.1, 0.0, 1.0)
	_spread_px_smooth = lerpf(_spread_px_smooth, _spread_px, clampf(delta * 16.0, 0.0, 1.0))
	if _crosshair != null and _crosshair.visible:
		_recoil_bloom = maxf(_recoil_bloom - delta * 4.0, 0.0)
		_crosshair.queue_redraw()

	if _scope_lines != null and _scope_lines.is_visible_in_tree():
		_scope_lines.queue_redraw()

	if _hitmarker_t > 0.0:
		_hitmarker_t -= delta
		if _hitmarker_t <= 0.0:
			_hitmarker.visible = false
		else:
			_hitmarker.modulate.a = clampf(_hitmarker_t / 0.15, 0.0, 1.0)
			_hitmarker.queue_redraw()

	if _damage_t > 0.0:
		_damage_t -= delta
		_damage_overlay.color.a = clampf(_damage_t / 0.45, 0.0, 1.0) * 0.40


# --- Public API ------------------------------------------------------------

var _armor := 0
var _helmet := false


func set_armor(armor: int, helmet: bool) -> void:
	if armor == _armor and helmet == _helmet:
		return
	_armor = armor
	_helmet = helmet
	set_hp(int(_hp_bar.value), int(_hp_bar.max_value))


func set_hp(hp: int, max_hp: int) -> void:
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_label.text = "%d HP" % hp
	if _armor > 0:
		_hp_label.text += "   ·   %s %d" % ["ARMOR+H" if _helmet else "ARMOR", _armor]
	if hp <= 25:
		_hp_label.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
	else:
		_hp_label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))


var _enemy_title := "ENEMY"


## Shows the rival's name, rank and level above their health bar.
func set_enemy_info(opp: Dictionary) -> void:
	_enemy_title = "%s  ·  %s  LV %d" % [
		str(opp.get("name", "ENEMY")).to_upper(),
		str(opp.get("rank", "")).to_upper(),
		int(opp.get("level", 1)),
	]
	var col: Color = opp.get("color", Color(0.95, 0.3, 0.35))
	_enemy_label.add_theme_color_override("font_color", col)
	_enemy_label.text = _enemy_title


func set_enemy_hp(hp: int, max_hp: int) -> void:
	_enemy_bar.max_value = max_hp
	_enemy_bar.value = hp
	_enemy_label.text = "%s   %d" % [_enemy_title, hp]


func set_weapon(w_name: String, ammo: int, reserve: int, is_melee: bool) -> void:
	_weapon_label.text = w_name
	if is_melee:
		_ammo_label.text = "∞"
	else:
		_ammo_label.text = "%d / %d" % [ammo, reserve]



func trigger_shot_bloom() -> void:
	_recoil_bloom = 1.0


var _spread_px := 0.0
var _spread_px_smooth := 0.0


## Crosshair gap follows the real bullet cone: pixels = tan(spread) / tan(fov / 2) * half-height.
func set_spread(spread_rad: float, fov_deg: float) -> void:
	var half_h := get_viewport().get_visible_rect().size.y * 0.5
	_spread_px = clampf(tan(spread_rad) / tan(deg_to_rad(fov_deg) * 0.5) * half_h, 0.0, 160.0)


func set_score(player_score: int, bot_score: int) -> void:
	_score_label.text = "YOU %d - %d BOT" % [player_score, bot_score]


## Duel shows the rival's health bar; team modes show alive counts instead.
func set_mode(mode_name: String) -> void:
	_team_mode = mode_name != "Duel"
	_enemy_bar.visible = not _team_mode
	_sub_label.text = ""
	_objective.text = ""
	set_progress("", -1.0)
	for c: Node in _feed.get_children():
		c.queue_free()
	if _team_mode:
		_enemy_label.remove_theme_color_override("font_color")
	var extra := "  •  E plant/defuse" if mode_name == "Bomb" else ("  •  E carry hostage" if mode_name == "Hostage" else "")
	_hint.text = "WASD move  •  SHIFT walk  •  CTRL crouch  •  LMB shoot  •  RMB scope  •  1-4 slots  •  B buy  •  R reload" + extra
	_hint.visible = touch == null


func set_score_text(text: String) -> void:
	_score_label.text = text


func set_sub_text(text: String, color: Color = Color(0.95, 0.97, 1.0)) -> void:
	_sub_label.text = text
	_sub_label.add_theme_color_override("font_color", color)


## "BLUE ●●○  vs  ●●● RED" above the score in team modes.
func set_alive(ally_alive: int, ally_total: int, enemy_alive: int, enemy_total: int) -> void:
	if not _team_mode:
		return
	var a := "●".repeat(ally_alive) + "○".repeat(maxi(ally_total - ally_alive, 0))
	var e := "●".repeat(enemy_alive) + "○".repeat(maxi(enemy_total - enemy_alive, 0))
	_enemy_label.text = "BLUE  %s     vs     %s  RED" % [a, e]


var _mouse_hint: Label


## Big prompt shown while the mouse is not captured during a match.
func set_mouse_hint(on: bool) -> void:
	if _mouse_hint == null:
		_mouse_hint = _make_label(get_child(0) as Control, Vector2(240, 460), Vector2(800, 70), 26, HORIZONTAL_ALIGNMENT_CENTER)
		_mouse_hint.text = "CLICK TO PLAY  (MOUSE LOOK)\nESC = PAUSE  ·  ESC ×2 = MAIN MENU"
		_mouse_hint.add_theme_color_override("font_color", Color(0.4, 0.95, 1.0))
	_mouse_hint.visible = on


func set_objective(text: String) -> void:
	_objective.text = text


## value < 0 hides the bar.
func set_progress(text: String, value: float) -> void:
	var on := value >= 0.0
	_progress_label.visible = on
	_progress_bar.visible = on
	if on:
		_progress_label.text = text
		_progress_bar.max_value = 1.0
		_progress_bar.value = clampf(value, 0.0, 1.0)


## Kill feed line: "Killer  [WEAPON]  Victim". good = our team got the kill.
func add_kill(killer: String, victim: String, weapon_name: String, headshot: bool, good: bool, involves_player: bool) -> void:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(400, 22)
	l.text = "%s   [%s%s]   %s" % [killer, weapon_name, " ✦HS" if headshot else "", victim]
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color(0.45, 0.80, 1.0) if good else Color(1.0, 0.45, 0.42))
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 5)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if involves_player:
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.0, 0.0, 0.0, 0.45)
		bg.set_corner_radius_all(3)
		l.add_theme_stylebox_override("normal", bg)
	_feed.add_child(l)
	while _feed.get_child_count() > 5:
		_feed.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func show_center(text: String) -> void:
	_center.text = text


func show_hitmarker(headshot: bool, killed: bool = false) -> void:
	_hitmarker.visible = true
	_hit_kill = killed
	_hitmarker_t = 0.38 if killed else 0.22
	_hit_color = Color(1.0, 0.25, 0.25) if killed else (Color(1.0, 0.85, 0.2) if headshot else Color.WHITE)
	_hitmarker.modulate = Color.WHITE
	_hitmarker.queue_redraw()
	if has_node("/root/Sounds"):
		if headshot:
			Sounds.play("headshot")
		else:
			Sounds.play("hit")


func set_grenades(he: int, flash: int, smoke: int) -> void:
	if _nade_label != null:
		_nade_label.text = "HE %d   FLASH %d   SMOKE %d" % [he, flash, smoke]


## CS slot bar: names of what is in slots 1-4 ("" = empty) and which slot is in hand.
func set_loadout(names: Array, active_slot: int, money: int, show_money: bool) -> void:
	for i in mini(names.size(), _weapon_slot_labels.size()):
		var n: String = names[i]
		_weapon_slot_labels[i].text = "[%d] %s" % [i + 1, n if n != "" else "—"]
	_update_weapon_bar(active_slot)
	if _money_label != null:
		_money_label.text = "$ %d" % money if show_money else ""
	if _buy_money != null:
		_buy_money.text = "$ %d" % money


func set_buy_hint(text: String) -> void:
	if _buy_hint != null:
		_buy_hint.text = text


func is_buy_open() -> bool:
	return _buy_panel != null and _buy_panel.visible


func show_buy_menu(on: bool) -> void:
	if _buy_panel != null:
		_buy_panel.visible = on


## Enables / disables buy buttons. `state` maps item id -> "ok" / "owned" / "money".
func refresh_buy(state: Dictionary) -> void:
	for item: String in _buy_buttons.keys():
		var b: Button = _buy_buttons[item]
		var st: String = state.get(item, "money")
		b.disabled = st != "ok"
		b.modulate = Color(1, 1, 1) if st == "ok" else (Color(0.55, 0.9, 1.0) if st == "owned" else Color(0.6, 0.6, 0.6))


func _build_buy_menu(root: Control) -> void:
	_buy_panel = PanelContainer.new()
	_buy_panel.set_anchors_preset(Control.PRESET_CENTER)
	_buy_panel.offset_left = -330
	_buy_panel.offset_right = 330
	_buy_panel.offset_top = -270
	_buy_panel.offset_bottom = 270
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.09, 0.94)
	st.border_color = Color(0.45, 1.0, 0.5, 0.7)
	st.set_border_width_all(2)
	st.set_corner_radius_all(8)
	st.set_content_margin_all(18)
	_buy_panel.add_theme_stylebox_override("panel", st)
	_buy_panel.visible = false
	_buy_panel.z_index = 50
	root.add_child(_buy_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_buy_panel.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var title := Label.new()
	title.text = "BUY MENU   (B to close)"
	title.add_theme_font_size_override("font_size", 22)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_buy_money = Label.new()
	_buy_money.add_theme_font_size_override("font_size", 22)
	_buy_money.add_theme_color_override("font_color", Color(0.45, 1.0, 0.5))
	head.add_child(_buy_money)
	for g: Array in BUY_GROUPS:
		var cap := Label.new()
		cap.text = str(g[0])
		cap.add_theme_font_size_override("font_size", 13)
		cap.add_theme_color_override("font_color", Color(0.6, 0.68, 0.8))
		col.add_child(cap)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		col.add_child(row)
		for it: Array in g[1]:
			var b := Button.new()
			b.text = "%s\n$%d" % [it[0], it[2]]
			b.custom_minimum_size = Vector2(146, 54)
			b.focus_mode = Control.FOCUS_NONE
			b.add_theme_font_size_override("font_size", 15)
			var item: String = it[1]
			b.pressed.connect(func() -> void: buy_pressed.emit(item))
			row.add_child(b)
			_buy_buttons[item] = b


func flash_blind(duration: float, strength: float) -> void:
	if duration >= _blind_t:
		_blind_t = duration
		_blind_dur = duration
		_blind_s = strength


func flash_damage() -> void:
	_damage_t = 0.45
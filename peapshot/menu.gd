extends CanvasLayer
## PeakShot hub: match setup with live map previews and a rival forecast, a skin
## locker, the player profile with the rank ladder, and the post-match results.

signal start_requested(map_name: String)
signal again_requested
signal menu_requested

const MAPS := ["Bazaar", "Harbor", "Outpost"]
const W := 1280.0
const BG := Color(0.06, 0.08, 0.13, 0.94)
const EDGE := Color(0.18, 0.25, 0.36)
const TEXT := Color(0.90, 0.93, 0.98)
const DIM := Color(0.55, 0.62, 0.74)
const CYAN := Color(0.30, 0.90, 1.00)
const DIFF_COLORS := {
	"Rookie": Color(0.40, 0.85, 0.45),
	"Normal": Color(0.30, 0.90, 1.00),
	"Hard": Color(1.00, 0.65, 0.20),
	"Insane": Color(1.00, 0.30, 0.35),
}

var _root: Control
var _main: Control
var _results: Control
var _pages: Array[Control] = []
var _nav: Array[Button] = []
var _page_index := 0

var _selected_map := "Bazaar"
var _selected_diff := "Normal"
var _skin_preview := 0

var _chip: Control
var _chip_name: Label
var _chip_rank: Label

const MODE_LABELS := {"Duel": "DUEL", "Team DM": "TEAM DM", "Bomb": "BOMB", "Hostage": "HOSTAGE", "Deathmatch": "WARMUP", "Training": "AIM"}
const MODE_COLORS := {
	"Duel": Color(0.30, 0.90, 1.00),
	"Team DM": Color(0.55, 0.65, 1.00),
	"Bomb": Color(1.00, 0.60, 0.20),
	"Deathmatch": Color(0.95, 0.40, 0.80),
	"Hostage": Color(0.45, 0.95, 0.55),
	"Training": Color(0.95, 0.95, 0.45),
}
const MODE_DESC := {
	"Duel": "1v1 against a ranked rival. First to 3 rounds.",
	"Team DM": "5v5: you + 4 bots vs 5 bots. Respawns. First team to 40 kills (5 min).",
	"Bomb": "5v5 rounds with buying. Attack: plant on A or B (hold E). Defend: defuse it (hold E). Sides swap after 6, first to 7.",
	"Deathmatch": "Warm-up: everyone for themselves, instant respawn, any gun free (B). 10 min or first to 30 kills.",
	"Hostage": "5v5 rounds. Attackers carry a hostage (hold E) back to their spawn. Defenders guard them.",
	"Training": "Aim range: targets pop up anywhere, some move. Reaction time, accuracy, kills / min. ESC to quit.",
}

var _map_cards: Dictionary = {}
# --- Online panel ---
var _net_name: LineEdit
var _net_ip: LineEdit
var _net_status: Label
var _net_lobby: Label
var _net_side: Button
var _net_wired := false
var _diff_buttons: Dictionary = {}
var _mode_buttons: Dictionary = {}
var _rival_title: Label
var _map_preview: Control
var _info_name: Label
var _info_desc: Label
var _rival_badge: Control
var _rival_rank: Label
var _rival_odds: Label
var _rival_col := Color.WHITE
var _rival_tier := 0


func _ready() -> void:
	layer = 2
	_selected_diff = Meta.difficulty
	_skin_preview = Meta.skin_index
	_build()
	show_main()


# --- Small UI helpers --------------------------------------------------------

func _make_style(fill: Color, border: Color, radius: int = 10, border_w: int = 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_corner_radius_all(radius)
	return s


func _panel(parent: Control, pos: Vector2, size: Vector2, fill: Color = BG, border: Color = EDGE) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = size
	p.add_theme_stylebox_override("panel", _make_style(fill, border))
	parent.add_child(p)
	return p


func _label(parent: Control, pos: Vector2, size: Vector2, text: String, font_size: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = size
	l.text = text
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("outline_size", 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _style_button(b: Button, base: Color, selected: bool = false) -> void:
	var fill := base.darkened(0.55) if selected else base.darkened(0.78)
	var width := 3 if selected else 1
	var normal := _make_style(fill, base if selected else base.darkened(0.3), 8, width)
	var hover := _make_style(base.darkened(0.45), base, 8, 2)
	var pressed := _make_style(base.darkened(0.30), base.lightened(0.2), 8, 2)
	for st: StyleBoxFlat in [normal, hover, pressed]:
		st.content_margin_left = 10.0
		st.content_margin_right = 10.0
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)


func _button(parent: Control, pos: Vector2, size: Vector2, text: String, font_size: int, color: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.add_theme_font_size_override("font_size", font_size)
	b.focus_mode = Control.FOCUS_NONE
	_style_button(b, color)
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _bar(parent: Control, pos: Vector2, size: Vector2, value: float, color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.position = pos
	bar.size = size
	bar.min_value = 0.0
	bar.max_value = 1.0
	bar.value = value
	bar.show_percentage = false
	bar.add_theme_font_size_override("font_size", 1)
	var fill := _make_style(color, color, 4, 0)
	var bg := _make_style(Color(0, 0, 0, 0.55), EDGE, 4, 1)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", bg)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	return bar


func _clear(node: Control) -> void:
	for child: Node in node.get_children():
		child.queue_free()


func _click_sound(high: bool = false) -> void:
	if has_node("/root/Sounds"):
		Sounds.play("beep_high" if high else "beep_low", 0.05, -6.0)


func _rank_progress(value: int) -> float:
	var ri := Meta.rank_index_for(value)
	var low := float(Meta.RANKS[ri]["elo"])
	if ri >= Meta.RANKS.size() - 1:
		return 1.0
	var high := float(Meta.RANKS[ri + 1]["elo"])
	return clampf((float(value) - low) / (high - low), 0.0, 1.0)


func _next_rank_text(value: int) -> String:
	var ri := Meta.rank_index_for(value)
	if ri >= Meta.RANKS.size() - 1:
		return "MAX RANK"
	return "%d ELO TO %s" % [int(Meta.RANKS[ri + 1]["elo"]) - value, str(Meta.RANKS[ri + 1]["name"]).to_upper()]


# --- Custom drawing ----------------------------------------------------------

func _draw_badge(c: Control, center: Vector2, r: float, col: Color, tier: int) -> void:
	var outer := PackedVector2Array([
		center + Vector2(0, -r), center + Vector2(r * 0.85, 0),
		center + Vector2(0, r), center + Vector2(-r * 0.85, 0)])
	c.draw_colored_polygon(outer, col.darkened(0.65))
	var closed: PackedVector2Array = outer.duplicate()
	closed.append(outer[0])
	c.draw_polyline(closed, col, maxf(2.0, r * 0.09))
	var ir := r * 0.55
	var inner := PackedVector2Array([
		center + Vector2(0, -ir), center + Vector2(ir * 0.85, 0),
		center + Vector2(0, ir), center + Vector2(-ir * 0.85, 0)])
	c.draw_colored_polygon(inner, col)
	if r >= 40.0:
		for i in tier + 1:
			var x := (float(i) - float(tier) * 0.5) * r * 0.24
			c.draw_circle(center + Vector2(x, r * 1.28), r * 0.07, col)


## Top-down plan of a map built from its box list (ramps in amber, spawns marked).
func _draw_minimap(c: Control, map_name: String, labels: bool) -> void:
	var m: Dictionary = MapData.get_map(map_name)
	var bounds: float = float(m.get("bounds", 28.0))
	var s := minf(c.size.x, c.size.y) / (bounds * 2.0 + 2.0)
	var origin := c.size * 0.5
	c.draw_rect(Rect2(Vector2.ZERO, c.size), Color(0.02, 0.03, 0.06, 1.0), true)
	var floor_col: Color = m.get("floor_color", Color(0.4, 0.4, 0.4))
	c.draw_rect(Rect2(origin - Vector2(bounds, bounds) * s, Vector2(bounds, bounds) * 2.0 * s), floor_col.darkened(0.3), true)
	for b: Dictionary in m.get("boxes", []):
		var size3: Vector3 = b["size"]
		var pos3: Vector3 = b["pos"]
		var basis: Basis = b.get("basis", Basis.IDENTITY)
		var ax := Vector2(basis.x.x, basis.x.z) * size3.x * 0.5
		var az := Vector2(basis.z.x, basis.z.z) * size3.z * 0.5
		var ctr := Vector2(pos3.x, pos3.z)
		var pts := PackedVector2Array([ctr - ax - az, ctr + ax - az, ctr + ax + az, ctr - ax + az])
		for i in pts.size():
			pts[i] = origin + pts[i] * s
		var col: Color = b["color"]
		col = col.lightened(clampf((pos3.y + size3.y * 0.5) / 9.0, 0.0, 0.45))
		if b.has("basis"):
			col = Color(0.95, 0.75, 0.30, 0.95)
		c.draw_colored_polygon(pts, col)
	var spawn_a: Vector3 = m.get("spawn_a", Vector3(-25, 0, 0))
	var spawn_b: Vector3 = m.get("spawn_b", Vector3(25, 0, 0))
	var pa := origin + Vector2(spawn_a.x, spawn_a.z) * s
	var pb := origin + Vector2(spawn_b.x, spawn_b.z) * s
	var rr := maxf(4.0, c.size.x * 0.018)
	c.draw_circle(pa, rr, CYAN)
	c.draw_circle(pb, rr, Color(1.0, 0.3, 0.35))
	if labels:
		var font := ThemeDB.fallback_font
		c.draw_string(font, pa + Vector2(-12, -rr - 4), "YOU", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, CYAN)
		c.draw_string(font, pb + Vector2(-16, -rr - 4), "RIVAL", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.4, 0.45))


## Stylised sniper rifle painted in the chosen skin.
func _draw_weapon(c: Control, skin_index: int) -> void:
	var skin := SkinData.get_skin(skin_index)
	var body := Color(0.07, 0.075, 0.09).lerp(skin["body"], float(skin["mix"])).lightened(0.10)
	var acc: Color = skin["accent"]
	var glow: float = float(skin["glow"])
	var dark := Color(0.05, 0.05, 0.06)
	var u := c.size.x / 560.0
	var o := c.size * 0.5
	var parts: Array = [
		[-250.0, -6.0, 120.0, 36.0, body],      # stock
		[-140.0, -22.0, 190.0, 42.0, body],     # receiver
		[40.0, -10.0, 210.0, 14.0, acc],        # barrel
		[242.0, -15.0, 30.0, 24.0, acc.darkened(0.3)],  # muzzle brake
		[-80.0, -58.0, 160.0, 22.0, dark],      # scope tube
		[-92.0, -62.0, 24.0, 30.0, acc],        # scope bell rear
		[68.0, -62.0, 24.0, 30.0, acc],         # scope bell front
		[-50.0, -36.0, 12.0, 16.0, dark],       # mount
		[34.0, -36.0, 12.0, 16.0, dark],
		[-20.0, 20.0, 40.0, 46.0, body],        # magazine
		[-130.0, 22.0, 26.0, 56.0, body],       # grip
		[-50.0, -30.0, 28.0, 8.0, acc],         # bolt handle
		[-140.0, -6.0, 190.0, 5.0, acc],        # accent stripe
	]
	if glow > 0.0:
		for p: Array in parts:
			if p[4] == acc:
				var halo := Color(acc.r, acc.g, acc.b, clampf(0.10 * glow, 0.0, 0.35))
				c.draw_rect(Rect2(o + Vector2(float(p[0]) - 5.0, float(p[1]) - 5.0) * u, Vector2(float(p[2]) + 10.0, float(p[3]) + 10.0) * u), halo, true)
	for p: Array in parts:
		var rect := Rect2(o + Vector2(float(p[0]), float(p[1])) * u, Vector2(float(p[2]), float(p[3])) * u)
		var fill := p[4] as Color
		c.draw_rect(rect, fill, true)
		c.draw_rect(Rect2(rect.position, Vector2(rect.size.x, maxf(2.0, 3.0 * u))), fill.lightened(0.28), true)
		c.draw_rect(rect, fill.darkened(0.55), false, 2.0)


# --- Build -------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_build_background(_root)

	_main = Control.new()
	_main.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_main)
	_build_header(_main)
	for i in 3:
		var page := Control.new()
		page.position = Vector2(0, 84)
		page.size = Vector2(W, 636)
		_main.add_child(page)
		_pages.append(page)
	_build_play_page()
	_rebuild_loadout()
	_rebuild_profile()

	_results = Control.new()
	_results.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_results)
	_results.visible = false


func _build_background(parent: Control) -> void:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
void fragment() {
	vec2 uv = UV;
	vec3 col = mix(vec3(0.02, 0.04, 0.09), vec3(0.05, 0.11, 0.19), uv.y);
	float lines = smoothstep(0.93, 1.0, abs(sin(uv.x * 46.0 + uv.y * 24.0 - TIME * 0.5)));
	col += vec3(0.04, 0.20, 0.28) * lines * 0.22;
	float glow = smoothstep(0.7, 0.0, distance(uv, vec2(0.5, 0.0)));
	col += vec3(0.05, 0.18, 0.30) * glow * 0.6;
	float vig = smoothstep(1.1, 0.35, length(uv - 0.5) * 1.3);
	COLOR = vec4(col * mix(0.55, 1.0, vig), 1.0);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.material = mat
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bg)


func _build_header(parent: Control) -> void:
	_panel(parent, Vector2(0, 0), Vector2(W, 72), Color(0.03, 0.05, 0.09, 0.92), Color(0.12, 0.2, 0.3))
	_label(parent, Vector2(28, 6), Vector2(300, 60), "PEAKSHOT", 40, CYAN)
	var names := ["MATCH", "LOADOUT", "PROFILE"]
	for i in names.size():
		var b := _button(parent, Vector2(350 + i * 152, 14), Vector2(142, 44), names[i], 18, CYAN, _go_page.bind(i))
		_nav.append(b)

	_chip = Control.new()
	_chip.position = Vector2(960, 8)
	_chip.size = Vector2(300, 56)
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip.draw.connect(func() -> void: _draw_badge(_chip, Vector2(30, 28), 20.0, Meta.rank_color(), Meta.rank_index()))
	parent.add_child(_chip)
	_chip_name = _label(_chip, Vector2(60, 4), Vector2(236, 24), "", 17, TEXT)
	_chip_rank = _label(_chip, Vector2(60, 28), Vector2(236, 24), "", 15, DIM)


func _build_play_page() -> void:
	var page := _pages[0]
	_label(page, Vector2(40, 0), Vector2(460, 30), "CHOOSE YOUR ARENA", 16, DIM)
	for i in MAPS.size():
		var map_name: String = MAPS[i]
		var m: Dictionary = MapData.get_map(map_name)
		var card := Button.new()
		card.text = map_name
		card.position = Vector2(40, 34 + i * 100)
		card.size = Vector2(470, 92)
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.add_theme_font_size_override("font_size", 26)
		card.focus_mode = Control.FOCUS_NONE
		card.pressed.connect(_on_map_pressed.bind(map_name))
		page.add_child(card)
		_map_cards[map_name] = card
		var thumb := Control.new()
		thumb.position = Vector2(8, 8)
		thumb.size = Vector2(76, 76)
		thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb.draw.connect(func() -> void: _draw_minimap(thumb, map_name, false))
		card.add_child(thumb)
		var blurb := _label(card, Vector2(96, 40), Vector2(366, 48), str(m.get("description", "")), 14, DIM)
		blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		blurb.vertical_alignment = VERTICAL_ALIGNMENT_TOP

	# Big plan of the selected map.
	_panel(page, Vector2(540, 34), Vector2(380, 380))
	_map_preview = Control.new()
	_map_preview.position = Vector2(550, 44)
	_map_preview.size = Vector2(360, 360)
	_map_preview.draw.connect(func() -> void: _draw_minimap(_map_preview, _selected_map, true))
	page.add_child(_map_preview)

	# Map name, game mode + bot difficulty.
	_panel(page, Vector2(940, 34), Vector2(300, 380))
	_info_name = _label(page, Vector2(956, 40), Vector2(270, 36), "", 28, TEXT)
	_label(page, Vector2(956, 78), Vector2(270, 22), "GAME MODE", 14, DIM)
	for i in Meta.MODES.size():
		var mode_name: String = Meta.MODES[i]
		var mb := Button.new()
		mb.text = MODE_LABELS[mode_name]
		mb.position = Vector2(956 + (i % 3) * 92, 100 + floori(i / 3.0) * 38)
		mb.size = Vector2(88, 34)
		mb.add_theme_font_size_override("font_size", 12)
		mb.focus_mode = Control.FOCUS_NONE
		mb.pressed.connect(_on_mode_pressed.bind(mode_name))
		page.add_child(mb)
		_mode_buttons[mode_name] = mb
	_info_desc = _label(page, Vector2(956, 176), Vector2(270, 58), "", 12, DIM)
	_info_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_desc.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_label(page, Vector2(956, 236), Vector2(270, 22), "BOT DIFFICULTY", 14, DIM)
	for i in Meta.DIFFICULTIES.size():
		var diff_name: String = Meta.DIFFICULTIES[i]
		var db := Button.new()
		db.text = diff_name
		db.position = Vector2(956 + (i % 2) * 138, 262 + floori(i / 2.0) * 50)
		db.size = Vector2(130, 42)
		db.add_theme_font_size_override("font_size", 17)
		db.focus_mode = Control.FOCUS_NONE
		db.pressed.connect(_on_diff_pressed.bind(diff_name))
		page.add_child(db)
		_diff_buttons[diff_name] = db
	_label(page, Vector2(956, 364), Vector2(270, 40), "NO ABILITIES  ·  PURE AIM AND MOVEMENT", 12, DIM)

	# Rival forecast.
	_panel(page, Vector2(540, 434), Vector2(700, 112))
	_rival_badge = Control.new()
	_rival_badge.position = Vector2(556, 444)
	_rival_badge.size = Vector2(90, 96)
	_rival_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rival_badge.draw.connect(func() -> void: _draw_badge(_rival_badge, Vector2(45, 40), 32.0, _rival_col, _rival_tier))
	page.add_child(_rival_badge)
	_rival_title = _label(page, Vector2(660, 440), Vector2(560, 24), "YOUR RIVAL", 14, DIM)
	_rival_rank = _label(page, Vector2(660, 466), Vector2(560, 36), "", 26, TEXT)
	_rival_odds = _label(page, Vector2(660, 506), Vector2(560, 30), "", 16, TEXT)

	_build_online_panel(page)

	var play := _button(page, Vector2(540, 562), Vector2(700, 66), "PLAY", 34, CYAN, _on_play)
	play.add_theme_color_override("font_color", Color.WHITE)
	var pulse := play.create_tween().set_loops()
	pulse.tween_property(play, "modulate", Color(1.15, 1.15, 1.15), 0.9).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(play, "modulate", Color(1, 1, 1), 0.9).set_trans(Tween.TRANS_SINE)

	_refresh_play_page()


func _refresh_play_page() -> void:
	for map_name: String in _map_cards.keys():
		var card: Button = _map_cards[map_name]
		_style_button(card, CYAN, map_name == _selected_map)
		var st: StyleBoxFlat = card.get_theme_stylebox("normal") as StyleBoxFlat
		st.content_margin_left = 128.0
		st.content_margin_top = 8.0
		st.content_margin_bottom = 78.0
		(card.get_theme_stylebox("hover") as StyleBoxFlat).content_margin_left = 128.0
		(card.get_theme_stylebox("hover") as StyleBoxFlat).content_margin_top = 8.0
		(card.get_theme_stylebox("hover") as StyleBoxFlat).content_margin_bottom = 78.0
		(card.get_theme_stylebox("pressed") as StyleBoxFlat).content_margin_left = 128.0
		(card.get_theme_stylebox("pressed") as StyleBoxFlat).content_margin_top = 8.0
		(card.get_theme_stylebox("pressed") as StyleBoxFlat).content_margin_bottom = 78.0
	for diff_name: String in _diff_buttons.keys():
		_style_button(_diff_buttons[diff_name], DIFF_COLORS[diff_name], diff_name == _selected_diff)

	for mode_name: String in _mode_buttons.keys():
		_style_button(_mode_buttons[mode_name], MODE_COLORS[mode_name], mode_name == Meta.mode)
	var m: Dictionary = MapData.get_map(_selected_map)
	_info_name.text = str(m.get("name", _selected_map)).to_upper()
	_info_desc.text = str(MODE_DESC.get(Meta.mode, ""))
	_rival_title.text = "YOUR RIVAL" if Meta.mode == "Duel" else "ENEMY SQUAD (AVERAGE)"

	var rating := clampi(Meta.elo + int(Meta.DIFF_OFFSET.get(_selected_diff, 0)), 100, 3500)
	var ri := Meta.rank_index_for(rating)
	_rival_col = Meta.RANKS[ri]["color"]
	_rival_tier = ri
	_rival_rank.text = "%s   ·   ~LV %d   ·   ~%d ELO" % [str(Meta.RANKS[ri]["name"]).to_upper(), int(rating / 55.0) + 4, rating]
	_rival_rank.add_theme_color_override("font_color", _rival_col)
	var expected := Meta.expected_score(Meta.elo, rating)
	var k := 64.0 if Meta.matches < 10 else 44.0
	var win_gain := maxi(int(round(k * (0.9 - expected))), 2)
	var loss := mini(int(round(k * (0.1 - expected))), -2)
	_rival_odds.text = "WIN CHANCE  %d%%        WIN  +%d ELO        LOSS  %d ELO" % [int(round(expected * 100.0)), win_gain, loss]
	_rival_badge.queue_redraw()
	_map_preview.queue_redraw()


func _refresh_header() -> void:
	_chip_name.text = "PLAYER   ·   LEVEL %d" % Meta.level
	_chip_rank.text = "%s   ·   %d ELO" % [Meta.rank_name().to_upper(), Meta.elo]
	_chip_rank.add_theme_color_override("font_color", Meta.rank_color())
	_chip.queue_redraw()


func _rebuild_loadout() -> void:
	var page := _pages[1]
	_clear(page)
	_label(page, Vector2(40, 0), Vector2(600, 30), "WEAPON SKINS   ·   UNLOCKED BY ACCOUNT LEVEL (YOU ARE LEVEL %d)" % Meta.level, 16, DIM)
	for i in SkinData.count():
		var col_i := i % 4
		var row_i := floori(i / 4.0)
		var card := Button.new()
		card.text = SkinData.skin_name(i)
		card.position = Vector2(40 + col_i * 164, 34 + row_i * 134)
		card.size = Vector2(154, 124)
		card.add_theme_font_size_override("font_size", 17)
		card.focus_mode = Control.FOCUS_NONE
		var unlocked := SkinData.is_unlocked(i, Meta.level)
		var rcol := SkinData.rarity_color(i)
		_style_button(card, rcol, i == _skin_preview)
		for key: String in ["normal", "hover", "pressed"]:
			var st: StyleBoxFlat = card.get_theme_stylebox(key) as StyleBoxFlat
			st.content_margin_top = 4.0
			st.content_margin_bottom = 66.0
		card.modulate = Color(1, 1, 1) if unlocked else Color(0.55, 0.55, 0.6)
		card.pressed.connect(_on_skin_pressed.bind(i))
		page.add_child(card)
		var swatch := Control.new()
		swatch.position = Vector2(14, 56)
		swatch.size = Vector2(126, 28)
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var skin_i := i
		swatch.draw.connect(func() -> void:
			swatch.draw_rect(Rect2(0, 0, 62, 28), Color(0.07, 0.075, 0.09).lerp(SkinData.body_color(skin_i), float(SkinData.get_skin(skin_i)["mix"])).lightened(0.15), true)
			swatch.draw_rect(Rect2(64, 0, 62, 28), SkinData.accent_color(skin_i), true))
		card.add_child(swatch)
		var status := SkinData.rarity(i).to_upper()
		if i == Meta.skin_index:
			status = "EQUIPPED"
		elif not unlocked:
			status = "LOCKED  ·  LV %d" % SkinData.unlock_level(i)
		var status_col := CYAN if i == Meta.skin_index else rcol
		_label(card, Vector2(0, 92), Vector2(154, 26), status, 13, status_col, HORIZONTAL_ALIGNMENT_CENTER)

	# Preview of the highlighted skin.
	_panel(page, Vector2(720, 34), Vector2(520, 400))
	var preview := Control.new()
	preview.position = Vector2(730, 44)
	preview.size = Vector2(500, 250)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.draw.connect(func() -> void: _draw_weapon(preview, _skin_preview))
	page.add_child(preview)
	var skin := SkinData.get_skin(_skin_preview)
	_label(page, Vector2(740, 300), Vector2(480, 40), str(skin["name"]).to_upper(), 32, skin["accent"])
	_label(page, Vector2(740, 340), Vector2(480, 26), SkinData.rarity(_skin_preview).to_upper(), 15, SkinData.rarity_color(_skin_preview))
	var unlocked_now := SkinData.is_unlocked(_skin_preview, Meta.level)
	var note := "Click a skin to equip it." if unlocked_now else "Locked: reach account level %d (win matches to earn XP)." % SkinData.unlock_level(_skin_preview)
	if _skin_preview == Meta.skin_index:
		note = "Equipped. It shows on your weapon in the match."
	_label(page, Vector2(740, 372), Vector2(480, 50), note, 14, DIM)


func _rebuild_profile() -> void:
	var page := _pages[2]
	_clear(page)
	var ri := Meta.rank_index()
	var rcol := Meta.rank_color()

	# Rank card.
	var card := _panel(page, Vector2(40, 10), Vector2(380, 440))
	var badge := Control.new()
	badge.position = Vector2(0, 0)
	badge.size = Vector2(380, 220)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.draw.connect(func() -> void: _draw_badge(badge, Vector2(190, 98), 72.0, rcol, ri))
	card.add_child(badge)
	_label(card, Vector2(0, 218), Vector2(380, 44), Meta.rank_name().to_upper(), 34, rcol, HORIZONTAL_ALIGNMENT_CENTER)
	_label(card, Vector2(0, 262), Vector2(380, 32), "%d ELO" % Meta.elo, 24, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_bar(card, Vector2(30, 302), Vector2(320, 14), _rank_progress(Meta.elo), rcol)
	_label(card, Vector2(0, 318), Vector2(380, 24), _next_rank_text(Meta.elo), 13, DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_label(card, Vector2(30, 358), Vector2(320, 28), "ACCOUNT LEVEL %d" % Meta.level, 18, TEXT)
	_bar(card, Vector2(30, 390), Vector2(320, 14), float(Meta.xp) / float(maxi(Meta.xp_needed(), 1)), CYAN)
	_label(card, Vector2(30, 406), Vector2(320, 24), "%d / %d XP" % [Meta.xp, Meta.xp_needed()], 13, DIM)

	# Lifetime stats.
	var stats := _panel(page, Vector2(440, 10), Vector2(400, 440))
	_label(stats, Vector2(20, 10), Vector2(360, 30), "CAREER", 16, DIM)
	var kd := float(Meta.total_kills) / float(maxi(Meta.total_deaths, 1))
	var rows := [
		["MATCHES", str(Meta.matches)],
		["WINS / LOSSES", "%d / %d" % [Meta.wins, Meta.losses]],
		["WIN RATE", "%.0f%%" % Meta.win_rate()],
		["ROUND K/D", "%.2f" % kd],
		["ACCURACY", "%.0f%%" % Meta.accuracy()],
		["HEADSHOTS", "%.0f%%" % Meta.headshot_pct()],
		["HIGHEST ELO", "%d  (%s)" % [Meta.highest_elo, Meta.rank_name_for(Meta.highest_elo)]],
		["SKIN", SkinData.skin_name(Meta.skin_index)],
	]
	for i in rows.size():
		var y := 50.0 + i * 47.0
		_label(stats, Vector2(20, y), Vector2(200, 36), str(rows[i][0]), 15, DIM)
		_label(stats, Vector2(180, y), Vector2(200, 36), str(rows[i][1]), 21, TEXT, HORIZONTAL_ALIGNMENT_RIGHT)

	# Rank ladder.
	var ladder := _panel(page, Vector2(860, 10), Vector2(380, 440))
	_label(ladder, Vector2(20, 10), Vector2(340, 30), "RANK LADDER", 16, DIM)
	for i in Meta.RANKS.size():
		var idx := Meta.RANKS.size() - 1 - i
		var rk: Dictionary = Meta.RANKS[idx]
		var y := 46.0 + i * 43.0
		var current := idx == ri
		if current:
			var hl := _panel(ladder, Vector2(10, y - 2), Vector2(360, 38), Color(1, 1, 1, 0.06), rk["color"])
			hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var reached := Meta.highest_elo >= int(rk["elo"])
		_label(ladder, Vector2(26, y), Vector2(220, 34), ("◆ " if reached else "◇ ") + str(rk["name"]).to_upper(), 18, rk["color"] if reached else DIM)
		_label(ladder, Vector2(200, y), Vector2(160, 34), "%d+" % int(rk["elo"]), 16, TEXT if current else DIM, HORIZONTAL_ALIGNMENT_RIGHT)

	# Recent matches.
	var recent := _panel(page, Vector2(40, 466), Vector2(1200, 160))
	_label(recent, Vector2(20, 6), Vector2(400, 26), "RECENT MATCHES", 16, DIM)
	if Meta.history.is_empty():
		_label(recent, Vector2(20, 60), Vector2(1100, 40), "No matches yet. Win rounds against the rival to climb the ladder.", 17, DIM)
	for i in mini(Meta.history.size(), 8):
		var h: Dictionary = Meta.history[i]
		var won: bool = bool(h.get("won", false))
		var x := 20.0 + floori(i / 4.0) * 590.0
		var y := 36.0 + (i % 4) * 30.0
		var delta := int(h.get("delta", 0))
		var line := "%s   %s   %s   vs %s (%d)   %s%d" % [
			"WIN " if won else "LOSS", str(h.get("score", "")), "%s %s" % [str(MODE_LABELS.get(str(h.get("mode", "Duel")), "DUEL")), str(h.get("map", ""))],
			str(h.get("opp_name", "?")), int(h.get("opp_rating", 0)), "+" if delta >= 0 else "", delta]
		_label(recent, Vector2(x, y), Vector2(570, 28), line, 16, Color(0.45, 1.0, 0.6) if won else Color(1.0, 0.45, 0.5))


# --- Navigation & callbacks --------------------------------------------------

func _go_page(index: int) -> void:
	_page_index = index
	for i in _pages.size():
		_pages[i].visible = i == index
		_style_button(_nav[i], CYAN, i == index)
	var page := _pages[index]
	page.modulate.a = 0.0
	page.create_tween().tween_property(page, "modulate:a", 1.0, 0.18)
	if index == 1:
		_skin_preview = Meta.skin_index
		_rebuild_loadout()
	elif index == 2:
		_rebuild_profile()
	_click_sound()


func _on_map_pressed(map_name: String) -> void:
	_selected_map = map_name
	_refresh_play_page()
	_click_sound()


func _on_mode_pressed(mode_name: String) -> void:
	Meta.mode = mode_name
	Meta.save_profile()
	_refresh_play_page()
	_click_sound()


func _on_diff_pressed(diff_name: String) -> void:
	_selected_diff = diff_name
	Meta.difficulty = diff_name
	Meta.save_profile()
	_refresh_play_page()
	_click_sound()


func _on_skin_pressed(index: int) -> void:
	_skin_preview = index
	if SkinData.is_unlocked(index, Meta.level):
		Meta.skin_index = index
		Meta.save_profile()
	_rebuild_loadout()
	_refresh_header()
	_click_sound()


func _on_play() -> void:
	_click_sound(true)
	var net := _net()
	if net != null and net.is_client:
		_net_status.text = "Only the host can start the match. Wait for it..."
		return
	start_requested.emit(_selected_map)


# --- Online -------------------------------------------------------------------

func _net() -> Node:
	var n := get_parent().get_node_or_null("Net")
	if n != null and not _net_wired:
		_net_wired = true
		n.lobby_changed.connect(_refresh_lobby)
		n.status.connect(func(t: String) -> void:
			if _net_status != null:
				_net_status.text = t)
	return n


## HOST a game (friends join with your IP) or JOIN a friend's game. The host then
## picks map + mode and presses PLAY for everyone. Bots fill the empty slots.
func _build_online_panel(page: Control) -> void:
	var box := _panel(page, Vector2(40, 336), Vector2(470, 326))
	_label(box, Vector2(16, 8), Vector2(440, 26), "ONLINE  ·  play with friends", 17, CYAN)
	_label(box, Vector2(16, 42), Vector2(90, 30), "Name", 14, DIM)
	_net_name = LineEdit.new()
	_net_name.position = Vector2(110, 40)
	_net_name.size = Vector2(200, 34)
	_net_name.text = "Player"
	_net_name.max_length = 16
	box.add_child(_net_name)
	_button(box, Vector2(320, 40), Vector2(134, 34), "HOST", 16, CYAN, _on_host)
	_label(box, Vector2(16, 86), Vector2(90, 30), "Room code" if OS.has_feature("web") else "Host IP", 14, DIM)
	_net_ip = LineEdit.new()
	_net_ip.position = Vector2(110, 84)
	_net_ip.size = Vector2(200, 34)
	_net_ip.placeholder_text = "1234" if OS.has_feature("web") else "192.168.1.5"
	box.add_child(_net_ip)
	_button(box, Vector2(320, 84), Vector2(134, 34), "JOIN", 16, Color(0.45, 1.0, 0.5), _on_join)
	_net_side = _button(box, Vector2(16, 128), Vector2(300, 32), "Friends: ENEMY team", 14, Color(1.0, 0.55, 0.4), _on_side)
	_button(box, Vector2(320, 128), Vector2(134, 32), "LEAVE", 14, Color(0.7, 0.7, 0.75), _on_leave)
	_net_status = _label(box, Vector2(16, 166), Vector2(440, 50), "Browser: HOST gives a 4-digit room code, friends JOIN with it." if OS.has_feature("web") else "Same Wi-Fi: HOST on one computer, JOIN with its IP on the other.", 13, TEXT)
	_net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_net_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_net_lobby = _label(box, Vector2(16, 218), Vector2(440, 100), "", 14, DIM)
	_net_lobby.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_net_lobby.vertical_alignment = VERTICAL_ALIGNMENT_TOP


func _on_host() -> void:
	_click_sound()
	var net := _net()
	_net_status.text = net.host_web(_net_name.text.strip_edges()) if net.web() else net.host_game(_net_name.text.strip_edges())
	_refresh_lobby()


func _on_join() -> void:
	_click_sound()
	var ip := _net_ip.text.strip_edges()
	if ip == "":
		_net_status.text = "Type the room code first." if OS.has_feature("web") else "Type the host's IP address first."
		return
	_net_status.text = _net().join_web(ip, _net_name.text.strip_edges()) if _net().web() else _net().join_game(ip, _net_name.text.strip_edges())


func _on_leave() -> void:
	_click_sound()
	_net().leave()
	_net_status.text = "Offline."


func _on_side() -> void:
	_click_sound()
	var m := get_parent()
	m.friends_vs_host = not m.friends_vs_host
	_net_side.text = "Friends: ENEMY team" if m.friends_vs_host else "Friends: MY team"


func _refresh_lobby() -> void:
	var net := _net()
	if _net_lobby == null or net == null:
		return
	if net.lobby.is_empty():
		_net_lobby.text = ""
		return
	var names := []
	for id: int in net.lobby.keys():
		names.append(("[HOST] " if id == 1 else "- ") + str(net.lobby[id]))
	_net_lobby.text = "In the lobby (%d):  %s\n%s" % [names.size(), "   ".join(names),
		"Pick map + mode, then PLAY." if net.is_host else "Waiting for the host to press PLAY."]


func show_main() -> void:
	show()
	_main.visible = true
	_results.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_selected_diff = Meta.difficulty
	_refresh_header()
	_refresh_play_page()
	_go_page(_page_index)


# --- Results -----------------------------------------------------------------

func show_results(result: Dictionary) -> void:
	show()
	_main.visible = false
	_results.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_clear(_results)
	_build_background(_results)

	var won: bool = result.get("won", false)
	var title_col := Color(0.4, 1.0, 0.6) if won else Color(1.0, 0.35, 0.4)
	var opp: Dictionary = result.get("opponent", {})
	var new_elo: int = int(result.get("new_elo", 0))
	var old_elo: int = int(result.get("old_elo", new_elo))
	var delta: int = int(result.get("delta", 0))
	var rcol: Color = Meta.RANKS[Meta.rank_index_for(new_elo)]["color"]

	_label(_results, Vector2(0, 26), Vector2(W, 100), "VICTORY" if won else "DEFEAT", 88, title_col, HORIZONTAL_ALIGNMENT_CENTER)
	_label(_results, Vector2(0, 120), Vector2(W, 46), "%s   ·   %s   ·   %s" % [str(result.get("score_text", "")), str(MODE_LABELS.get(str(result.get("mode", "Duel")), "DUEL")), str(result.get("map", "")).to_upper()], 30, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	_label(_results, Vector2(0, 162), Vector2(W, 30), "KILLS %d   ·   DEATHS %d   ·   ACCURACY %.0f%%   ·   HEADSHOTS %d" % [int(result.get("kills", 0)), int(result.get("deaths", 0)), float(result.get("accuracy", 0.0)), int(result.get("headshots", 0))], 17, DIM, HORIZONTAL_ALIGNMENT_CENTER)

	# Rival card (left) and rating card (right).
	var rival := _panel(_results, Vector2(90, 200), Vector2(480, 250))
	_label(rival, Vector2(20, 10), Vector2(440, 26), "RIVAL", 15, DIM)
	var ocol: Color = opp.get("color", Color(1.0, 0.4, 0.4))
	var obadge := Control.new()
	obadge.position = Vector2(20, 44)
	obadge.size = Vector2(120, 140)
	obadge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var otier := int(opp.get("rank_index", 0))
	obadge.draw.connect(func() -> void: _draw_badge(obadge, Vector2(60, 56), 44.0, ocol, otier))
	rival.add_child(obadge)
	_label(rival, Vector2(150, 56), Vector2(310, 44), str(opp.get("name", "BOT")).to_upper(), 34, ocol)
	_label(rival, Vector2(150, 100), Vector2(310, 30), "%s  ·  LEVEL %d" % [str(opp.get("rank", "")).to_upper(), int(opp.get("level", 1))], 18, TEXT)
	_label(rival, Vector2(150, 130), Vector2(310, 30), "%d ELO" % int(opp.get("rating", 0)), 20, DIM)
	var odds := "You were %d%% to win" % int(round(float(result.get("expected", 0.5)) * 100.0))
	_label(rival, Vector2(20, 196), Vector2(440, 30), odds, 16, DIM)

	var rating := _panel(_results, Vector2(610, 200), Vector2(580, 250))
	_label(rating, Vector2(20, 10), Vector2(540, 26), "RATING", 15, DIM)
	var elo_label := _label(rating, Vector2(20, 40), Vector2(540, 70), "%d ELO" % old_elo, 54, TEXT)
	var delta_label := _label(rating, Vector2(20, 108), Vector2(540, 40), "%s%d" % ["+" if delta >= 0 else "", delta], 32, Color(0.4, 1.0, 0.6) if delta >= 0 else Color(1.0, 0.45, 0.45))
	var bar := _bar(rating, Vector2(20, 160), Vector2(540, 16), _rank_progress(old_elo), rcol)
	var note := "RANK: %s" % str(result.get("new_rank", "")).to_upper()
	if result.get("promoted", false):
		note = "PROMOTED TO %s!" % str(result.get("new_rank", "")).to_upper()
	elif result.get("demoted", false):
		note = "DEMOTED TO %s" % str(result.get("new_rank", "")).to_upper()
	_label(rating, Vector2(20, 184), Vector2(540, 28), note, 20, rcol)
	if bool(result.get("provisional", false)):
		_label(rating, Vector2(20, 214), Vector2(540, 24), "Placement match: ratings move faster", 13, DIM)
	var tw := create_tween().set_parallel(true)
	tw.tween_method(func(v: float) -> void: elo_label.text = "%d ELO" % int(round(v)), float(old_elo), float(new_elo), 1.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: bar.value = v, _rank_progress(old_elo), _rank_progress(new_elo), 1.3)
	delta_label.modulate.a = 0.0
	tw.tween_property(delta_label, "modulate:a", 1.0, 0.6).set_delay(0.5)

	# XP.
	var xp_gain := int(result.get("xp_gain", 0))
	var lvls := int(result.get("levels_gained", 0))
	var xp_text := "+%d XP" % xp_gain
	if lvls > 0:
		xp_text += "      LEVEL UP  →  %d" % int(result.get("level", 1))
	_label(_results, Vector2(0, 470), Vector2(W, 36), xp_text, 24, CYAN, HORIZONTAL_ALIGNMENT_CENTER)
	var xp_bar := _bar(_results, Vector2(390, 512), Vector2(500, 14), float(result.get("xp", 0)) / float(maxi(int(result.get("xp_needed", 1)), 1)), CYAN)
	xp_bar.value = float(result.get("xp", 0)) / float(maxi(int(result.get("xp_needed", 1)), 1))

	_button(_results, Vector2(400, 566), Vector2(230, 62), "PLAY AGAIN", 24, CYAN, func() -> void: again_requested.emit())
	_button(_results, Vector2(650, 566), Vector2(230, 62), "MAIN MENU", 24, DIM, func() -> void: menu_requested.emit())

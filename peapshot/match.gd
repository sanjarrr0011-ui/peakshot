extends Node
## PeakShot match controller. Owns the world, the actors, the round flow of
## every mode and the profile stat tracking.
##   Duel     - 1v1 against a ranked rival, first to 3 rounds.
##   Team DM  - 3v3 (you + 2 bots vs 3 bots) with respawns: first team to 20 kills,
##              or the most kills when the 4 minute clock runs out.
##   Bomb     - 3v3 rounds without respawn. Attackers plant the bomb on site A or B
##              (hold E for 3 s), defenders defuse it (hold E for 5 s). Win by
##              eliminating the other side, by the bomb exploding (attack) or by
##              defusing / running out the clock (defence). Sides swap after 3 rounds,
##              first to 4 rounds wins.

const HudScript := preload("res://peapshot/hud.gd")
const NetScript := preload("res://peapshot/net.gd")
const RemoteScript := preload("res://peapshot/remote_actor.gd")
const MenuScript := preload("res://peapshot/menu.gd")

enum State { MENU, COUNTDOWN, PLAYING, ROUND_OVER, MATCH_OVER }

const PlayerScene: PackedScene = preload("res://Player.tscn")
const BotScene: PackedScene = preload("res://Bot.tscn")
const WINS_NEEDED := 3
const COUNTDOWN_TIME := 3.0
const ROUND_OVER_TIME := 2.5

const TEAM_SIZE := 5
const TDM_KILLS := 40
const TDM_TIME := 300.0
const RESPAWN_TIME := 2.5
const DM_KILLS := 30          # Deathmatch: first player to 30 kills wins
const DM_TIME := 600.0
const DM_RESPAWN := 1.5
const SPAWN_PROTECT := 1.5

const BOMB_WINS := 7          # first to 7 (max 12 rounds), sides swap after 6
const BOMB_HALF := 6
const BOMB_ROUND_TIME := 115.0
const BOMB_TIMER := 40.0
const BUY_FREEZE := 8.0       # freeze time at round start (buy menu open)
const BUY_TIME := 20.0        # you can keep buying this long after the freeze
const WIN_REWARD := 3250
const LOSS_BASE := 1400
const LOSS_STEP := 500
const PLANT_BONUS := 800
const PLANT_TIME := 3.0
const DEFUSE_TIME := 5.0
const SITE_RADIUS := 4.5
const PICKUP_RADIUS := 1.6
const DEFUSE_RADIUS := 2.2
const BOMB_KILL_RADIUS := 14.0
const BOMB_ROUND_OVER_TIME := 3.5

const BLUE := Color(0.45, 0.80, 1.0)
const RED := Color(1.0, 0.42, 0.40)
const AMBER := Color(1.0, 0.75, 0.25)

@onready var world: Node3D = $World
@onready var hud: HudScript = $HUD
@onready var menu: MenuScript = $Menu

var mode := "Duel"
var arena: Arena
var player: PeakPlayer
var bot: Bot                       # the duel rival (Duel mode only)
var bots: Array[Bot] = []
var actors: Array[Actor] = []
var current_map: Dictionary = {}
var opponent: Dictionary = {}      # duel rival, or a summary of the enemy squad
var enemy_profiles: Array[Dictionary] = []

var state: int = State.MENU
var score_player := 0              # the player's team
var score_bot := 0                 # the enemy team
var last_map := "Bazaar"

var _timer := 0.0
var _fight_banner_t := 0.0
var _match_done := false
var _clock := 0.0                  # Team DM: time left in the match. Bomb: time left in the round.
var _respawn: Dictionary = {}      # Actor -> seconds until respawn (Team DM)

# --- Bomb mode state ---
var _player_attacking := true
var _round_num := 0
var _bomb_state := "carried"       # carried / dropped / planted / done
var _bomb_carrier: Actor
var _bomb_pos := Vector3.ZERO
var _bomb_site := ""
var _bomb_timer := 0.0
var _beep_t := 0.0
var _plant_t := 0.0
var _defuse_t := 0.0
var _defuser: Actor
var _attack_site := "A"
var _assign_t := 0.0
var _bomb_node: Node3D
var _bomb_light: OmniLight3D
var _spectate_cam: Camera3D
var _pause_layer: CanvasLayer
var _stats: Dictionary = {}        # Actor -> {kills, deaths, assists, dmg, hs, mvp}
var _dmg_round := {}               # attacker -> {victim -> [damage, hits]} (this round / life)
var _round_k := {}                 # Actor -> kills this round (MVP)
var _killcam_t := 0.0
var _killcam: Actor
var _report := {}                  # client: last damage report from the host
var _callout_cd := {}              # Bot -> seconds before it talks again
var _orders := {}                  # Bot -> {kind, pos, until, by}: radio commands from players
var _knife_round := false          # Bomb mode opens with a knives-only round; winners pick a side
# --- Training ---
var _train_kills := 0
var _train_react_sum := 0.0
var _train_start := 0.0
var _train_spawn_t := {}           # dummy -> time it appeared (reaction time)
var _train_clock := 0.0            # game time on the range (independent of frame rate)
# --- Hostage mode ---
const RESCUE_RADIUS := 8.0
const PICKUP_TIME := 1.0
var _hostages: Array = []          # [{node, pos, carrier, rescued}]
var _pick_t := {}                  # Actor -> seconds holding E on a hostage
var _side_pick_t := 0.0
var _side_pick_attack := true
var _callout_global := 0.0
var _spotted: Dictionary = {}      # enemy Actor -> seconds left on the radar
var _streak := 0
var _streak_t := -10.0
var _round_kills := 0
var _board_open := false
var _tab_held := false
var _board_t := 0.0
var _spectating: Actor

# Per-match stats for the profile.
var _fired := 0
var _hit := 0
var _headshots := 0
var _kills := 0
var _deaths := 0


var _sun: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial
var _route_progress := {}   # Bot -> index of its next lane waypoint (Bomb mode)
# --- Team tactics (Bomb mode bots) ---
var _round_t := 0.0         # seconds since the round went live
var _execute := false       # attackers stacked up and now go onto the site together
var _hot_site := ""         # site where defenders saw / heard attackers ("" = none)
var _fake_site := ""        # this round the attackers fake this site first, then hit the other
var _real_site := ""
var _site_memory := {}      # team -> {"A": losses, "B": losses}: bots avoid sites they lose on
var _hot_t := 0.0
var _buy_t := 0.0           # seconds of buy time left (Bomb mode)
var _loss_streak := [0, 0]  # consecutive round losses per team (loss bonus)
var _reset_econ := true     # next round starts from $800 pistols (match start / half time)

# --- Online ---
var net: Node                       # net.gd (child "Net")
var humans: Array = []              # host: RemoteActor proxies of players on other computers
var _net_client := false            # this computer joined someone else's match
var _by_id := {}                    # net_id -> Actor
var _snap := {}                     # client: latest game state from the host
var friends_vs_host := true         # lobby option: friends join the other team

# --- Weapons on the floor (dropped by the dead, picked up by walking over / E) ---
const DROP_RADIUS := 1.4
const MAX_DROPS := 12
var _drops: Array = []              # [{id, w, mag, res, node, t}]
var _drop_seq := 0
var _swap_cd := {}                  # Actor -> seconds before it may swap again


func _ready() -> void:
	# Browser / tablets: keep the 16:9 layout (bars on 4:3 iPads) so the HUD and the
	# touch buttons never drift away from the screen edges.
	if OS.has_feature("web") or DisplayServer.is_touchscreen_available():
		get_tree().root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	# The controller, HUD and menus keep running while paused; the 3D world freezes.
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	_build_pause_menu()
	_build_environment()
	net = NetScript.new()
	net.name = "Net"
	net.match_node = self
	add_child(net)
	menu.start_requested.connect(_on_start_requested)
	menu.again_requested.connect(_on_again_requested)
	menu.menu_requested.connect(_on_menu_requested)
	hud.visible = false
	state = State.MENU


# --- World: sky, sun, haze --------------------------------------------------

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.48, 0.78)
	sky_mat.sky_horizon_color = Color(0.74, 0.82, 0.90)
	sky_mat.ground_horizon_color = Color(0.60, 0.58, 0.54)
	sky_mat.ground_bottom_color = Color(0.28, 0.27, 0.26)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.9
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_white = 2.0
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.08
	environment.adjustment_saturation = 1.10
	environment.glow_enabled = true
	environment.glow_intensity = 0.5
	environment.glow_bloom = 0.1
	environment.ssao_enabled = true
	environment.ssao_radius = 1.6
	environment.ssao_intensity = 2.0
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.66, 0.73, 0.82)
	environment.fog_density = 0.004
	environment.fog_sun_scatter = 0.2

	if OS.has_feature("web"):
		# Browser / iPad: no glow, and render 3D at 80 % resolution (the HUD stays sharp).
		environment.glow_enabled = false
		environment.ssao_enabled = false
		get_viewport().scaling_3d_scale = 0.7
	var env_node := WorldEnvironment.new()
	env_node.environment = environment
	world.add_child(env_node)

	var sun := DirectionalLight3D.new()
	_sun = sun
	_sky_mat = sky_mat
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.light_energy = 1.4
	sun.light_color = Color(1.0, 0.93, 0.80)
	# Browser / iPad: no real-time shadows (they draw the whole map twice).
	sun.shadow_enabled = not OS.has_feature("web")
	sun.directional_shadow_max_distance = 60.0 if OS.has_feature("web") else 110.0
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.5
	world.add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-24.0, 145.0, 0.0)
	fill.light_energy = 0.3
	fill.light_color = Color(0.70, 0.80, 1.0)
	world.add_child(fill)


# --- Menu signals -----------------------------------------------------------

func _on_start_requested(map_name: String) -> void:
	last_map = map_name
	_start_match(map_name)


func _on_again_requested() -> void:
	_start_match(last_map)


func _on_menu_requested() -> void:
	_return_to_menu()


## In a match: ESC = pause (game frozen, pause menu), ESC again = quit to the main
## menu (pick any mode/map and start again). Click on the game = grab the mouse.
func _input(event: InputEvent) -> void:
	if state == State.MENU or state == State.MATCH_OVER:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.keycode == KEY_TAB or k.physical_keycode == KEY_TAB:
			_tab_held = k.pressed
			get_viewport().set_input_as_handled()  # no GUI focus hopping on TAB
			return
	if event.is_action_pressed("ui_cancel"):
		if get_tree().paused or _pause_layer.visible:
			_return_to_menu()
		else:
			_pause()
		get_viewport().set_input_as_handled()
		return
	if get_tree().paused:
		return
	if hud.is_buy_open() or hud.touch != null:
		return  # clicks go to the buy menu buttons / touch screens never grab the mouse
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_grab_mouse()
		get_viewport().set_input_as_handled()


func _pause() -> void:
	if player != null and is_instance_valid(player):
		player.cancel_aim()
	get_tree().paused = not net.online()   # an online match keeps running for everyone
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	hud.set_mouse_hint(false)
	_pause_layer.visible = true


func _resume() -> void:
	get_tree().paused = false
	_pause_layer.visible = false
	_grab_mouse()


## Pause screen: big title, RESUME and QUIT TO MENU buttons, ESC hint.
func _build_pause_menu() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.layer = 5
	_pause_layer.visible = false
	add_child(_pause_layer)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.04, 0.08, 0.62)
	_pause_layer.add_child(dim)
	# Full-screen centring container: the box stays centred at any window size.
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(380, 0)
	box.add_theme_constant_override("separation", 14)
	center.add_child(box)
	var title := Label.new()
	title.text = "PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color(0.4, 0.95, 1.0))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	title.add_theme_constant_override("outline_size", 8)
	box.add_child(title)
	for spec: Array in [["RESUME", Color(0.3, 0.9, 1.0), _resume], ["QUIT TO MENU", Color(1.0, 0.45, 0.4), _return_to_menu]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(380, 62)
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 26)
		var col: Color = spec[1]
		for st_name: String in ["normal", "hover", "pressed"]:
			var st := StyleBoxFlat.new()
			st.bg_color = col.darkened(0.78 if st_name == "normal" else 0.5)
			st.border_color = col
			st.set_border_width_all(2)
			st.set_corner_radius_all(8)
			b.add_theme_stylebox_override(st_name, st)
		b.pressed.connect(spec[2])
		box.add_child(b)
	var hint := Label.new()
	hint.text = "ESC AGAIN = QUIT TO MENU\n(then pick any mode and map)"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 17)
	hint.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9))
	box.add_child(hint)

	# --- Settings (saved to the profile, applied instantly) ---
	var sep := HSeparator.new()
	box.add_child(sep)
	_setting_slider(box, "MOUSE SENSITIVITY", 0.2, 3.0, 0.05, Meta.sensitivity, "%.2fx",
		func(v: float) -> void: Meta.sensitivity = v)
	_setting_slider(box, "FIELD OF VIEW", 65.0, 100.0, 1.0, Meta.fov, "%d°",
		func(v: float) -> void:
			Meta.fov = v
			if player != null and is_instance_valid(player) and player.camera != null and player.zoom_level == 0:
				player.camera.fov = v)
	_setting_slider(box, "VOLUME", 0.0, 1.0, 0.05, Meta.volume, "%d%%",
		func(v: float) -> void: Meta.volume = v, 100.0)
	var xh := Button.new()
	xh.focus_mode = Control.FOCUS_NONE
	xh.custom_minimum_size = Vector2(380, 40)
	xh.add_theme_font_size_override("font_size", 17)
	var refresh_xh := func() -> void:
		xh.text = "CROSSHAIR:  %s" % Meta.CROSSHAIR_NAMES[Meta.crosshair]
		xh.add_theme_color_override("font_color", Meta.crosshair_color())
		xh.add_theme_color_override("font_hover_color", Meta.crosshair_color())
	refresh_xh.call()
	xh.pressed.connect(func() -> void:
		Meta.crosshair = (Meta.crosshair + 1) % Meta.CROSSHAIR_COLORS.size()
		Meta.save_profile()
		refresh_xh.call())
	box.add_child(xh)


## One labelled slider row. `shown_mult` scales the number in the label (e.g. 0..1 -> 0..100 %).
func _setting_slider(parent: Control, title: String, lo: float, hi: float, step: float, value: float,
		fmt: String, setter: Callable, shown_mult: float = 1.0) -> void:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	parent.add_child(row)
	var l := Label.new()
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.75, 0.82, 0.92))
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size = Vector2(380, 22)
	row.add_child(s)
	var upd := func(v: float) -> void:
		var txt := (fmt % int(round(v * shown_mult))) if fmt.contains("%d") else (fmt % (v * shown_mult))
		l.text = "%s   %s" % [title, txt]
	upd.call(value)
	s.value_changed.connect(func(v: float) -> void:
		setter.call(v)
		Meta.apply_settings()
		Meta.save_profile()
		upd.call(v))


func _notification(what: int) -> void:
	# Alt-tab / clicking another window: let the cursor go, a click brings it back.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state != State.MENU and state != State.MATCH_OVER:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _return_to_menu() -> void:
	get_tree().paused = false
	if _net_client:
		net.leave()   # a client quitting the match leaves the game
	elif net.is_host:
		net.event("end", {"sp": score_player, "sb": score_bot})
	if _pause_layer != null:
		_pause_layer.visible = false
	_clear_match()
	state = State.MENU
	hud.visible = false
	menu.show_main()


# --- Setup ------------------------------------------------------------------

func _clear_match() -> void:
	Actor.Fx.clear()
	_clear_hostages()
	_clear_drops()
	humans.clear()
	_by_id.clear()
	_snap = {}
	_net_client = false
	Actor.Nade.clear_all()
	for node: Node in [arena, player, _spectate_cam]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	for b: Bot in bots:
		if is_instance_valid(b):
			b.queue_free()
	arena = null
	player = null
	bot = null
	_spectate_cam = null
	_spectating = null
	_bomb_node = null
	_bomb_light = null
	_bomb_carrier = null
	_defuser = null
	bots.clear()
	actors.clear()
	enemy_profiles.clear()
	_respawn.clear()
	_stats.clear()
	_spotted.clear()
	_streak = 0
	_board_open = false


func _start_match(map_name: String) -> void:
	_clear_match()
	mode = Meta.mode if Meta.MODES.has(Meta.mode) else "Duel"
	if net.online() and mode == "Duel":
		mode = "Team DM"   # online games need teams
	score_player = 0
	score_bot = 0
	_fired = 0
	_hit = 0
	_headshots = 0
	_kills = 0
	_deaths = 0
	_match_done = false
	_round_num = 0
	_player_attacking = true
	_reset_econ = true
	_loss_streak = [0, 0]
	_knife_round = Meta.mode == "Bomb" or Meta.mode == "Hostage"
	_side_pick_t = 0.0

	Actor.Fx.splat_texture()  # build the blood texture now, not on the first hit
	if mode == "Training":
		map_name = "Range"
	current_map = MapData.get_map(map_name)
	arena = Arena.new()
	world.add_child(arena)
	arena.build(current_map)
	# Per-map mood: warm desert sun on Bazaar, cool overcast light at the Harbor.
	if _sun != null:
		_sun.light_color = current_map.get("sun", Color(1.0, 0.93, 0.80))
	if _sky_mat != null:
		_sky_mat.sky_top_color = current_map.get("sky", Color(0.28, 0.48, 0.78))
	hud.set_radar_map(current_map)

	player = PlayerScene.instantiate() as PeakPlayer
	player.team = 0
	world.add_child(player)
	actors.append(player)
	player.health_changed.connect(hud.set_hp)
	player.weapon_changed.connect(hud.set_weapon)
	player.zoom_changed.connect(hud.set_zoom)
	player.grenades_changed.connect(hud.set_grenades)
	if not hud.buy_pressed.is_connected(_on_buy_pressed):
		hud.buy_pressed.connect(_on_buy_pressed)
	player.shot.connect(_on_player_shot)

	var names: Array = Meta.OPP_NAMES.duplicate()
	names.shuffle()
	if mode == "Duel":
		opponent = Meta.make_opponent(Meta.difficulty)
		bot = _spawn_bot(1, opponent, false)
		bot.setup(player)
		hud.set_enemy_info(opponent)
		bot.health_changed.connect(hud.set_enemy_hp)
	elif mode == "Training":
		# Aim range: six targets that never shoot back; half of them strafe.
		for i in 6:
			var tgt := Meta.make_opponent(Meta.difficulty)
			tgt["name"] = "Target %d" % (i + 1)
			var d := _spawn_bot(1, tgt, true)
			d.dummy = true
		opponent = {"name": "Targets", "rating": 0, "rank_index": 0, "rank": "TRAINING", "color": Color(1, 0.9, 0.4), "level": 1}
	elif mode == "Deathmatch":
		# Everyone for themselves: every bot is its own team.
		for i in TEAM_SIZE * 2 - 1:
			var rival := Meta.make_opponent(Meta.difficulty)
			rival["name"] = str(names.pop_back())
			enemy_profiles.append(rival)
			_spawn_bot(i + 1, rival, false)
		opponent = {"name": "Deathmatch", "rating": int(enemy_profiles[0]["rating"]), "rank_index": 0,
			"rank": "WARMUP", "color": Color(0.95, 0.4, 0.8), "level": 1}
	else:
		for i in TEAM_SIZE - 1:
			var ally := Meta.make_opponent(Meta.difficulty)
			ally["name"] = str(names.pop_back())
			_spawn_bot(0, ally, true)
		var total := 0
		for i in TEAM_SIZE:
			var enemy := Meta.make_opponent(Meta.difficulty)
			enemy["name"] = str(names.pop_back())
			enemy_profiles.append(enemy)
			_spawn_bot(1, enemy, true)
			total += int(enemy["rating"])
		var avg := int(round(float(total) / float(TEAM_SIZE)))
		var ri := Meta.rank_index_for(avg)
		opponent = {
			"name": "%s's squad" % str(enemy_profiles[0]["name"]),
			"rating": avg,
			"rank_index": ri,
			"rank": str(Meta.RANKS[ri]["name"]),
			"color": Meta.RANKS[ri]["color"],
			"level": int(enemy_profiles[0]["level"]),
		}

	if net.is_host:
		_host_add_humans()
	_assign_roles()
	Bot.danger = {}
	_site_memory = {0: {"A": 0.0, "B": 0.0}, 1: {"A": 0.0, "B": 0.0}}
	for a: Actor in actors:
		a.died.connect(_on_actor_died.bind(a))
		a.damaged.connect(_on_actor_damaged.bind(a))
		if a is Bot and not (a is RemoteActor):
			(a as Bot).spotted.connect(func(e: Actor) -> void:
				_callout(a, "Contact%s! %s" % [_zone_suffix(e.global_position), e.weapon_name()]))
	if net.is_host:
		_host_wire_network()

	_spectate_cam = Camera3D.new()
	_spectate_cam.fov = 78.0
	world.add_child(_spectate_cam)

	if mode == "Bomb":
		_build_bomb_props()
	if mode == "Team DM":
		_clock = TDM_TIME
	elif mode == "Deathmatch":
		_clock = DM_TIME

	hud.set_mode(mode)
	menu.hide()
	hud.visible = true
	if net.is_host:
		net.send_start(current_map.get("name", map_name), mode, _roster())
	_begin_round()


func _spawn_bot(team_id: int, profile: Dictionary, team_colors: bool) -> Bot:
	var b := BotScene.instantiate() as Bot
	b.opponent = profile
	b.team = team_id
	b.team_colors = team_colors
	world.add_child(b)
	b.apply_difficulty(Meta.difficulty)
	bots.append(b)
	actors.append(b)
	return b


## Team 0 starts at spawn_a unless it is defending in Bomb mode.
func _team_on_side_a(team_id: int) -> bool:
	var player_side_a := _player_attacking if _rounds() else true
	return player_side_a if team_id == 0 else not player_side_a


func _spawn_point(team_id: int, index: int) -> Vector3:
	var a: Vector3 = current_map.get("spawn_a", Vector3(-25.0, 0.1, 0.0))
	var b: Vector3 = current_map.get("spawn_b", Vector3(25.0, 0.1, 0.0))
	var base := a if _team_on_side_a(team_id) else b
	# Two staggered rows so 5 players never stand in each other.
	var offsets := [Vector2(0.0, 0.0), Vector2(0.0, 3.0), Vector2(0.0, -3.0), Vector2(1.8, 1.5), Vector2(1.8, -1.5)]
	var o: Vector2 = offsets[index % offsets.size()]
	var inward := 1.0 if base.x < 0.0 else -1.0
	var p := base + Vector3(o.x * inward, 0.0, o.y)
	p.y = 0.1
	return p


func _yaw_towards(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)


func _begin_round() -> void:
	Actor.Nade.clear_all()
	if _rounds():
		_clear_drops()
		if net.is_host:
			net.event("undrop_all", {})
	var counts := [0, 0]
	var a: Vector3 = current_map.get("spawn_a", Vector3(-25.0, 0.1, 0.0))
	var b: Vector3 = current_map.get("spawn_b", Vector3(25.0, 0.1, 0.0))
	var eco := _rounds()
	for act: Actor in actors:
		act.eco_mode = eco
		if eco:
			if _reset_econ:
				act.money = Actor.START_MONEY
				act.keep_loadout = false
			else:
				act.keep_loadout = act.alive and _round_num > 0
	_reset_econ = false
	for act: Actor in actors:
		if mode == "Deathmatch":
			var dp := _safe_spawn(act.team)
			act.reset_actor(dp, randf() * TAU)
			continue
		var p := _spawn_point(act.team, counts[act.team])
		counts[act.team] += 1
		var enemy_side := b if _team_on_side_a(act.team) else a
		act.reset_actor(p, _yaw_towards(p, enemy_side))
	for bb: Bot in bots:
		bb.goal = Vector3.INF
		bb.goal_action = ""
		bb.goal_look = Vector3.INF
		bb.on_route = false
		bb.set_side_model(_team_on_side_a(bb.team))
		bb.set_bomb_carrier(false)
	for h: RemoteActor in humans:
		h.set_side_model(_team_on_side_a(h.team))
	_respawn.clear()
	_round_kills = 0
	_dmg_round.clear()
	_round_k.clear()
	_orders.clear()
	_killcam_t = 0.0
	hud.show_scoreboard(false)
	hud.set_hp(player.hp, Actor.MAX_HP)
	if bot != null:
		hud.set_enemy_hp(bot.hp, Actor.MAX_HP)
	hud.set_zoom(0)
	hud.set_progress("", -1.0)
	hud.set_objective("")
	_stop_spectating()
	if _rounds() and _knife_round:
		# Knife round: knives only, no bomb, no buying.
		for act: Actor in actors:
			act.apply_loadout({"weapons": [], "nades": [0, 0, 0], "money": act.money, "armor": 0, "helmet": false})
		if net.is_host:
			for h: RemoteActor in humans:
				net.event("loadout", {"lo": h.loadout_dict(), "w": Actor.W_KNIFE}, 0, h.peer_id)
		_bomb_state = "none"
		_bomb_carrier = null
		_clock = 60.0
		if _bomb_node != null:
			_bomb_node.visible = false
	elif mode == "Bomb":
		_setup_bomb_round()
		for bb: Bot in bots:
			bb.auto_buy()
	elif mode == "Hostage":
		_setup_hostage_round()
		for bb: Bot in bots:
			bb.auto_buy()
	elif mode == "Training":
		_setup_training()
	_buy_t = 0.0 if _knife_round else BUY_FREEZE + BUY_TIME
	hud.show_buy_menu(false)
	if _knife_round:
		hud.announce("KNIFE ROUND  ·  winners pick a side", Color(1.0, 0.8, 0.4))
	_update_score_hud()
	_timer = BUY_FREEZE if _rounds() else COUNTDOWN_TIME
	state = State.COUNTDOWN
	_center(str(ceili(_timer)))


# --- Main loop --------------------------------------------------------------

func _process(delta: float) -> void:
	if get_tree().paused:
		return  # round timers, bomb timer and respawns stop while paused
	if _net_client:
		_client_process(delta)
		return
	if net.is_host and state != State.MENU:
		net.host_tick(delta)
	if state == State.PLAYING:
		_tick_drops(delta)
	if player != null and is_instance_valid(player) and player.camera != null:
		hud.set_spread(player.current_spread(), player.camera.fov)
		_tick_buy(delta)

	if _fight_banner_t > 0.0:
		_fight_banner_t -= delta
		if _fight_banner_t <= 0.0 and state == State.PLAYING:
			_center("")

	match state:
		State.COUNTDOWN:
			_timer -= delta
			if _timer <= 0.0:
				for act: Actor in actors:
					act.set_frozen(false)
				state = State.PLAYING
				_center("FIGHT!")
				_fight_banner_t = 0.7
			else:
				_center(str(ceili(_timer)))
		State.PLAYING:
			if mode == "Team DM" or mode == "Deathmatch":
				_tick_tdm(delta)
			elif mode == "Bomb":
				_tick_bomb(delta)
			elif mode == "Hostage":
				_tick_hostage(delta)
			elif mode == "Training":
				_tick_training(delta)
		State.ROUND_OVER:
			if _rounds() and _bomb_state == "planted":
				_tick_bomb_visuals(delta)
			if _side_pick_t > 0.0:
				_side_pick_t -= delta
				if Input.is_physical_key_pressed(KEY_1):
					_side_pick_attack = true
				elif Input.is_physical_key_pressed(KEY_2):
					_side_pick_attack = false
				hud.set_objective("YOU PICK THE SIDE:   [1] ATTACK%s      [2] DEFEND%s" % [" <" if _side_pick_attack else "", "" if _side_pick_attack else " <"])
				# Team 0 attacks if the winning team (ours) chose attack.
				_player_attacking = _side_pick_attack if player.team == 0 else not _side_pick_attack
			_timer -= delta
			if _timer <= 0.0:
				if _match_done or _match_finished():
					_end_match()
				else:
					_begin_round()

	_update_touch()
	if state != State.MENU and state != State.MATCH_OVER:
		_update_spectator(delta)
		_update_score_hud()
		_update_radar(delta)
		_update_scoreboard()
		hud.set_mouse_hint(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and hud.touch == null)
	elif Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		# Menus always need a visible cursor.
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _rounds() -> bool:
	return mode == "Bomb" or mode == "Hostage"


func _match_finished() -> bool:
	match mode:
		"Bomb", "Hostage":
			return score_player >= BOMB_WINS or score_bot >= BOMB_WINS
		"Team DM", "Deathmatch":
			return _match_done
		"Training":
			return false
		_:
			return score_player >= WINS_NEEDED or score_bot >= WINS_NEEDED


func _alive(team_id: int) -> int:
	var n := 0
	for a: Actor in actors:
		if a.team == team_id and a.alive:
			n += 1
	return n


func _team_count(team_id: int) -> int:
	var n := 0
	for a: Actor in actors:
		if a.team == team_id:
			n += 1
	return n


func _fmt_time(t: float) -> String:
	var s := maxi(ceili(t), 0)
	return "%d:%02d" % [floori(s / 60.0), s % 60]


func _update_score_hud() -> void:
	if player == null:
		return
	match mode:
		"Duel":
			hud.set_score(score_player, score_bot)
			hud.set_sub_text("")
		"Team DM":
			hud.set_score_text("BLUE %d  -  %d RED" % [score_player, score_bot])
			hud.set_sub_text("FIRST TO %d   ·   %s" % [TDM_KILLS, _fmt_time(_clock)])
			hud.set_alive(_alive(0), _team_count(0), _alive(1), _team_count(1))
		"Training":
			var mins := maxf(_train_clock / 60.0, 0.05)
			var react := _train_react_sum / float(maxi(_train_kills, 1))
			var acc := 0.0 if _fired == 0 else float(_hit) / float(_fired) * 100.0
			hud.set_score_text("KILLS %d   ·   %.0f / MIN" % [_train_kills, float(_train_kills) / mins])
			hud.set_sub_text("AIM TRAINING   ·   AVG REACTION %.2f s   ·   ACCURACY %.0f%%   ·   ESC to quit" % [react if _train_kills > 0 else 0.0, acc])
		"Deathmatch":
			hud.set_score_text(_dm_score_text())
			hud.set_sub_text("WARMUP DEATHMATCH   ·   FIRST TO %d   ·   %s" % [DM_KILLS, _fmt_time(_clock)])
		"Bomb", "Hostage":
			hud.set_score_text("BLUE %d  -  %d RED" % [score_player, score_bot])
			var side := "ATTACK" if _player_attacking else "DEFEND"
			if mode == "Hostage":
				side = "RESCUE" if _player_attacking else "GUARD"
			if _knife_round:
				hud.set_sub_text("KNIFE ROUND   ·   %s" % _fmt_time(_clock))
			elif _bomb_state == "planted":
				hud.set_sub_text("%s   ·   BOMB PLANTED ON %s   ·   %s" % [side, _bomb_site, _fmt_time(_bomb_timer)], RED)
			else:
				hud.set_sub_text("%s   ·   ROUND %d   ·   %s" % [side, _round_num + 1, _fmt_time(_clock)])
			hud.set_alive(_alive(0), _team_count(0), _alive(1), _team_count(1))


func _on_player_shot(hit: bool, headshot: bool, killed: bool) -> void:
	_fired += 1
	if hit:
		_hit += 1
		if headshot:
			_headshots += 1
		hud.show_hitmarker(headshot, killed)


## Per-actor K/D for the scoreboard.
func _stat(a: Actor) -> Dictionary:
	if not _stats.has(a):
		_stats[a] = {"kills": 0, "deaths": 0, "assists": 0, "dmg": 0, "hs": 0, "mvp": 0, "rounds": 0}
	return _stats[a]


## Multi-kills within 4 s, headshot callouts and the Bomb-mode ACE (whole enemy team in one round).
func _on_player_kill(victim: Actor) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	_streak = _streak + 1 if now - _streak_t < 4.0 else 1
	_streak_t = now
	_round_kills += 1
	if _rounds() and _round_kills >= _team_count(1):
		hud.announce("ACE!", Color(1.0, 0.35, 0.9))
		Sounds.play("win")
		return
	var names := {2: "DOUBLE KILL", 3: "TRIPLE KILL", 4: "QUAD KILL", 5: "RAMPAGE!"}
	if _streak >= 2:
		hud.announce(str(names.get(mini(_streak, 5), "RAMPAGE!")), Color(1.0, 0.75, 0.2))
		Sounds.play("beep_high", 0.0, -2.0)
	elif victim.last_hit_head:
		hud.announce("HEADSHOT", Color(1.0, 0.9, 0.4))


func _update_scoreboard() -> void:
	var held := (_tab_held or Input.is_physical_key_pressed(KEY_TAB)) and state != State.MENU and state != State.MATCH_OVER
	if not held:
		if _board_open:
			hud.show_scoreboard(false)
			_board_open = false
		return
	_board_t -= get_process_delta_time()
	if _board_open and _board_t > 0.0:
		return
	_board_open = true
	_board_t = 0.25
	var rows: Array = []
	for a: Actor in actors:
		var s := _stat(a)
		var extra := ""
		if _rounds() and a == _bomb_carrier:
			extra = "   [BOMB]"
		var shots_k := maxi(int(s["kills"]), 1)
		var adr := float(s["dmg"]) / float(maxi(int(s["rounds"]), 1)) if _rounds() else float(s["dmg"])
		rows.append({"name": _actor_name(a), "kills": s["kills"], "deaths": s["deaths"], "assists": s["assists"],
			"dmg": int(round(adr)), "hs": int(round(100.0 * float(s["hs"]) / float(shots_k))), "mvp": s["mvp"],
			"team": 0 if mode == "Deathmatch" else (0 if a.team == player.team else 1),
			"alive": a.alive, "me": a == player, "extra": extra})
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if int(x["team"]) != int(y["team"]):
			return int(x["team"]) < int(y["team"])
		return int(x["kills"]) > int(y["kills"]))
	var title := "%s   ·   %s   ·   BLUE %d - %d RED" % [mode.to_upper(), last_map.to_upper(), score_player, score_bot]
	if mode == "Duel":
		title = "DUEL   ·   %s   ·   YOU %d - %d %s" % [last_map.to_upper(), score_player, score_bot, str(opponent.get("name", "BOT")).to_upper()]
	hud.show_scoreboard(true, title, rows)


## Radar: team-mates always, enemies only while spotted (seen by your team or heard firing).
func _update_radar(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	for e: Actor in _spotted.keys().duplicate():
		_spotted[e] = float(_spotted[e]) - delta
		if float(_spotted[e]) <= 0.0:
			_spotted.erase(e)
	# Enemies your team-mates can see show up on your radar too.
	for b: Actor in actors:
		if b is Bot and b != player and b.team == player.team and b.alive and (b as Bot)._target_vis and (b as Bot).target != null:
			_spotted[(b as Bot).target] = 1.5
	for a: Actor in actors:
		if a.team != player.team and a.alive and (a.is_loud() or _player_sees(a)):
			_spotted[a] = 1.5
	var pts: Array = []
	if _rounds():
		pts.append([_site_pos("A"), Color(1.0, 0.65, 0.25), "site_A"])
		pts.append([_site_pos("B"), Color(1.0, 0.65, 0.25), "site_B"])
		if _bomb_state == "dropped" or _bomb_state == "planted":
			pts.append([_bomb_pos, Color(1.0, 0.25, 0.15), "bomb"])
	if mode == "Hostage":
		for h: Dictionary in _hostages:
			if not bool(h["rescued"]):
				pts.append([h["pos"], Color(0.45, 1.0, 0.55), "bomb"])
	for a: Actor in actors:
		if a == player:
			continue
		if a.team == player.team:
			pts.append([a.global_position, Color(0.4, 0.8, 1.0) if a.alive else Color(0.4, 0.6, 0.8, 0.6), "ally" if a.alive else "dead"])
		elif a.alive and _spotted.has(a):
			pts.append([a.global_position, Color(1.0, 0.3, 0.28), "enemy"])
	hud.set_radar(player.global_position, player.rotation.y, pts)


func _player_sees(e: Actor) -> bool:
	if not player.alive or player.camera == null:
		return false
	var to := e.global_position + Vector3.UP * 1.2 - player.camera.global_position
	if to.length() > 70.0 or (-player.camera.global_transform.basis.z).dot(to.normalized()) < 0.55:
		return false
	var q := PhysicsRayQueryParameters3D.create(player.camera.global_position, e.global_position + Vector3.UP * 1.2)
	q.collision_mask = 1
	if Actor.Nade.sight_blocked(player.camera.global_position, e.global_position + Vector3.UP * 1.2):
		return false
	return world.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _actor_name(a: Actor) -> String:
	if a == null:
		return "BOMB"
	return "You" if a == player else a.display_name


func _on_actor_died(who: Actor) -> void:
	if state != State.PLAYING:
		return
	var killer := who.last_attacker
	if mode != "Duel":
		var good := who.team == 1
		hud.add_kill(_actor_name(killer), _actor_name(who), who.last_weapon if killer != null else "", who.last_hit_head, good, who == player or killer == player)
	if net.is_host:
		net.event("kill", {"k": killer.net_id if killer != null else -1, "v": who.net_id,
			"w": who.last_weapon if killer != null else "", "h": who.last_hit_head})
	if who == player:
		_deaths += 1
	if killer == player and who != player:
		_kills += 1
		_on_player_kill(who)
	_stat(who)["deaths"] += 1
	if killer != null and killer != who and killer.team != who.team:
		_stat(killer)["kills"] += 1
		_round_k[killer] = int(_round_k.get(killer, 0)) + 1
		if who.last_hit_head:
			_stat(killer)["hs"] += 1
	# Assists: anybody else on the killer's side who did 40+ damage to the victim.
	for att: Actor in _dmg_round.keys():
		if att != killer and att != who and att.team != who.team:
			var per: Dictionary = _dmg_round[att]
			if per.has(who) and int(per[who][0]) >= 40:
				_stat(att)["assists"] += 1
	if who is Bot and killer != null and killer != who and killer.team != who.team:
		Bot.remember_danger(who.team, killer.global_position)
	if who is Bot and not (who is RemoteActor) and killer != null and killer != who:
		_callout(who, "I'm down! %s%s" % [killer.weapon_name(), _zone_suffix(killer.global_position)], true)
	if who == player and killer != null and killer != who:
		_show_death_report(killer)
		_killcam = killer
		_killcam_t = 2.2 if not _rounds() else 3.0
	elif net.is_host and who is RemoteActor and killer != null and killer != who:
		net.event("report", {"text": _report_text(who, killer), "k": killer.net_id}, 0, (who as RemoteActor).peer_id)

	match mode:
		"Duel":
			state = State.ROUND_OVER
			_timer = ROUND_OVER_TIME
			if who == bot:
				score_player += 1
				_center("ROUND WON")
			else:
				score_bot += 1
				_center("ROUND LOST")
			for act: Actor in actors:
				act.set_frozen(true)
		"Training":
			if killer == player:
				_train_kills += 1
				_train_react_sum += _train_clock - float(_train_spawn_t.get(who, 0.0))
			_respawn[who] = 0.5
		"Deathmatch":
			_respawn[who] = DM_RESPAWN
			_drop_from(who)
			if killer != null and killer != who:
				score_player = int(_stat(player)["kills"])
				var top := 0
				for a: Actor in actors:
					if a != player:
						top = maxi(top, int(_stat(a)["kills"]))
				score_bot = top
				if int(_stat(killer)["kills"]) >= DM_KILLS:
					_finish_tdm()
		"Team DM":
			if killer != null and killer.team != who.team:
				if killer.team == 0:
					score_player += 1
				else:
					score_bot += 1
			_respawn[who] = RESPAWN_TIME
			_drop_from(who)
			if score_player >= TDM_KILLS or score_bot >= TDM_KILLS:
				_finish_tdm()
		"Bomb", "Hostage":
			_drop_from(who)
			if killer != null and killer != who and killer.team != who.team:
				killer.add_money(_kill_reward(who.last_weapon))
			if who == _bomb_carrier and _bomb_state == "carried":
				_drop_bomb(who.global_position)
			if who == _defuser:
				_defuser = null
				_defuse_t = 0.0
			_check_elimination()
	_update_score_hud()


# --- Team Deathmatch ----------------------------------------------------------

func _tick_tdm(delta: float) -> void:
	_clock -= delta
	_apply_orders()
	for a: Actor in _respawn.keys().duplicate():
		var t: float = float(_respawn[a]) - delta
		if a is RemoteActor and (a as RemoteActor).net_disconnected:
			_respawn.erase(a)
			continue
		if t <= 0.0:
			_respawn.erase(a)
			_respawn_actor(a)
		else:
			_respawn[a] = t
	if not player.alive and _respawn.has(player):
		_center("RESPAWN IN %d" % ceili(float(_respawn[player])))
	if _clock <= 0.0:
		_finish_tdm()


func _finish_tdm() -> void:
	_match_done = true
	state = State.ROUND_OVER
	_timer = ROUND_OVER_TIME + 0.5
	if mode == "Deathmatch":
		_center("TOP FRAGGER!" if score_player > score_bot else ("DRAW" if score_player == score_bot else "WARMUP OVER"))
	else:
		_center("VICTORY" if score_player > score_bot else ("DRAW" if score_player == score_bot else "DEFEAT"))
	for act: Actor in actors:
		act.set_frozen(true)


func _respawn_actor(a: Actor) -> void:
	_forget_damage(a)
	var p := _safe_spawn(a.team)
	var b: Vector3 = current_map.get("spawn_b", Vector3(25.0, 0.1, 0.0))
	var look := Vector3.ZERO if p.distance_to(Vector3.ZERO) > 6.0 else b
	a.reset_actor(p, _yaw_towards(p, look))
	a.set_frozen(false)
	a.spawn_protect = SPAWN_PROTECT
	if a == player:
		hud.set_hp(player.hp, Actor.MAX_HP)
		_center("")


## A navmesh point on the ground, far from enemies and out of their sight.
func _safe_spawn(team_id: int) -> Vector3:
	var map_rid := world.get_world_3d().navigation_map
	var space := world.get_world_3d().direct_space_state
	var best := _spawn_point(team_id, randi() % TEAM_SIZE)
	var best_score := -INF
	for i in 24:
		var p := NavigationServer3D.map_get_random_point(map_rid, 1, false)
		var lim := float(current_map.get("bounds", 42.0)) - 2.0
		if p.y > 0.8 or absf(p.x) > lim or absf(p.z) > lim:
			continue
		var nearest := INF
		var seen := false
		for e: Actor in actors:
			if e.team == team_id or not e.alive:
				continue
			nearest = minf(nearest, e.global_position.distance_to(p))
			var q := PhysicsRayQueryParameters3D.create(e.global_position + Vector3.UP * 1.5, p + Vector3.UP * 1.2)
			q.collision_mask = 1
			if space.intersect_ray(q).is_empty():
				seen = true
		var score := minf(nearest, 30.0) - (40.0 if seen else 0.0)
		if score > best_score:
			best_score = score
			best = Vector3(p.x, 0.1, p.z)
	return best


# --- Bomb mode ----------------------------------------------------------------

func _attack_team() -> int:
	return 0 if _player_attacking else 1


func _site_pos(site: String) -> Vector3:
	return current_map.get("site_a" if site == "A" else "site_b", Vector3.ZERO)


## "A" / "B" if the position is on a bomb site, else "".
func _site_at(pos: Vector3) -> String:
	for s: String in ["A", "B"]:
		var c := _site_pos(s)
		if Vector2(pos.x - c.x, pos.z - c.z).length() < SITE_RADIUS and absf(pos.y - c.y) < 1.5:
			return s
	return ""


func _build_bomb_props() -> void:
	for s: String in ["A", "B"]:
		var c := _site_pos(s)
		var ring := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = SITE_RADIUS
		cyl.bottom_radius = SITE_RADIUS
		cyl.height = 0.04
		ring.mesh = cyl
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.55, 0.15, 0.22)
		ring.material_override = mat
		ring.position = c + Vector3.UP * 0.03
		arena.add_child(ring)
		var edge := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = SITE_RADIUS - 0.08
		torus.outer_radius = SITE_RADIUS
		edge.mesh = torus
		var emat := StandardMaterial3D.new()
		emat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		emat.albedo_color = Color(1.0, 0.6, 0.2)
		edge.material_override = emat
		edge.scale = Vector3(1.0, 0.2, 1.0)
		edge.position = c + Vector3.UP * 0.04
		arena.add_child(edge)
		var tag := Label3D.new()
		tag.text = s
		tag.font_size = 200
		tag.pixel_size = 0.008
		tag.outline_size = 24
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.no_depth_test = true
		tag.modulate = Color(1.0, 0.65, 0.25, 0.75)
		tag.position = c + Vector3.UP * 3.4
		arena.add_child(tag)

	_bomb_node = Node3D.new()
	_bomb_node.visible = false
	arena.add_child(_bomb_node)
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.18, 0.30)
	body.mesh = box
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.20, 0.18, 0.16)
	body.material_override = bmat
	body.position = Vector3.UP * 0.09
	_bomb_node.add_child(body)
	var strip := MeshInstance3D.new()
	var sbox := BoxMesh.new()
	sbox.size = Vector3(0.30, 0.03, 0.12)
	strip.mesh = sbox
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(1.0, 0.15, 0.1)
	smat.emission_enabled = true
	smat.emission = Color(1.0, 0.1, 0.05)
	smat.emission_energy_multiplier = 3.0
	strip.material_override = smat
	strip.position = Vector3.UP * 0.2
	_bomb_node.add_child(strip)
	_bomb_light = OmniLight3D.new()
	_bomb_light.light_color = Color(1.0, 0.15, 0.1)
	_bomb_light.omni_range = 4.0
	_bomb_light.light_energy = 0.0
	_bomb_light.position = Vector3.UP * 0.4
	_bomb_node.add_child(_bomb_light)


func _setup_bomb_round() -> void:
	_bomb_state = "carried"
	_bomb_site = ""
	_plant_t = 0.0
	_defuse_t = 0.0
	_defuser = null
	_clock = BOMB_ROUND_TIME
	_bomb_timer = BOMB_TIMER
	# Bots remember where their attacks failed and lean toward the other site.
	var memo: Dictionary = _site_memory.get(_attack_team(), {"A": 0.0, "B": 0.0})
	var wa := 1.0 / (1.0 + float(memo["A"]))
	var wb := 1.0 / (1.0 + float(memo["B"]))
	_attack_site = "A" if randf() * (wa + wb) < wa else "B"
	# Sometimes: fake the other site first (noise + utility), then rotate and hit this one.
	_fake_site = ""
	_real_site = _attack_site
	if randf() < 0.3:
		_fake_site = "B" if _attack_site == "A" else "A"
		_attack_site = _fake_site
	_route_progress.clear()
	_round_t = 0.0
	_execute = false
	_hot_site = ""
	_hot_t = 0.0
	_assign_t = 0.0
	if _bomb_node != null:
		_bomb_node.visible = false
	if _player_attacking:
		_set_carrier(player)
	else:
		var attackers: Array[Bot] = []
		for b: Bot in bots:
			if b.team == _attack_team():
				attackers.append(b)
		_set_carrier(attackers[randi() % attackers.size()])


func _set_carrier(a: Actor) -> void:
	_bomb_carrier = a
	for b: Bot in bots:
		b.set_bomb_carrier(b == a)
	if a != null:
		_bomb_state = "carried"
		if _bomb_node != null:
			_bomb_node.visible = false


func _drop_bomb(pos: Vector3) -> void:
	_bomb_carrier = null
	_bomb_state = "dropped"
	_bomb_pos = Vector3(pos.x, pos.y, pos.z)
	for b: Bot in bots:
		b.set_bomb_carrier(false)
	if _bomb_node != null:
		_bomb_node.global_position = _bomb_pos
		_bomb_node.visible = true
	if _bomb_light != null:
		_bomb_light.light_energy = 0.6


func _tick_bomb(delta: float) -> void:
	if _knife_round:
		_clock -= delta
		if _clock <= 0.0:
			var w := 0 if _alive(0) > _alive(1) else (1 if _alive(1) > _alive(0) else randi() % 2)
			_round_end(w, "TIME RAN OUT")
		return
	_round_t += delta
	_hot_t = maxf(_hot_t - delta, 0.0)
	if _hot_t <= 0.0:
		_hot_site = ""
	_assign_t -= delta
	if _assign_t <= 0.0:
		_assign_t = 0.4
		_assign_bomb_goals()
		_apply_orders()

	var hint := ""
	match _bomb_state:
		"carried":
			_clock -= delta
			var c := _bomb_carrier
			if c != null and c.alive:
				var site := _site_at(c.global_position)
				if site != "" and c.wants_use() and c.is_on_floor():
					c.busy = true
					_plant_t += delta
					if c == player:
						hud.set_progress("PLANTING THE BOMB", _plant_t / PLANT_TIME)
					if _plant_t >= PLANT_TIME:
						_plant(c, site)
				else:
					c.busy = false
					_plant_t = 0.0
					if c == player:
						hud.set_progress("", -1.0)
				if c == player and _bomb_state == "carried":
					hint = "HOLD [E] TO PLANT ON %s" % site if site != "" else "YOU HAVE THE BOMB  ·  PLANT IT ON A OR B"
			if _clock <= 0.0 and _bomb_state != "planted":
				_round_end(1 - _attack_team(), "TIME RAN OUT")
		"dropped":
			_clock -= delta
			for a: Actor in actors:
				if a.alive and a.team == _attack_team() and a.global_position.distance_to(_bomb_pos) < PICKUP_RADIUS:
					_set_carrier(a)
					if a == player:
						Sounds.play("beep_high")
					break
			if _player_attacking and _bomb_state == "dropped":
				hint = "THE BOMB WAS DROPPED  ·  PICK IT UP"
			if _clock <= 0.0:
				_round_end(1 - _attack_team(), "TIME RAN OUT")
		"planted":
			_tick_bomb_visuals(delta)
			_bomb_timer -= delta
			_tick_defuse(delta)
			if not _player_attacking and player.alive and _bomb_state == "planted":
				var near := player.global_position.distance_to(_bomb_pos) < DEFUSE_RADIUS
				if _defuser != player:
					hint = "HOLD [E] TO DEFUSE" if near else "THE BOMB IS PLANTED ON %s  ·  DEFUSE IT" % _bomb_site
			if _bomb_state == "planted" and _bomb_timer <= 0.0:
				_explode()
	if _defuser != player and not (_bomb_carrier == player and _plant_t > 0.0):
		hud.set_progress("", -1.0)
	hud.set_objective(hint)


func _tick_defuse(delta: float) -> void:
	if _defuser != null and (not _defuser.alive or not _defuser.wants_use()
			or _defuser.global_position.distance_to(_bomb_pos) > DEFUSE_RADIUS):
		_defuser.busy = false
		_defuser = null
		_defuse_t = 0.0
	if _defuser == null:
		for a: Actor in actors:
			if a.alive and a.team != _attack_team() and a.wants_use() and a.is_on_floor() \
					and a.global_position.distance_to(_bomb_pos) < DEFUSE_RADIUS:
				_defuser = a
				_defuse_t = 0.0
				break
	if _defuser != null:
		_defuser.busy = true
		_defuse_t += delta
		if _defuser == player:
			hud.set_progress("DEFUSING", _defuse_t / DEFUSE_TIME)
		if _defuse_t >= DEFUSE_TIME:
			_defuser.busy = false
			_bomb_state = "done"
			if _bomb_light != null:
				_bomb_light.light_energy = 0.0
			Sounds.play("defuse")
			_round_end(1 - _attack_team(), "BOMB DEFUSED BY %s" % _actor_name(_defuser).to_upper())


func _tick_bomb_visuals(delta: float) -> void:
	_beep_t -= delta
	if _beep_t <= 0.0:
		var frac := clampf(_bomb_timer / BOMB_TIMER, 0.0, 1.0)
		_beep_t = lerpf(0.12, 1.0, frac)
		Sounds.play_at("bomb_beep", _bomb_pos, 0.0, 2.0)
		if _bomb_light != null:
			_bomb_light.light_energy = 3.0
	if _bomb_light != null:
		_bomb_light.light_energy = maxf(_bomb_light.light_energy - delta * 14.0, 0.2)


func _plant(c: Actor, site: String) -> void:
	c.busy = false
	_plant_t = 0.0
	_bomb_carrier = null
	_bomb_state = "planted"
	c.add_money(300)
	if c is Bot:
		_callout(c, "Bomb planted on %s, play the bomb!" % site, true)
	_bomb_site = site
	_bomb_timer = BOMB_TIMER
	_bomb_pos = Vector3(c.global_position.x, c.global_position.y, c.global_position.z) - c.global_transform.basis.z * 0.6
	for b: Bot in bots:
		b.set_bomb_carrier(false)
	if _bomb_node != null:
		_bomb_node.global_position = _bomb_pos
		_bomb_node.visible = true
	Sounds.play("plant")
	hud.set_progress("", -1.0)
	hud.add_kill(_actor_name(c), "SITE " + site, "PLANTED", false, c.team == 0, c == player)
	_center("BOMB PLANTED")
	_fight_banner_t = 1.2
	_assign_t = 0.0
	_check_elimination()


func _explode() -> void:
	_bomb_state = "done"
	Sounds.play("explosion", 0.0, 2.0)
	if _bomb_node != null:
		_bomb_node.visible = false
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.6, 0.3)
	flash.light_energy = 16.0
	flash.omni_range = 22.0
	arena.add_child(flash)
	flash.global_position = _bomb_pos + Vector3.UP * 1.5
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	ball.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.55, 0.2, 0.85)
	ball.material_override = mat
	arena.add_child(ball)
	ball.global_position = _bomb_pos + Vector3.UP
	var tw := ball.create_tween().set_parallel(true)
	tw.tween_property(ball, "scale", Vector3.ONE * BOMB_KILL_RADIUS * 0.7, 0.6).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.9)
	tw.tween_property(flash, "light_energy", 0.0, 1.2)
	tw.chain().tween_callback(ball.queue_free)
	tw.chain().tween_callback(flash.queue_free)
	_round_end(_attack_team(), "THE BOMB EXPLODED")
	for a: Actor in actors:
		var d := a.global_position.distance_to(_bomb_pos)
		if a.alive and d < BOMB_KILL_RADIUS:
			a.take_damage(int(round(lerpf(200.0, 40.0, d / BOMB_KILL_RADIUS))), false, _bomb_pos, null)


func _check_elimination() -> void:
	if state != State.PLAYING:
		return
	var atk := _attack_team()
	var def := 1 - atk
	if _alive(def) == 0:
		_round_end(atk, "DEFENDERS ELIMINATED")
	elif _alive(atk) == 0 and _bomb_state != "planted":
		_round_end(def, "ATTACKERS ELIMINATED")


func _round_end(winner: int, reason: String) -> void:
	if state != State.PLAYING:
		return
	if _knife_round:
		_end_knife_round(winner)
		return
	state = State.ROUND_OVER
	_timer = BOMB_ROUND_OVER_TIME
	if winner == 0:
		score_player += 1
	else:
		score_bot += 1
	_round_num += 1
	var won := winner == 0
	_center("ROUND WON" if won else "ROUND LOST")
	hud.set_objective(reason)
	hud.set_progress("", -1.0)
	Sounds.play("win" if won else "loss")
	for act: Actor in actors:
		act.busy = false
		act.set_frozen(true)
	_round_mvp(winner)
	if _rounds() and not _site_memory.is_empty():
		var atk_t := _attack_team()
		var memo: Dictionary = _site_memory[atk_t]
		var tried := _real_site if _real_site != "" else _attack_site
		if winner != atk_t:
			memo[tried] = float(memo[tried]) + 1.0
		else:
			memo[tried] = maxf(float(memo[tried]) - 0.5, 0.0)
	# Economy: winners get the win reward, losers a loss bonus that grows with
	# consecutive losses; attackers who planted get a bit extra even if they lost.
	var loser := 1 - winner
	_loss_streak[winner] = 0
	_loss_streak[loser] = mini(int(_loss_streak[loser]) + 1, 5)
	var atk := _attack_team()
	for act: Actor in actors:
		if act.team == winner:
			act.add_money(WIN_REWARD)
		else:
			act.add_money(LOSS_BASE + LOSS_STEP * (int(_loss_streak[loser]) - 1))
			if act.team == atk and (_bomb_state == "planted" or _bomb_state == "done"):
				act.add_money(PLANT_BONUS)
	if _round_num == BOMB_HALF and not _match_finished():
		_reset_econ = true
		_player_attacking = not _player_attacking
		hud.set_objective(reason + "   ·   SWITCHING SIDES")
	_update_score_hud()


## Gives every bot its job for the current bomb situation.
func _assign_bomb_goals() -> void:
	var atk := _attack_team()
	var site_c := _site_pos(_attack_site)
	var a: Vector3 = current_map.get("spawn_a", Vector3(-25.0, 0.1, 0.0))
	var mid: Vector3 = current_map.get("mid", Vector3.ZERO)
	var routes: Array = (current_map.get("routes", {}) as Dictionary).get(_attack_site, [])
	var attackers: Array[Bot] = []
	var defenders: Array[Bot] = []
	for b: Bot in bots:
		if not b.alive:
			continue
		if b.team == atk:
			attackers.append(b)
		else:
			defenders.append(b)

	# Attackers.
	var fetcher: Bot = null
	if _bomb_state == "dropped":
		var best := INF
		for b: Bot in attackers:
			var d := b.global_position.distance_to(_bomb_pos)
			if d < best:
				best = d
				fetcher = b
	# Stack, then execute: attackers wait at the end of their lane until most of the
	# team is in place (or 30 s pass / a fight starts), then flash + smoke and go in together.
	var waiting := 0
	var laning := 0
	var fighting := false
	for i in attackers.size():
		var b := attackers[i]
		if b._target_vis:
			fighting = true
		if not routes.is_empty() and _bomb_state != "planted" and b != fetcher and b.role != "lurker":
			laning += 1
			var route: Array = routes[i % routes.size()]
			if int(_route_progress.get(b, 0)) >= route.size():
				waiting += 1
	var human_attacker := player != null and player.alive and player.team == atk
	if not _execute and _bomb_state != "planted" and (routes.is_empty() or _round_t > 30.0 or fighting \
			or (laning > 0 and waiting >= maxi(1, int(ceil(float(laning) * 0.75)))) or human_attacker and _round_t > 18.0):
		_execute = true
		_execute_utility(attackers, site_c)
		if _fake_site != "":
			# That was the fake: everyone rotates to the real site, straight there.
			_attack_site = _real_site
			_fake_site = ""
			site_c = _site_pos(_attack_site)
			routes = []
			for b: Bot in attackers:
				_route_progress[b] = 999
			if not attackers.is_empty():
				_callout(attackers[0], "That was the fake! Rotate to %s!" % _attack_site, true)
		if not attackers.is_empty():
			_callout(attackers[0], "Go go go! Hitting %s" % _attack_site, true)
	for i in attackers.size():
		var b := attackers[i]
		var off := Vector3(cos(float(i) * 2.1), 0.0, sin(float(i) * 2.1)) * 2.2
		b.goal_look = mid + Vector3.UP * 1.5
		# Walk the attacker's lane first (long / short / tunnels), then go to the site.
		# The lurker walks the OTHER site's lane alone: pressure and flanks.
		var lane_routes := routes
		if b.role == "lurker" and _bomb_state != "planted" and not _execute:
			var other := "B" if _attack_site == "A" else "A"
			lane_routes = (current_map.get("routes", {}) as Dictionary).get(other, routes)
		var wp := _next_waypoint(b, i, lane_routes)
		b.on_route = _bomb_state != "planted" and b != fetcher and wp != Vector3.INF
		if b.on_route:
			b.goal = wp
			b.goal_action = ""
			continue
		if not _execute and _bomb_state != "planted" and b != fetcher and not routes.is_empty():
			# Lane walked: hold the stack point, watching the site, until the team is ready.
			var route2: Array = lane_routes[i % lane_routes.size()]
			b.goal = route2[route2.size() - 1]
			b.goal_action = "hold"
			b.goal_look = site_c + Vector3.UP * 1.5
			continue
		if _bomb_state == "planted":
			b.goal = _bomb_pos + off
			b.goal_action = "hold"
		elif b == _bomb_carrier:
			b.goal = site_c
			b.goal_action = "plant"
		elif b == fetcher:
			b.goal = _bomb_pos
			b.goal_action = ""
		else:
			b.goal = site_c + off
			b.goal_action = "hold"

	# Defenders: who saw or heard attackers near a site? That site is "hot" for 20 s.
	var sa0 := _site_pos("A")
	var sb0 := _site_pos("B")
	var threat_at_bomb := false
	for b: Bot in defenders:
		var seen := Vector3.INF
		if b._target_vis and b.target != null:
			seen = b.target.global_position
		elif b._last_known != Vector3.INF and b._last_known_t < 1.5:
			seen = b._last_known
		if seen == Vector3.INF:
			continue
		if _bomb_state == "planted" and seen.distance_to(_bomb_pos) < 28.0:
			threat_at_bomb = true
		for s: String in ["A", "B"]:
			if seen.distance_to(sa0 if s == "A" else sb0) < 24.0:
				if _hot_site != s:
					_callout(b, "Enemies at %s! Rotate!" % s, true)
				_hot_site = s
				_hot_t = 20.0
	var defuser: Bot = null
	if _bomb_state == "planted":
		var best := INF
		for b: Bot in defenders:
			var d := b.global_position.distance_to(_bomb_pos)
			if d < best:
				best = d
				defuser = b
	for i in defenders.size():
		var b := defenders[i]
		b.goal_look = a + Vector3.UP * 1.5
		if _bomb_state == "planted":
			if b == defuser:
				# Only start the defuse when nobody is shooting at the bomb, unless time is short.
				if threat_at_bomb and _bomb_timer > 9.0:
					b.goal = _bomb_pos + Vector3(1.5, 0.0, 1.5)
					b.goal_action = "hold"
				else:
					b.goal = _bomb_pos
					b.goal_action = "defuse"
					if b.global_position.distance_to(_bomb_pos) < 3.0:
						_callout(b, "Defusing, cover me!")
			else:
				b.goal = _bomb_pos + Vector3(2.0, 0.0, 2.0 * float(i - 1))
				b.goal_action = "hold"
		else:
			# 5v5: two on A, two on B, one anchoring mid (fewer bots fill A, B, mid first).
			var sa := _site_pos("A")
			var sb := _site_pos("B")
			var spots: Array = current_map.get("defend_spots", [sa, sb, mid + Vector3(6.0, 0.0, 0.0), sa + Vector3(3.0, 0.0, -2.0 * signf(sa.z)), sb + Vector3(3.0, 0.0, -2.0 * signf(sb.z))])
			b.goal = spots[i % spots.size()]
			b.goal_action = "hold"
	# Rotations: when a site is hot, up to two defenders from elsewhere (mid first)
	# run over to help; one anchor always stays on the other site.
	if _hot_site != "" and _bomb_state != "planted":
		var hot := sa0 if _hot_site == "A" else sb0
		var helpers: Array[Bot] = []
		for b: Bot in defenders:
			if b.goal.distance_to(hot) > 14.0:
				helpers.append(b)
		helpers.sort_custom(func(x: Bot, y: Bot) -> bool:
			return x.global_position.distance_to(hot) < y.global_position.distance_to(hot))
		var slots := [Vector3(3.0, 0.0, 2.5), Vector3(-3.0, 0.0, -2.5)]
		for k in mini(2, helpers.size() - 1 if helpers.size() > 1 else helpers.size()):
			helpers[k].goal = hot + slots[k]
			helpers[k].goal_action = "hold"


# --- Online play ---------------------------------------------------------------------

func _center(text: String) -> void:
	hud.show_center(text)
	if net != null and net.is_host:
		net.event("center", {"text": text})


## Host: each player in the lobby takes the place of a bot (friends on the other team by
## default, alternating if there are several).
func _host_add_humans() -> void:
	var player_name: String = net.my_name
	player.display_name = player_name
	var k := 0
	for peer: int in net.lobby.keys():
		if peer == 1:
			continue
		var t := 1 if friends_vs_host else 0
		if k % 2 == 1:
			t = 1 - t
		if mode == "Deathmatch":
			t = 20 + k
		k += 1
		# Remove one bot of that team to keep the teams 5 v 5.
		for b: Bot in bots:
			if b.team == t or (mode == "Deathmatch" and b.team > 0 and b.team < 20):
				bots.erase(b)
				actors.erase(b)
				b.queue_free()
				break
		var r := BotScene.instantiate()
		r.set_script(RemoteScript)
		var ra := r as RemoteActor
		ra.net_role = "proxy"
		ra.peer_id = peer
		ra.team = t
		ra.team_colors = true
		ra.opponent = {"name": str(net.lobby[peer]), "rank": "PLAYER", "level": 1, "rank_index": 0}
		world.add_child(ra)
		humans.append(ra)
		actors.append(ra)


func _host_wire_network() -> void:
	for i in actors.size():
		var a: Actor = actors[i]
		a.net_id = i
		_by_id[i] = a
		_wire_actor(a)


func _wire_actor(a: Actor) -> void:
	a.fired.connect(_net_on_fired.bind(a))
	a.threw.connect(_net_on_threw.bind(a))
	a.respawned.connect(_net_on_respawned.bind(a))
	a.died.connect(_net_on_died.bind(a))
	if a is RemoteActor:
		var ra := a as RemoteActor
		ra.health_changed.connect(func(hp: int, _m: int) -> void:
			net.event("hurt", {"hp": hp, "dir": ra.last_hit_dir, "head": ra.last_hit_head}, 0, ra.peer_id))


## Host: somebody joined while a match is running. They take over a bot's slot (same id),
## sit out the current round in round modes, and get the whole match sent to them.
func net_join_midgame(peer: int) -> void:
	if not net.is_host or state == State.MENU or state == State.MATCH_OVER or mode == "Training" or mode == "Duel":
		return
	if _proxy_for(peer) != null:
		return
	var want_team := 1 if friends_vs_host else 0
	if humans.size() % 2 == 1:
		want_team = 1 - want_team
	var victim: Bot = null
	for b: Bot in bots:
		if b is RemoteActor:
			continue
		if mode == "Deathmatch" or b.team == want_team:
			if victim == null or (victim.alive and not b.alive):
				victim = b
	if victim == null:
		for b: Bot in bots:
			if not (b is RemoteActor):
				victim = b
				break
	if victim == null:
		return
	var idx := actors.find(victim)
	var nid := victim.net_id
	if victim == _bomb_carrier and _bomb_state == "carried":
		_drop_bomb(victim.global_position)
	var r := BotScene.instantiate()
	r.set_script(RemoteScript)
	var ra := r as RemoteActor
	ra.net_role = "proxy"
	ra.peer_id = peer
	ra.team = victim.team
	ra.team_colors = true
	ra.eco_mode = victim.eco_mode
	ra.opponent = {"name": str(net.lobby.get(peer, "Player")), "rank": "PLAYER", "level": 1, "rank_index": 0}
	world.add_child(ra)
	ra.global_position = victim.global_position
	ra.net_id = nid
	actors[idx] = ra
	_by_id[nid] = ra
	humans.append(ra)
	bots.erase(victim)
	_stats.erase(victim)
	victim.queue_free()
	ra.died.connect(_on_actor_died.bind(ra))
	ra.damaged.connect(_on_actor_damaged.bind(ra))
	_wire_actor(ra)
	ra.set_side_model(_team_on_side_a(ra.team))
	# Round modes: wait for the next round. Respawn modes: in after a second.
	ra.alive = false
	ra.hp = 0
	if _rounds():
		ra.visible = false
	else:
		_respawn[ra] = 1.0
	net.start_match.rpc_id(peer, current_map.get("name", last_map), mode, _roster())
	for d: Dictionary in _drops:
		net.event("drop", {"id": d["id"], "w": d["w"], "pos": (d["node"] as Node3D).global_position}, 0, peer)
	net.event("replace", {"id": nid, "name": ra.display_name}, peer)
	hud.chat("%s joined the match" % ra.display_name, Color(0.6, 1.0, 0.7))


func _roster() -> Array:
	var out := []
	for a: Actor in actors:
		var prof: Dictionary = (a as Bot).opponent if a is Bot else {"name": a.display_name, "rank": "PLAYER", "level": 1, "rank_index": 0}
		out.append({"id": a.net_id, "team": a.team, "name": a.display_name,
			"peer": (a as RemoteActor).peer_id if a is RemoteActor else (1 if a == player else 0),
			"profile": prof})
	return out


func _net_on_fired(origin: Vector3, dirs: Array, w: int, a: Actor) -> void:
	net.event("shot", {"id": a.net_id, "o": origin, "d": dirs, "w": w}, (a as RemoteActor).peer_id if a is RemoteActor else 0)


func _net_on_threw(kind: int, origin: Vector3, vel: Vector3, a: Actor) -> void:
	net.event("nade", {"id": a.net_id, "k": kind, "o": origin, "v": vel}, (a as RemoteActor).peer_id if a is RemoteActor else 0)


func _net_on_respawned(a: Actor) -> void:
	a.visible = true
	net.event("respawn", {"id": a.net_id, "pos": a.global_position, "yaw": a.rotation.y,
		"atk": _team_on_side_a(a.team), "lo": a.loadout_dict(), "w": a.weapon})


func _net_on_died(a: Actor) -> void:
	net.event("died", {"id": a.net_id, "push": a.last_hit_dir, "h": a.last_hit_head, "w": a.last_weapon})


func _proxy_for(peer: int) -> RemoteActor:
	for h: RemoteActor in humans:
		if h.peer_id == peer:
			return h
	return null


func net_client_state(peer: int, pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool, w: int, use: bool) -> void:
	var p := _proxy_for(peer)
	if p != null and p.alive:
		p.net_state(pos, yaw, pitch, vel, crouch, w, use)


func net_client_fire(peer: int, origin: Vector3, dirs: Array, w: int) -> void:
	var p := _proxy_for(peer)
	if p != null and state == State.PLAYING:
		p.remote_fire(origin, dirs, w)


func net_client_throw(peer: int, kind: int, origin: Vector3, vel: Vector3) -> void:
	var p := _proxy_for(peer)
	if p != null and state == State.PLAYING:
		p.remote_throw(kind, origin, vel)


func net_client_buy(peer: int, item: String) -> void:
	var p := _proxy_for(peer)
	if p == null or not p.alive or (_rounds() and _buy_t <= 0.0):
		return
	if p.buy(item, not _rounds()):
		net.event("loadout", {"lo": p.loadout_dict(), "w": p.weapon}, 0, peer)


func net_peer_left(peer: int) -> void:
	var p := _proxy_for(peer)
	if p == null:
		return
	p.net_disconnected = true
	if p.alive and state != State.MENU:
		p.take_damage(999, false, p.global_position, null)
	p.visible = false


## Host -> clients, 20 times a second: every body and the round state.
func net_snapshot() -> Dictionary:
	var bodies := []
	for a: Actor in actors:
		var flags := (1 if a.alive else 0) | (2 if a.is_crouching else 0) | (4 if a.frozen else 0) \
			| (8 if a.busy else 0)
		var pitch := 0.0
		if a.camera != null:
			pitch = a.camera.rotation.x
		bodies.append([a.net_id, a.global_position, a.rotation.y, pitch, a.velocity, flags, a.weapon, a.hp, a.money, a.armor, a.helmet])
	return {
		"b": bodies, "st": state, "sp": score_player, "sb": score_bot, "rn": _round_num, "clk": _clock,
		"bs": _bomb_state, "bp": _bomb_pos, "bsite": _bomb_site, "bt": _bomb_timer,
		"car": _bomb_carrier.net_id if _bomb_carrier != null else -1, "pt": _plant_t,
		"def": _defuser.net_id if _defuser != null else -1, "dt": _defuse_t,
		"atk": _attack_team() if _rounds() else 0, "buy": _buy_t, "mode": mode,
		"stats": _stats_for_net(),
		"hos": _hostages.map(func(h: Dictionary) -> Array:
			return [h["pos"], (h["carrier"] as Actor).net_id if h["carrier"] != null and is_instance_valid(h["carrier"]) else -1, h["rescued"]]),
	}


func _stats_for_net() -> Array:
	var out := []
	for a: Actor in actors:
		var s := _stat(a)
		out.append([a.net_id, s["kills"], s["assists"], s["deaths"], s["dmg"], s["hs"], s["mvp"], s["rounds"]])
	return out


# --- Client side ------------------------------------------------------------------------

## Client: build the same match the host started and wait for its snapshots.
var _joined_ms := 0


func net_client_start(map_name: String, mode_name: String, roster: Array, my_peer: int) -> void:
	_clear_match()
	_joined_ms = Time.get_ticks_msec()
	_net_client = true
	mode = mode_name
	score_player = 0
	score_bot = 0
	_round_num = 0
	Actor.Fx.splat_texture()
	current_map = MapData.get_map(map_name)
	arena = Arena.new()
	world.add_child(arena)
	arena.build(current_map)
	if _sun != null:
		_sun.light_color = current_map.get("sun", Color(1.0, 0.93, 0.80))
	if _sky_mat != null:
		_sky_mat.sky_top_color = current_map.get("sky", Color(0.28, 0.48, 0.78))
	hud.set_radar_map(current_map)
	for r: Dictionary in roster:
		var a: Actor
		if int(r["peer"]) == my_peer:
			player = PlayerScene.instantiate() as PeakPlayer
			player.team = int(r["team"])
			player.cosmetic = true
			world.add_child(player)
			player.display_name = str(r["name"])
			player.health_changed.connect(hud.set_hp)
			player.weapon_changed.connect(hud.set_weapon)
			player.zoom_changed.connect(hud.set_zoom)
			player.grenades_changed.connect(hud.set_grenades)
			player.shot.connect(_on_player_shot)
			player.fired.connect(func(o: Vector3, d: Array, w: int) -> void: net.c_fire.rpc_id(1, o, d, w))
			player.threw.connect(func(k: int, o: Vector3, v: Vector3) -> void: net.c_throw.rpc_id(1, k, o, v))
			a = player
		else:
			var b := BotScene.instantiate()
			b.set_script(RemoteScript)
			var ra := b as RemoteActor
			ra.net_role = "puppet"
			ra.cosmetic = true
			ra.team = int(r["team"])
			ra.team_colors = true
			ra.opponent = r["profile"]
			world.add_child(ra)
			ra.display_name = str(r["name"])
			a = ra
		a.net_id = int(r["id"])
		a.eco_mode = _rounds()
		_by_id[a.net_id] = a
		actors.append(a)
	if not hud.buy_pressed.is_connected(_on_buy_pressed):
		hud.buy_pressed.connect(_on_buy_pressed)
	_spectate_cam = Camera3D.new()
	_spectate_cam.fov = 78.0
	world.add_child(_spectate_cam)
	if mode == "Bomb":
		_build_bomb_props()
	hud.set_mode(mode)
	menu.hide()
	hud.visible = true
	state = State.COUNTDOWN
	_grab_mouse()


func net_apply_snapshot(data: Dictionary) -> void:
	if not _net_client or player == null:
		return
	_snap = data
	state = int(data["st"])
	score_player = int(data["sp"])
	score_bot = int(data["sb"])
	_round_num = int(data["rn"])
	_clock = float(data["clk"])
	_buy_t = float(data["buy"])
	_bomb_state = str(data["bs"])
	_bomb_pos = data["bp"]
	_bomb_site = str(data["bsite"])
	_bomb_timer = float(data["bt"])
	_client_hostages(data.get("hos", []))
	for st: Array in data.get("stats", []):
		var who: Actor = _by_id.get(int(st[0]))
		if who != null:
			_stats[who] = {"kills": st[1], "assists": st[2], "deaths": st[3], "dmg": st[4], "hs": st[5], "mvp": st[6], "rounds": st[7]}
	for e: Array in data["b"]:
		var a: Actor = _by_id.get(int(e[0]))
		if a == null:
			continue
		var flags: int = e[5]
		if a == player:
			# Joined mid-round: sit out (spectate) until the host respawns us.
			if not bool(flags & 1) and player.alive and Time.get_ticks_msec() - _joined_ms < 3000:
				player.alive = false
				player.hp = 0
				hud.set_hp(0, Actor.MAX_HP)
				hud.show_center("YOU JOIN NEXT ROUND")
			if player.frozen != bool(flags & 4):
				player.set_frozen(bool(flags & 4))
			player.busy = bool(flags & 8)
			player.money = int(e[8])
			player.armor = int(e[9])
			player.helmet = bool(e[10])
			if player.alive and int(e[7]) != player.hp and int(e[7]) > 0:
				player.hp = int(e[7])
				player.health_changed.emit(player.hp, Actor.MAX_HP)
		else:
			var ra := a as RemoteActor
			ra.net_state(e[1], e[2], e[3], e[4], bool(flags & 2), int(e[6]), false)
			ra.hp = int(e[7])
			ra.frozen = bool(flags & 4)
			ra.set_bomb_carrier(int(data["car"]) == ra.net_id and _bomb_state == "carried")


func net_on_event(kind: String, d: Dictionary) -> void:
	if not _net_client:
		if kind == "end" and state == State.MENU:
			return
		return
	var a: Actor = _by_id.get(int(d.get("id", -99)))
	match kind:
		"shot":
			if a != null and a != player:
				(a as RemoteActor).cosmetic_fire(d["o"], d["d"], int(d["w"]))
		"nade":
			if a != null and a != player:
				Actor.Nade.throw(world, a, int(d["k"]), d["o"], d["v"], true)
		"respawn":
			if a != null:
				a.reset_actor(d["pos"], float(d["yaw"]))
				if a == player:
					player.apply_loadout(d["lo"], int(d["w"]))
					hud.set_hp(player.hp, Actor.MAX_HP)
					_stop_spectating()
				else:
					(a as RemoteActor).set_side_model(bool(d["atk"]))
		"died":
			if a != null and a.alive:
				a.last_hit_dir = d["push"]
				a.last_hit_head = bool(d["h"])
				a.last_weapon = str(d["w"])
				a.hp = 0
				a.health_changed.emit(0, Actor.MAX_HP)
				a._die()
		"hurt":
			if player != null and player.alive:
				player.hp = int(d["hp"])
				player.health_changed.emit(player.hp, Actor.MAX_HP)
				player.last_hit_dir = d["dir"]
				if player.hp > 0:
					player._on_damaged(bool(d["head"]), player.global_position - (d["dir"] as Vector3) * 5.0)
		"loadout":
			player.apply_loadout(d["lo"], int(d["w"]))
		"report":
			hud.show_report(str(d["text"]), 6.0)
		"replace":
			var ra := a as RemoteActor
			if ra != null:
				ra.display_name = str(d["name"])
				if ra._nameplate != null:
					ra._nameplate.text = "%s\nPLAYER" % str(d["name"])
			hud.chat("%s joined the match" % str(d["name"]), Color(0.6, 1.0, 0.7))
		"feed":
			hud.chat(str(d["text"]), Color(1.0, 0.85, 0.4))
		"chat":
			if int(d.get("team", -1)) == player.team:
				hud.chat(str(d["text"]))
		"drop":
			_spawn_drop(int(d["w"]), 0, 0, d["pos"], int(d["id"]))
		"undrop":
			for dd: Dictionary in _drops.duplicate():
				if int(dd["id"]) == int(d["id"]):
					_remove_drop(dd)
		"undrop_all":
			_clear_drops()
		"center":
			var t: String = d["text"]
			if player != null and player.team == 1:
				# The host's words are from team BLUE's side.
				t = {"ROUND WON": "ROUND LOST", "ROUND LOST": "ROUND WON", "VICTORY": "DEFEAT", "DEFEAT": "VICTORY"}.get(t, t)
			hud.show_center(t)
		"kill":
			var killer: Actor = _by_id.get(int(d["k"]))
			var victim: Actor = _by_id.get(int(d["v"]))
			if victim != null:
				hud.add_kill(_name_for(killer), _name_for(victim), str(d["w"]), bool(d["h"]),
					victim.team != player.team, killer == player or victim == player)
				if victim == player and killer != null and killer != player:
					_killcam = killer
					_killcam_t = 2.2 if not _rounds() else 3.0
		"end":
			var mine := int(d["sp"]) if player.team == 0 else int(d["sb"])
			var theirs := int(d["sb"]) if player.team == 0 else int(d["sp"])
			hud.show_center("VICTORY" if mine > theirs else ("DRAW" if mine == theirs else "DEFEAT"))
			get_tree().create_timer(4.0).timeout.connect(func() -> void:
				if _net_client:
					_clear_match_keep_net())


func _name_for(a: Actor) -> String:
	if a == null:
		return "BOMB"
	return "You" if a == player else a.display_name


func _clear_match_keep_net() -> void:
	_clear_match()
	state = State.MENU
	hud.visible = false
	menu.show_main()


func net_host_left() -> void:
	if _net_client or state != State.MENU:
		_clear_match()
		state = State.MENU
		hud.visible = false
		get_tree().paused = false
		menu.show_main()


## Mouse look needs a captured cursor; touch screens never capture (no pointer lock there).
func _grab_mouse() -> void:
	if hud != null and hud.touch != null:
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Touch controls are shown only while actually playing (not in menus or the buy menu).
func _update_touch() -> void:
	if hud.touch == null:
		return
	var playing := state == State.COUNTDOWN or state == State.PLAYING or state == State.ROUND_OVER
	hud.touch.visible = playing and not hud.is_buy_open() and not _pause_layer.visible
	if hud.touch.visible:
		hud.set_mouse_hint(false)


## Client: hostage bodies follow the host's snapshot (carried ones ride on the carrier's back).
func _client_hostages(list: Array) -> void:
	if mode != "Hostage":
		return
	while _hostages.size() < list.size():
		var node := _make_hostage()
		world.add_child(node)
		_hostages.append({"node": node, "pos": Vector3.ZERO, "carrier": null, "rescued": false})
	for i in list.size():
		var e: Array = list[i]
		var h: Dictionary = _hostages[i]
		h["pos"] = e[0]
		h["carrier"] = _by_id.get(int(e[1]))
		h["rescued"] = bool(e[2])
		var node: Node3D = h["node"]
		node.visible = not bool(e[2])
		var c: Actor = h["carrier"]
		if c != null:
			node.global_position = c.global_position + c.global_transform.basis.z * 0.55 + Vector3.UP * 0.35
			node.rotation.y = c.rotation.y
		else:
			node.global_position = e[0]


## Client frame: send our state, keep the HUD in step with the host's snapshot.
func _client_process(delta: float) -> void:
	_update_touch()
	if player == null or not is_instance_valid(player):
		return
	net.client_tick(delta, player)
	hud.set_spread(player.current_spread(), player.camera.fov if player.camera != null else 78.0)
	_tick_buy(delta)
	if _snap.is_empty():
		return
	# Score line and alive counters.
	hud.set_score_text("BLUE %d  -  %d RED" % [score_player, score_bot])
	var atk := int(_snap["atk"])
	if _rounds():
		var side := "ATTACK" if atk == player.team else "DEFEND"
		if _bomb_state == "planted":
			hud.set_sub_text("%s   ·   BOMB PLANTED ON %s   ·   %s" % [side, _bomb_site, _fmt_time(_bomb_timer)], RED)
		else:
			hud.set_sub_text("%s   ·   ROUND %d   ·   %s" % [side, _round_num + 1, _fmt_time(_clock)])
	elif mode == "Deathmatch":
		hud.set_score_text(_dm_score_text())
		hud.set_sub_text("WARMUP DEATHMATCH   ·   FIRST TO %d   ·   %s" % [DM_KILLS, _fmt_time(_clock)])
	else:
		hud.set_sub_text("FIRST TO %d   ·   %s" % [TDM_KILLS, _fmt_time(_clock)])
	if mode != "Deathmatch":
		hud.set_alive(_alive(0), _team_count(0), _alive(1), _team_count(1))
	# Bomb: where it is, our own plant / defuse hints and progress.
	if _rounds():
		if _bomb_node != null:
			_bomb_node.visible = _bomb_state == "dropped" or _bomb_state == "planted"
			_bomb_node.global_position = _bomb_pos
		if _bomb_state == "planted":
			_tick_bomb_visuals(delta)
		var hint := ""
		var me := player.net_id
		if player.alive and _bomb_state == "carried" and int(_snap["car"]) == me:
			var site := _site_at(player.global_position)
			hint = "HOLD [E] TO PLANT ON %s" % site if site != "" else "YOU HAVE THE BOMB  ·  PLANT IT ON A OR B"
		elif player.alive and _bomb_state == "planted" and atk != player.team:
			hint = "HOLD [E] TO DEFUSE" if player.global_position.distance_to(_bomb_pos) < DEFUSE_RADIUS else "THE BOMB IS PLANTED ON %s  ·  DEFUSE IT" % _bomb_site
		if int(_snap["car"]) == me and float(_snap["pt"]) > 0.0:
			hud.set_progress("PLANTING THE BOMB", float(_snap["pt"]) / PLANT_TIME)
		elif int(_snap["def"]) == me:
			hud.set_progress("DEFUSING", float(_snap["dt"]) / DEFUSE_TIME)
		else:
			hud.set_progress("", -1.0)
		if player.alive:
			hud.set_objective(hint)
	if mode == "Hostage" and player.alive:
		var hint := ""
		var atk_t := int(_snap["atk"])
		for h: Dictionary in _hostages:
			if bool(h["rescued"]):
				continue
			if h["carrier"] == player:
				hint = "BRING THE HOSTAGE TO YOUR SPAWN"
				break
			if h["carrier"] == null and player.team == atk_t and player.global_position.distance_to(h["pos"]) < 2.0:
				hint = "HOLD [E] TO PICK UP THE HOSTAGE"
		if hint == "" and player.team != atk_t:
			hint = "PROTECT THE HOSTAGES"
		hud.set_objective(hint)
	_update_radar(delta)
	_update_spectator(delta)
	_update_scoreboard()
	hud.set_mouse_hint(Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not hud.is_buy_open() and not _pause_layer.visible)


# --- Stats, damage reports, killcam ---------------------------------------------------

func _on_actor_damaged(amount: int, attacker: Actor, _head: bool, victim: Actor) -> void:
	if attacker == null or attacker == victim or attacker.team == victim.team or amount <= 0:
		return
	_stat(attacker)["dmg"] += amount
	var per: Dictionary = _dmg_round.get(attacker, {})
	var cur: Array = per.get(victim, [0, 0])
	per[victim] = [int(cur[0]) + amount, int(cur[1]) + 1]
	_dmg_round[attacker] = per


## CS-style "damage given / taken" lines for `who` (who was just killed by `killer`).
func _report_text(who: Actor, killer: Actor) -> String:
	var lines: Array[String] = []
	var hp_left := killer.hp if killer.alive else 0
	lines.append("KILLED BY  %s   (%s%s)   ·   %d HP left" % [_actor_name(killer).to_upper(),
		who.last_weapon, ", HEADSHOT" if who.last_hit_head else "", hp_left])
	var given: Dictionary = _dmg_round.get(who, {})
	if not given.is_empty():
		lines.append("DAMAGE GIVEN:")
		for v: Actor in given.keys():
			lines.append("   %s   %d in %d hit%s" % [_actor_name(v), int(given[v][0]), int(given[v][1]), "" if int(given[v][1]) == 1 else "s"])
	var taken := []
	for att: Actor in _dmg_round.keys():
		var per: Dictionary = _dmg_round[att]
		if per.has(who):
			taken.append("   %s   %d in %d hit%s" % [_actor_name(att), int(per[who][0]), int(per[who][1]), "" if int(per[who][1]) == 1 else "s"])
	if not taken.is_empty():
		lines.append("DAMAGE TAKEN:")
		for t: String in taken:
			lines.append(t)
	return "\n".join(lines)


func _show_death_report(killer: Actor) -> void:
	hud.show_report(_report_text(player, killer), 6.0)


func _dm_score_text() -> String:
	var leader: Actor = null
	for a: Actor in actors:
		if leader == null or int(_stat(a)["kills"]) > int(_stat(leader)["kills"]):
			leader = a
	var mine := int(_stat(player)["kills"])
	if leader == null or leader == player:
		return "YOU LEAD   ·   %d KILLS" % mine
	return "YOU %d   ·   LEADER %s %d" % [mine, _actor_name(leader).to_upper(), int(_stat(leader)["kills"])]


## Knife round over: no score, no money; the winners choose attack or defence.
func _end_knife_round(winner: int) -> void:
	state = State.ROUND_OVER
	_knife_round = false
	_reset_econ = true
	for act: Actor in actors:
		act.busy = false
		act.set_frozen(true)
	var we_won := player != null and winner == player.team
	_center("KNIFE ROUND WON" if we_won else "KNIFE ROUND LOST")
	if we_won:
		# 5 seconds to choose: 1 = attack, 2 = defend (attack if you do not choose).
		_side_pick_t = 5.0
		_side_pick_attack = true
		_timer = 5.5
		hud.set_objective("YOU PICK THE SIDE:   [1] ATTACK      [2] DEFEND")
	else:
		# The bots take defence (the stronger side on these maps): you attack first.
		_player_attacking = winner != 0
		_timer = BOMB_ROUND_OVER_TIME
		hud.set_objective("THE ENEMY CHOSE TO DEFEND" if winner != 0 else "")
	_update_score_hud()


# --- Training -------------------------------------------------------------------------

func _setup_training() -> void:
	_train_kills = 0
	_train_react_sum = 0.0
	_train_clock = 0.0
	_fired = 0
	_hit = 0
	for b: Bot in bots:
		_place_target(b)


func _place_target(b: Bot) -> void:
	var p := Vector3(randf_range(-10.0, 50.0), 0.1, randf_range(-48.0, 48.0))
	b.reset_actor(p, 0.0)
	b.set_frozen(false)
	b.dummy_moving = randf() < 0.5
	b.armor = 0
	_train_spawn_t[b] = _train_clock


func _tick_training(_delta: float) -> void:
	_train_clock += _delta
	for a: Actor in _respawn.keys().duplicate():
		var t: float = float(_respawn[a]) - _delta
		if t <= 0.0:
			_respawn.erase(a)
			if a is Bot:
				_place_target(a as Bot)
		else:
			_respawn[a] = t
	# Unlimited ammo on the range.
	if player != null:
		for w: int in player._reserve.keys():
			if w != Actor.W_KNIFE:
				player._reserve[w] = Actor.DEFAULT_RESERVE[w]
		player.reserve = int(player._reserve.get(player.weapon, player.reserve))


# --- Hostage mode ----------------------------------------------------------------------

func _setup_hostage_round() -> void:
	_clear_hostages()
	_bomb_state = "none"
	_bomb_carrier = null
	_clock = BOMB_ROUND_TIME
	_round_t = 0.0
	_pick_t.clear()
	for site: String in ["A", "B"]:
		var pos := _site_pos(site)
		var node := _make_hostage()
		world.add_child(node)
		node.global_position = pos
		_hostages.append({"node": node, "pos": pos, "carrier": null, "rescued": false})


func _clear_hostages() -> void:
	for h: Dictionary in _hostages:
		if is_instance_valid(h["node"]):
			(h["node"] as Node).queue_free()
	_hostages.clear()
	for a: Actor in actors:
		a.speed_scale = 1.0


## A hostage: the "Soldier" model without a gun, crouched until somebody carries it.
func _make_hostage() -> Node3D:
	var root := Node3D.new()
	var model := (load(Bot.MODEL_DEFENDER) as PackedScene).instantiate() as Node3D
	model.scale = Vector3.ONE * Bot.MODEL_SCALE * 0.95
	model.rotation.y = PI
	root.add_child(model)
	for n: String in Bot.ALL_HAND_MESHES:
		var m := model.find_child(n, true, false) as Node3D
		if m != null:
			m.visible = false
	var ap := model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap != null and ap.has_animation("CharacterArmature|Duck"):
		ap.get_animation("CharacterArmature|Duck").loop_mode = Animation.LOOP_LINEAR
		ap.play("CharacterArmature|Duck")
	var tag := Label3D.new()
	tag.text = "HOSTAGE"
	tag.font_size = 44
	tag.pixel_size = 0.004
	tag.outline_size = 10
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color(0.45, 1.0, 0.55)
	tag.position = Vector3(0.0, 2.1, 0.0)
	root.add_child(tag)
	return root


func _rescue_zone() -> Vector3:
	return current_map.get("spawn_a" if _team_on_side_a(_attack_team()) else "spawn_b", Vector3.ZERO)


func _carrying(a: Actor) -> Dictionary:
	for h: Dictionary in _hostages:
		if h["carrier"] == a:
			return h
	return {}


func _tick_hostage(delta: float) -> void:
	if _knife_round:
		_clock -= delta
		if _clock <= 0.0:
			var w := 0 if _alive(0) > _alive(1) else (1 if _alive(1) > _alive(0) else randi() % 2)
			_round_end(w, "TIME RAN OUT")
		return
	_round_t += delta
	_clock -= delta
	var atk := _attack_team()
	var zone := _rescue_zone()
	var hint := ""
	for h: Dictionary in _hostages:
		if bool(h["rescued"]):
			continue
		var node: Node3D = h["node"]
		var c: Actor = h["carrier"]
		if c != null and (not is_instance_valid(c) or not c.alive):
			# Carrier down: the hostage stays where it fell.
			h["carrier"] = null
			h["pos"] = c.global_position if is_instance_valid(c) else h["pos"]
			if is_instance_valid(c):
				c.speed_scale = 1.0
			c = null
		if c != null:
			h["pos"] = c.global_position
			node.global_position = c.global_position - c.global_transform.basis.z * -0.55 + Vector3.UP * 0.35
			node.rotation.y = c.rotation.y
			if Vector2(c.global_position.x - zone.x, c.global_position.z - zone.z).length() < RESCUE_RADIUS:
				h["rescued"] = true
				node.visible = false
				c.speed_scale = 1.0
				c.add_money(1000)
				_callout(c, "Hostage rescued!", true)
				_round_end(atk, "HOSTAGE RESCUED")
				return
			if c == player:
				hint = "BRING THE HOSTAGE TO YOUR SPAWN  (%d m)" % int(c.global_position.distance_to(zone))
			continue
		node.global_position = h["pos"]
		# Pick up: an attacker holds E next to it for a second.
		for a: Actor in actors:
			if not a.alive or a.team != atk or not _carrying(a).is_empty():
				continue
			var near := Vector2(a.global_position.x - (h["pos"] as Vector3).x, a.global_position.z - (h["pos"] as Vector3).z).length() < 1.9
			if not near:
				continue
			if a == player:
				hint = "HOLD [E] TO PICK UP THE HOSTAGE"
			if a.wants_use():
				_pick_t[a] = float(_pick_t.get(a, 0.0)) + delta
				if a == player:
					hud.set_progress("PICKING UP THE HOSTAGE", float(_pick_t[a]) / PICKUP_TIME)
				if float(_pick_t[a]) >= PICKUP_TIME:
					h["carrier"] = a
					a.speed_scale = 0.8
					_pick_t[a] = 0.0
					_callout(a, "I have a hostage, cover me!", true)
					if a == player:
						hud.set_progress("", -1.0)
			else:
				_pick_t[a] = 0.0
	if player != null and player.alive and player.team != atk and hint == "":
		hint = "PROTECT THE HOSTAGES"
	hud.set_objective(hint)
	if hint.begins_with("BRING") or not hint.begins_with("HOLD"):
		if not (player != null and _pick_t.get(player, 0.0) > 0.0):
			hud.set_progress("", -1.0)
	if _clock <= 0.0:
		_round_end(1 - atk, "TIME RAN OUT")
		return
	_assign_t -= delta
	if _assign_t <= 0.0:
		_assign_t = 0.4
		_assign_hostage_goals()
		_apply_orders()


## Bots: attackers fetch the nearest hostage and escort whoever carries one home;
## defenders guard the hostages and hunt down a carrier.
func _assign_hostage_goals() -> void:
	var atk := _attack_team()
	var zone := _rescue_zone()
	var carrier: Actor = null
	var target: Dictionary = {}
	for h: Dictionary in _hostages:
		if bool(h["rescued"]):
			continue
		if h["carrier"] != null:
			carrier = h["carrier"]
		elif target.is_empty():
			target = h
	var attackers: Array[Bot] = []
	var defenders: Array[Bot] = []
	for b: Bot in bots:
		if b.alive:
			(attackers if b.team == atk else defenders).append(b)
	var fetcher: Bot = null
	if carrier == null and not target.is_empty():
		var best := INF
		for b: Bot in attackers:
			var d := b.global_position.distance_to(target["pos"])
			if d < best:
				best = d
				fetcher = b
	for i in attackers.size():
		var b := attackers[i]
		var off := Vector3(cos(float(i) * 2.1), 0.0, sin(float(i) * 2.1)) * 2.5
		b.on_route = false
		if b == carrier:
			b.goal = zone
			b.goal_action = ""
		elif carrier != null:
			b.goal = carrier.global_position + off
			b.goal_action = "hold"
		elif b == fetcher:
			b.goal = target["pos"]
			b.goal_action = "plant"     # "plant" = hold E at the goal
		elif not target.is_empty():
			b.goal = (target["pos"] as Vector3) + off * 2.0
			b.goal_action = "hold"
	var spots: Array = current_map.get("defend_spots", [])
	for i in defenders.size():
		var b := defenders[i]
		b.on_route = false
		if carrier != null and i < 4:
			b.goal = carrier.global_position
			b.goal_action = ""
		elif not spots.is_empty():
			b.goal = spots[i % spots.size()]
			b.goal_action = "hold"


## Every team gets an entry fragger, an AWPer, a support player and a lurker.
func _assign_roles() -> void:
	if mode == "Deathmatch" or mode == "Duel":
		return
	for t in 2:
		var roles := ["entry", "awper", "support", "lurker", "rifler"]
		var k := 0
		for b: Bot in bots:
			if b.team == t and not (b is RemoteActor):
				b.set_role(roles[k % roles.size()])
				k += 1


## Radio command from a player (0 go, 1 backup, 2 enemy spotted, 3 fall back, 4 hold).
func radio(cmd: int, sender: Actor, look_point: Vector3 = Vector3.INF) -> void:
	if sender == null or state == State.MENU:
		return
	if _net_client:
		var lp := Vector3.INF
		if sender.camera != null:
			lp = _look_point(sender)
		net.c_radio.rpc_id(1, cmd, lp)
		return
	if look_point == Vector3.INF:
		look_point = _look_point(sender)
	var line := "%s (radio): %s" % [sender.display_name if sender != player else "You", HudScript.RADIO[cmd]]
	if player != null and sender.team == player.team:
		hud.chat(line, Color(0.7, 1.0, 0.75))
	if net.is_host:
		net.event("chat", {"text": line, "team": sender.team})
	var now := Time.get_ticks_msec() / 1000.0
	var mates: Array[Bot] = []
	for b: Bot in bots:
		if b.alive and b.team == sender.team and not (b is RemoteActor):
			mates.append(b)
	mates.sort_custom(func(x: Bot, y: Bot) -> bool:
		return x.global_position.distance_to(sender.global_position) < y.global_position.distance_to(sender.global_position))
	match cmd:
		0:
			if _rounds() and sender.team == _attack_team():
				_execute = true
				_round_t = maxf(_round_t, 31.0)
			for b: Bot in mates:
				_orders.erase(b)
			if not mates.is_empty():
				_callout(mates[0], "Roger, going in!", true)
		1:
			for k in mini(2, mates.size()):
				_orders[mates[k]] = {"kind": "follow", "by": sender, "until": now + 15.0}
			if not mates.is_empty():
				_callout(mates[0], "On my way!", true)
		2:
			for b: Bot in mates:
				if look_point != Vector3.INF and b.global_position.distance_to(look_point) < 45.0:
					b._last_known = look_point
					b._last_known_t = 0.0
			if not mates.is_empty():
				_callout(mates[0], "Checking it!", true)
		3:
			for b: Bot in mates:
				_orders[b] = {"kind": "follow", "by": sender, "until": now + 12.0}
			if not mates.is_empty():
				_callout(mates[0], "Falling back!", true)
		4:
			for b: Bot in mates:
				_orders[b] = {"kind": "hold", "pos": b.global_position, "until": now + 15.0}
			if not mates.is_empty():
				_callout(mates[0], "Holding!", true)


func _look_point(a: Actor) -> Vector3:
	var from := a.get_aim_origin()
	var q := PhysicsRayQueryParameters3D.create(from, from + a.get_aim_direction() * 80.0)
	q.collision_mask = 1
	var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else from + a.get_aim_direction() * 30.0


func net_client_radio(peer: int, cmd: int, look_point: Vector3) -> void:
	var p := _proxy_for(peer)
	if p != null:
		radio(cmd, p, look_point)


## Active radio orders override the bots' own plans.
func _apply_orders() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for b: Bot in _orders.keys():
		var o: Dictionary = _orders[b]
		if not is_instance_valid(b) or not b.alive or now > float(o["until"]):
			_orders.erase(b)
			continue
		if o["kind"] == "follow":
			var by: Actor = o["by"]
			if by == null or not is_instance_valid(by) or not by.alive:
				_orders.erase(b)
				continue
			b.goal = by.global_position + (b.global_position - by.global_position).normalized() * 2.0
			b.goal_action = "hold"
			b.on_route = false
		else:
			b.goal = o["pos"]
			b.goal_action = "hold"
			b.on_route = false


## Where on the map a position is, for callouts ("" if nowhere special).
func _zone_name(pos: Vector3) -> String:
	var zones := {}
	if _rounds():
		zones["A"] = _site_pos("A")
		zones["B"] = _site_pos("B")
	zones["mid"] = current_map.get("mid", Vector3.ZERO)
	zones["T spawn"] = current_map.get("spawn_a", Vector3.ZERO)
	zones["CT spawn"] = current_map.get("spawn_b", Vector3.ZERO)
	var best := ""
	var bd := 20.0
	for n: String in zones:
		var d := Vector2(pos.x - (zones[n] as Vector3).x, pos.z - (zones[n] as Vector3).z).length()
		if d < bd:
			bd = d
			best = n
	return best


func _zone_suffix(pos: Vector3) -> String:
	var z := _zone_name(pos)
	return "" if z == "" else " " + z


## A bot says something in its team chat (rate limited so the chat stays readable).
func _callout(b: Actor, text: String, force: bool = false) -> void:
	if b == null or not is_instance_valid(b) or b == player or mode == "Duel" or mode == "Deathmatch":
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not force and (now < _callout_global or now < float(_callout_cd.get(b, 0.0))):
		return
	_callout_global = now + 1.5
	_callout_cd[b] = now + 7.0
	var line := "%s: %s" % [b.display_name, text]
	if player != null and b.team == player.team:
		hud.chat(line)
	if net.is_host:
		net.event("chat", {"text": line, "team": b.team})


## A fresh life (Team DM / Deathmatch respawn): forget who hurt whom in the last one.
func _forget_damage(a: Actor) -> void:
	_dmg_round.erase(a)
	for att: Actor in _dmg_round.keys():
		(_dmg_round[att] as Dictionary).erase(a)


## Round over (Bomb): MVP of the winning side and a short summary for the player.
func _round_mvp(winner: int) -> void:
	var best: Actor = null
	var best_k := -1
	var best_d := -1
	for a: Actor in actors:
		_stat(a)["rounds"] += 1
		if a.team != winner:
			continue
		var k := int(_round_k.get(a, 0))
		var d := 0
		for v in (_dmg_round.get(a, {}) as Dictionary).values():
			d += int(v[0])
		if k > best_k or (k == best_k and d > best_d):
			best = a
			best_k = k
			best_d = d
	if best != null and best_k > 0:
		_stat(best)["mvp"] += 1
		hud.announce("MVP: %s" % _actor_name(best).to_upper(), Color(1.0, 0.85, 0.3))
		if net.is_host:
			net.event("feed", {"text": "MVP: %s (%d kills)" % [best.display_name, best_k]})
	if player != null and player.alive:
		var dmg := 0
		for v in (_dmg_round.get(player, {}) as Dictionary).values():
			dmg += int(v[0])
		hud.show_report("ROUND %d   ·   %d kill%s   ·   %d damage" % [_round_num, int(_round_k.get(player, 0)),
			"" if int(_round_k.get(player, 0)) == 1 else "s", dmg], 3.5)
	_round_k.clear()


## Killcam: for a few seconds after you die, watch through your killer's eyes.
func _tick_killcam(delta: float) -> bool:
	if _killcam_t <= 0.0 or player == null or player.alive:
		_killcam_t = 0.0
		return false
	_killcam_t -= delta
	if _killcam == null or not is_instance_valid(_killcam):
		_killcam_t = 0.0
		return false
	var eye := _killcam.get_aim_origin()
	_spectate_cam.current = true
	_spectate_cam.global_position = eye
	_spectate_cam.look_at(eye + _killcam.get_aim_direction() * 10.0, Vector3.UP)
	hud.set_objective("KILLCAM  ·  %s" % _actor_name(_killcam).to_upper())
	if _killcam_t <= 0.0:
		_stop_spectating()
		hud.set_objective("")
	return true


# --- Weapons on the floor -----------------------------------------------------------

func _drop_from(who: Actor) -> void:
	var d := who.drop_primary()
	if not d.is_empty():
		_spawn_drop(int(d["w"]), int(d["mag"]), int(d["res"]), who.global_position)


func _spawn_drop(w: int, mag: int, res: int, pos: Vector3, id: int = -1) -> void:
	if id < 0:
		_drop_seq += 1
		id = _drop_seq
	var node := Node3D.new()
	node.add_to_group("drops")
	node.set_meta("w", w)
	world.add_child(node)
	node.global_position = Vector3(pos.x, pos.y + 0.12, pos.z)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.08, 0.08, 0.09)
	mat.metallic = 0.5
	mat.roughness = 0.4
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.75, 0.3)
	mat.emission_energy_multiplier = 0.25
	var gun := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.11, 0.12, 0.95)
	gun.mesh = bm
	gun.material_override = mat
	gun.rotation.z = PI * 0.5
	node.add_child(gun)
	var mag_mi := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.09, 0.22, 0.12)
	mag_mi.mesh = mm
	mag_mi.material_override = mat
	mag_mi.position = Vector3(0.12, 0.0, 0.05)
	node.add_child(mag_mi)
	var tag := Label3D.new()
	tag.text = Actor.Stats.get_stats(w).get("name", "?")
	tag.font_size = 40
	tag.pixel_size = 0.004
	tag.outline_size = 10
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = Color(1.0, 0.85, 0.5)
	tag.position = Vector3(0.0, 0.45, 0.0)
	node.add_child(tag)
	var tw := node.create_tween().set_loops()
	tw.tween_property(node, "rotation:y", TAU, 3.0).from(0.0)
	_drops.append({"id": id, "w": w, "mag": mag, "res": res, "node": node, "t": 0.0})
	while _drops.size() > MAX_DROPS:
		_remove_drop(_drops[0])
	if net.is_host:
		net.event("drop", {"id": id, "w": w, "pos": pos})


func _remove_drop(d: Dictionary) -> void:
	_drops.erase(d)
	if is_instance_valid(d["node"]):
		(d["node"] as Node).queue_free()
	if net.is_host:
		net.event("undrop", {"id": d["id"]})


func _clear_drops() -> void:
	for d: Dictionary in _drops:
		if is_instance_valid(d["node"]):
			(d["node"] as Node).queue_free()
	_drops.clear()
	_swap_cd.clear()


## Host / offline: walk over a gun with no primary = take it; hold E next to one = swap.
func _tick_drops(delta: float) -> void:
	if _net_client:
		return
	for a: Actor in _swap_cd.keys():
		_swap_cd[a] = float(_swap_cd[a]) - delta
	for d: Dictionary in _drops.duplicate():
		d["t"] = float(d["t"]) + delta
		if mode == "Team DM" and float(d["t"]) > 40.0:
			_remove_drop(d)
			continue
		var node: Node3D = d["node"]
		for a: Actor in actors:
			if not a.alive or a.frozen:
				continue
			var off := a.global_position - node.global_position
			if Vector2(off.x, off.z).length() > DROP_RADIUS or absf(off.y) > 1.6:
				continue
			var swap := a.primary() >= 0 and a.wants_use() and float(_swap_cd.get(a, 0.0)) <= 0.0 \
				and not (a == _bomb_carrier and _site_at(a.global_position) != "")
			if a.primary() >= 0 and not swap:
				continue
			_remove_drop(d)
			if swap:
				var old := a.drop_primary()
				_spawn_drop(int(old["w"]), int(old["mag"]), int(old["res"]), a.global_position + a.global_transform.basis.z * 0.6)
				_swap_cd[a] = 0.8
			a.pick_up(int(d["w"]), int(d["mag"]), int(d["res"]))
			if a is RemoteActor:
				net.event("loadout", {"lo": a.loadout_dict(), "w": a.weapon}, 0, (a as RemoteActor).peer_id)
			break


## "Press E to take the AK" when you stand on a gun and already carry one.
func _drop_hint() -> String:
	if player == null or not player.alive or player.primary() < 0:
		return ""
	for d: Dictionary in _drops:
		var node: Node3D = d["node"]
		if is_instance_valid(node):
			var off := player.global_position - node.global_position
			if Vector2(off.x, off.z).length() <= DROP_RADIUS:
				return "HOLD [E] TO SWAP FOR %s" % Actor.Stats.get_stats(int(d["w"])).get("name", "?")
	return ""


# --- Buying ----------------------------------------------------------------------

func _kill_reward(weapon_label: String) -> int:
	match weapon_label:
		"KNIFE": return 1500
		"SHOTGUN": return 900
		"SMG": return 600
		"AWM": return 100
	return 300


func can_buy_now() -> bool:
	if player == null or not player.alive:
		return false
	if state != State.COUNTDOWN and state != State.PLAYING:
		return false
	return not _rounds() or _buy_t > 0.0


## B: open / close the buy menu (mouse is freed while it is open).
func toggle_buy_menu() -> void:
	var open := not hud.is_buy_open() and can_buy_now()
	hud.show_buy_menu(open)
	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		_grab_mouse()
	if open:
		_refresh_buy()


func _on_buy_pressed(item: String) -> void:
	if not can_buy_now():
		return
	if _net_client:
		net.c_buy.rpc_id(1, item)
		return
	if player.buy(item, not _rounds()):
		Sounds.play("reload", 0.1, -6.0)
	_refresh_buy()


func _refresh_buy() -> void:
	var free := not _rounds()
	var st := {}
	for g: Array in HudScript.BUY_GROUPS:
		for it: Array in g[1]:
			var item: String = it[1]
			if player.can_buy(item, free):
				st[item] = "ok"
			elif player.can_buy(item, true):
				st[item] = "money"
			else:
				st[item] = "owned"
	hud.refresh_buy(st)


func _tick_buy(delta: float) -> void:
	if state == State.COUNTDOWN or state == State.PLAYING:
		_buy_t = maxf(_buy_t - delta, 0.0)
	var can := can_buy_now()
	if hud.is_buy_open():
		if not can:
			toggle_buy_menu()
		else:
			_refresh_buy()
	var drop_hint := _drop_hint()
	if _rounds() and can:
		hud.set_buy_hint("BUY TIME  %d s   ·   press B" % ceili(_buy_t))
	elif not _rounds() and can and state == State.COUNTDOWN:
		hud.set_buy_hint("press B to pick your weapons")
	elif drop_hint != "":
		hud.set_buy_hint(drop_hint)
	else:
		hud.set_buy_hint("")
	hud.set_armor(player.armor, player.helmet)
	# CS slot bar + money.
	var p := player
	var nade_name: String = Actor.Nade.NAMES[p.nade_sel] if p.has_nades() else ""
	var names := [p.weapon_name_of(p.primary()), p.weapon_name_of(p.secondary()), "KNIFE", nade_name]
	var active := 0
	if p.weapon == Actor.W_KNIFE:
		active = 2
	elif p.weapon == Actor.W_NADE:
		active = 3
	elif Actor.SECONDARIES.has(p.weapon):
		active = 1
	hud.set_loadout(names, active, p.money, _rounds())


## Execute: two attackers flash the site, one smokes off the defenders' side.
func _execute_utility(attackers: Array[Bot], site_c: Vector3) -> void:
	var def_spawn: Vector3 = current_map.get("spawn_b" if _team_on_side_a(_attack_team()) else "spawn_a", Vector3.ZERO)
	var ct_side := (def_spawn - site_c)
	ct_side.y = 0.0
	var smoke_at := site_c + ct_side.normalized() * 7.0 + Vector3.UP * 0.2
	var flashes := 0
	var smoked := false
	for b: Bot in attackers:
		if b.global_position.distance_to(site_c) > 30.0:
			continue
		if not smoked and b.nades[Actor.Nade.SMOKE] > 0 and b.throw_grenade(Actor.Nade.SMOKE, smoke_at, true):
			smoked = true
		elif flashes < 2 and b.nades[Actor.Nade.FLASH] > 0 and b.throw_grenade(Actor.Nade.FLASH, site_c + Vector3.UP * 2.0, true):
			flashes += 1


## Next lane waypoint for attacker number `i`, or INF once the lane is walked.
## Progress is kept per bot and reset every round.
func _next_waypoint(b: Bot, i: int, routes: Array) -> Vector3:
	if routes.is_empty():
		return Vector3.INF
	var route: Array = routes[i % routes.size()]
	var idx: int = _route_progress.get(b, 0)
	while idx < route.size():
		var wp: Vector3 = route[idx]
		if Vector2(b.global_position.x - wp.x, b.global_position.z - wp.z).length() > 3.0:
			break
		idx += 1
	_route_progress[b] = idx
	return route[idx] if idx < route.size() else Vector3.INF


# --- Spectating (Bomb mode, after you die) -----------------------------------

func _update_spectator(delta: float) -> void:
	if _tick_killcam(delta):
		return
	if not _rounds() or player == null or player.alive:
		if _spectating != null:
			_stop_spectating()
		return
	if _spectating == null or not _spectating.alive:
		_spectating = null
		for b: Actor in actors:
			if b != player and b.team == player.team and b.alive:
				_spectating = b
				break
		if _spectating == null:
			_stop_spectating()
			return
		_spectate_cam.current = true
		_spectate_cam.global_position = _spectating.global_position + Vector3.UP * 2.0
	var s := _spectating
	var fwd := -s.global_transform.basis.z
	var want := s.global_position + Vector3.UP * 2.1 - fwd * 2.6 + s.global_transform.basis.x * 0.6
	_spectate_cam.global_position = _spectate_cam.global_position.lerp(want, clampf(delta * 8.0, 0.0, 1.0))
	_spectate_cam.look_at(s.global_position + Vector3.UP * 1.5 + fwd * 6.0, Vector3.UP)
	if state == State.PLAYING and _fight_banner_t <= 0.0:
		_center("")
		hud.set_objective("SPECTATING  %s" % s.display_name.to_upper())


func _stop_spectating() -> void:
	_spectating = null
	if player != null and is_instance_valid(player) and player.camera != null:
		player.camera.current = true


# --- End of match -------------------------------------------------------------

func _end_match() -> void:
	if net.is_host:
		net.event("end", {"sp": score_player, "sb": score_bot})
	state = State.MATCH_OVER
	_stop_spectating()
	var won: bool = score_player > score_bot
	var margin := -1
	if mode == "Team DM":
		margin = clampi(ceili(absf(float(score_player - score_bot)) / 5.0), 1, 3)
	var result: Dictionary = Meta.record_match(
		won, _fired, _hit, _headshots, _kills, _deaths,
		int(opponent.get("rating", -1)), score_player, score_bot, last_map,
		str(opponent.get("name", "")), mode, margin)
	result["score_text"] = "%d - %d" % [score_player, score_bot]
	result["opponent"] = opponent
	result["map"] = last_map
	result["mode"] = mode
	result["kills"] = _kills
	result["deaths"] = _deaths
	result["accuracy"] = 0.0 if _fired == 0 else float(_hit) / float(_fired) * 100.0
	result["headshots"] = _headshots
	hud.visible = false
	_center("")
	menu.show_results(result)

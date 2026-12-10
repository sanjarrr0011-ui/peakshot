class_name Bot
extends Actor
## AI duelist / team-mate. Navigates with the arena navmesh, sees only what is in
## front of it (plus what it hears), flicks onto targets and then tracks them
## (with lead), counter-strafes before precise shots, controls spray recoil,
## retreats to reload and plays objectives (plant / defuse / hold) for the match.
## Skill per difficulty lives in apply_difficulty().

const TEAM_COLORS := [Color(0.30, 0.70, 1.00), Color(1.00, 0.34, 0.30)]
const FOV_DOT := 0.30            # ~145 degree field of view
const HEAR_SHOT := 38.0
const HEAR_STEPS := 13.0
const MEMORY_TIME := 4.0

# --- Skill (set by apply_difficulty) ---
var reaction_time := 0.38
var flick_error := 1.1          # metres of aim error at 10 m on first sight
var track_speed := 4.5          # how fast the aim converges (1/s)
var lead_skill := 0.6           # 0..1 how well it leads a moving target
var head_chance := 0.2
var recoil_control := 0.45      # 0..1 share of the spray recoil it pulls down
var turn_speed := 8.0
var jitter := 0.012             # per-shot aim shake (radians)
var hop_chance := 0.08
var preferred_range := 13.0

## Rival profile from Meta.make_opponent(): name, rating, rank, rank colour, level.
## Set by the match before the bot enters the tree so the body can be styled.
var opponent: Dictionary = {}
## Team mode: tint the body/nameplate with the team colour instead of the rank colour.
var team_colors := false

# --- Objective (set by the match) ---
var goal := Vector3.INF
var goal_action := ""           # "", "plant", "defuse", "hold"
var goal_look := Vector3.INF    # where to watch while holding
var on_route := false           # walking an attack lane: only fight what is close
signal spotted(enemy: Actor)    # first sight of an enemy after a while (team callouts)
## Team role, like in a real CS team:
##   entry   - goes in first, aggressive, quick to shoot, likes to jump
##   awper   - AWM, holds long angles from range
##   support - buys and throws the utility before the others
##   lurker  - attacks alone from the other side of the map (flanks, makes noise)
##   rifler  - the solid all-rounder
var role := "rifler"
var dummy := false            # aim-training target: never shoots, may strafe
var dummy_moving := false
var _dummy_phase := 0.0
## Places where team-mates were killed from: pre-aimed when walking near them.
## Shared per team: team id -> Array[Vector3]. Learned during the match.
static var danger: Dictionary = {}


func set_role(r: String) -> void:
	role = r
	match r:
		"entry":
			_favorite = W_RIFLE if randf() < 0.6 else W_SMG
			reaction_time *= 0.85
			hop_chance = minf(hop_chance * 2.5, 0.35)
			preferred_range = 9.0
		"awper":
			_favorite = W_AWM
			preferred_range = 26.0
		"support":
			_favorite = W_CARBINE if randf() < 0.5 else W_RIFLE
		"lurker":
			_favorite = W_RIFLE if randf() < 0.5 else W_SCOUT
			hop_chance = 0.0   # lurkers move quietly
		_:
			_favorite = W_RIFLE if randf() < 0.55 else W_CARBINE


static func remember_danger(team_id: int, pos: Vector3) -> void:
	var list: Array = danger.get(team_id, [])
	for p: Vector3 in list:
		if p.distance_to(pos) < 4.0:
			return
	list.append(pos)
	while list.size() > 10:
		list.pop_front()
	danger[team_id] = list

## Current target (the closest visible enemy, or the duel opponent).
var target: Actor

# --- Outputs read by Actor ---
var _move_vec := Vector2.ZERO
var _jump := false
var _crouch := false
var _fire := false
var _use := false
var _weapon_wish := -1

# --- Perception / aim state ---
var _target_vis := false
var _target_point := Vector3.ZERO
var _aim_point := Vector3.ZERO
var _react_t := 0.0
var _aim_head := false
var _patience := 1.0
var _last_known := Vector3.INF
var _last_known_t := 99.0
var _lost_t := 99.0
var _burst := 0
var _burst_pause := 0.0
var _favorite := W_AWM
var _switch_cd := 0.0
var _strafe := 1.0
var _strafe_timer := 0.0
var _hop_cd := 0.0
var _bhop_held := false
var _nade_cd := 0.0
var _cover_pt := Vector3.INF
var _cover_t := 0.0

# --- Navigation ---
var _path := PackedVector3Array()
var _path_idx := 0
var _path_dest := Vector3.INF
var _repath_t := 0.0
var _stuck_t := 0.0
var _unstick_t := 0.0
var _unstick_dir := Vector3.ZERO
var _hunt_offset := Vector3.ZERO
var _hunt_t := 0.0

var _visual: Node3D
var _nameplate: Label3D
var _bomb_pack: Node3D


func _ready() -> void:
	super._ready()
	display_name = str(opponent.get("name", "Bot"))
	_strafe = 1.0 if randf() < 0.5 else -1.0
	var r := randf()
	# Most bots play rifles, as in CS; a few are snipers or eco players.
	if r < 0.32: _favorite = W_RIFLE
	elif r < 0.55: _favorite = W_CARBINE
	elif r < 0.70: _favorite = W_AWM
	elif r < 0.80: _favorite = W_SCOUT
	elif r < 0.90: _favorite = W_DEAGLE
	else: _favorite = W_SMG
	_build_body()
	_build_nameplate()


## Rank tier 0..8 drives how much armour the rival wears.
func _tier() -> int:
	return int(opponent.get("rank_index", 0))


func _rank_color() -> Color:
	if team_colors:
		return TEAM_COLORS[clampi(team, 0, 1)]
	return opponent.get("color", Color(0.95, 0.25, 0.30))


const MODEL_ATTACKER := "res://assets/models/enemy.glb"    # Quaternius "Character Enemy" (CC0)
const MODEL_DEFENDER := "res://assets/models/soldier.glb"  # Quaternius "Character Soldier" (CC0)
const MODEL_SCALE := 0.92
const LOOPING_ANIMS := ["Idle", "Idle_Shoot", "Run", "Run_Gun", "Run_Shoot", "Walk", "Walk_Shoot", "Duck"]

var _model: Node3D
var _anim: AnimationPlayer
var _model_path := ""
var _anim_now := ""


## Animated soldier: attackers wear the "Enemy" model, defenders the "Soldier" one.
## The models carry their own rifles; the nameplate shows the team colour.
func _build_body() -> void:
	var body := Node3D.new()
	body.name = "Visual"
	add_child(body)
	_visual = body
	set_side_model(team == 0)
	weapon_changed.connect(func(_n: String, _a: int, _r: int, _m: bool) -> void: _show_hand_weapon())
	# Bomb pack on the back (Bomb mode carrier only).
	_bomb_pack = Node3D.new()
	_bomb_pack.visible = false
	body.add_child(_bomb_pack)
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.85, 0.15, 0.12)
	red.emission_enabled = true
	red.emission = Color(1.0, 0.2, 0.1)
	red.emission_energy_multiplier = 1.2
	_part(_bomb_pack, Vector3(0.30, 0.26, 0.14), Vector3(0.0, 1.05, 0.30), red)


## Swaps the character model for the side this bot plays this round.
func set_side_model(attacker: bool) -> void:
	var path := MODEL_ATTACKER if attacker else MODEL_DEFENDER
	if path == _model_path or _visual == null:
		return
	_model_path = path
	if _model != null:
		_model.queue_free()
	var scene := load(path) as PackedScene
	_model = scene.instantiate() as Node3D
	_model.scale = Vector3.ONE * MODEL_SCALE
	_model.rotation.y = PI   # glTF faces +Z, actors face -Z
	_visual.add_child(_model)
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim != null:
		for n: String in LOOPING_ANIMS:
			var full := _anim_name(n)
			if _anim.has_animation(full):
				_anim.get_animation(full).loop_mode = Animation.LOOP_LINEAR
	_anim_now = ""
	_show_hand_weapon()
	_play("Idle")


## Which of the model's built-in weapon meshes stands in for each game weapon.
const HAND_MESH := {
	W_AWM: "Sniper", W_SCOUT: "Sniper_2", W_GLOCK: "Pistol", W_DEAGLE: "Revolver",
	W_SMG: "SMG", W_SHOTGUN: "Shotgun", W_RIFLE: "AK", W_CARBINE: "AK", W_KNIFE: "Knife_1",
}
const ALL_HAND_MESHES := ["Revolver", "Sniper", "Revolver_Small", "Pistol", "SMG", "GrenadeLauncher",
	"ShortCannon", "Shotgun", "Sniper_2", "RocketLauncher", "AK", "Shovel", "Knife_2", "Knife_1"]


## Shows only the gun the bot is holding (the models carry every gun in the hand).
func _show_hand_weapon() -> void:
	if _model == null:
		return
	var want: String = HAND_MESH.get(weapon, "")
	for n: String in ALL_HAND_MESHES:
		var m := _model.find_child(n, true, false) as Node3D
		if m != null:
			m.visible = n == want


func _anim_name(n: String) -> String:
	if _anim != null and _anim.has_animation("CharacterArmature|" + n):
		return "CharacterArmature|" + n
	return n


func _play(n: String, speed: float = 1.0) -> void:
	if _anim == null:
		return
	var full := _anim_name(n)
	if not _anim.has_animation(full):
		full = _anim_name("Run_Gun") if n.begins_with("Walk") or n.begins_with("Run") else _anim_name("Idle")
	_anim.speed_scale = speed
	if full != _anim_now:
		_anim_now = full
		_anim.play(full, 0.15)


## Picks the animation from what the bot is doing (called every frame).
func _update_anim() -> void:
	if _anim == null or not alive:
		return
	var sp := Vector2(velocity.x, velocity.z).length()
	var shooting := _since_shot < 0.35
	if is_crouching:
		_play("Duck")
	elif sp > 5.0:
		_play("Run_Shoot" if shooting else "Run_Gun", clampf(sp / 9.0, 0.7, 1.3))
	elif sp > 0.8:
		_play("Walk_Shoot" if shooting else "Walk", clampf(sp / 4.0, 0.6, 1.3))
	else:
		_play("Idle_Shoot" if shooting else "Idle")


## Floating tag above the head: "Name" over "Rank  Lv N", in the rank colour.
func _build_nameplate() -> void:
	var tag := Label3D.new()
	tag.name = "Nameplate"
	tag.text = "%s\n%s  ·  LV %d" % [display_name, str(opponent.get("rank", "Bronze")).to_upper(), int(opponent.get("level", 1))]
	tag.font_size = 56
	tag.pixel_size = 0.0042
	tag.outline_size = 14
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = _rank_color()
	tag.outline_modulate = Color(0, 0, 0, 0.9)
	tag.position = Vector3(0.0, 2.45 + 0.05 * float(_tier() >= 8), 0.0)
	# Team-mates are visible through walls, like in CS.
	tag.no_depth_test = team_colors and team == 0
	add_child(tag)
	_nameplate = tag


func set_bomb_carrier(on: bool) -> void:
	if _bomb_pack != null:
		_bomb_pack.visible = on


func _part(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)


func setup(t: Actor) -> void:
	target = t


# --- Difficulty --------------------------------------------------------------

## Tunes reflexes and aim to the difficulty picked in the menu.
func apply_difficulty(diff: String) -> void:
	match diff:
		"Rookie":
			_set_skill(0.58, 1.7, 3.0, 0.35, 0.06, 0.15, 5.0, 0.022, 0.03)
		"Hard":
			_set_skill(0.26, 0.75, 6.5, 0.80, 0.34, 0.70, 12.0, 0.007, 0.12)
		"Insane":
			_set_skill(0.17, 0.45, 9.5, 0.92, 0.52, 0.88, 17.0, 0.0035, 0.18)
		_:
			_set_skill(0.38, 1.10, 4.6, 0.60, 0.20, 0.45, 8.5, 0.012, 0.08)


func _set_skill(react: float, flick: float, track: float, lead: float, head: float,
		recoil: float, turn: float, shake: float, hop: float) -> void:
	reaction_time = react
	flick_error = flick
	track_speed = track
	lead_skill = lead
	head_chance = head
	recoil_control = recoil
	turn_speed = turn
	jitter = shake
	hop_chance = hop


func _spawn_weapon() -> int:
	return _favorite if PRIMARIES.has(_favorite) else W_RIFLE


## Round start in Bomb mode: buy like a CS player. Full buy when rich, force-buy
## something cheaper sometimes, otherwise save (eco) with the pistol.
func auto_buy() -> void:
	var fav := _favorite if PRIMARIES.has(_favorite) else (W_RIFLE if randf() < 0.5 else W_CARBINE)
	# Pistol round: most players take kevlar instead of a better pistol.
	if primary() < 0 and money <= 1000 and armor == 0 and randf() < 0.55:
		buy("kevlar")
	if primary() < 0:
		var fav_price := int(PRICES[fav])
		if money >= fav_price + 1000:
			buy(str(fav))
			buy("helmet")
		elif money >= fav_price + 400:
			buy(str(fav))
		elif money >= 3100 and money < fav_price + 400:
			buy(str(W_RIFLE if randf() < 0.6 else W_SMG))
		elif money >= 2200 and randf() < 0.45:
			buy(str(W_SMG if randf() < 0.6 else W_SHOTGUN))
		elif money >= 1700 and randf() < 0.25:
			buy(str(W_SCOUT))
	if secondary() == W_GLOCK and money >= 1600 and randf() < 0.5:
		buy(str(W_DEAGLE))
	elif primary() < 0 and money >= 700 and randf() < 0.5:
		buy(str(W_DEAGLE))
	# Support players buy the full set of grenades before anything else extra.
	if role == "support" and primary() >= 0:
		for item: String in ["smoke", "flash", "flash", "he"]:
			if money >= 300:
				buy(item)
	# Armour before grenades: kevlar keeps you alive, utility is a bonus.
	if primary() >= 0 and (armor < 100 or not helmet) and money >= 1000:
		buy("helmet")
	elif primary() >= 0 and armor < 100 and money >= 650:
		buy("kevlar")
	# Grenades with what is left (keep a little for next round).
	for item: String in ["flash", "smoke", "he", "flash"]:
		if money >= 900 or (primary() >= 0 and money >= 300):
			buy(item)
	equip(best_weapon())


func _recoil_follow() -> float:
	return 1.0 - recoil_control


# --- Body state --------------------------------------------------------------

## How hard a kill throws the body (metres), by weapon; headshots add more.
func _knockback_distance() -> float:
	var d := 0.5
	match last_weapon:
		"AWM": d = 2.6
		"SHOTGUN": d = 2.4
		"SCOUT": d = 1.8
		"AK": d = 1.3
		"M4": d = 1.1
		"DEAGLE": d = 1.4
		"SMG", "GLOCK": d = 0.7
		"KNIFE": d = 0.5
		"": d = 3.2   # the bomb
	if last_hit_head:
		d += 0.5
	return d


## Death: the body is thrown away from the shooter, spins a little and falls on its back.
func _on_died() -> void:
	set_bomb_carrier(false)
	if _nameplate != null:
		_nameplate.visible = false
	if _visual == null:
		return
	_visual.scale = Vector3.ONE
	var push := last_hit_dir if last_hit_dir.length() > 0.01 else global_transform.basis.z
	var dist := _knockback_distance()
	# Do not fly through walls.
	var from := global_position + Vector3.UP * 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from + push * (dist + 1.8))
	q.collision_mask = 1
	q.exclude = _self_rids
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		dist = clampf(from.distance_to(hit["position"]) - 1.9, 0.0, dist)
	var local_push: Vector3 = global_transform.basis.inverse() * push
	local_push.y = 0.0
	var land := local_push.normalized() * dist
	var dur := 0.28 + dist * 0.06
	if _anim != null:
		# Face the shooter so the death animation falls back, away from the shot.
		if local_push.length() > 0.01:
			_visual.rotation.y = atan2(local_push.x, local_push.z)
		_anim_now = ""
		_play("Death")
		var tw := _visual.create_tween().set_parallel(true)
		tw.tween_property(_visual, "position:x", land.x, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(_visual, "position:z", land.z, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		return
	_visual.rotation = Vector3(0.0, atan2(local_push.x, local_push.z), 0.0)
	var tw := _visual.create_tween().set_parallel(true)
	tw.tween_property(_visual, "rotation:x", PI * 0.5, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_visual, "position:x", land.x, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_visual, "position:z", land.z, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Hit flinch: the body jerks away from the bullet.
func _on_damaged(is_head: bool, _from_pos: Vector3) -> void:
	if _visual == null or not alive or hp <= 0:
		return
	var local: Vector3 = global_transform.basis.inverse() * last_hit_dir
	var kick := 0.22 if is_head else 0.12
	_visual.rotation.x = clampf(local.z, -1.0, 1.0) * kick
	_visual.rotation.z = clampf(-local.x, -1.0, 1.0) * kick
	var tw := _visual.create_tween().set_parallel(true)
	tw.tween_property(_visual, "rotation:x", 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_visual, "rotation:z", 0.0, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Getting shot reveals the shooter's direction to the bot.
	if last_attacker != null and not _target_vis:
		_last_known = last_attacker.global_position
		_last_known_t = 0.0


func _on_respawn() -> void:
	_nade_cd = randf_range(2.0, 5.0)
	if _nameplate != null:
		_nameplate.visible = true
	if _visual != null:
		_visual.rotation = Vector3.ZERO
		_visual.position = Vector3.ZERO
		_visual.scale = Vector3.ONE
	_anim_now = ""
	_play("Idle")
	_target_vis = false
	_last_known = Vector3.INF
	_last_known_t = 99.0
	_lost_t = 99.0
	_react_t = 0.0
	_path = PackedVector3Array()
	_path_dest = Vector3.INF
	_stuck_t = 0.0
	_unstick_t = 0.0
	_burst = 0
	_crouch = false
	_aim_point = global_position - global_transform.basis.z * 10.0 + Vector3.UP * 1.5


# --- Thinking ----------------------------------------------------------------

func _think(delta: float) -> void:
	_move_vec = Vector2.ZERO
	_jump = false
	_fire = false
	_use = false
	_weapon_wish = -1
	_hop_cd = maxf(_hop_cd - delta, 0.0)
	_switch_cd = maxf(_switch_cd - delta, 0.0)
	_burst_pause = maxf(_burst_pause - delta, 0.0)
	_last_known_t += delta
	_lost_t += delta
	_nade_cd = maxf(_nade_cd - delta, 0.0)

	if not alive or frozen:
		_target_vis = false
		_react_t = reaction_time
		_crouch = false
		return

	if dummy:
		_dummy_think(delta)
		return
	_perceive()
	_maybe_throw()

	var wish := Vector3.ZERO
	if _target_vis and target != null:
		wish = _combat(delta)
	else:
		_crouch = false
		_burst = 0
		wish = _roam(delta)

	wish = _separate(wish)
	wish = _unstick(wish, delta)
	if wish.length_squared() > 0.0001:
		var local: Vector3 = global_transform.basis.inverse() * wish
		_move_vec.x = clampf(local.x, -1.0, 1.0)
		_move_vec.y = clampf(-local.z, -1.0, 1.0)

	# Crouch visual: squash the body so the model matches the lowered head hitbox.
	_update_anim()


## Who can I see or hear? Picks the best visible enemy, otherwise remembers sounds.
func _perceive() -> void:
	if is_blind():
		# Flashed: sees nothing, loses the target, and the aim drifts.
		_target_vis = false
		_aim_point += Vector3(randf_range(-1.0, 1.0), randf_range(-0.3, 0.3), randf_range(-1.0, 1.0)) * 0.08
		return
	var best: Actor = null
	var best_score := INF
	var best_point := Vector3.ZERO
	var forward := -global_transform.basis.z
	for e: Actor in _enemies():
		var to := e.global_position - global_position
		var dist := to.length()
		var flat := Vector3(to.x, 0.0, to.z)
		var in_fov := dist < 3.0 or (flat.length() > 0.01 and forward.dot(flat.normalized()) > FOV_DOT)
		# Keep tracking the current target even if it strafes out of the cone.
		if e == target and _target_vis:
			in_fov = true
		if in_fov:
			var p := _visible_point(e)
			if p != Vector3.INF:
				var score := dist - (6.0 if e == target else 0.0)
				if score < best_score:
					best_score = score
					best = e
					best_point = p
				continue
		# Hearing: gunshots carry far, running footsteps only nearby.
		if (e.is_loud() and dist < HEAR_SHOT) or (e.is_running() and dist < HEAR_STEPS):
			if _last_known_t > 0.5 or _last_known == Vector3.INF or dist < global_position.distance_to(_last_known):
				_last_known = e.global_position
				_last_known_t = 0.0

	if best != null:
		if best != target or not _target_vis:
			_acquire(best, best_point)
		target = best
		_target_vis = true
		_target_point = best_point
		_last_known = best.global_position
		_last_known_t = 0.0
		_lost_t = 0.0
	else:
		if _target_vis:
			_lost_t = 0.0
		_target_vis = false


func _enemies() -> Array[Actor]:
	var out: Array[Actor] = []
	if not is_inside_tree():
		return out
	for n: Node in get_tree().get_nodes_in_group("actors"):
		var a := n as Actor
		if a != null and a != self and a.alive and a.team != team:
			out.append(a)
	return out


## Returns the point of `e` the bot will aim at if it is visible (chest or head), else INF.
func _visible_point(e: Actor) -> Vector3:
	var head_y := e._head.position.y if e._head != null else 1.6
	var head := e.global_position + Vector3.UP * head_y
	var chest := e.global_position + Vector3.UP * (0.85 if e.is_crouching else 1.15)
	var first := head if _aim_head else chest
	var second := chest if _aim_head else head
	var origin := get_aim_origin()
	if _clear_line(origin, first):
		return first
	if _clear_line(origin, second):
		return second
	return Vector3.INF


func _clear_line(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	q.exclude = _self_rids
	if Nade.sight_blocked(from, to):
		return false
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _dummy_think(_delta: float) -> void:
	_fire = false
	_crouch = false
	var foes := _enemies()
	if not foes.is_empty():
		var to := foes[0].global_position - global_position
		_aim_point = foes[0].global_position + Vector3.UP * 1.4
		rotation.y = atan2(-to.x, -to.z)
	if dummy_moving:
		_dummy_phase += _delta * 1.6
		_move_vec = Vector2(sin(_dummy_phase), 0.0)


## Grenade use: HE / flash at an enemy we heard or just lost sight of; attackers
## smoke off the defenders' side when they reach the site.
func _maybe_throw() -> void:
	if _nade_cd > 0.0 or reloading or busy or _target_vis:
		return
	var origin := get_aim_origin()
	if _last_known != Vector3.INF and _last_known_t < 2.5:
		var d := _flat_dist(global_position, _last_known)
		if d > 7.0 and d < 26.0 and randf() < 0.025:
			var kind := Nade.HE if nades[Nade.HE] > 0 and randf() < 0.6 else Nade.FLASH
			if throw_grenade(kind, _last_known, true):
				_nade_cd = randf_range(5.0, 9.0)
				return
	if nades[Nade.SMOKE] > 0 and goal != Vector3.INF and goal_look != Vector3.INF \
			and (goal_action == "plant" or goal_action == "hold") and _flat_dist(global_position, goal) < 12.0:
		var toward := goal_look - goal
		toward.y = 0.0
		if toward.length() > 1.0:
			var spot := goal + toward.normalized() * minf(10.0, toward.length() * 0.5)
			spot.y = 0.2
			if origin.distance_to(spot) > 4.0 and throw_grenade(Nade.SMOKE, spot, true):
				_nade_cd = 3.0


## First sight of a target: the crosshair lands near it with a flick error, then has to settle.
func _acquire(e: Actor, point: Vector3) -> void:
	if _lost_t > 3.0:
		spotted.emit(e)
	var dist := global_position.distance_to(e.global_position)
	var err := flick_error * clampf(dist / 10.0, 0.4, 2.5)
	var off := Vector3(randf_range(-1.0, 1.0), randf_range(-0.5, 0.7), randf_range(-1.0, 1.0)).normalized() * err
	# Re-acquiring a target we just lost is much faster (the angle is pre-aimed).
	if _lost_t < 1.0 and e == target:
		off *= 0.35
		_react_t = reaction_time * 0.4
	else:
		_react_t = reaction_time * randf_range(0.85, 1.2)
	_aim_point = point + off
	_aim_head = randf() < head_chance
	_patience = randf_range(0.7, 1.4)


# --- Combat ------------------------------------------------------------------

func _combat(delta: float) -> Vector3:
	var to_t := target.global_position - global_position
	var dist := to_t.length()
	var flat := Vector3(to_t.x, 0.0, to_t.z)
	var to_p := flat.normalized() if flat.length() > 0.01 else -global_transform.basis.z
	var side := Vector3(-to_p.z, 0.0, to_p.x)

	# Track with lead: the aim converges on where the target is going.
	var lead := target.velocity * (lead_skill / maxf(track_speed, 0.1))
	lead.y = 0.0
	_aim_point = _aim_point.lerp(_target_point + lead, 1.0 - exp(-track_speed * delta))
	_react_t -= delta

	if not reloading:
		_weapon_wish = _choose_weapon(dist)

	var auto := weapon == W_SMG or weapon == W_RIFLE or weapon == W_CARBINE
	var precise := weapon == W_AWM or weapon == W_SCOUT or weapon == W_DEAGLE or weapon == W_GLOCK
	var err := _aim_point.distance_to(_target_point)
	var aim_ok := err < _tolerance() * _patience and _facing_error() < deg_to_rad(12.0)

	var wish := Vector3.ZERO
	if reloading or (ammo <= 0 and weapon != W_KNIFE) or (hp <= 30 and dist > 8.0 and _burst_pause > 0.0):
		# Reloading / hurt: get out of sight behind something, else back off strafing.
		_cover_t -= delta
		if _cover_t <= 0.0:
			_cover_t = 0.8
			_cover_pt = _cover_from(target)
		if _cover_pt != Vector3.INF and _flat_dist(global_position, _cover_pt) > 0.6:
			wish = _nav_dir(_cover_pt, delta)
		else:
			wish = (-to_p + side * _strafe * 0.6).normalized()
	elif weapon == W_KNIFE or weapon == W_SHOTGUN:
		wish = (to_p + side * _strafe * 0.45).normalized()
	elif precise or (auto and dist > 9.0):
		# Peek-strafe, and counter-strafe (stop dead) once the shot is lined up.
		if aim_ok and _react_t <= 0.05 and _fire_cd <= 0.05:
			wish = _counter_strafe()
		else:
			wish = side * _strafe
			if dist > preferred_range + 10.0:
				wish = (wish + to_p * 0.6).normalized()
	else:
		wish = (side * _strafe + to_p * (0.5 if dist > preferred_range else -0.3)).normalized()

	_strafe_timer -= delta
	if _strafe_timer <= 0.0:
		_strafe_timer = randf_range(0.35, 0.9)
		if randf() < 0.75:
			_strafe = -_strafe

	# Crouch to spray at range (tighter spread, smaller head).
	_crouch = auto and dist > 8.0 and recoil_control > 0.3 and not reloading

	if _react_t <= 0.0 and aim_ok and not reloading and _fire_cd <= 0.0 and ammo != 0:
		var steady := Vector2(velocity.x, velocity.z).length() < BASE_SPEED * _speed_mult() * 0.36
		if auto:
			if _burst_pause <= 0.0:
				_fire = true
				_burst += 1
				# Rifles: spray up close, tap / short bursts at range.
				var far_burst := lerpf(3.0, 8.0, recoil_control) if weapon == W_SMG else lerpf(1.0, 5.0, recoil_control)
				var max_burst := 30 if dist < 9.0 else int(far_burst)
				if _burst >= max_burst:
					_burst = 0
					_burst_pause = randf_range(0.22, 0.36)
		elif weapon == W_KNIFE:
			_fire = dist < 3.2
		elif weapon == W_SHOTGUN:
			_fire = dist < 16.0
		else:
			_fire = steady or dist < 7.0
		if _fire and precise:
			_patience = randf_range(0.7, 1.4)
	if ammo <= 0 and reserve > 0 and not reloading:
		start_reload()
	return wish


## How close (in metres) the aim must be to the target point before pulling the trigger.
func _tolerance() -> float:
	match weapon:
		W_AWM, W_SCOUT:
			return 0.16 if _aim_head else 0.24
		W_DEAGLE, W_GLOCK:
			return 0.20 if _aim_head else 0.30
		W_SMG:
			return 0.45
		W_RIFLE, W_CARBINE:
			return 0.32 if _aim_head else 0.4
		W_SHOTGUN:
			return 1.0
		_:
			return 3.0


func _facing_error() -> float:
	var to := _aim_point - global_position
	if Vector2(to.x, to.z).length() < 0.01:
		return 0.0
	var desired := atan2(-to.x, -to.z)
	return absf(wrapf(desired - rotation.y, -PI, PI))


## Push against the current velocity to stop quickly (CS counter-strafe).
func _counter_strafe() -> Vector3:
	var v := Vector3(velocity.x, 0.0, velocity.z)
	if v.length() > 2.0:
		return -v.normalized()
	return Vector3.ZERO


func _has_ammo(w: int) -> bool:
	if w == W_KNIFE:
		return true
	if w == weapon:
		return ammo + reserve > 0
	return int(_mag.get(w, 0)) + int(_reserve.get(w, 0)) > 0


## Distance bands with hysteresis so the bot does not flip weapons every frame.
func _choose_weapon(dist: float) -> int:
	if _switch_cd > 0.0:
		return -1
	var want := _favorite
	var rifle := _favorite == W_RIFLE or _favorite == W_CARBINE
	if rifle and _has_ammo(_favorite) and dist >= 2.5:
		want = _favorite
	elif dist < 2.5:
		# Only pull the knife when there is nothing to shoot with.
		want = W_SHOTGUN if _has_ammo(W_SHOTGUN) else (best_weapon() if _has_ammo(best_weapon()) else W_KNIFE)
	elif dist < 6.5:
		want = W_SHOTGUN
	elif dist < 13.0:
		want = W_SMG
	elif _favorite == W_SMG and dist > 22.0:
		want = W_SCOUT
	if want == weapon:
		return -1
	# Hysteresis: keep the current gun if we are near a band edge.
	if _has_ammo(weapon) and weapon != W_KNIFE:
		for e: float in [2.5, 6.5, 13.0, 22.0]:
			if absf(dist - e) < 1.5:
				return -1
	for w: int in [want, W_RIFLE, W_CARBINE, W_DEAGLE, W_GLOCK, W_SMG, W_SCOUT, W_KNIFE]:
		if _has_ammo(w):
			if w == weapon:
				return -1
			_switch_cd = 0.8
			return w
	return -1


# --- Roaming / objectives ----------------------------------------------------

func _roam(delta: float) -> Vector3:
	# Out of combat: switch back to the favourite gun and top up the mag.
	if not reloading and _lost_t > 1.2:
		if weapon != _favorite and _has_ammo(_favorite) and _switch_cd <= 0.0:
			_weapon_wish = _favorite
			_switch_cd = 0.8
		elif weapon != W_KNIFE and ammo < int(mag_size() * 0.6) and reserve > 0:
			start_reload()

	var holding := goal_action == "hold"
	var objective := goal_action == "plant" or goal_action == "defuse"
	var remembered := _last_known != Vector3.INF and _last_known_t < MEMORY_TIME
	var dest := Vector3.INF
	var drop := _nearest_drop() if primary() < 0 and not objective else Vector3.INF
	# Lane discipline: on the way to a site, do not run off after distant noises (that
	# is how everyone ended up dying in mid); only react to enemies close by.
	var distracted := remembered and not (on_route and _flat_dist(global_position, _last_known) > 14.0)
	if distracted and not holding and not objective:
		dest = _last_known
	elif drop != Vector3.INF:
		dest = drop   # a dead player's rifle beats our pistol
	elif goal != Vector3.INF:
		dest = goal
	else:
		dest = _hunt_point(delta)

	var look := Vector3.INF
	if remembered:
		look = _last_known + Vector3.UP * 1.4

	var wish := Vector3.ZERO
	var at_goal := goal != Vector3.INF and dest == goal \
		and _flat_dist(global_position, goal) < (0.9 if not holding else 2.0) \
		and absf(global_position.y - goal.y) < 1.6
	if at_goal:
		if objective:
			_use = true
		elif holding and look == Vector3.INF and goal_look != Vector3.INF:
			look = goal_look
	else:
		wish = _nav_dir(dest, delta)
		if dest == _last_known and _flat_dist(global_position, _last_known) < 1.5:
			_last_known_t = MEMORY_TIME  # checked it, nothing there

	# Where to face: remembered danger, else the way we walk, pre-aimed at head height.
	if look == Vector3.INF:
		if wish.length_squared() > 0.01:
			# Pre-aim: a remembered danger spot in view (where team-mates died from),
			# else a few metres further along the path, at head height.
			var spot := _danger_in_view()
			look = spot if spot != Vector3.INF else _path_ahead(7.0) + Vector3.UP * 1.5
		elif goal_look != Vector3.INF:
			look = goal_look
	if look != Vector3.INF:
		_aim_point = _aim_point.lerp(look, 1.0 - exp(-6.0 * delta))

	# Bunny-hop on open runs when nothing is around.
	if is_on_floor():
		if wish.length_squared() > 0.5 and _last_known_t > 2.0 and _hop_cd <= 0.0 and randf() < hop_chance:
			_jump = true
			_bhop_held = true
			_hop_cd = randf_range(0.25, 0.6)
		else:
			_bhop_held = false
	else:
		_jump = _bhop_held
	return wish


func _danger_in_view() -> Vector3:
	var fwd := -global_transform.basis.z
	for p: Vector3 in danger.get(team, []):
		var to := p - global_position
		var d := Vector2(to.x, to.z).length()
		if d > 6.0 and d < 32.0 and Vector2(fwd.x, fwd.z).dot(Vector2(to.x, to.z).normalized()) > 0.3 \
				and _clear_line(get_aim_origin(), p + Vector3.UP * 1.5):
			return p + Vector3.UP * 1.5
	return Vector3.INF


## Nearest gun on the floor within 25 m (only wanted when we have no primary).
func _nearest_drop() -> Vector3:
	var best := Vector3.INF
	var bd := 25.0
	for n: Node in get_tree().get_nodes_in_group("drops"):
		var d := _flat_dist(global_position, (n as Node3D).global_position)
		if d < bd:
			bd = d
			best = (n as Node3D).global_position
	return best


## A point `dist` metres ahead along the current nav path (falls back to straight ahead).
func _path_ahead(dist: float) -> Vector3:
	if _path.is_empty() or _path_idx >= _path.size():
		return global_position + velocity.normalized() * dist if velocity.length() > 0.5 else global_position - global_transform.basis.z * dist
	var left := dist
	var prev := global_position
	for i in range(_path_idx, _path.size()):
		var seg := _path[i] - prev
		seg.y = 0.0
		if seg.length() >= left:
			return prev + seg.normalized() * left
		left -= seg.length()
		prev = _path[i]
	return prev


## Somewhere close that the target cannot see (to reload / heal behind), or INF.
func _cover_from(enemy: Actor) -> Vector3:
	if enemy == null:
		return Vector3.INF
	var eye := enemy.global_position + Vector3.UP * 1.5
	var away := global_position - enemy.global_position
	away.y = 0.0
	var base_ang := atan2(away.x, away.z)
	for i in 10:
		var ang := base_ang + (float(i % 5) - 2.0) * 0.5 + (PI if i >= 5 else 0.0) * 0.0
		var dist := 3.0 if i < 5 else 6.0
		var p := global_position + Vector3(sin(ang), 0.0, cos(ang)) * dist
		# Reachable in a straight line, and hidden from the enemy's eyes.
		if _blocked(global_position + Vector3.UP * 0.9, p + Vector3.UP * 0.9):
			continue
		if not _clear_line(eye, p + Vector3.UP * 1.3):
			return p
	return Vector3.INF


## With no objective (Duel / Team DM) bots hunt the nearest enemy's rough area.
func _hunt_point(delta: float) -> Vector3:
	_hunt_t -= delta
	if _hunt_t <= 0.0:
		_hunt_t = randf_range(2.5, 5.0)
		_hunt_offset = Vector3(randf_range(-6.0, 6.0), 0.0, randf_range(-6.0, 6.0))
	var nearest: Actor = null
	var nd := INF
	for e: Actor in _enemies():
		var d := global_position.distance_to(e.global_position)
		if d < nd:
			nd = d
			nearest = e
	if nearest == null:
		return Vector3.INF
	return nearest.global_position + (_hunt_offset if nd > 12.0 else Vector3.ZERO)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Direction to walk to reach `dest` along the navmesh (falls back to ray steering).
func _nav_dir(dest: Vector3, delta: float) -> Vector3:
	if dest == Vector3.INF:
		return Vector3.ZERO
	_repath_t -= delta
	if _repath_t <= 0.0 or _path_dest == Vector3.INF or _path_dest.distance_to(dest) > 2.0:
		_repath_t = 0.7
		_path_dest = dest
		_path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, global_position, dest, true)
		_path_idx = 0
	while _path_idx < _path.size() and _flat_dist(global_position, _path[_path_idx]) < 0.8:
		_path_idx += 1
	var next := dest
	if _path.size() > 0:
		if _path_idx >= _path.size():
			next = dest
		else:
			next = _path[_path_idx]
	var d := Vector3(next.x - global_position.x, 0.0, next.z - global_position.z)
	if d.length() < 0.3:
		return Vector3.ZERO
	d = d.normalized()
	return _avoid(d) if _path.is_empty() else d


## Keep ~1.4 m away from team-mates so a squad does not walk inside itself.
func _separate(wish: Vector3) -> Vector3:
	var push := Vector3.ZERO
	for n: Node in get_tree().get_nodes_in_group("actors"):
		var a := n as Actor
		if a == null or a == self or not a.alive or a.team != team:
			continue
		var d := global_position - a.global_position
		d.y = 0.0
		var gap := d.length()
		if gap < 1.4:
			push += (d / maxf(gap, 0.05)) * (1.4 - gap)
	if push.length_squared() < 0.0001:
		return wish
	var out := wish + push * 1.5
	return out.normalized() if out.length() > 1.0 else out


## Stuck on a corner? Hop and sidestep for a moment, then re-path.
func _unstick(wish: Vector3, delta: float) -> Vector3:
	if _unstick_t > 0.0:
		_unstick_t -= delta
		return _unstick_dir
	if wish.length_squared() > 0.25 and is_on_floor() and Vector2(velocity.x, velocity.z).length() < 1.2:
		_stuck_t += delta
		if _stuck_t > 0.7:
			_stuck_t = 0.0
			_unstick_t = 0.45
			_unstick_dir = wish.rotated(Vector3.UP, deg_to_rad(90.0 * _strafe)).normalized()
			_jump = true
			_repath_t = 0.0
			return _unstick_dir
	else:
		_stuck_t = 0.0
	return wish


func _avoid(wish: Vector3) -> Vector3:
	if wish.length() < 0.01:
		return wish
	var origin := global_position + Vector3.UP * 0.9
	if not _blocked(origin, origin + wish.normalized() * 2.4):
		return wish
	var left := wish.rotated(Vector3.UP, deg_to_rad(60.0))
	var right := wish.rotated(Vector3.UP, deg_to_rad(-60.0))
	var l_free := not _blocked(origin, origin + left.normalized() * 2.4)
	var r_free := not _blocked(origin, origin + right.normalized() * 2.4)
	if l_free and not r_free:
		return left
	if r_free and not l_free:
		return right
	if l_free and r_free:
		return left if _strafe > 0.0 else right
	return -wish


func _blocked(from: Vector3, to: Vector3) -> bool:
	return not _clear_line(from, to)


# --- Aim & actor hooks -------------------------------------------------------

func _update_aim(delta: float) -> void:
	if not alive:
		return
	var to := _aim_point - global_position
	if Vector2(to.x, to.z).length() < 0.05:
		return
	var desired_yaw := atan2(-to.x, -to.z)
	rotation.y = lerp_angle(rotation.y, desired_yaw, clampf(turn_speed * delta, 0.0, 1.0))


func get_aim_origin() -> Vector3:
	return global_position + Vector3.UP * (1.0 if is_crouching else 1.55)


func get_aim_direction() -> Vector3:
	var dir := _aim_point - get_aim_origin()
	if dir.length() < 0.01:
		return -global_transform.basis.z
	dir = dir.normalized()
	dir += Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * jitter
	return dir.normalized()


func _move_input() -> Vector2:
	return _move_vec


func _want_jump() -> bool:
	return _jump


func _want_crouch() -> bool:
	return _crouch


func _want_fire() -> bool:
	return _fire


func _want_use() -> bool:
	return _use


func _want_reload() -> bool:
	return weapon != W_KNIFE and ammo <= 0 and reserve > 0


func _want_weapon() -> int:
	return _weapon_wish

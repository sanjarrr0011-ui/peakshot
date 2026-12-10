class_name Actor
extends CharacterBody3D
## Shared base for the player and the bot in PeakShot.
## Counter-Strike style movement (bhop + air-strafe + counter-strafing),
## full arsenal, raycast hit detection, headshots, and procedural sound/FX.

signal died
signal health_changed(hp: int, max_hp: int)
signal weapon_changed(weapon_name: String, ammo: int, reserve: int, is_melee: bool)
signal shot(hit: bool, headshot: bool, killed: bool)
signal zoom_changed(level: int)
signal grenades_changed(he: int, flash: int, smoke: int)
# --- Online play ---
signal fired(origin: Vector3, dirs: Array, weapon_id: int)    # every gun shot (for the network)
signal threw(kind: int, origin: Vector3, vel: Vector3)        # every grenade throw
signal respawned                                             # after reset_actor()
signal damaged(amount: int, attacker: Actor, is_head: bool)  # real health lost (after armour)

const Stats := preload("res://peapshot/weapon_stats.gd")
const Fx := preload("res://peapshot/fx.gd")
const Nade := preload("res://peapshot/grenades.gd")
const NADE_START := [1, 2, 1]   # HE, flash, smoke at every (re)spawn
const TAG_TIME := 0.3          # CS "tagging": getting shot slows you down briefly
const TAG_SPEED := 0.6

# Standard CS health scale
const MAX_HP := 100

# --- Movement tuning (Quake/Source physics) --------------------------------
const GRAVITY := 24.0
const JUMP_VELOCITY := 7.6
const BASE_SPEED := 9.0
const WALK_SPEED_MULT := 0.52
const CROUCH_SPEED_MULT := 0.45
const ACCEL := 13.0
const FRICTION := 8.5
const AIR_ACCEL := 38.0
const AIR_WISH_CAP := 1.6
const BHOP_BOOST := 1.04
const MAX_BHOP_SPEED := 17.0

# --- Weapons (CS Arsenal) --------------------------------------------------
const W_AWM := 0        # AWP: 1-shot body & head
const W_KNIFE := 1      # Knife: fast melee
const W_GLOCK := 2      # Glock: secondary pistol
const W_DEAGLE := 3     # Desert Eagle: 1-tap headshot cannon
const W_SMG := 4        # SMG: high fire rate spray
const W_SHOTGUN := 5    # Shotgun: multi-pellet close range
const W_SCOUT := 6      # SSG 08: mobile sniper, 1-tap headshot
const W_RIFLE := 7      # AK: auto rifle, 1-tap headshot, learnable spray
const W_CARBINE := 8    # M4: faster, softer auto rifle
const WEAPON_COUNT := 9
const W_NADE := 9       # slot 4: holding a grenade (which one = nade_sel)

# --- CS-style loadout: one primary, one pistol, the knife, grenades ----------
const PRIMARIES := [W_RIFLE, W_CARBINE, W_AWM, W_SCOUT, W_SMG, W_SHOTGUN]
const SECONDARIES := [W_GLOCK, W_DEAGLE]
const PRICES := {
	W_GLOCK: 200, W_DEAGLE: 700, W_SMG: 1250, W_SHOTGUN: 1100,
	W_SCOUT: 1700, W_RIFLE: 2700, W_CARBINE: 3100, W_AWM: 4750,
}
const NADE_PRICES := [300, 200, 300]   # HE, flash, smoke
const KEVLAR_PRICE := 650
const HELMET_PRICE := 1000             # kevlar + helmet (350 if you already have kevlar)
const NADE_MAX := [1, 2, 1]
const START_MONEY := 800
const MAX_MONEY := 16000

# AWM / AWP
const AWM_MAG := 5
const AWM_RESERVE := 25
const AWM_RELOAD_TIME := 2.4
const AWM_SPEED_MULT := 0.88

# Knife
const KNIFE_SPEED_MULT := 1.20

# Glock
const GLOCK_MAG := 20
const GLOCK_RESERVE := 60
const GLOCK_RELOAD_TIME := 1.5
const GLOCK_SPEED_MULT := 1.05

# Desert Eagle
const DEAGLE_MAG := 7
const DEAGLE_RESERVE := 35
const DEAGLE_RELOAD_TIME := 1.8
const DEAGLE_SPEED_MULT := 1.0

# SMG (MP9 / MAC-10 style)
const SMG_MAG := 30
const SMG_RESERVE := 90
const SMG_RELOAD_TIME := 2.0
const SMG_SPEED_MULT := 1.12

# Shotgun
const SHOTGUN_MAG := 6
const SHOTGUN_RESERVE := 30
const SHOTGUN_RELOAD_TIME := 2.2
const SHOTGUN_SPEED_MULT := 0.95

# Scout (SSG 08)
const SCOUT_MAG := 10
const SCOUT_RESERVE := 40
const SCOUT_RELOAD_TIME := 2.1
const SCOUT_SPEED_MULT := 1.04

# Auto rifles
const RIFLE_MAG := 30
const RIFLE_RESERVE := 90
const RIFLE_RELOAD_TIME := 2.5
const RIFLE_SPEED_MULT := 0.96
const CARBINE_MAG := 30
const CARBINE_RESERVE := 90
const CARBINE_RELOAD_TIME := 3.0
const CARBINE_SPEED_MULT := 0.98

const DEFAULT_MAG := {
	W_AWM: AWM_MAG, W_KNIFE: -1, W_GLOCK: GLOCK_MAG, W_DEAGLE: DEAGLE_MAG,
	W_SMG: SMG_MAG, W_SHOTGUN: SHOTGUN_MAG, W_SCOUT: SCOUT_MAG,
	W_RIFLE: RIFLE_MAG, W_CARBINE: CARBINE_MAG,
}
const DEFAULT_RESERVE := {
	W_AWM: AWM_RESERVE, W_KNIFE: -1, W_GLOCK: GLOCK_RESERVE, W_DEAGLE: DEAGLE_RESERVE,
	W_SMG: SMG_RESERVE, W_SHOTGUN: SHOTGUN_RESERVE, W_SCOUT: SCOUT_RESERVE,
	W_RIFLE: RIFLE_RESERVE, W_CARBINE: CARBINE_RESERVE,
}

# --- Sniper Zooms (AWM has dual zoom 38° & 16°; Scout has 35°) ------------
const FOV_HIP := 78.0


## Hip-fire FOV from the settings (scoped FOVs stay fixed).
func hip_fov() -> float:
	return float(Meta.fov) if has_node("/root/Meta") else FOV_HIP

const ZOOM_FOVS := {
	W_AWM: [38.0, 16.0],
	W_SCOUT: [35.0, 15.0],
}
const ZOOM_SENS := {
	W_AWM: [0.5, 0.25],
	W_SCOUT: [0.5, 0.25],
}

var hp: int = MAX_HP
var alive := true
var frozen := true

var weapon: int = W_AWM
var ammo: int = AWM_MAG
var reserve: int = AWM_RESERVE
var reloading := false
var zoom_level := 0
var _zoom_held := false   # состояние зажатого аима (Shift)
var _zoom_hold_t := 0.0
const MIN_AIM_HOLD := 0.12
var fire_rate_mult := 1.0

# --- Combat state (recoil / accuracy) ---
var _punch := Vector2.ZERO        # view punch: x = pitch up, y = yaw (radians)
var _burst_idx := 0               # which bullet of the current spray we are on
var _since_shot := 99.0           # seconds since the last shot
var _fire_inacc := 0.0            # inaccuracy accumulated by shooting (radians)

var is_crouching := false
var is_walking := false

var display_name := "Actor"
var camera: Camera3D
var collision_shape: CollisionShape3D

# --- Teams & match info ---
var team := 0                    # 0 = the player's side, 1 = the enemy side
var busy := false                # planting / defusing: cannot move or shoot
var spawn_protect := 0.0         # seconds of invulnerability after a respawn
var last_attacker: Actor = null  # who dealt the last damage (for the kill feed)
var last_hit_head := false
var last_weapon := ""
var last_hit_dir := Vector3.ZERO   # flat direction the last bullet pushed us (for knockback)
var last_damage := 0
var _tag_t := 0.0
var _head: Area3D
var _head_base_y := 1.6

var _fire_cd := 0.0
var _reload_t := 0.0
var _step_timer := 0.0
var _self_rids: Array[RID] = []
var _mag := {}
var _reserve := {}
var nades: Array[int] = [1, 2, 1]
var net_id := -1            # index shared by host and clients
var cosmetic := false       # client copy: shots/grenades draw effects but never deal damage
var nade_sel := 0
var money := START_MONEY
var armor := 0               # kevlar points (0-100)
var speed_scale := 1.0       # e.g. 0.8 while carrying a hostage
var helmet := false
signal dropped_weapon(w: int, mag: int, reserve: int, pos: Vector3)
var eco_mode := false       # Bomb mode: spawn with knife + pistol and buy the rest
var keep_loadout := false   # survived the round: keep the guns (ammo refilled)
var preferred_primary := -1 # what the full kit hands out (no-economy modes)
signal loadout_changed
var blind_t := 0.0                 # seconds left of being flashed
var blind_strength := 0.0
var _throw_cd := 0.0


func _ready() -> void:
	camera = get_node_or_null("Camera") as Camera3D
	collision_shape = get_node_or_null("Collision") as CollisionShape3D
	_head = get_node_or_null("Head") as Area3D
	if _head != null:
		_head_base_y = _head.position.y
	add_to_group("actors")
	_collect_rids()
	_reset_ammo()


## Plays a sound from this actor: full volume for the local player, positional for everyone else.
func _snd(sound_name: String, pitch_range: float = 0.04, volume_db: float = 0.0) -> void:
	if not has_node("/root/Sounds"):
		return
	if camera != null and camera.current:
		Sounds.play(sound_name, pitch_range, volume_db)
	else:
		Sounds.play_at(sound_name, global_position, pitch_range, volume_db)


## True while this actor is making noise the bots can hear (shooting, or running).
func is_loud() -> bool:
	if not alive:
		return false
	return _since_shot < 0.35


func is_running() -> bool:
	return alive and is_on_floor() and not is_walking and not is_crouching \
		and Vector2(velocity.x, velocity.z).length() > BASE_SPEED * 0.55


## Fresh spawn kit. Bomb mode (economy): knife + Glock, no grenades.
## Other modes: knife, Deagle, the preferred primary and a full set of grenades.
func _reset_ammo() -> void:
	_mag = {W_KNIFE: -1}
	_reserve = {W_KNIFE: -1}
	if eco_mode:
		give(W_GLOCK)
		nades.assign([0, 0, 0])
		armor = 0
		helmet = false
	else:
		give(W_DEAGLE)
		give(preferred_primary if preferred_primary >= 0 else _spawn_weapon())
		nades.assign(NADE_START)
		armor = 100
		helmet = true
	nade_sel = 0
	grenades_changed.emit(nades[0], nades[1], nades[2])
	_sync_ammo()


func _refill_ammo() -> void:
	for w: int in _mag.keys():
		_mag[w] = DEFAULT_MAG[w]
		_reserve[w] = DEFAULT_RESERVE[w]
	grenades_changed.emit(nades[0], nades[1], nades[2])


## Puts weapon `w` in its slot (a new primary / pistol replaces the old one).
func give(w: int) -> void:
	var slot: Array = PRIMARIES if PRIMARIES.has(w) else (SECONDARIES if SECONDARIES.has(w) else [])
	for old: int in slot:
		if old != w and _mag.has(old):
			_mag.erase(old)
			_reserve.erase(old)
			if weapon == old:
				weapon = w
	_mag[w] = DEFAULT_MAG[w]
	_reserve[w] = DEFAULT_RESERVE[w]


func owns(w: int) -> bool:
	return w == W_KNIFE or (w == W_NADE and has_nades()) or _mag.has(w)


func primary() -> int:
	for w: int in PRIMARIES:
		if _mag.has(w):
			return w
	return -1


func secondary() -> int:
	for w: int in SECONDARIES:
		if _mag.has(w):
			return w
	return -1


func best_weapon() -> int:
	var p := primary()
	if p >= 0:
		return p
	var s := secondary()
	return s if s >= 0 else W_KNIFE


func has_nades() -> bool:
	return nades[0] + nades[1] + nades[2] > 0


func _cycle_nade() -> void:
	for i in 3:
		nade_sel = (nade_sel + 1) % 3
		if nades[nade_sel] > 0:
			return


func price_of(item: String) -> int:
	match item:
		"he": return NADE_PRICES[Nade.HE]
		"flash": return NADE_PRICES[Nade.FLASH]
		"smoke": return NADE_PRICES[Nade.SMOKE]
		"kevlar": return KEVLAR_PRICE
		"helmet": return HELMET_PRICE if armor < 100 else HELMET_PRICE - KEVLAR_PRICE
	return int(PRICES.get(int(item), 0))


## Can this item be bought right now (money and slot limits)? `free` skips money.
func can_buy(item: String, free: bool = false) -> bool:
	if not free and money < price_of(item):
		return false
	match item:
		"he": return nades[Nade.HE] < NADE_MAX[Nade.HE]
		"flash": return nades[Nade.FLASH] < NADE_MAX[Nade.FLASH]
		"smoke": return nades[Nade.SMOKE] < NADE_MAX[Nade.SMOKE]
		"kevlar": return armor < 100
		"helmet": return armor < 100 or not helmet
	return not _mag.has(int(item))


## Buys a weapon (id as a string, e.g. "7") or a grenade ("he" / "flash" / "smoke").
func buy(item: String, free: bool = false) -> bool:
	if not can_buy(item, free):
		return false
	if not free:
		money -= price_of(item)
	match item:
		"he": nades[Nade.HE] += 1
		"flash": nades[Nade.FLASH] += 1
		"smoke": nades[Nade.SMOKE] += 1
		"kevlar": armor = 100
		"helmet":
			armor = 100
			helmet = true
		_:
			var w := int(item)
			_commit_ammo()
			give(w)
			if PRIMARIES.has(w):
				preferred_primary = w
			# Pull out what you just bought, as in CS.
			weapon = w
			reloading = false
			set_zoom(0)
			_sync_ammo()
	grenades_changed.emit(nades[0], nades[1], nades[2])
	_emit_weapon()
	return true


## Network: everything the player owns, to rebuild it on the other side.
func loadout_dict() -> Dictionary:
	return {"weapons": _mag.keys().filter(func(w: int) -> bool: return w != W_KNIFE),
		"nades": nades.duplicate(), "money": money, "armor": armor, "helmet": helmet}


func apply_loadout(d: Dictionary, equip_w: int = -1) -> void:
	_commit_ammo()
	var keep := _mag.duplicate()
	var keep_r := _reserve.duplicate()
	_mag = {W_KNIFE: -1}
	_reserve = {W_KNIFE: -1}
	for w: int in d.get("weapons", []):
		_mag[w] = keep.get(w, DEFAULT_MAG[w])
		_reserve[w] = keep_r.get(w, DEFAULT_RESERVE[w])
	nades.assign(d.get("nades", [0, 0, 0]))
	money = int(d.get("money", money))
	armor = int(d.get("armor", armor))
	helmet = bool(d.get("helmet", helmet))
	if equip_w >= 0 and owns(equip_w):
		weapon = equip_w
	elif not owns(weapon) or (weapon == W_NADE and not has_nades()):
		weapon = best_weapon()
	reloading = false
	_sync_ammo()
	grenades_changed.emit(nades[0], nades[1], nades[2])
	_emit_weapon()


## Death drop / swap: take the primary out of the inventory (with its ammo).
func drop_primary() -> Dictionary:
	_commit_ammo()
	var w := primary()
	if w < 0:
		return {}
	var d := {"w": w, "mag": int(_mag[w]), "res": int(_reserve[w])}
	_mag.erase(w)
	_reserve.erase(w)
	if weapon == w:
		weapon = best_weapon()
		_sync_ammo()
	return d


## Picks up a weapon from the floor (keeps the ammo that was left in it).
func pick_up(w: int, mag: int, res: int) -> void:
	_commit_ammo()
	give(w)
	_mag[w] = mag
	_reserve[w] = res
	weapon = w
	reloading = false
	set_zoom(0)
	_sync_ammo()
	_snd("reload", 0.1, -6.0)
	_emit_weapon()


func add_money(amount: int) -> void:
	money = clampi(money + amount, 0, MAX_MONEY)
	loadout_changed.emit()


func _sync_ammo() -> void:
	ammo = int(_mag.get(weapon, 0))
	reserve = int(_reserve.get(weapon, 0))


func _commit_ammo() -> void:
	if weapon == W_KNIFE or weapon == W_NADE or not _mag.has(weapon):
		return
	_mag[weapon] = ammo
	_reserve[weapon] = reserve


func mag_size() -> int:
	return int(DEFAULT_MAG.get(weapon, AWM_MAG))


func reload_time() -> float:
	match weapon:
		W_GLOCK: return GLOCK_RELOAD_TIME
		W_DEAGLE: return DEAGLE_RELOAD_TIME
		W_SMG: return SMG_RELOAD_TIME
		W_SHOTGUN: return SHOTGUN_RELOAD_TIME
		W_SCOUT: return SCOUT_RELOAD_TIME
		W_RIFLE: return RIFLE_RELOAD_TIME
		W_CARBINE: return CARBINE_RELOAD_TIME
		_: return AWM_RELOAD_TIME


func _collect_rids() -> void:
	_self_rids = [get_rid()]
	for child in get_children():
		if child is Area3D:
			_self_rids.append((child as Area3D).get_rid())
		elif child is CollisionObject3D:
			_self_rids.append((child as CollisionObject3D).get_rid())


func _physics_process(delta: float) -> void:
	_fire_cd = maxf(_fire_cd - delta, 0.0)
	_throw_cd = maxf(_throw_cd - delta, 0.0)
	blind_t = maxf(blind_t - delta, 0.0)
	spawn_protect = maxf(spawn_protect - delta, 0.0)
	_tick_combat(delta)
	if reloading:
		_reload_t -= delta
		if _reload_t <= 0.0:
			_finish_reload()

	if not alive or frozen:
		velocity = Vector3.ZERO
		move_and_slide()
		_update_aim(delta)
		_think(delta)
		return

	if busy:
		# Planting / defusing: rooted in place, can still look around.
		_think(delta)
		_update_aim(delta)
		velocity.x = 0.0
		velocity.z = 0.0
		if not is_on_floor():
			velocity.y -= GRAVITY * delta
		move_and_slide()
		return

	_think(delta)
	_update_aim(delta)
	_handle_weapon_switch()
	var nade := _want_throw()
	if nade >= 0:
		throw_grenade(nade, get_aim_origin() + get_aim_direction() * 20.0, false)

	if _want_reload() and can_reload():
		start_reload()

	_update_aim_zoom()
	_move(delta)

	if _want_fire() and _fire_cd <= 0.0 and not reloading:
		fire()


# --- Movement --------------------------------------------------------------

func _move(delta: float) -> void:
	is_crouching = _want_crouch()
	is_walking = _want_walk()

	# Smooth camera height adjustment for crouch
	if camera != null:
		var target_cam_y := 1.05 if is_crouching else 1.6
		camera.position.y = lerpf(camera.position.y, target_cam_y, clampf(delta * 14.0, 0.0, 1.0))
	# The head hitbox follows the crouch, so crouching really protects your head.
	if _head != null:
		var target_head_y := _head_base_y - 0.55 if is_crouching else _head_base_y
		_head.position.y = lerpf(_head.position.y, target_head_y, clampf(delta * 14.0, 0.0, 1.0))

	var wish := _wish_direction()
	var current_speed_mult := _speed_mult() * speed_scale
	if _tag_t > 0.0:
		_tag_t -= delta
		current_speed_mult *= TAG_SPEED
	if zoom_level > 0:
		# Scoping in slows you down, a lot for the sniper rifles (as in CS).
		current_speed_mult *= 0.5 if bool(Stats.get_stats(weapon).get("needs_scope", false)) else 0.85
	if is_crouching:
		current_speed_mult *= CROUCH_SPEED_MULT
	elif is_walking:
		current_speed_mult *= WALK_SPEED_MULT

	if is_on_floor():
		if _want_jump():
			velocity.y = JUMP_VELOCITY
			_apply_bhop_boost()
		else:
			if velocity.y < 0.0:
				velocity.y = 0.0
			_apply_friction(delta)
		_accelerate(wish, BASE_SPEED * current_speed_mult, ACCEL, delta)

		# Footstep audio
		var horiz_speed := Vector2(velocity.x, velocity.z).length()
		if horiz_speed > 2.0 and not is_walking and not is_crouching:
			_step_timer -= delta * (horiz_speed / BASE_SPEED)
			if _step_timer <= 0.0:
				_step_timer = 0.36
				_snd("footstep", 0.08, -10.0 if camera != null else -3.0)
	else:
		velocity.y -= GRAVITY * delta
		_accelerate(wish, AIR_WISH_CAP, AIR_ACCEL, delta)

	move_and_slide()


func _wish_direction() -> Vector3:
	var inp := _move_input()
	if inp.length_squared() < 0.01:
		return Vector3.ZERO
	var b := global_transform.basis
	var dir := b.x * inp.x + (-b.z) * inp.y
	dir.y = 0.0
	if dir.length() < 0.001:
		return Vector3.ZERO
	return dir.normalized()


func _apply_bhop_boost() -> void:
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var sp := horiz.length()
	if sp < 3.5:
		return
	var boosted := minf(sp * BHOP_BOOST, MAX_BHOP_SPEED)
	velocity.x = horiz.x / sp * boosted
	velocity.z = horiz.z / sp * boosted


func _apply_friction(delta: float) -> void:
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	var speed := horiz.length()
	if speed < 0.1:
		return
	var drop := speed * FRICTION * delta
	var new_speed := maxf(speed - drop, 0.0)
	var factor := new_speed / speed
	velocity.x *= factor
	velocity.z *= factor


func _accelerate(dir: Vector3, wish_speed: float, accel: float, delta: float) -> void:
	if dir.length_squared() < 0.001:
		return
	var current := velocity.dot(dir)
	var add := wish_speed - current
	if add <= 0.0:
		return
	var accel_speed := minf(accel * wish_speed * delta, add)
	velocity += dir * accel_speed


func _speed_mult() -> float:
	match weapon:
		W_KNIFE, W_NADE: return KNIFE_SPEED_MULT
		W_GLOCK: return GLOCK_SPEED_MULT
		W_DEAGLE: return DEAGLE_SPEED_MULT
		W_SMG: return SMG_SPEED_MULT
		W_SHOTGUN: return SHOTGUN_SPEED_MULT
		W_SCOUT: return SCOUT_SPEED_MULT
		W_RIFLE: return RIFLE_SPEED_MULT
		W_CARBINE: return CARBINE_SPEED_MULT
		_: return AWM_SPEED_MULT


# --- Weapons ---------------------------------------------------------------

func weapon_name() -> String:
	match weapon:
		W_KNIFE: return "KNIFE"
		W_NADE: return Nade.NAMES[nade_sel]
		W_GLOCK: return "GLOCK"
		W_DEAGLE: return "DEAGLE"
		W_SMG: return "SMG"
		W_SHOTGUN: return "SHOTGUN"
		W_SCOUT: return "SCOUT"
		W_RIFLE: return "AK"
		W_CARBINE: return "M4"
		_: return "AWM"


## Display name of any weapon id ("" for none).
func weapon_name_of(w: int) -> String:
	if w < 0:
		return ""
	var keep := weapon
	weapon = w
	var n := weapon_name()
	weapon = keep
	return n


func _handle_weapon_switch() -> void:
	var sel := _want_weapon()
	if sel >= 0 and sel != weapon:
		equip(sel)


func equip(w: int) -> void:
	if w == W_NADE:
		if not has_nades():
			return
		if weapon == W_NADE:
			_cycle_nade()
			_emit_weapon()
			return
		if nades[nade_sel] <= 0:
			_cycle_nade()
	elif w != W_KNIFE and not _mag.has(w):
		return
	if w == weapon:
		return
	_commit_ammo()
	reloading = false
	weapon = w
	set_zoom(0)
	_sync_ammo()
	_fire_cd = maxf(_fire_cd, 0.22 if weapon == W_KNIFE else 0.14)
	_emit_weapon()


# --- Aim zoom (Right-click toggle) -----------------------------------------

func _zoom_fovs() -> Array:
	return ZOOM_FOVS.get(weapon, [])


func _zoom_sens() -> Array:
	return ZOOM_SENS.get(weapon, [])


func max_zoom() -> int:
	return _zoom_fovs().size()


func is_zoomed() -> bool:
	return zoom_level > 0


func zoom_sensitivity_scale() -> float:
	var sens: Array = _zoom_sens()
	if zoom_level <= 0 or zoom_level > sens.size():
		return 1.0
	return float(sens[zoom_level - 1])


func _zoom_fov(level: int) -> float:
	var fovs: Array = _zoom_fovs()
	if level <= 0 or level > fovs.size():
		return hip_fov()
	return float(fovs[level - 1])


## CS scoping: right mouse button steps through the zoom levels (AWM 2, Scout 1) and back out.
func _update_aim_zoom() -> void:
	if _want_scope_toggle() and max_zoom() > 0 and alive and not frozen and not reloading:
		set_zoom((zoom_level + 1) % (max_zoom() + 1))
		_snd("reload", 0.2, -18.0)


## Drop the aim without shooting (window lost focus, menus...).
func cancel_aim() -> void:
	_zoom_held = false
	_zoom_hold_t = 0.0
	if zoom_level > 0:
		set_zoom(0)


func set_zoom(level: int) -> void:
	zoom_level = clampi(level, 0, max_zoom())
	if camera != null:
		camera.fov = _zoom_fov(zoom_level)
	zoom_changed.emit(zoom_level)


func can_reload() -> bool:
	return weapon != W_KNIFE and weapon != W_NADE and not reloading and ammo < mag_size() and reserve > 0


func start_reload() -> void:
	if not can_reload():
		return
	reloading = true
	_reload_t = reload_time()
	set_zoom(0)
	_snd("reload", 0.05, -3.0)


func _finish_reload() -> void:
	reloading = false
	var need := mag_size() - ammo
	var take := mini(need, reserve)
	ammo += take
	reserve -= take
	_commit_ammo()
	_emit_weapon()


func fire() -> void:
	if weapon == W_NADE:
		if throw_grenade(nade_sel, get_aim_origin() + get_aim_direction() * 20.0, false):
			if nades[nade_sel] <= 0:
				if has_nades():
					_cycle_nade()
					_emit_weapon()
				else:
					equip(best_weapon())
		return
	if weapon == W_KNIFE:
		_snd("knife")
		_fire_knife()
		_since_shot = 0.0
		return
	if ammo <= 0:
		start_reload()
		return
	_snd(weapon_name().to_lower())
	_shoot(Stats.get_stats(weapon))


# --- Recoil, accuracy and damage (CS style; numbers live in weapon_stats.gd) ---

func _tick_combat(delta: float) -> void:
	_since_shot += delta
	if weapon == W_KNIFE or weapon == W_NADE:
		_punch *= exp(-10.0 * delta)
		return
	var s: Dictionary = Stats.get_stats(weapon)
	var firing := _since_shot < maxf(float(s["fire_time"]) * 1.6, 0.12)
	var rate := float(s["decay_fire"]) if firing else float(s["decay_idle"])
	_punch *= exp(-rate * delta)
	_fire_inacc = maxf(_fire_inacc - deg_to_rad(float(s["fire_recover"])) * delta, 0.0)
	if _since_shot > float(s["reset_time"]):
		_burst_idx = 0


## Current cone half-angle (radians) the next bullet will be spread within.
func _current_inaccuracy(s: Dictionary) -> float:
	var base := 0.0
	if bool(s["needs_scope"]):
		# Duelists without a camera (the bot) count as scoped; players must really scope in.
		var scoped := zoom_level > 0 or camera == null
		base = float(s["stand_scoped"] if scoped else s["stand_unscoped"])
	else:
		base = float(s["stand"])
	if is_crouching:
		base *= float(s["crouch_mult"])
	var speed := Vector2(velocity.x, velocity.z).length()
	var max_speed := BASE_SPEED * _speed_mult()
	# Walking slowly / counter-strafing is accurate; only real running spreads bullets.
	var threshold := 0.42 * max_speed
	var move_factor := clampf((speed - threshold) / maxf(max_speed - threshold, 0.1), 0.0, 1.3)
	var spread := base + float(s["move"]) * move_factor
	if not is_on_floor():
		spread += float(s["air"])
	return deg_to_rad(spread) + _fire_inacc


## Spread the crosshair should show for the equipped weapon (radians).
func current_spread() -> float:
	if weapon == W_KNIFE or weapon == W_NADE:
		return 0.0
	return _current_inaccuracy(Stats.get_stats(weapon))


## Where a bullet flies before inaccuracy: the camera for the player (so it already
## includes the view punch), or the aim direction plus part of the punch for the bot.
func _shot_direction() -> Vector3:
	var d := get_aim_direction()
	if camera != null:
		var rest := 1.0 - view_frac()
		if rest <= 0.001:
			return d
		var cam_right := camera.global_transform.basis.x
		return d.rotated(cam_right, _punch.x * rest).rotated(Vector3.UP, _punch.y * rest).normalized()
	var right := d.cross(Vector3.UP)
	if right.length_squared() < 0.0001:
		return d
	right = right.normalized()
	var follow := _recoil_follow()
	return d.rotated(right, _punch.x * follow).rotated(Vector3.UP, _punch.y * follow).normalized()


## Share of the recoil punch the camera shows (rifles: half, like CS, so the
## crosshair lies and the spray has to be learned). Bullets always get all of it.
func view_frac() -> float:
	if weapon == W_KNIFE or weapon == W_NADE:
		return 1.0
	return float(Stats.get_stats(weapon).get("view_frac", 1.0))


## How much of the view punch moves the bot's bullets (1 = no recoil control at all).
func _recoil_follow() -> float:
	return 0.35


## Uniformly random direction inside a cone of half-angle `radius` around `dir`.
func _cone(dir: Vector3, radius: float) -> Vector3:
	if radius <= 0.00001:
		return dir
	var ref := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
	var right := dir.cross(ref).normalized()
	var up := right.cross(dir).normalized()
	var ang := randf() * TAU
	var r := tan(radius) * sqrt(randf())
	return (dir + right * cos(ang) * r + up * sin(ang) * r).normalized()


func _shoot(s: Dictionary) -> void:
	ammo -= 1
	_fire_cd = float(s["fire_time"]) * fire_rate_mult
	var origin := get_aim_origin()
	var base_dir := _shot_direction()
	var inacc := _current_inaccuracy(s)
	var shot_range := float(s["range"])
	var any_hit := false
	var any_head := false
	var any_kill := false
	var dirs: Array = []
	for i in int(s["pellets"]):
		var dir := _cone(base_dir, inacc)
		dirs.append(dir)
		var info := _fire_bullet(origin, dir, shot_range, s, i == 0)
		any_hit = any_hit or bool(info["hit"])
		any_head = any_head or bool(info["head"])
		any_kill = any_kill or bool(info["killed"])
	_spawn_muzzle_flash(origin, base_dir)
	var parent3d := get_parent() as Node3D
	if parent3d != null and weapon != W_SHOTGUN:
		Fx.shell(parent3d, _shell_origin(origin, base_dir), _shell_dir(base_dir), weapon == W_AWM or weapon == W_SCOUT)
	shot.emit(any_hit, any_head, any_kill)
	fired.emit(origin, dirs, weapon)

	# The bullet has left: now the gun kicks and gets less accurate.
	_punch += Stats.kick(weapon, _burst_idx)
	_fire_inacc = minf(_fire_inacc + deg_to_rad(float(s["fire_add"])), deg_to_rad(float(s["fire_max"])))
	_burst_idx += 1
	_since_shot = 0.0
	if bool(s["unscope_on_shot"]) and zoom_level > 0:
		set_zoom(0)
	_commit_ammo()
	_emit_weapon()


## One bullet: flies, punches through thin walls/crates (losing damage each time,
## see "pen" in weapon_stats.gd) and stops in the first body or thick wall.
func _fire_bullet(origin: Vector3, dir: Vector3, shot_range: float, s: Dictionary, tracer: bool) -> Dictionary:
	var result := {"hit": false, "head": false, "killed": false}
	var from := origin
	var left := shot_range
	var mult := 1.0
	var pen := float(s.get("pen", 0.0))
	for _layer in 3:
		var res := _ray(from, from + dir * left)
		if tracer:
			_tracer(from, dir, res, left)
		var info := _resolve_hit(res, s, origin, mult)
		if bool(info["hit"]):
			return info
		if res.is_empty() or not bool(info.get("wall", false)):
			return result
		var hit_pos: Vector3 = res["position"]
		var thick := _solid_thickness(res, dir)
		if thick < 0.0 or thick > pen:
			return result
		var exit := hit_pos + dir * thick
		var parent := get_parent() as Node3D
		if parent != null:
			Fx.bullet_hole(parent, exit, dir)
		mult *= lerpf(0.3, 0.85, 1.0 - thick / maxf(pen, 0.01))
		left -= from.distance_to(exit)
		from = exit + dir * 0.02
		if left <= 0.5:
			return result
	return result


## How much solid the ray crosses inside the box it hit (metres), or -1 if unknown.
func _solid_thickness(res: Dictionary, dir: Vector3) -> float:
	var body := res.get("collider") as CollisionObject3D
	if body == null:
		return -1.0
	var owner_id := body.shape_find_owner(int(res.get("shape", 0)))
	var cs := body.shape_owner_get_owner(owner_id) as CollisionShape3D
	if cs == null or not (cs.shape is BoxShape3D):
		return -1.0
	var half := (cs.shape as BoxShape3D).size * 0.5
	var inv := cs.global_transform.affine_inverse()
	var o: Vector3 = inv * (res["position"] as Vector3)
	var d: Vector3 = inv.basis * dir
	var t_exit := INF
	for a in 3:
		if absf(d[a]) > 0.00001:
			var bound := half[a] if d[a] > 0.0 else -half[a]
			t_exit = minf(t_exit, (bound - o[a]) / d[a])
	return t_exit if t_exit < INF else -1.0


func _shell_origin(origin: Vector3, dir: Vector3) -> Vector3:
	var right := dir.cross(Vector3.UP).normalized()
	if camera != null:
		return origin + dir * 0.45 + right * 0.2 - Vector3.UP * 0.12
	return origin + dir * 0.4 + right * 0.15 - Vector3.UP * 0.2


func _shell_dir(dir: Vector3) -> Vector3:
	var right := dir.cross(Vector3.UP).normalized()
	return (right * 1.0 + Vector3.UP * 0.6 - dir * 0.2).normalized()


func _fire_knife() -> void:
	var s: Dictionary = Stats.get_stats(W_KNIFE)
	_fire_cd = float(s["fire_time"]) * fire_rate_mult
	var origin := get_aim_origin()
	var dir := get_aim_direction()
	var res := _ray(origin, origin + dir * float(s["range"]))
	var info := _resolve_hit(res, s, origin)
	shot.emit(info["hit"], info["head"], info["killed"])


# --- Tracers, Muzzle Flash & Impacts ---------------------------------------

func _spawn_muzzle_flash(origin: Vector3, dir: Vector3) -> void:
	var parent := get_parent()
	if parent == null:
		return
	if OS.has_feature("web"):
		# Browser: no flash light (creating lights stalls WebGL); keep the sprite.
		if parent is Node3D and weapon != W_KNIFE:
			var right0 := dir.cross(Vector3.UP).normalized()
			var muzzle0 := origin + dir * 0.7
			if camera != null:
				muzzle0 = origin + dir * 0.95 + right0 * 0.17 - camera.global_transform.basis.y * 0.13
			Fx.muzzle_flash(parent as Node3D, muzzle0, dir, 0.3)
		return
	var flash := OmniLight3D.new()
	flash.light_color = Color(1.0, 0.88, 0.55)
	flash.light_energy = 3.5
	flash.omni_range = 3.5
	parent.add_child(flash)
	flash.global_position = origin + dir * 0.7
	if parent is Node3D and weapon != W_KNIFE:
		var right := dir.cross(Vector3.UP).normalized()
		var muzzle := origin + dir * 0.7
		if camera != null:
			# Roughly where the view-model's barrel ends (lower right of the screen).
			muzzle = origin + dir * 0.95 + right * 0.17 - camera.global_transform.basis.y * 0.13
		var big := weapon == W_AWM or weapon == W_SHOTGUN or weapon == W_DEAGLE
		Fx.muzzle_flash(parent as Node3D, muzzle, dir, 0.42 if big else 0.3)
	var tw := flash.create_tween()
	tw.tween_property(flash, "light_energy", 0.0, 0.06)
	tw.tween_callback(flash.queue_free)


func _tracer(origin: Vector3, dir: Vector3, res: Dictionary, max_range: float) -> void:
	var start := origin + dir * 0.8
	var end := origin + dir * max_range
	if not res.is_empty():
		end = res.get("position", end)
	if start.distance_to(end) < 0.4:
		return
	var parent := get_parent()
	if parent == null:
		return

	var tracer := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.016, 0.016, start.distance_to(end))
	tracer.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.94, 0.62, 0.45)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.9, 0.55)
	mat.emission_energy_multiplier = 3.0
	tracer.material_override = mat
	parent.add_child(tracer)

	var mid := (start + end) * 0.5
	tracer.global_position = mid
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	tracer.look_at(mid + dir, up)

	var tw := tracer.create_tween()
	tw.tween_property(mat, "albedo_color", Color(1.0, 0.94, 0.62, 0.0), 0.16)
	tw.parallel().tween_property(mat, "emission_energy_multiplier", 0.0, 0.16)
	tw.tween_callback(tracer.queue_free)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 0b111  # world (1) + bodies (2) + head hitboxes (4)
	q.collide_with_areas = true
	q.exclude = _ray_excludes()
	return space.intersect_ray(q)


## Bullets pass through yourself, your team-mates (no friendly fire) and dead bodies.
func _ray_excludes() -> Array[RID]:
	var ex: Array[RID] = _self_rids.duplicate()
	if not is_inside_tree():
		return ex
	for n: Node in get_tree().get_nodes_in_group("actors"):
		var a := n as Actor
		if a != null and a != self and (a.team == team or not a.alive):
			ex.append_array(a._self_rids)
	return ex


func _resolve_hit(res: Dictionary, s: Dictionary, origin: Vector3, dmg_mult: float = 1.0) -> Dictionary:
	var none := {"hit": false, "head": false, "killed": false}
	if res.is_empty():
		return none
	var hit_pos: Vector3 = res.get("position", Vector3.ZERO)
	var hit_normal: Vector3 = res.get("normal", Vector3.UP)
	var collider: Object = res.get("collider")
	var is_head := false
	var target: Object = collider
	if collider is Area3D and (collider as Area3D).is_in_group("head"):
		is_head = true
		target = (collider as Node).get_parent()
	if target == self:
		return none
	if target is Actor and target.has_method("take_damage"):
		var victim := target as Actor
		var dmg := maxi(int(round(_damage_for(s, victim, hit_pos, origin, is_head) * dmg_mult)), 1)
		var was_alive := victim.alive
		var helmet_hit := is_head and victim.helmet and victim.armor > 0
		if not cosmetic:
			victim.take_damage(dmg, is_head, global_position, self)
			# Leg shots slow you right down; headshots on a helmet ring out.
			if hit_pos.y - victim.global_position.y < 0.65:
				victim._tag_t = maxf(victim._tag_t, 0.8)
		if helmet_hit and has_node("/root/Sounds"):
			Sounds.play_at("helmet", hit_pos, 0.08, 2.0)
		var dir := (hit_pos - origin).normalized()
		var parent := get_parent() as Node3D
		if parent != null and was_alive:
			Fx.blood_burst(parent, hit_pos, dir, is_head)
			Fx.blood_splats(parent, hit_pos, dir, victim._self_rids, is_head or not victim.alive)
			if is_head:
				_spawn_hit_spark(hit_pos, true)
			if camera != null:
				Fx.damage_number(parent, hit_pos, dmg, is_head, not victim.alive)
		return {"hit": true, "head": is_head, "killed": was_alive and not victim.alive}
	else:
		_spawn_wall_impact(hit_pos, hit_normal, collider)
		return {"hit": false, "head": false, "killed": false, "wall": not s.has("back_damage")}
	return none


## CS damage: distance falloff, then zone (head, stomach, legs); knife backstabs.
func _damage_for(s: Dictionary, victim: Actor, hit_pos: Vector3, origin: Vector3, is_head: bool) -> float:
	var dist := origin.distance_to(hit_pos)
	if s.has("back_damage"):
		var victim_forward := -victim.global_transform.basis.z
		var attack_dir := (hit_pos - origin).normalized()
		return float(s["back_damage"]) if victim_forward.dot(attack_dir) > 0.5 else float(s["damage"])
	var dmg := float(s["damage"]) * pow(float(s["range_mod"]), dist * 39.4 / 500.0)
	if is_head:
		return dmg * float(s["head_mult"])
	var height := hit_pos.y - victim.global_position.y
	if height < 0.65:
		dmg *= 0.75
	elif height < 1.1:
		dmg *= 1.25
	return dmg


func _spawn_hit_spark(pos: Vector3, is_head: bool) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var particles := CPUParticles3D.new()
	particles.emitting = true
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = 14 if is_head else 8
	particles.lifetime = 0.28
	particles.initial_velocity_min = 2.5
	particles.initial_velocity_max = 5.0
	particles.spread = 180.0
	var pmesh := SphereMesh.new()
	pmesh.radius = 0.03
	pmesh.height = 0.06
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.albedo_color = Color(1.0, 0.85, 0.2) if is_head else Color(0.9, 0.15, 0.2)
	pmesh.material = pmat
	particles.mesh = pmesh
	parent.add_child(particles)
	particles.global_position = pos
	var tw := particles.create_tween()
	tw.tween_interval(0.35)
	tw.tween_callback(particles.queue_free)


func _spawn_wall_impact(pos: Vector3, normal: Vector3, collider: Object = null) -> void:
	var parent := get_parent()
	if parent == null:
		return
	if parent is Node3D:
		Fx.bullet_hole(parent as Node3D, pos, normal)
		Fx.impact_dust(parent as Node3D, pos, normal, Fx.surface_color(collider))
	var particles := CPUParticles3D.new()
	particles.direction = normal
	particles.emitting = true
	particles.one_shot = true
	particles.explosiveness = 0.92
	particles.amount = 10
	particles.lifetime = 0.22
	particles.initial_velocity_min = 2.0
	particles.initial_velocity_max = 4.5
	particles.spread = 45.0
	var pmesh := BoxMesh.new()
	pmesh.size = Vector3(0.02, 0.02, 0.02)
	var pmat := StandardMaterial3D.new()
	pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pmat.albedo_color = Color(1.0, 0.9, 0.5)
	pmesh.material = pmat
	particles.mesh = pmesh
	parent.add_child(particles)
	particles.global_position = pos
	var tw := particles.create_tween()
	tw.tween_interval(0.3)
	tw.tween_callback(particles.queue_free)


# --- Damage & Health -------------------------------------------------------

func take_damage(amount: int, is_head: bool, from_pos: Vector3, attacker: Actor = null, weapon_label: String = "") -> void:
	if not alive or spawn_protect > 0.0:
		return
	if attacker != null and attacker != self and attacker.team == team:
		return
	last_attacker = attacker
	last_hit_head = is_head
	last_weapon = weapon_label if weapon_label != "" else (attacker.weapon_name() if attacker != null else "")
	last_damage = amount
	var push := global_position - from_pos
	push.y = 0.0
	last_hit_dir = push.normalized() if push.length() > 0.01 else -global_transform.basis.z
	_tag_t = TAG_TIME
	# Kevlar (and a helmet for head shots) soaks part of the hit, as in CS: the
	# weapon's armour penetration decides how much still reaches your health.
	if armor > 0 and (not is_head or helmet):
		var pen := _armor_pen(attacker, last_weapon)
		var to_health := int(round(float(amount) * pen))
		armor = maxi(armor - int(round(float(amount - to_health) * 0.5)), 0)
		amount = maxi(to_health, 1)
	# Every hit shoves you away from the shooter (big guns shove hard).
	var shove := clampf(float(amount) * 0.045, 0.4, 4.5)
	velocity.x += last_hit_dir.x * shove
	velocity.z += last_hit_dir.z * shove
	var lost := mini(amount, hp)
	hp = maxi(hp - amount, 0)
	damaged.emit(lost, attacker, is_head)
	health_changed.emit(hp, MAX_HP)
	_on_damaged(is_head, from_pos)
	if hp <= 0:
		_die()


func _on_damaged(_is_head: bool, _from_pos: Vector3) -> void:
	pass


func _armor_pen(attacker: Actor, label: String) -> float:
	if label == "HE":
		return 0.5
	if attacker == null:
		return 1.0   # the bomb ignores armour
	return float(Stats.get_stats(attacker.weapon).get("armor_pen", 0.8))


func _die() -> void:
	if not alive:
		return
	alive = false
	busy = false
	reloading = false
	velocity = Vector3.ZERO
	set_zoom(0)
	_on_died()
	died.emit()


func reset_actor(pos: Vector3, yaw: float) -> void:
	hp = MAX_HP
	alive = true
	frozen = true
	busy = false
	last_attacker = null
	last_hit_head = false
	last_weapon = ""
	last_hit_dir = Vector3.ZERO
	_tag_t = 0.0
	_zoom_held = false
	velocity = Vector3.ZERO
	global_position = pos
	rotation = Vector3(0.0, yaw, 0.0)
	reloading = false
	if keep_loadout:
		_refill_ammo()
	else:
		_reset_ammo()
	keep_loadout = false
	weapon = best_weapon()
	_sync_ammo()
	zoom_level = 0
	_fire_cd = 0.0
	_reload_t = 0.0
	_punch = Vector2.ZERO
	_burst_idx = 0
	_since_shot = 99.0
	_fire_inacc = 0.0
	is_crouching = false
	is_walking = false
	blind_t = 0.0
	_throw_cd = 0.0
	grenades_changed.emit(nades[0], nades[1], nades[2])
	if camera != null:
		camera.position = Vector3(0.0, 1.6, 0.0)
		camera.fov = hip_fov()
		camera.rotation = Vector3.ZERO
	if _head != null:
		_head.position.y = _head_base_y
	_on_respawn()
	_emit_weapon()
	respawned.emit()


func set_frozen(value: bool) -> void:
	frozen = value
	if frozen:
		velocity = Vector3.ZERO


func _emit_weapon() -> void:
	weapon_changed.emit(weapon_name(), ammo, reserve, weapon == W_KNIFE or weapon == W_NADE)
	loadout_changed.emit()


## Holding the use key (E): plant / defuse the bomb.
func wants_use() -> bool:
	return alive and not frozen and _want_use()


# --- Grenades ------------------------------------------------------------------

## Throws grenade `kind` (Nade.HE / FLASH / SMOKE). The player throws along the view;
## bots lob it so it lands on `target` (lob = true).
func throw_grenade(kind: int, target: Vector3, lob: bool) -> bool:
	if kind < 0 or kind >= nades.size() or nades[kind] <= 0:
		return false
	if not alive or frozen or busy or _throw_cd > 0.0:
		return false
	var parent := get_parent() as Node3D
	if parent == null:
		return false
	var dir := get_aim_direction()
	var origin := get_aim_origin() + dir * 0.5 + Vector3.UP * 0.05
	var vel: Vector3
	if lob:
		vel = Nade.lob_velocity(origin, target)
	else:
		vel = (dir + Vector3.UP * 0.12).normalized() * Nade.THROW_SPEED + Vector3(velocity.x, 0.0, velocity.z) * 0.7
	Nade.throw(parent, self, kind, origin, vel, cosmetic)
	threw.emit(kind, origin, vel)
	nades[kind] -= 1
	_throw_cd = 0.9
	_fire_cd = maxf(_fire_cd, 0.35)
	_snd("knife", 0.1, -8.0)
	grenades_changed.emit(nades[0], nades[1], nades[2])
	return true


## Flashbang hit: `strength` 0..1 (1 = looked straight at it).
func blind(duration: float, strength: float) -> void:
	if not alive:
		return
	if duration > blind_t:
		blind_t = duration
		blind_strength = strength
	_on_blinded(duration, strength)


func is_blind() -> bool:
	return blind_t > 0.25 and blind_strength > 0.3


# Virtual methods for subclasses
func _want_throw() -> int: return -1
func _on_blinded(_duration: float, _strength: float) -> void: pass
func add_shake(_amount: float) -> void: pass
func _spawn_weapon() -> int: return W_RIFLE
func _on_died() -> void: pass
func _on_respawn() -> void: pass
func _want_use() -> bool: return false
func _think(_delta: float) -> void: pass
func _update_aim(_delta: float) -> void: pass
func _move_input() -> Vector2: return Vector2.ZERO
func _want_jump() -> bool: return false
func _want_crouch() -> bool: return false
func _want_walk() -> bool: return false
func _want_fire() -> bool: return false
func _want_reload() -> bool: return false
func _want_scope_toggle() -> bool: return false
func _want_weapon() -> int: return -1
func get_aim_origin() -> Vector3:
	return camera.global_position if camera != null else global_position + Vector3.UP * 1.55


## Players aim exactly where the camera looks (pitch and punch included).
func get_aim_direction() -> Vector3:
	return -camera.global_transform.basis.z if camera != null else -global_transform.basis.z
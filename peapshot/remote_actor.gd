class_name RemoteActor
extends Bot
## A body driven by the network instead of AI (same model, animations and hitboxes as a bot).
##   net_role "proxy":  on the HOST, stands in for a player on another computer. It follows the
##                  position / aim that player reports, takes real damage and buys real guns.
##   net_role "puppet": on a CLIENT, shows somebody else (a bot, the host or another player).
##                  It follows the host's snapshots and never takes damage itself.

var net_role := "puppet"
var peer_id := 0              # proxy: the ENet peer that controls it
var net_disconnected := false

var _net_pos := Vector3.ZERO
var _net_yaw := 0.0
var _net_pitch := 0.0
var _net_vel := Vector3.ZERO
var _net_crouch := false
var _net_use := false
var _has_state := false


## Proxy: latest state from its player. Puppet: latest snapshot from the host.
func net_state(pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool, w: int, use: bool) -> void:
	_net_pos = pos
	_net_yaw = yaw
	_net_pitch = pitch
	_net_vel = vel
	_net_crouch = crouch
	_net_use = use
	if w != weapon and w >= 0 and (net_role == "puppet" or owns(w)):
		_commit_ammo()
		weapon = w
		_sync_ammo()
		_show_hand_weapon()
	if not _has_state:
		_has_state = true
		global_position = pos
		rotation.y = yaw


func _physics_process(delta: float) -> void:
	spawn_protect = maxf(spawn_protect - delta, 0.0)
	_since_shot += delta
	if not alive:
		return
	if frozen and net_role == "proxy":
		# Round start: the host decides where everyone stands.
		_net_pos = global_position
	elif _has_state:
		# Proxies snap (the owner already moved smoothly); puppets glide between snapshots.
		var k := 1.0 if net_role == "proxy" else clampf(delta * 14.0, 0.0, 1.0)
		global_position = global_position.lerp(_net_pos + _net_vel * (0.0 if net_role == "proxy" else 0.05), k)
		rotation.y = lerp_angle(rotation.y, _net_yaw, clampf(delta * 20.0, 0.0, 1.0))
	velocity = _net_vel
	is_crouching = _net_crouch
	# Footsteps for running players (walking / crouching stays silent, like in CS).
	var sp := Vector2(_net_vel.x, _net_vel.z).length()
	if sp > BASE_SPEED * 0.55 and not _net_crouch:
		_step_timer -= delta * (sp / BASE_SPEED)
		if _step_timer <= 0.0:
			_step_timer = 0.36
			_snd("footstep", 0.08, -3.0)
	if _head != null:
		var target_head_y := _head_base_y - 0.55 if is_crouching else _head_base_y
		_head.position.y = lerpf(_head.position.y, target_head_y, clampf(delta * 14.0, 0.0, 1.0))
	_update_anim()


## Proxy: aim of the remote player (used for grenades and the bomb, never for AI).
func get_aim_direction() -> Vector3:
	var fwd := -global_transform.basis.z
	return fwd.rotated(global_transform.basis.x, _net_pitch).normalized()


func get_aim_origin() -> Vector3:
	return global_position + Vector3.UP * (1.05 if is_crouching else 1.6)


func _want_use() -> bool:
	return _net_use and net_role == "proxy"


## Proxy: the remote player fired. The host traces the bullets itself, so damage is fair.
func remote_fire(origin: Vector3, dirs: Array, w: int) -> void:
	if not alive or frozen or busy:
		return
	if w != weapon and owns(w):
		weapon = w
		_sync_ammo()
		_show_hand_weapon()
	var s: Dictionary = Stats.get_stats(weapon)
	_since_shot = 0.0
	if weapon == W_KNIFE:
		var dir: Vector3 = dirs[0] if not dirs.is_empty() else get_aim_direction()
		var res := _ray(origin, origin + dir * float(s["range"]))
		_resolve_hit(res, s, origin)
	else:
		for i in dirs.size():
			_fire_bullet(origin, dirs[i], float(s["range"]), s, i == 0)
		_spawn_muzzle_flash(origin, dirs[0] if not dirs.is_empty() else get_aim_direction())
		_snd(weapon_name().to_lower())
	fired.emit(origin, dirs, weapon)


## Puppet: replay somebody's shot (sound, flash, tracer, impacts) with no damage.
func cosmetic_fire(origin: Vector3, dirs: Array, w: int) -> void:
	cosmetic = true
	if w != weapon:
		weapon = w
		_show_hand_weapon()
	_since_shot = 0.0
	var s: Dictionary = Stats.get_stats(weapon)
	_snd(weapon_name().to_lower())
	if weapon == W_KNIFE:
		return
	for i in dirs.size():
		_fire_bullet(origin, dirs[i], float(s["range"]), s, i == 0)
	if not dirs.is_empty():
		_spawn_muzzle_flash(origin, dirs[0])


## Proxy: the remote player threw a grenade; the host spawns the real one.
func remote_throw(kind: int, origin: Vector3, vel: Vector3) -> void:
	if kind < 0 or kind > 2 or nades[kind] <= 0 or not alive:
		return
	var parent := get_parent() as Node3D
	if parent == null:
		return
	nades[kind] -= 1
	Nade.throw(parent, self, kind, origin, vel)
	threw.emit(kind, origin, vel)


func take_damage(amount: int, is_head: bool, from_pos: Vector3, attacker: Actor = null, weapon_label: String = "") -> void:
	if net_role == "puppet":
		return  # the host owns everybody's health; snapshots carry it
	super.take_damage(amount, is_head, from_pos, attacker, weapon_label)


# No AI, no buying on its own, no grenades of its own.
func _think(_delta: float) -> void: pass
func _update_aim(_delta: float) -> void: pass
func auto_buy() -> void: pass
func _maybe_throw() -> void: pass

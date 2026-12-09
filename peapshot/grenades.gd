extends RigidBody3D
## Thrown grenades (CS style): HE (damage + shove), flashbang (blinds whoever looks
## at it), smoke (a thick cloud that blocks sight for bots and players, ~15 s).
## They bounce off walls and floors; HE and flash pop on a fuse, smoke once it settles.

const HE := 0
const FLASH := 1
const SMOKE := 2
const NAMES := ["HE", "FLASH", "SMOKE"]

const HE_FUSE := 1.6
const FLASH_FUSE := 1.5
const HE_RADIUS := 8.0
const HE_MAX_DAMAGE := 98.0
const FLASH_RANGE := 32.0
const SMOKE_RADIUS := 4.4
const SMOKE_TIME := 15.0
const THROW_SPEED := 17.0

## Active smoke clouds: [{"pos": Vector3, "until": float (msec time)}].
static var smokes: Array[Dictionary] = []
static var _live: Array[Node] = []

var kind := HE
var thrower: Node3D
var cosmetic := false   # client copy: looks and sounds the same, deals no damage
var _t := 0.0
var _popped := false


static func throw(parent: Node3D, who: Node3D, k: int, origin: Vector3, vel: Vector3, is_cosmetic: bool = false) -> void:
	var g := (load("res://peapshot/grenades.gd") as GDScript).new() as RigidBody3D
	g.set("kind", k)
	g.set("cosmetic", is_cosmetic)
	g.set("thrower", who)
	parent.add_child(g)
	g.global_position = origin
	g.linear_velocity = vel
	g.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
	_live.append(g)


## Removes every grenade and smoke (new round / new match).
static func clear_all() -> void:
	for n: Node in _live:
		if is_instance_valid(n):
			n.queue_free()
	_live.clear()
	smokes.clear()


## Launch speed for a bot lobbing a grenade from `from` to land near `to`.
static func lob_velocity(from: Vector3, to: Vector3) -> Vector3:
	var g := 9.8
	var flat := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var d := flat.length()
	var h := to.y - from.y
	var v := THROW_SPEED
	var disc := v * v * v * v - g * (g * d * d + 2.0 * h * v * v)
	var ang := PI * 0.25
	if disc >= 0.0 and d > 0.1:
		ang = atan((v * v - sqrt(disc)) / (g * d))
	var dir := flat.normalized() if d > 0.1 else Vector3.FORWARD
	return dir * cos(ang) * v + Vector3.UP * sin(ang) * v


## True if a live smoke cloud sits between a and b.
static func sight_blocked(a: Vector3, b: Vector3) -> bool:
	var now := Time.get_ticks_msec()
	for s: Dictionary in smokes:
		if now > int(s["until"]) or now < int(s.get("from", 0)):
			continue
		var c: Vector3 = s["pos"]
		var ab := b - a
		var t := clampf((c - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		if (a + ab * t).distance_to(c) < SMOKE_RADIUS * 0.9:
			return true
	return false


func _ready() -> void:
	collision_layer = 0
	collision_mask = 1
	mass = 0.4
	continuous_cd = true
	linear_damp = 0.05
	angular_damp = 1.5
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.38
	pm.friction = 0.9
	physics_material_override = pm
	var shape := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.08
	shape.shape = sph
	add_child(shape)
	# Body: a can for the smoke, rounded for HE / flash, coloured by type.
	var mi := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.5
	mat.metallic = 0.4
	if kind == SMOKE:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.06
		cyl.height = 0.2
		mi.mesh = cyl
		mat.albedo_color = Color(0.35, 0.42, 0.38)
	else:
		var s := SphereMesh.new()
		s.radius = 0.08
		s.height = 0.17 if kind == HE else 0.22
		mi.mesh = s
		mat.albedo_color = Color(0.25, 0.32, 0.18) if kind == HE else Color(0.6, 0.62, 0.66)
	mi.material_override = mat
	add_child(mi)
	contact_monitor = true
	max_contacts_reported = 1
	body_entered.connect(func(_b: Node) -> void:
		if linear_velocity.length() > 2.0 and has_node("/root/Sounds"):
			Sounds.play_at("nade_bounce", global_position, 0.15, -6.0))


func _physics_process(delta: float) -> void:
	if _popped:
		return
	_t += delta
	match kind:
		HE:
			if _t >= HE_FUSE:
				_explode_he()
		FLASH:
			if _t >= FLASH_FUSE:
				_pop_flash()
		SMOKE:
			if (_t > 1.0 and linear_velocity.length() < 0.6) or _t > 3.5:
				_pop_smoke()


func _actors() -> Array:
	return get_tree().get_nodes_in_group("actors") if is_inside_tree() else []


func _los(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# --- HE ------------------------------------------------------------------------

func _explode_he() -> void:
	_popped = true
	var pos := global_position + Vector3.UP * 0.15
	var parent := get_parent() as Node3D
	for n: Node in _actors():
		var a := n as Node3D
		if a == null or not bool(a.get("alive")):
			continue
		var chest := a.global_position + Vector3.UP * 1.0
		var d := pos.distance_to(chest)
		if not cosmetic and d < HE_RADIUS and _los(pos, chest):
			var dmg := HE_MAX_DAMAGE * pow(1.0 - d / HE_RADIUS, 1.3)
			if dmg >= 1.0:
				a.call("take_damage", int(round(dmg)), false, pos, thrower, "HE")
		if a.has_method("add_shake") and d < HE_RADIUS * 2.5:
			a.call("add_shake", clampf(1.4 - d / (HE_RADIUS * 2.5), 0.2, 1.4))
	if has_node("/root/Sounds"):
		Sounds.play_at("explosion", pos, 0.1, -4.0)
	if parent != null:
		_he_fx(parent, pos)
	queue_free()


func _he_fx(parent: Node3D, pos: Vector3) -> void:
	if OS.has_feature("web"):
		_he_particles(parent, pos)
		return
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.6, 0.25)
	light.light_energy = 9.0
	light.omni_range = 12.0
	parent.add_child(light)
	light.global_position = pos + Vector3.UP * 0.6
	var lt := light.create_tween()
	lt.tween_property(light, "light_energy", 0.0, 0.35)
	lt.tween_callback(light.queue_free)
	_he_particles(parent, pos)


func _he_particles(parent: Node3D, pos: Vector3) -> void:
	# Fireball, then dark smoke rolling up, then debris.
	_burst(parent, pos, 26, 0.45, Color(1.0, 0.75, 0.3), Color(0.9, 0.25, 0.05), 6.0, 11.0, 0.35, -2.0, true)
	_burst(parent, pos, 22, 1.8, Color(0.22, 0.2, 0.18, 0.8), Color(0.35, 0.33, 0.3, 0.0), 1.5, 4.0, 0.7, 1.2, false)
	_burst(parent, pos, 18, 0.9, Color(0.25, 0.22, 0.2), Color(0.25, 0.22, 0.2), 5.0, 12.0, 0.06, -16.0, false)
	# Scorch mark on the floor.
	var d := Decal.new()
	d.texture_albedo = Actor.Fx.hole_texture()
	d.size = Vector3(3.2, 1.0, 3.2)
	d.modulate = Color(1, 1, 1, 0.8)
	parent.add_child(d)
	d.global_position = pos
	d.rotate_y(randf() * TAU)


func _burst(parent: Node3D, pos: Vector3, amount: int, life: float, c0: Color, c1: Color,
		v_min: float, v_max: float, size: float, gravity_y: float, glow: bool) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.95
	p.amount = amount
	p.lifetime = life
	p.direction = Vector3.UP
	p.spread = 180.0
	p.initial_velocity_min = v_min
	p.initial_velocity_max = v_max
	p.gravity = Vector3(0.0, gravity_y, 0.0)
	p.damping_min = 1.5
	p.damping_max = 3.0
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.5
	var m := SphereMesh.new()
	m.radius = size
	m.height = size * 2.0
	m.radial_segments = 8
	m.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	if glow:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.material = mat
	p.mesh = m
	var grad := Gradient.new()
	grad.set_color(0, c0)
	grad.set_color(1, c1 if c1.a < 1.0 else Color(c1.r, c1.g, c1.b, 0.0))
	p.color_ramp = grad
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	var tw := p.create_tween()
	tw.tween_interval(life + 0.2)
	tw.tween_callback(p.queue_free)


# --- Flashbang -------------------------------------------------------------------

func _pop_flash() -> void:
	_popped = true
	var pos := global_position + Vector3.UP * 0.1
	for n: Node in _actors():
		var a := n as Node3D
		if a == null or not bool(a.get("alive")) or not a.has_method("blind"):
			continue
		var eye: Vector3 = a.call("get_aim_origin")
		var to := pos - eye
		var d := to.length()
		if d > FLASH_RANGE or not _los(pos, eye):
			continue
		var look: Vector3 = a.call("get_aim_direction")
		var facing := look.dot(to.normalized())
		# Looking at it: full flash. Side-on: partial. Turned away: barely.
		var s := 1.0 if facing > 0.55 else (0.55 if facing > -0.1 else 0.18)
		s *= clampf(1.15 - d / FLASH_RANGE, 0.25, 1.0)
		a.call("blind", 0.35 + 3.9 * s, s)
	if has_node("/root/Sounds"):
		Sounds.play_at("flashbang", pos, 0.05, -2.0)
	var parent := get_parent() as Node3D
	if parent != null and OS.has_feature("web"):
		_burst(parent, pos, 14, 0.3, Color(1, 1, 0.9), Color(1, 1, 1, 0.0), 4.0, 9.0, 0.05, 0.0, true)
	elif parent != null:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 1.0, 0.95)
		light.light_energy = 16.0
		light.omni_range = 18.0
		parent.add_child(light)
		light.global_position = pos
		var lt := light.create_tween()
		lt.tween_property(light, "light_energy", 0.0, 0.25)
		lt.tween_callback(light.queue_free)
		_burst(parent, pos, 14, 0.3, Color(1, 1, 0.9), Color(1, 1, 1, 0.0), 4.0, 9.0, 0.05, 0.0, true)
	queue_free()


# --- Smoke ------------------------------------------------------------------------

func _pop_smoke() -> void:
	_popped = true
	freeze = true
	var pos := global_position
	var now := Time.get_ticks_msec()
	# The cloud blocks sight once it has grown a bit, until it starts thinning out.
	smokes.append({"pos": pos + Vector3.UP * 1.4, "from": now + 600, "until": now + int((SMOKE_TIME - 1.5) * 1000.0)})
	if has_node("/root/Sounds"):
		Sounds.play_at("smoke_hiss", pos, 0.05, -3.0)
	var parent := get_parent() as Node3D
	if parent == null:
		return
	var cloud := Node3D.new()
	parent.add_child(cloud)
	cloud.global_position = pos
	_live.append(cloud)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # still grey from the inside
	mat.albedo_color = Color(0.72, 0.73, 0.72, 0.0)
	# A heap of overlapping puffs makes a lumpy, solid-looking cloud.
	for i in 16:
		var puff := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := randf_range(1.6, 2.4)
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 12
		sm.rings = 6
		puff.mesh = sm
		puff.material_override = mat
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var ang := randf() * TAU
		var rad := randf_range(0.0, SMOKE_RADIUS - 1.6)
		puff.position = Vector3(cos(ang) * rad, randf_range(0.6, 3.2), sin(ang) * rad)
		puff.scale = Vector3.ONE * 0.15
		cloud.add_child(puff)
		var gt := puff.create_tween()
		gt.tween_property(puff, "scale", Vector3.ONE, randf_range(0.8, 1.6)).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	var tw := cloud.create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.93, 0.8)
	tw.tween_interval(SMOKE_TIME - 2.3)
	tw.tween_property(mat, "albedo_color:a", 0.0, 1.5)
	tw.tween_callback(cloud.queue_free)
	tw.tween_callback(queue_free)

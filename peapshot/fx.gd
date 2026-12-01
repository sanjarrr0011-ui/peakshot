extends RefCounted
## Combat effects: blood bursts, blood splats on walls/floor, floating damage numbers.
## Everything is procedural (no texture files) and capped so long matches stay fast.

const MAX_DECALS := 48

const MAX_HOLES := 80
const MAX_SHELLS := 30

static var _splat_tex: ImageTexture
static var _hole_tex: ImageTexture
static var _flash_tex: ImageTexture
static var _decals: Array[Node3D] = []
static var _holes: Array[Node3D] = []
static var _shells: Array[Node3D] = []


## Round-ish blood splat with ragged edges and droplets, generated once.
static func splat_texture() -> ImageTexture:
	if _splat_tex != null:
		return _splat_tex
	var n := 96
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	var lobes: Array[float] = []
	for i in 9:
		lobes.append(randf_range(0.65, 1.0))
	var drops: Array[Vector3] = []
	for i in 10:
		var ang := randf() * TAU
		var r := randf_range(0.42, 0.62) * n * 0.5
		drops.append(Vector3(c.x + cos(ang) * r, c.y + sin(ang) * r, randf_range(2.0, 5.0)))
	for y in n:
		for x in n:
			var p := Vector2(x, y) - c
			var ang := atan2(p.y, p.x)
			var li := int((ang + PI) / TAU * 9.0) % 9
			var lj := (li + 1) % 9
			var t := fmod((ang + PI) / TAU * 9.0, 1.0)
			var radius := lerpf(lobes[li], lobes[lj], t) * n * 0.32
			var a := clampf((radius - p.length()) / 3.0, 0.0, 1.0)
			for d: Vector3 in drops:
				a = maxf(a, clampf((d.z - Vector2(x, y).distance_to(Vector2(d.x, d.y))) / 1.5, 0.0, 1.0))
			var shade := 0.75 + 0.25 * sin(float(x * 7 + y * 13))
			img.set_pixel(x, y, Color(0.42 * shade, 0.02, 0.03, a * 0.92))
	_splat_tex = ImageTexture.create_from_image(img)
	return _splat_tex


## Spray of blood droplets flying along the bullet's direction.
static func blood_burst(parent: Node, pos: Vector3, dir: Vector3, headshot: bool) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 34 if headshot else 18
	p.lifetime = 0.7
	p.direction = (dir.normalized() + Vector3.UP * 0.25).normalized()
	p.spread = 28.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 7.5 if headshot else 5.5
	p.gravity = Vector3(0.0, -14.0, 0.0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var mesh := SphereMesh.new()
	mesh.radius = 0.028
	mesh.height = 0.056
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.55, 0.03, 0.04)
	mat.roughness = 0.3
	mesh.material = mat
	p.mesh = mesh
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	# A quick red mist puff on top of the droplets.
	var mist := CPUParticles3D.new()
	mist.one_shot = true
	mist.explosiveness = 1.0
	mist.amount = 6
	mist.lifetime = 0.35
	mist.direction = dir
	mist.spread = 50.0
	mist.initial_velocity_min = 0.6
	mist.initial_velocity_max = 1.6
	mist.gravity = Vector3.ZERO
	mist.scale_amount_min = 3.0
	mist.scale_amount_max = 5.0
	var qm := SphereMesh.new()
	qm.radius = 0.05
	qm.height = 0.1
	var mmat := StandardMaterial3D.new()
	mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mmat.albedo_color = Color(0.7, 0.05, 0.05, 0.35)
	qm.material = mmat
	mist.mesh = qm
	parent.add_child(mist)
	mist.global_position = pos
	mist.emitting = true
	var tw := p.create_tween()
	tw.tween_interval(1.0)
	tw.tween_callback(p.queue_free)
	tw.tween_callback(mist.queue_free)


## Blood on the wall behind the victim (if close) and a pool on the floor below.
static func blood_splats(parent: Node3D, hit_pos: Vector3, dir: Vector3, exclude: Array[RID], big: bool) -> void:
	var space := parent.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(hit_pos, hit_pos + dir.normalized() * 3.5)
	q.collision_mask = 1
	q.exclude = exclude
	var res := space.intersect_ray(q)
	if not res.is_empty():
		_decal(parent, res["position"], res["normal"], randf_range(0.7, 1.1) * (1.3 if big else 1.0))
	var down := PhysicsRayQueryParameters3D.create(hit_pos, hit_pos + Vector3.DOWN * 3.0 + dir.normalized() * 0.6)
	down.collision_mask = 1
	down.exclude = exclude
	var res2 := space.intersect_ray(down)
	if not res2.is_empty():
		_decal(parent, res2["position"], res2["normal"], randf_range(0.6, 1.0) * (1.4 if big else 1.0))


static func _decal(parent: Node3D, pos: Vector3, normal: Vector3, size: float) -> void:
	var d := Decal.new()
	d.texture_albedo = splat_texture()
	d.size = Vector3(size, 0.5, size)
	d.cull_mask = 1
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	parent.add_child(d)
	# A Decal projects along its -Y axis: point +Y out of the surface.
	var up := normal.normalized()
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	var basis := Basis(x, up, z).rotated(up, randf() * TAU)
	d.global_transform = Transform3D(basis, pos + up * 0.02)
	_decals.append(d)
	while _decals.size() > MAX_DECALS:
		var old: Node3D = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()


## Floating damage number for the local player's hits.
static func damage_number(parent: Node, pos: Vector3, amount: int, headshot: bool, killed: bool) -> void:
	var l := Label3D.new()
	l.text = str(amount)
	l.font_size = 64 if headshot or killed else 48
	l.pixel_size = 0.004
	l.outline_size = 12
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.modulate = Color(1.0, 0.25, 0.25) if killed else (Color(1.0, 0.85, 0.2) if headshot else Color.WHITE)
	l.outline_modulate = Color(0, 0, 0, 0.9)
	parent.add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.2, 0.2), 0.3, randf_range(-0.2, 0.2))
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "global_position:y", l.global_position.y + 0.9, 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.35)
	tw.chain().tween_callback(l.queue_free)


## Removes all blood splats, bullet holes and shells (called when a match ends / restarts).
static func clear() -> void:
	for list: Array[Node3D] in [_decals, _holes, _shells]:
		for d: Node3D in list:
			if is_instance_valid(d):
				d.queue_free()
		list.clear()


# --- Bullet impacts ----------------------------------------------------------

## Dark bullet hole with a scorched, cracked rim, generated once.
static func hole_texture() -> ImageTexture:
	if _hole_tex != null:
		return _hole_tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	var cracks: Array[float] = []
	for i in 6:
		cracks.append(randf() * TAU)
	for y in n:
		for x in n:
			var p := Vector2(x, y) - c
			var r := p.length() / (n * 0.5)
			var ang := atan2(p.y, p.x)
			var col := Color(0, 0, 0, 0)
			if r < 0.16:
				col = Color(0.02, 0.02, 0.02, 1.0)                      # the hole
			elif r < 0.42:
				var k := (r - 0.16) / 0.26
				col = Color(0.08, 0.07, 0.06, (1.0 - k) * 0.85)          # scorch ring
			for ca: float in cracks:
				var da := absf(wrapf(ang - ca, -PI, PI))
				if r < 0.85 and da < 0.07 * (1.0 - r):
					col = Color(0.05, 0.05, 0.05, maxf(col.a, 0.7 * (1.0 - r)))
			img.set_pixel(x, y, col)
	_hole_tex = ImageTexture.create_from_image(img)
	return _hole_tex


## Bullet hole decal on a surface whose outward normal is `normal`.
static func bullet_hole(parent: Node3D, pos: Vector3, normal: Vector3) -> void:
	var d := Decal.new()
	d.texture_albedo = hole_texture()
	var sz := randf_range(0.11, 0.16)
	d.size = Vector3(sz, 0.12, sz)
	d.cull_mask = 1
	parent.add_child(d)
	d.global_transform = Transform3D(_surface_basis(normal), pos + normal.normalized() * 0.01)
	_holes.append(d)
	while _holes.size() > MAX_HOLES:
		var old: Node3D = _holes.pop_front()
		if is_instance_valid(old):
			old.queue_free()


static func _surface_basis(normal: Vector3) -> Basis:
	var up := normal.normalized()
	var ref := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT
	var x := ref.cross(up).normalized()
	var z := x.cross(up).normalized()
	return Basis(x, up, z).rotated(up, randf() * TAU)


## Albedo of whatever a bullet hit (for dust that matches the wall), grey if unknown.
static func surface_color(collider: Object) -> Color:
	var node := collider as Node
	if node != null:
		for child in node.get_children():
			var mi := child as MeshInstance3D
			if mi != null and mi.material_override is StandardMaterial3D:
				return (mi.material_override as StandardMaterial3D).albedo_color
	return Color(0.55, 0.55, 0.55)


## Puff of dust and chips in the wall's colour, blown out of the surface.
static func impact_dust(parent: Node3D, pos: Vector3, normal: Vector3, color: Color) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = 12
	p.lifetime = 0.7
	p.direction = normal
	p.spread = 30.0
	p.initial_velocity_min = 0.8
	p.initial_velocity_max = 2.4
	p.gravity = Vector3(0.0, -2.5, 0.0)
	p.damping_min = 2.0
	p.damping_max = 4.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.5))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1.0, 0.0))
	p.scale_amount_curve = curve
	var m := SphereMesh.new()
	m.radius = 0.06
	m.height = 0.12
	m.radial_segments = 6
	m.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	var dust := color.lerp(Color(0.8, 0.78, 0.72), 0.35)
	var grad := Gradient.new()
	grad.set_color(0, Color(dust.r, dust.g, dust.b, 0.75))
	grad.set_color(1, Color(dust.r, dust.g, dust.b, 0.0))
	p.color_ramp = grad
	parent.add_child(p)
	p.global_position = pos + normal * 0.03
	p.emitting = true
	# Heavier chips that fall.
	var chips := CPUParticles3D.new()
	chips.one_shot = true
	chips.explosiveness = 1.0
	chips.amount = 6
	chips.lifetime = 0.6
	chips.direction = normal
	chips.spread = 55.0
	chips.initial_velocity_min = 2.0
	chips.initial_velocity_max = 4.5
	chips.gravity = Vector3(0.0, -14.0, 0.0)
	var cm := BoxMesh.new()
	cm.size = Vector3(0.025, 0.025, 0.025)
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = color.darkened(0.25)
	cm.material = cmat
	chips.mesh = cm
	parent.add_child(chips)
	chips.global_position = pos + normal * 0.03
	chips.emitting = true
	var tw := p.create_tween()
	tw.tween_interval(1.0)
	tw.tween_callback(p.queue_free)
	tw.tween_callback(chips.queue_free)


# --- Shells & muzzle flash -----------------------------------------------------

## A brass casing kicked out of the gun: it flies, tumbles, bounces and lies there a while.
static func shell(parent: Node3D, pos: Vector3, dir: Vector3, big: bool) -> void:
	var body := RigidBody3D.new()
	body.collision_layer = 0
	body.collision_mask = 1
	body.mass = 0.02
	var pm := PhysicsMaterial.new()
	pm.bounce = 0.35
	pm.friction = 0.8
	body.physics_material_override = pm
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.025, 0.025, 0.06 if big else 0.045)
	shape.shape = box
	body.add_child(shape)
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.008 if big else 0.006
	cyl.bottom_radius = cyl.top_radius
	cyl.height = 0.06 if big else 0.045
	cyl.radial_segments = 8
	cyl.rings = 1
	mi.mesh = cyl
	mi.rotation.x = PI * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.85, 0.62, 0.22)
	mat.metallic = 0.9
	mat.roughness = 0.3
	mi.material_override = mat
	body.add_child(mi)
	parent.add_child(body)
	body.global_position = pos
	body.linear_velocity = dir * randf_range(2.2, 3.4) + Vector3(randf_range(-0.3, 0.3), randf_range(0.0, 0.6), randf_range(-0.3, 0.3))
	body.angular_velocity = Vector3(randf_range(-20, 20), randf_range(-20, 20), randf_range(-20, 20))
	_shells.append(body)
	while _shells.size() > MAX_SHELLS:
		var old: Node3D = _shells.pop_front()
		if is_instance_valid(old):
			old.queue_free()


static func flash_texture() -> ImageTexture:
	if _flash_tex != null:
		return _flash_tex
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var p := (Vector2(x, y) - c) / (n * 0.5)
			var r := p.length()
			var ang := atan2(p.y, p.x)
			var spikes := pow(absf(cos(ang * 3.0)), 6.0) * 0.6 + 0.3
			var a := clampf((spikes - r) / 0.25, 0.0, 1.0)
			var core := clampf(1.0 - r / 0.35, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.75 + core * 0.25, 0.35 + core * 0.6, a))
	_flash_tex = ImageTexture.create_from_image(img)
	return _flash_tex


## Bright star of fire at the muzzle, a frame or two long.
static func muzzle_flash(parent: Node3D, pos: Vector3, dir: Vector3, size: float) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.albedo_texture = flash_texture()
	mat.albedo_color = Color(1.0, 0.9, 0.7, 1.0)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.rotate_object_local(Vector3.FORWARD, randf() * TAU)
	# A second, stretched flame along the barrel.
	var side := mi.duplicate() as MeshInstance3D
	parent.add_child(side)
	side.global_position = pos + dir * size * 0.35
	side.scale = Vector3(0.7, 0.7, 0.7)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.05)
	tw.tween_property(mi, "scale", Vector3(1.4, 1.4, 1.4), 0.05)
	tw.chain().tween_callback(mi.queue_free)
	tw.chain().tween_callback(side.queue_free)

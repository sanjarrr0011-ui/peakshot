extends RefCounted
## Combat effects: blood bursts, blood splats on walls/floor, floating damage numbers.
## Everything is procedural (no texture files) and capped so long matches stay fast.

const MAX_DECALS := 48

static var _splat_tex: ImageTexture
static var _decals: Array[Node3D] = []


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


## Removes all blood splats (called when a match ends / restarts).
static func clear() -> void:
	for d: Node3D in _decals:
		if is_instance_valid(d):
			d.queue_free()
	_decals.clear()

class_name Arena
extends Node3D
## Builds a playable arena: floor, perimeter walls and interior obstacles.
## Every box is a StaticBody3D on collision layer 1 (world).
## Procedurally generates sleek sci-fi metal textures so maps look sharp without external files.

static var _floor_texture: ImageTexture
static var _wall_texture: ImageTexture


static func get_floor_tex() -> ImageTexture:
	if _floor_texture == null:
		var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		for y in 128:
			for x in 128:
				# Concrete floor: random cracks, stains and subtle wear noise.
				var crack := (x % 16 < 1) or (y % 16 < 1) or ((x + y) % 32 < 2)
				var stain := (x % 8 == 0 and y % 8 == 0)
				var noise := float(((x * 73 + y * 151) % 17)) / 17.0
				# Base concrete gray, darkened in cracks, stained where noise is high.
				var base := Color(0.43, 0.43, 0.43)
				var col := Color(0.26, 0.26, 0.26) if crack else (Color(0.55, 0.55, 0.55) if stain else base.lerp(Color(0.39, 0.39, 0.39), noise * 0.3))
				img.set_pixel(x, y, col)
		_floor_texture = ImageTexture.create_from_image(img)
	return _floor_texture


static func get_wall_tex() -> ImageTexture:
	if _wall_texture == null:
		var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
		for y in 128:
			for x in 128:
				# Armour panels: beveled border, horizontal grooves and vertical ribs.
				var border := (x < 3 or x >= 125 or y < 3 or y >= 125)
				var groove := (y % 32 == 0 or y % 32 == 1)
				var rib := (x % 42 == 0 or x % 42 == 1)
				var noise := float(((x * 37 + y * 89) % 13)) / 13.0
				var base := Color(0.43, 0.43, 0.43).lerp(Color(0.38, 0.38, 0.38), noise * 0.5)
				var col := Color(0.20, 0.20, 0.20) if (border or groove) else (Color(0.30, 0.30, 0.30) if rib else base)
				img.set_pixel(x, y, col)
		_wall_texture = ImageTexture.create_from_image(img)
	return _wall_texture


var _textures := {}          # kind ("wall", "floor", "wood", "metal") -> ambientCG folder name
static var _mat_cache := {}  # "kind|color" -> StandardMaterial3D


## Real PBR material (ambientCG CC0 maps, tiled in world space), tinted by `color`.
func _pbr(kind: String, color: Color, tile: float) -> StandardMaterial3D:
	var folder: String = _textures.get(kind, "")
	if folder == "":
		return null
	var key := "%s|%s|%s" % [folder, color.to_html(), tile]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var base := "res://assets/textures/%s/" % folder
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(base + "Color.jpg")
	mat.normal_enabled = true
	mat.normal_texture = load(base + "NormalGL.jpg")
	mat.roughness_texture = load(base + "Roughness.jpg")
	mat.roughness = 1.0
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * tile
	# Keep each map's palette: tint the photo texture toward the surface colour.
	mat.albedo_color = Color(1, 1, 1).lerp(color * 1.5, 0.55)
	if kind == "metal":
		mat.metallic = 0.5
	_mat_cache[key] = mat
	return mat


func build(map: Dictionary) -> void:
	_textures = map.get("textures", {})
	var bounds: float = float(map.get("bounds", 18.0))
	var wall_h: float = float(map.get("wall_height", 6.0))
	var floor_color: Color = map.get("floor_color", Color(0.25, 0.22, 0.20))
	var wall_color: Color = map.get("wall_color", Color(0.35, 0.32, 0.28))
	var accent: Color = map.get("accent", Color(0.65, 0.25, 0.15))

	# Floor (photo texture when the map has one, else the procedural plating).
	_add_box(Vector3(0, -0.5, 0), Vector3(bounds * 2.0 + 6.0, 1.0, bounds * 2.0 + 6.0), floor_color, 0.0, get_floor_tex(), 0.34, true, Basis.IDENTITY, _pbr("floor", floor_color, 0.25))

	# Perimeter walls (armour-panel texture).
	var t := 1.0
	var span := bounds * 2.0 + t * 2.0
	_add_box(Vector3(bounds + t * 0.5, wall_h * 0.5, 0), Vector3(t, wall_h, span), wall_color, 0.0, get_wall_tex(), 0.28)
	_add_box(Vector3(-bounds - t * 0.5, wall_h * 0.5, 0), Vector3(t, wall_h, span), wall_color, 0.0, get_wall_tex(), 0.28)
	_add_box(Vector3(0, wall_h * 0.5, bounds + t * 0.5), Vector3(span, wall_h, t), wall_color, 0.0, get_wall_tex(), 0.28)
	_add_box(Vector3(0, wall_h * 0.5, -bounds - t * 0.5), Vector3(span, wall_h, t), wall_color, 0.0, get_wall_tex(), 0.28)

	# --- Wall detail (decoration only, no collision so it never snags a jump) ---
	var base := wall_color.darkened(0.5)
	var trim := wall_color.darkened(0.25)
	# Baseboard + top coping around the whole arena.
	_add_box(Vector3(bounds - 0.05, 0.4, 0), Vector3(0.1, 0.8, bounds * 2.0), base, 0.0, null, 0.0, false)
	_add_box(Vector3(-bounds + 0.05, 0.4, 0), Vector3(0.1, 0.8, bounds * 2.0), base, 0.0, null, 0.0, false)
	_add_box(Vector3(0, 0.4, bounds - 0.05), Vector3(bounds * 2.0, 0.8, 0.1), base, 0.0, null, 0.0, false)
	_add_box(Vector3(0, 0.4, -bounds + 0.05), Vector3(bounds * 2.0, 0.8, 0.1), base, 0.0, null, 0.0, false)
	_add_box(Vector3(bounds + t * 0.5, wall_h + 0.2, 0), Vector3(t * 1.4, 0.4, span), trim, 0.0, null, 0.0, false)
	_add_box(Vector3(-bounds - t * 0.5, wall_h + 0.2, 0), Vector3(t * 1.4, 0.4, span), trim, 0.0, null, 0.0, false)
	_add_box(Vector3(0, wall_h + 0.2, bounds + t * 0.5), Vector3(span, 0.4, t * 1.4), trim, 0.0, null, 0.0, false)
	_add_box(Vector3(0, wall_h + 0.2, -bounds - t * 0.5), Vector3(span, 0.4, t * 1.4), trim, 0.0, null, 0.0, false)

	# Clean glowing strip along each wall.
	var y := wall_h - 0.7
	_add_box(Vector3(bounds - 0.04, y, 0), Vector3(0.12, 0.28, span), accent, 2.0, null, 0.0, false)
	_add_box(Vector3(-bounds + 0.04, y, 0), Vector3(0.12, 0.28, span), accent, 2.0, null, 0.0, false)

	# Corner posts with glowing edges.
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var cx := sx * (bounds - 0.14)
			var cz := sz * (bounds - 0.14)
			_add_box(Vector3(cx, wall_h * 0.5, cz), Vector3(0.28, wall_h, 0.28), trim, 0.0, get_wall_tex(), 0.5, false)
			_add_box(Vector3(cx - sx * 0.17, wall_h * 0.5, cz), Vector3(0.06, wall_h * 0.92, 0.34), accent, 1.5, null, 0.0, false)

	# Subtle glowing floor border markings.
	_add_box(Vector3(0, 0.02, bounds - 0.7), Vector3(bounds * 1.9, 0.04, 0.26), accent, 0.8, null, 0.0, false)
	_add_box(Vector3(0, 0.02, -bounds + 0.7), Vector3(bounds * 1.9, 0.04, 0.26), accent, 0.8, null, 0.0, false)
	_add_box(Vector3(bounds - 0.7, 0.02, 0), Vector3(0.26, 0.04, bounds * 1.9), accent, 0.8, null, 0.0, false)
	_add_box(Vector3(-bounds + 0.7, 0.02, 0), Vector3(0.26, 0.04, bounds * 1.9), accent, 0.8, null, 0.0, false)

	# Interior obstacles + per-map decorative detail.
	for b: Dictionary in map.get("boxes", []):
		_add_obstacle(b)
	for b: Dictionary in map.get("details", []):
		# Browser: keep the site floors, skip roof trims and tile bands (fewer draw calls).
		if OS.has_feature("web") and not b.has("mat"):
			continue
		_add_obstacle(b)
	for pr: Dictionary in map.get("props", []):
		_add_prop(pr)

	# Coloured light pools that give each map its mood (no shadows: cheap).
	# The browser build (iPad) skips the decorative lamps: lights are costly in WebGL.
	for p: Vector3 in ([] if OS.has_feature("web") else map.get("lights", [])):
		var light := OmniLight3D.new()
		light.position = p
		light.light_color = accent
		light.light_energy = 0.8
		light.omni_range = 14.0
		light.shadow_enabled = false
		add_child(light)

	_bake_navigation(bounds)


## Bakes a navigation mesh from the collision boxes so bots can path around walls,
## up ramps and onto the high ground (they used to steer with rays only and got stuck).
func _bake_navigation(bounds: float) -> void:
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.5
	nm.agent_max_slope = 40.0
	nm.filter_baking_aabb = AABB(Vector3(-bounds, -1.0, -bounds), Vector3(bounds * 2.0, 14.0, bounds * 2.0))
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, self)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	var region := NavigationRegion3D.new()
	region.name = "Navigation"
	region.navigation_mesh = nm
	add_child(region)


## A model prop (crate, barrel...) with a simple box collider when it is solid.
func _add_prop(pr: Dictionary) -> void:
	var scene := load(pr["scene"]) as PackedScene
	if scene == null:
		return
	var holder: Node3D
	var box: Vector3 = pr["box"]
	if box != Vector3.ZERO:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = box
		shape.shape = bs
		shape.position = Vector3(0.0, box.y * 0.5, 0.0)
		body.add_child(shape)
		holder = body
	else:
		holder = Node3D.new()
	holder.position = pr["pos"]
	holder.rotation.y = float(pr["yaw"])
	add_child(holder)
	var model := scene.instantiate() as Node3D
	model.scale = pr["scale"]
	holder.add_child(model)


func _add_obstacle(b: Dictionary) -> void:
	var em: float = float(b.get("emission", 0.0))
	var col: Color = b.get("color", Color(0.3, 0.3, 0.35))
	var pbr: StandardMaterial3D = null
	if b.has("mat") and em <= 0.0:
		var tile := 0.22 if b["mat"] == "wall" else 0.5
		pbr = _pbr(b["mat"], col, tile)
	_add_box(
		b.get("pos", Vector3.ZERO),
		b.get("size", Vector3.ONE),
		b.get("color", Color(0.3, 0.3, 0.35)),
		em,
		get_wall_tex() if em <= 0.0 else null,
		0.32,
		not bool(b.get("deco", false)),
		b.get("basis", Basis.IDENTITY),
		pbr
	)


func _add_box(pos: Vector3, size: Vector3, color: Color, emission: float = 0.0, tex: Texture2D = null, tex_scale: float = 0.0, collide: bool = true, rot: Basis = Basis.IDENTITY, override: StandardMaterial3D = null) -> void:
	var mat := StandardMaterial3D.new() if override == null else override
	if override == null:
		mat.roughness = 0.85
		mat.metallic = 0.12
	if override != null:
		pass
	elif tex != null and tex_scale > 0.0:
		mat.albedo_texture = tex
		mat.uv1_triplanar = true
		mat.uv1_scale = Vector3(tex_scale, tex_scale, tex_scale)
		mat.albedo_color = _tint(color)
	else:
		mat.albedo_color = color
	if emission > 0.0:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = emission

	var mesh_inst := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_inst.mesh = mesh
	mesh_inst.material_override = mat

	if collide:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.transform = Transform3D(rot, pos)
		add_child(body)
		body.add_child(mesh_inst)
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
	else:
		mesh_inst.transform = Transform3D(rot, pos)
		add_child(mesh_inst)


func _tint(color: Color) -> Color:
	# The texture is a mid-grey (~0.42), so scaling keeps the map's own hue instead
	# of saturating to white.
	return Color(color.r * 2.2, color.g * 2.2, color.b * 2.2)
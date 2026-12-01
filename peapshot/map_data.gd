class_name MapData
extends RefCounted
## PeakShot arenas, 56 x 56 m. Every map has two spawns on opposite short sides,
## a centre route, two outer routes ("A" and "B"), cover at several distances and
## ramp-accessed high ground. Layouts are point-symmetric so neither side is favoured.
## Gaps are kept >= 4 m wide so the bot (ray steering, no navmesh) never gets pinned.
## Colours are the target surface colour (arena.gd scales them against a neutral grey texture).
## "site_a"/"site_b" are the bomb sites (Bomb mode). They sit in the spawn_b half: attackers
## always start at spawn_a, defenders at spawn_b.

static func list() -> Array[String]:
	return ["Bazaar", "Arena", "Yard", "Neon", "Towers"]


## Every layout below is authored at 56 x 56 m and then enlarged by SCALE so 5v5 fits.
## Long things (walls, platforms, containers: > 4 m) stretch; crates and pillars keep
## their size and just move outwards, ramps are rebuilt between their scaled ends.
const SCALE := 1.5


static func get_map(map_name: String) -> Dictionary:
	var m: Dictionary
	match map_name:
		"Yard":
			m = _yard()
		"Neon":
			m = _neon()
		"Towers":
			m = _towers()
		"Bazaar":
			return _bazaar()   # authored at full size, no enlarging / spawn shields
		_:
			m = _arena()
	return _enlarge(m, SCALE)


static func _sv(v: Vector3, s: float) -> Vector3:
	return Vector3(v.x * s, v.y, v.z * s)


static func _enlarge(m: Dictionary, s: float) -> Dictionary:
	m["bounds"] = float(m.get("bounds", 28.0)) * s
	for key: String in ["spawn_a", "spawn_b", "site_a", "site_b"]:
		if m.has(key):
			m[key] = _sv(m[key], s)
	var lights: Array = []
	for p: Vector3 in m.get("lights", []):
		lights.append(_sv(p, s))
	m["lights"] = lights
	for list_key: String in ["boxes", "details"]:
		var out: Array = []
		for b: Dictionary in m.get(list_key, []):
			out.append(_enlarge_box(b, s))
		m[list_key] = out
	# Spawn shields: no more AWM shots straight from one spawn into the other.
	var bnd: float = m["bounds"]
	var col: Color = m.get("wall_color", Color(0.4, 0.4, 0.4))
	var boxes: Array = m["boxes"]
	boxes.append(_block(-(bnd - 9.0), 0.0, 1.0, 3.2, 9.0, col))
	boxes.append(_block(bnd - 9.0, 0.0, 1.0, 3.2, 9.0, col))
	return m


static func _enlarge_box(b: Dictionary, s: float) -> Dictionary:
	if b.has("basis"):
		var basis: Basis = b["basis"]
		var size: Vector3 = b["size"]
		var center: Vector3 = b["pos"] + Vector3(0.0, 0.2, 0.0)
		var half := -basis.z * size.z * 0.5
		return _ramp(_sv(center - half, s), _sv(center + half, s), size.x, b["color"])
	var out := b.duplicate()
	out["pos"] = _sv(b["pos"], s)
	var sz: Vector3 = b["size"]
	out["size"] = Vector3(sz.x * s if sz.x > 4.0 else sz.x, sz.y, sz.z * s if sz.z > 4.0 else sz.z)
	return out


# --- Builders ---------------------------------------------------------------

static func _box(pos: Vector3, size: Vector3, color: Color, emission: float = 0.0) -> Dictionary:
	return {"pos": pos, "size": size, "color": color, "emission": emission}


## Decorative prop: drawn but with NO collision.
static func _deco(pos: Vector3, size: Vector3, color: Color, emission: float = 0.0) -> Dictionary:
	return {"pos": pos, "size": size, "color": color, "emission": emission, "deco": true}


## Solid block standing on the floor, given by its footprint centre.
static func _block(x: float, z: float, sx: float, h: float, sz: float, color: Color) -> Dictionary:
	return _box(Vector3(x, h * 0.5, z), Vector3(sx, h, sz), color)


## Wall running along X between x1..x2 at depth z.
static func _wall_x(x1: float, x2: float, z: float, h: float, color: Color, t: float = 1.0) -> Dictionary:
	return _block((x1 + x2) * 0.5, z, absf(x2 - x1), h, t, color)


## Wall running along Z between z1..z2 at lateral position x.
static func _wall_z(z1: float, z2: float, x: float, h: float, color: Color, t: float = 1.0) -> Dictionary:
	return _block(x, (z1 + z2) * 0.5, t, h, absf(z2 - z1), color)


## Walkable slope from a ground point `start` up to `top`.
static func _ramp(start: Vector3, top: Vector3, width: float, color: Color) -> Dictionary:
	var delta := top - start
	var length := delta.length()
	var dir := delta / length
	return {
		"pos": (start + top) * 0.5 - Vector3(0.0, 0.2, 0.0),
		"size": Vector3(width, 0.4, length),
		"color": color,
		"emission": 0.0,
		"basis": Basis.looking_at(dir, Vector3.UP),
	}


# --- Arena: desert three-route map (Dust-style) -----------------------------

static func _arena() -> Dictionary:
	var sand := Color(0.52, 0.44, 0.31)
	var stone := Color(0.47, 0.40, 0.33)
	var wood := Color(0.40, 0.28, 0.17)
	var plat := Color(0.46, 0.39, 0.30)
	var rust := Color(0.80, 0.45, 0.20)
	return {
		"name": "Arena",
		"site_a": Vector3(14.0, 2.0, 21.0),
		"site_b": Vector3(13.0, 0.0, -17.0),
		"description": "Desert: a mid with doors, and a long route to a raised A site and B site.",
		"bounds": 28.0,
		"wall_height": 7.0,
		"floor_color": Color(0.46, 0.42, 0.36),
		"wall_color": Color(0.47, 0.41, 0.33),
		"accent": rust,
		"spawn_a": Vector3(-25.0, 0.1, 0.0),
		"spawn_b": Vector3(25.0, 0.1, 0.0),
		"lights": [
			Vector3(-14.0, 5.0, 0.0), Vector3(14.0, 5.0, 0.0), Vector3(0.0, 5.0, 0.0),
			Vector3(-12.0, 5.0, -18.0), Vector3(12.0, 5.0, 18.0),
			Vector3(12.0, 5.0, -18.0), Vector3(-12.0, 5.0, 18.0),
		],
		"boxes": [
			# Mid is enclosed by long walls with a 5 m door at the centre of each.
			_wall_x(-16.0, -2.5, 9.0, 4.0, stone),
			_wall_x(2.5, 16.0, 9.0, 4.0, stone),
			_wall_x(-16.0, -2.5, -9.0, 4.0, stone),
			_wall_x(2.5, 16.0, -9.0, 4.0, stone),
			# Mid cover.
			_block(0.0, 0.0, 4.0, 1.3, 4.0, plat),
			_block(-8.0, 4.0, 2.0, 1.8, 2.0, wood),
			_block(8.0, -4.0, 2.0, 1.8, 2.0, wood),
			_block(-8.0, -4.0, 2.0, 1.8, 2.0, wood),
			_block(8.0, 4.0, 2.0, 1.8, 2.0, wood),
			# A route (north): raised site with ramp and crates.
			_block(14.0, 21.0, 10.0, 2.0, 8.0, plat),
			_ramp(Vector3(14.0, 0.0, 10.5), Vector3(14.0, 2.0, 17.0), 3.0, plat),
			_block(6.0, 14.0, 2.4, 2.0, 2.4, wood),
			_block(-6.0, 20.0, 3.0, 2.0, 2.4, wood),
			_block(-18.0, 15.0, 2.0, 1.6, 2.0, wood),
			_block(-20.0, 22.0, 3.0, 5.0, 3.0, stone),
			# B route (south), the mirror image.
			_block(-14.0, -21.0, 10.0, 2.0, 8.0, plat),
			_ramp(Vector3(-14.0, 0.0, -10.5), Vector3(-14.0, 2.0, -17.0), 3.0, plat),
			_block(-6.0, -14.0, 2.4, 2.0, 2.4, wood),
			_block(6.0, -20.0, 3.0, 2.0, 2.4, wood),
			_block(18.0, -15.0, 2.0, 1.6, 2.0, wood),
			_block(20.0, -22.0, 3.0, 5.0, 3.0, stone),
			# Spawn cover.
			_block(-21.0, 6.0, 1.8, 1.8, 1.8, wood),
			_block(-21.0, -6.0, 1.8, 1.8, 1.8, wood),
			_block(21.0, 6.0, 1.8, 1.8, 1.8, wood),
			_block(21.0, -6.0, 1.8, 1.8, 1.8, wood),
			# Low walls closing the far ends of the outer routes.
			_wall_x(-3.0, 3.0, 25.0, 1.5, sand, 0.6),
			_wall_x(-3.0, 3.0, -25.0, 1.5, sand, 0.6),
		],
		"details": [
			_deco(Vector3(14.0, 2.03, 21.0), Vector3(10.2, 0.06, 8.2), rust, 0.6),
			_deco(Vector3(-14.0, 2.03, -21.0), Vector3(10.2, 0.06, 8.2), rust, 0.6),
			_deco(Vector3(0.0, 1.32, 0.0), Vector3(4.1, 0.04, 4.1), rust, 0.5),
			_deco(Vector3(-20.0, 5.1, 22.0), Vector3(3.2, 0.2, 3.2), rust, 1.2),
			_deco(Vector3(20.0, 5.1, -22.0), Vector3(3.2, 0.2, 3.2), rust, 1.2),
		],
	}


# --- Yard: freight containers (Mirage-style) -------------------------------

static func _yard() -> Dictionary:
	var red := Color(0.52, 0.18, 0.14)
	var blue := Color(0.16, 0.30, 0.42)
	var yellow := Color(0.66, 0.50, 0.14)
	var concrete := Color(0.44, 0.43, 0.40)
	var fence := Color(0.38, 0.38, 0.36)
	var hazard := Color(0.95, 0.65, 0.15)
	return {
		"name": "Yard",
		"site_a": Vector3(15.0, 0.0, 19.0),
		"site_b": Vector3(14.0, 0.0, -11.0),
		"description": "Freight yard: container walls, a central block with ramps, and two climbable roofs.",
		"bounds": 28.0,
		"wall_height": 7.0,
		"floor_color": Color(0.41, 0.40, 0.37),
		"wall_color": Color(0.43, 0.41, 0.37),
		"accent": hazard,
		"spawn_a": Vector3(-25.0, 0.1, 0.0),
		"spawn_b": Vector3(25.0, 0.1, 0.0),
		"lights": [
			Vector3(0.0, 6.0, 0.0), Vector3(-14.0, 6.0, 14.0), Vector3(14.0, 6.0, -14.0),
			Vector3(-14.0, 6.0, -14.0), Vector3(14.0, 6.0, 14.0), Vector3(-22.0, 6.0, 0.0), Vector3(22.0, 6.0, 0.0),
		],
		"boxes": [
			# Container walls at x = +-8 with a 16 m opening to the mid.
			_block(-8.0, 14.0, 2.4, 2.6, 12.0, red),
			_block(-8.0, -14.0, 2.4, 2.6, 12.0, blue),
			_block(8.0, 14.0, 2.4, 2.6, 12.0, yellow),
			_block(8.0, -14.0, 2.4, 2.6, 12.0, red),
			# Central block with ramps from north and south.
			_block(0.0, 0.0, 10.0, 3.0, 6.0, concrete),
			_ramp(Vector3(0.0, 0.0, -12.0), Vector3(0.0, 3.0, -3.0), 3.0, concrete),
			_ramp(Vector3(0.0, 0.0, 12.0), Vector3(0.0, 3.0, 3.0), 3.0, concrete),
			# Mid cover.
			_block(-4.0, 9.0, 2.0, 1.6, 2.0, yellow),
			_block(4.0, -9.0, 2.0, 1.6, 2.0, yellow),
			# Roof containers reached by ramps from the spawn sides.
			_block(-14.0, -12.0, 8.0, 2.6, 2.4, blue),
			_ramp(Vector3(-25.0, 0.0, -12.0), Vector3(-18.0, 2.6, -12.0), 2.4, concrete),
			_block(14.0, 12.0, 8.0, 2.6, 2.4, yellow),
			_ramp(Vector3(25.0, 0.0, 12.0), Vector3(18.0, 2.6, 12.0), 2.4, concrete),
			# Lane covers between spawn and the walls.
			_block(-16.0, 5.0, 2.0, 1.8, 2.0, red),
			_block(16.0, -5.0, 2.0, 1.8, 2.0, red),
			_block(-17.0, 17.0, 3.0, 2.2, 2.4, yellow),
			_block(17.0, -17.0, 3.0, 2.2, 2.4, yellow),
			# Spawn crates.
			_block(-21.0, 6.0, 1.6, 1.6, 1.6, yellow),
			_block(-21.0, -6.0, 1.6, 1.6, 1.6, red),
			_block(21.0, 6.0, 1.6, 1.6, 1.6, red),
			_block(21.0, -6.0, 1.6, 1.6, 1.6, yellow),
			# Fences across the open ends.
			_wall_x(-5.0, 5.0, 25.0, 1.6, fence, 0.35),
			_wall_x(-5.0, 5.0, -25.0, 1.6, fence, 0.35),
		],
		"details": [
			_deco(Vector3(0.0, 3.04, 0.0), Vector3(10.1, 0.05, 6.1), hazard, 0.8),
			_deco(Vector3(-14.0, 2.64, -12.0), Vector3(8.1, 0.05, 2.5), hazard, 0.8),
			_deco(Vector3(14.0, 2.64, 12.0), Vector3(8.1, 0.05, 2.5), hazard, 0.8),
			_deco(Vector3(-4.0, 0.16, -20.0), Vector3(1.4, 0.32, 1.1), Color(0.40, 0.30, 0.18)),
			_deco(Vector3(4.0, 0.16, 20.0), Vector3(1.4, 0.32, 1.1), Color(0.40, 0.30, 0.18)),
		],
	}


# --- Neon: stage and raised wings ------------------------------------------

static func _neon() -> Dictionary:
	var plat := Color(0.28, 0.30, 0.38)
	var wall := Color(0.30, 0.32, 0.40)
	var glow := Color(0.20, 0.90, 0.95)
	var pink := Color(1.0, 0.25, 0.60)
	return {
		"name": "Neon",
		"site_a": Vector3(12.0, 0.0, 19.0),
		"site_b": Vector3(12.0, 0.0, -19.0),
		"description": "Night club: a wide stage in the centre, two raised wings and walled approaches.",
		"bounds": 28.0,
		"wall_height": 9.0,
		"floor_color": Color(0.25, 0.26, 0.33),
		"wall_color": Color(0.27, 0.28, 0.37),
		"accent": glow,
		"spawn_a": Vector3(-25.0, 0.1, 0.0),
		"spawn_b": Vector3(25.0, 0.1, 0.0),
		"lights": [
			Vector3(0.0, 7.0, 0.0), Vector3(-14.0, 7.0, -14.0), Vector3(14.0, 7.0, 14.0),
			Vector3(-14.0, 7.0, 14.0), Vector3(14.0, 7.0, -14.0), Vector3(-22.0, 7.0, 0.0), Vector3(22.0, 7.0, 0.0),
		],
		"boxes": [
			# Central stage (1 m) with ramps from north and south.
			_block(0.0, 0.0, 12.0, 1.0, 12.0, plat),
			_ramp(Vector3(0.0, 0.0, -16.0), Vector3(0.0, 1.0, -6.5), 4.0, plat),
			_ramp(Vector3(0.0, 0.0, 16.0), Vector3(0.0, 1.0, 6.5), 4.0, plat),
			# Walls channel the stage ramps.
			_wall_x(-16.0, -4.0, -12.0, 3.0, wall),
			_wall_x(4.0, 16.0, -12.0, 3.0, wall),
			_wall_x(-16.0, -4.0, 12.0, 3.0, wall),
			_wall_x(4.0, 16.0, 12.0, 3.0, wall),
			# Raised wings (2.5 m) with ramps from the stage.
			_block(-17.0, 0.0, 6.0, 2.5, 10.0, plat),
			_ramp(Vector3(-9.0, 0.0, 0.0), Vector3(-14.0, 2.5, 0.0), 3.0, plat),
			_block(17.0, 0.0, 6.0, 2.5, 10.0, plat),
			_ramp(Vector3(9.0, 0.0, 0.0), Vector3(14.0, 2.5, 0.0), 3.0, plat),
			# Corner pillars and spawn-side crates.
			_block(-20.0, 18.0, 2.4, 3.0, 2.4, wall),
			_block(20.0, -18.0, 2.4, 3.0, 2.4, wall),
			_block(-20.0, -18.0, 2.4, 3.0, 2.4, wall),
			_block(20.0, 18.0, 2.4, 3.0, 2.4, wall),
			_block(-22.0, 7.0, 1.8, 1.8, 1.8, plat),
			_block(-22.0, -7.0, 1.8, 1.8, 1.8, plat),
			_block(22.0, 7.0, 1.8, 1.8, 1.8, plat),
			_block(22.0, -7.0, 1.8, 1.8, 1.8, plat),
			# Neon tubes by the spawns.
			_box(Vector3(-27.0, 4.5, 10.0), Vector3(0.5, 9.0, 0.5), pink, 2.0),
			_box(Vector3(-27.0, 4.5, -10.0), Vector3(0.5, 9.0, 0.5), pink, 2.0),
			_box(Vector3(27.0, 4.5, 10.0), Vector3(0.5, 9.0, 0.5), glow, 2.0),
			_box(Vector3(27.0, 4.5, -10.0), Vector3(0.5, 9.0, 0.5), glow, 2.0),
		],
		"details": [
			_deco(Vector3(0.0, 1.04, -6.1), Vector3(12.2, 0.06, 0.16), pink, 1.6),
			_deco(Vector3(0.0, 1.04, 6.1), Vector3(12.2, 0.06, 0.16), pink, 1.6),
			_deco(Vector3(-6.1, 1.04, 0.0), Vector3(0.16, 0.06, 12.2), pink, 1.6),
			_deco(Vector3(6.1, 1.04, 0.0), Vector3(0.16, 0.06, 12.2), pink, 1.6),
			_deco(Vector3(-17.0, 2.54, -4.6), Vector3(6.2, 0.06, 0.16), glow, 1.6),
			_deco(Vector3(-17.0, 2.54, 4.6), Vector3(6.2, 0.06, 0.16), glow, 1.6),
			_deco(Vector3(17.0, 2.54, -4.6), Vector3(6.2, 0.06, 0.16), glow, 1.6),
			_deco(Vector3(17.0, 2.54, 4.6), Vector3(6.2, 0.06, 0.16), glow, 1.6),
		],
	}


# --- Towers: sniper tower and side decks -----------------------------------

static func _towers() -> Dictionary:
	var tower := Color(0.43, 0.41, 0.38)
	var tower2 := Color(0.37, 0.36, 0.35)
	var wall := Color(0.41, 0.39, 0.35)
	var sky := Color(0.55, 0.80, 1.0)
	return {
		"name": "Towers",
		"site_a": Vector3(14.0, 0.0, 17.0),
		"site_b": Vector3(14.0, 0.0, -17.0),
		"description": "Vertical duel: a 6 m sniper tower with long ramps, side decks and cover below.",
		"bounds": 28.0,
		"wall_height": 11.0,
		"floor_color": Color(0.37, 0.37, 0.36),
		"wall_color": Color(0.41, 0.40, 0.38),
		"accent": sky,
		"spawn_a": Vector3(-25.0, 0.1, 0.0),
		"spawn_b": Vector3(25.0, 0.1, 0.0),
		"lights": [
			Vector3(0.0, 9.0, 0.0), Vector3(-15.0, 7.0, 0.0), Vector3(15.0, 7.0, 0.0),
			Vector3(-14.0, 7.0, -16.0), Vector3(14.0, 7.0, 16.0), Vector3(-14.0, 7.0, 16.0), Vector3(14.0, 7.0, -16.0),
		],
		"boxes": [
			# Central sniper tower with ramps from north and south.
			_block(0.0, 0.0, 8.0, 6.0, 8.0, tower),
			_ramp(Vector3(0.0, 0.0, -21.0), Vector3(0.0, 6.0, -4.0), 3.5, tower2),
			_ramp(Vector3(0.0, 0.0, 21.0), Vector3(0.0, 6.0, 4.0), 3.5, tower2),
			# Side decks (2.5 m) with ramps from the tower side.
			_block(-15.0, 0.0, 6.0, 2.5, 10.0, tower2),
			_ramp(Vector3(-8.0, 0.0, 0.0), Vector3(-12.0, 2.5, 0.0), 3.0, tower2),
			_block(15.0, 0.0, 6.0, 2.5, 10.0, tower2),
			_ramp(Vector3(8.0, 0.0, 0.0), Vector3(12.0, 2.5, 0.0), 3.0, tower2),
			# Corner pillars.
			_block(-20.0, -20.0, 3.0, 6.0, 3.0, tower2),
			_block(20.0, 20.0, 3.0, 6.0, 3.0, tower2),
			_block(-20.0, 20.0, 3.0, 4.0, 3.0, tower2),
			_block(20.0, -20.0, 3.0, 4.0, 3.0, tower2),
			# Ground cover between the structures.
			_wall_x(-12.0, -6.0, 10.0, 1.6, wall, 0.8),
			_wall_x(6.0, 12.0, -10.0, 1.6, wall, 0.8),
			_wall_x(-12.0, -6.0, -10.0, 1.6, wall, 0.8),
			_wall_x(6.0, 12.0, 10.0, 1.6, wall, 0.8),
			_block(-21.0, 7.0, 1.8, 1.8, 1.8, wall),
			_block(-21.0, -7.0, 1.8, 1.8, 1.8, wall),
			_block(21.0, 7.0, 1.8, 1.8, 1.8, wall),
			_block(21.0, -7.0, 1.8, 1.8, 1.8, wall),
		],
		"details": [
			_deco(Vector3(0.0, 6.02, 0.0), Vector3(8.2, 0.06, 8.2), sky, 1.0),
			_deco(Vector3(-15.0, 2.52, 0.0), Vector3(6.2, 0.06, 10.2), sky, 1.0),
			_deco(Vector3(15.0, 2.52, 0.0), Vector3(6.2, 0.06, 10.2), sky, 1.0),
			_deco(Vector3(0.0, 7.0, 0.0), Vector3(0.3, 2.0, 0.3), Color(0.5, 0.5, 0.55)),
			_deco(Vector3(0.0, 8.1, 0.0), Vector3(0.5, 0.5, 0.5), Color(1.0, 0.3, 0.25), 2.5),
		],
	}


# --- Bazaar: old clay town with lanes and chokepoints (tactical 5v5 map) -------
## Authored as a 20 x 20 grid of 4 m cells (80 x 80 m). Row 0 is the north edge
## (z = +40), column 0 the west edge (x = -40). Attackers start west (T), defenders
## east (C). Three routes: long A (north, through double doors), mid (with doors
## into the defender side, and branches to short A and to B), and the B tunnels (south).
##   #  building          .  street         T / C  spawns
##   a / b  bomb site     x  small crate     X      big crate stack
##   D  door frame in a corridor running along x (thin walls: rifles shoot through)
##   w  wooden plank wall (cover you can wallbang)
const BAZAAR_GRID: Array[String] = [
	"####################",
	"##....D.....aaaaa###",
	"##.##.D.#...aXaxa###",
	"##.#######..aaaaa###",
	"##.#######.#awaaa###",
	"##.#######.####.####",
	"##.#######.####.####",
	"#TTT######.####.CCC#",
	"#TTT...x.....D..CCC#",
	"#TTT.........D..CCC#",
	"#TTT######.####.CCC#",
	"#TTT######.####.CCC#",
	"##.#######.####.####",
	"##.#######x####.####",
	"##.#######.#bbbbb###",
	"##.#######..bXbbb###",
	"##.##.D.#...bxbwb###",
	"##....D.....bbbbb###",
	"####################",
	"####################",
]
const CELL := 4.0


static func _cell_center(r: int, c: int) -> Vector3:
	return Vector3(-40.0 + CELL * c + CELL * 0.5, 0.0, 40.0 - CELL * r - CELL * 0.5)


static func _bazaar() -> Dictionary:
	var clay := Color(0.62, 0.47, 0.33)
	var clay2 := Color(0.55, 0.40, 0.28)
	var plaster := Color(0.70, 0.62, 0.50)
	var wood := Color(0.42, 0.29, 0.17)
	var tile := Color(0.15, 0.45, 0.62)   # blue glazed tiles, the town's accent
	var boxes: Array = []
	var details: Array = []
	var grid := BAZAAR_GRID
	for r in grid.size():
		var row: String = grid[r]
		var c := 0
		while c < row.length():
			var ch := row[c]
			if ch == "#":
				# Merge a run of buildings into one block; heights vary per block.
				var start := c
				while c < row.length() and row[c] == "#":
					c += 1
				var a := _cell_center(r, start)
				var b := _cell_center(r, c - 1)
				var h := 6.0 + float((r * 7 + start * 13) % 4)
				var col := clay if (r + start) % 2 == 0 else clay2
				boxes.append(_block((a.x + b.x) * 0.5, a.z, (c - start) * CELL, h, CELL, col))
				# Roof parapet trim in plaster, and a tile band on taller blocks.
				details.append(_deco(Vector3((a.x + b.x) * 0.5, h + 0.15, a.z), Vector3((c - start) * CELL + 0.2, 0.3, CELL + 0.2), plaster))
				if h >= 8.0:
					details.append(_deco(Vector3((a.x + b.x) * 0.5, h - 1.2, a.z), Vector3((c - start) * CELL + 0.06, 0.35, CELL + 0.06), tile, 0.4))
				continue
			var p := _cell_center(r, c)
			match ch:
				"x":
					boxes.append(_block(p.x, p.z, 1.6, 1.3, 1.6, wood))
				"X":
					boxes.append(_block(p.x - 0.2, p.z + 0.1, 2.4, 1.3, 2.4, wood))
					boxes.append(_box(Vector3(p.x + 0.1, 1.3 + 0.55, p.z - 0.1), Vector3(1.6, 1.1, 1.6), wood.darkened(0.15)))
				"w":
					boxes.append(_block(p.x, p.z, 3.2, 2.1, 0.25, wood.lightened(0.1)))
				"D":
					# Door frame across a corridor that runs along x: posts at the cell's
					# north/south edges, a 2.4 m opening, and a lintel overhead.
					var post := (CELL - 2.4) * 0.5
					boxes.append(_box(Vector3(p.x, 1.75, p.z + 1.2 + post * 0.5), Vector3(0.3, 3.5, post), plaster))
					boxes.append(_box(Vector3(p.x, 1.75, p.z - 1.2 - post * 0.5), Vector3(0.3, 3.5, post), plaster))
					boxes.append(_box(Vector3(p.x, 3.1, p.z), Vector3(0.3, 0.8, 2.4), wood))
					details.append(_deco(Vector3(p.x, 3.55, p.z), Vector3(0.5, 0.12, CELL), tile, 0.5))
				"a", "b":
					details.append(_deco(Vector3(p.x, 0.015, p.z), Vector3(CELL, 0.03, CELL), Color(0.75, 0.55, 0.30) if ch == "a" else Color(0.55, 0.45, 0.35)))
			c += 1

	var site_a := Vector3(18.0, 0.0, 28.0)
	var site_b := Vector3(18.0, 0.0, -24.0)
	# Painted site rings.
	details.append(_deco(site_a + Vector3(0.0, 0.035, 0.0), Vector3(9.0, 0.02, 0.25), tile, 1.2))
	details.append(_deco(site_b + Vector3(0.0, 0.035, 0.0), Vector3(9.0, 0.02, 0.25), tile, 1.2))
	# Market awnings over the streets (no collision) and hanging lamps.
	for awn: Vector3 in [Vector3(-22.0, 4.2, 34.0), Vector3(-2.0, 4.2, 4.0), Vector3(-30.0, 4.2, -20.0), Vector3(2.0, 4.2, -30.0)]:
		details.append(_deco(awn, Vector3(5.0, 0.12, 3.6), Color(0.62, 0.20, 0.16)))

	return {
		"name": "Bazaar",
		"description": "Old clay town: long A through doors, mid doors, B tunnels. Pick your lane.",
		"bounds": 40.0,
		"wall_height": 9.0,
		"floor_color": Color(0.58, 0.50, 0.40),
		"wall_color": clay2,
		"accent": Color(1.0, 0.68, 0.38),
		"spawn_a": Vector3(-30.0, 0.1, 0.0),
		"spawn_b": Vector3(30.0, 0.1, 0.0),
		"site_a": site_a,
		"site_b": site_b,
		"mid": Vector3(0.0, 0.0, 4.0),
		# Where defenders set up (A, B, mid doors, second A, second B).
		"defend_spots": [
			Vector3(20.0, 0.0, 25.0), Vector3(18.0, 0.0, -24.0), Vector3(22.0, 0.0, 4.0),
			Vector3(24.0, 0.0, 32.0), Vector3(24.0, 0.0, -28.0),
		],
		# Ways the attackers walk to each site (they split between them).
		"routes": {
			"A": [[Vector3(-30.0, 0.0, 34.0), Vector3(-2.0, 0.0, 34.0)], [Vector3(-6.0, 0.0, 4.0), Vector3(2.0, 0.0, 16.0)]],
			"B": [[Vector3(-30.0, 0.0, -30.0), Vector3(-2.0, 0.0, -30.0)], [Vector3(-6.0, 0.0, 4.0), Vector3(2.0, 0.0, -10.0)]],
		},
		"lights": [
			Vector3(-30.0, 5.0, 0.0), Vector3(30.0, 5.0, 0.0), Vector3(0.0, 5.0, 4.0),
			Vector3(-20.0, 5.0, 34.0), Vector3(18.0, 5.0, 28.0), Vector3(-20.0, 5.0, -30.0),
			Vector3(18.0, 5.0, -24.0), Vector3(2.0, 5.0, 18.0), Vector3(2.0, 5.0, -14.0),
		],
		"boxes": boxes,
		"details": details,
	}

class_name MapData
extends RefCounted
## PeakShot maps: big (120 x 120 m) tactical 5v5 maps in the CS mould. Each is drawn
## as a 30 x 30 grid of 4 m cells (see _grid_map for the legend): attackers spawn
## west (T), defenders east (C), two bomb sites, three lanes, and the defenders
## always reach the sites well before the attackers. Colours are surface colours
## (arena.gd scales them against a neutral grey texture).


static func list() -> Array[String]:
	return ["Bazaar", "Harbor", "Outpost"]


static func get_map(map_name: String) -> Dictionary:
	match map_name:
		"Harbor":
			return _harbor()
		"Outpost":
			return _outpost()
		"Range":
			return _range()
		_:
			return _bazaar()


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


# --- Grid maps -------------------------------------------------------------------
## Legend (one character per 4 m cell; row 0 = north edge, column 0 = west edge):
##   #  building (merged per row run; heights vary)      .  street / open ground
##   T  attacker spawn    C  defender spawn              a / b  bomb site floor
##   x  crate (1.3 m, crouch cover)    X  stacked crates (2.4 m)
##   K  shipping container (6 m long)  D  door frame across an east-west corridor
##   w / v  wooden plank wall along x / along z (rifles shoot through it)
const CELL := 4.0
const PLATFORM_H := 2.2

const GRID_BAZAAR: Array[String] = [
	"##############################",
	"##############################",
	"##.........D.......aaaaaaaa###",
	"##.....x...D.......aaaaaaXa###",
	"##.........D.......aaaXaaaa###",
	"##..###############axaaaaaa###",
	"##..###############aaaawaxa###",
	"##..###############aaaaaXaa###",
	"##..###########....aaxaaaaa###",
	"##..###########....aaaaaaaa###",
	"##..###########..########..###",
	"##..####....###..########..###",
	"#TTTTT...x..###..########CCCC#",
	"#TTTTT......###..########CCCC#",
	"#TTTTT##....##########...CCCC#",
	"#TTTTT##.............D...CCCC#",
	"#TTTTT##......x......D.x.CCCC#",
	"#TTTTT###..###########..#CCCC#",
	"##..#####..###########..#..###",
	"##..#####..###########..#..###",
	"##..#####..########bbbbbbbb###",
	"##..#####..##..####bbbbbxbb###",
	"##..#####..##..####bbXbbbbb###",
	"##..#####..##......bbbbvbbb###",
	"##..#####..........bbbxbbbb###",
	"##......D..........bbbbbXbb###",
	"##...x..D......####bXbbbbbb###",
	"##......D......####bbbbbbbb###",
	"##############################",
	"##############################",
]
const GRID_HARBOR: Array[String] = [
	"##############################",
	"##############################",
	"##############################",
	"##............aaaaaaaaxa######",
	"##......x.....aaKaaaaaaa######",
	"##............aaaaaaaKaa######",
	"##...#########aaaXaaaaaa######",
	"##...#########aaaaaKaaaa######",
	"##...#########aKaaaaaaaa######",
	"##...#######..aaaaaaaaaa######",
	"##...######...########...#####",
	"##...######..#########.x.#####",
	"##...######..#########...CCCC#",
	"#TTTTT#####..###########CCCCC#",
	"#TTTTT...x.....#########CCCCC#",
	"#TTTTT.........#########CCCCC#",
	"#TTTTT###..##..#########CCCCC#",
	"#TTTTT###..##...x..D......####",
	"##...####..##......D......####",
	"##...####..#############..####",
	"##...####..#############..####",
	"##...####........bbbbbbbbb####",
	"##...####....v...bbXbbbbbb####",
	"##...############bbbbbbXbb####",
	"##...############bbbxbbbbb####",
	"##..........D....bbbbbXbbb####",
	"##.....x....D....bxbbbbbbb####",
	"##..........D....bbbbbbbbb####",
	"##############################",
	"##############################",
]


const GRID_OUTPOST: Array[String] = [
	"##############################",
	"##############################",
	"##############################",
	"##........D...x...EHHHHHHH####",
	"##....x...D.......EHHHHHHH####",
	"##..###############HHHHHxH####",
	"##..###############HHxHHHH####",
	"##..###############HHHXHHH####",
	"##..#############HHHHHHHHH####",
	"##..#############H######NN####",
	"##..#############H######...###",
	"##..####..#######H######...###",
	"#TTTTT..x.#######H#######CCCC#",
	"#TTTTT....EHHHHHHH#######CCCC#",
	"#TTTTT##.............#...CCCC#",
	"#TTTTT##.....x.......D...CCCC#",
	"#TTTTT##.............D.x.CCCC#",
	"#TTTTT#########..########CCCC#",
	"##..###########..########..###",
	"##..###########..########..###",
	"##..###########..########..###",
	"##..###########...bbbbbbxb####",
	"##..#############.bbXbbbbb####",
	"##..##############bbbbSbbb####",
	"##..##############bbbbHHbb####",
	"##.......D........bbbbHHbb####",
	"##....x..D........bXbxbbbb####",
	"##.......D........bbbbbbXb####",
	"##############################",
	"##############################",
]


static func _cc(rows: int, r: int, c: int) -> Vector3:
	var half := rows * CELL * 0.5
	return Vector3(-half + CELL * c + CELL * 0.5, 0.0, half - CELL * r - CELL * 0.5)


## Turns a grid into map data: boxes with collision, decoration, lights.
static func _grid_map(grid: Array[String], th: Dictionary) -> Dictionary:
	var boxes: Array = []
	var details: Array = []
	var lights: Array = []
	var walls: Array = th["walls"]
	var wood: Color = th["wood"]
	var tile: Color = th["tile"]
	var trim: Color = th["trim"]
	var conts: Array = th.get("containers", [wood])
	var props: Array = []
	var rows := grid.size()
	for r in rows:
		var row: String = grid[r]
		var c := 0
		while c < row.length():
			var ch := row[c]
			if ch == "#":
				var start := c
				while c < row.length() and row[c] == "#":
					c += 1
				var a := _cc(rows, r, start)
				var b := _cc(rows, r, c - 1)
				var w := (c - start) * CELL
				var h := 7.0 + float((r * 7 + start * 13) % 5)
				var col: Color = walls[(r * 3 + start) % walls.size()]
				var bld := _block((a.x + b.x) * 0.5, a.z, w, h, CELL, col)
				bld["mat"] = "wall"
				boxes.append(bld)
				details.append(_deco(Vector3((a.x + b.x) * 0.5, h + 0.15, a.z), Vector3(w + 0.2, 0.3, CELL + 0.2), trim))
				if h >= 9.0:
					details.append(_deco(Vector3((a.x + b.x) * 0.5, h - 1.3, a.z), Vector3(w + 0.06, 0.35, CELL + 0.06), tile, 0.4))
				continue
			var p := _cc(rows, r, c)
			match ch:
				"H":
					# Raised deck: walk on top (2.2 m), reach it by the ramps.
					var deck := _block(p.x, p.z, CELL, PLATFORM_H, CELL, th.get("platform", walls[0]))
					deck["mat"] = "metal"
					boxes.append(deck)
				"N", "S", "E", "W":
					# Ramp rising toward that side (north = +z, east = +x), up to the deck height.
					var dir: Vector3 = {"N": Vector3(0, 0, 1), "S": Vector3(0, 0, -1), "E": Vector3(1, 0, 0), "W": Vector3(-1, 0, 0)}[ch]
					var ramp := _ramp(p - dir * CELL * 0.5, p + dir * CELL * 0.5 + Vector3.UP * PLATFORM_H, CELL, th.get("platform", walls[0]))
					ramp["mat"] = "metal"
					boxes.append(ramp)
				"x":
					props.append(_prop("crate", p, float((r + c) % 4) * 0.2, Vector3(1.6, 1.4, 1.6)))
				"X":
					props.append(_prop("crate", p + Vector3(-0.2, 0.0, 0.1), 0.0, Vector3(2.4, 1.4, 2.4)))
					props.append(_prop("crate", p + Vector3(0.1, 1.4, -0.1), 0.35, Vector3(1.6, 1.1, 1.6)))
				"K":
					var cont := _block(p.x, p.z, 6.0, 2.6, 2.4, conts[(r + c) % conts.size()])
					cont["mat"] = "metal"
					boxes.append(cont)
					details.append(_deco(Vector3(p.x, 1.3, p.z), Vector3(6.06, 0.08, 2.46), Color(0.1, 0.1, 0.1)))
				"w":
					var ww := _block(p.x, p.z, 3.2, 2.1, 0.25, wood.lightened(0.1))
					ww["mat"] = "wood"
					boxes.append(ww)
				"v":
					var wv := _block(p.x, p.z, 0.25, 2.1, 3.2, wood.lightened(0.1))
					wv["mat"] = "wood"
					boxes.append(wv)
				"D":
					var post := (CELL - 2.4) * 0.5
					boxes.append(_box(Vector3(p.x, 1.75, p.z + 1.2 + post * 0.5), Vector3(0.3, 3.5, post), trim))
					boxes.append(_box(Vector3(p.x, 1.75, p.z - 1.2 - post * 0.5), Vector3(0.3, 3.5, post), trim))
					boxes.append(_box(Vector3(p.x, 3.1, p.z), Vector3(0.3, 0.8, 2.4), wood))
					details.append(_deco(Vector3(p.x, 3.55, p.z), Vector3(0.5, 0.12, CELL), tile, 0.5))
				"a", "b":
					var site := _deco(Vector3(p.x, 0.015, p.z), Vector3(CELL, 0.03, CELL), th["site_a"] if ch == "a" else th["site_b"])
					site["mat"] = "floor"
					details.append(site)
			# Clutter against walls: barrels, sandbags, tyres, boxes... Lanes stay >= 2.5 m wide.
			if (ch == "." or ch == "a" or ch == "b") and (r * 31 + c * 17) % 7 == 0:
				var wall_dir := _wall_side(grid, r, c)
				if wall_dir != Vector3.ZERO and not _near_ramp(grid, r, c):
					var kinds := ["barrel", "sandbags", "tires", "boxes", "gas_tank", "barrel", "pallet", "planks"]
					var kind: String = kinds[(r * 13 + c * 7) % kinds.size()]
					var yaw := 0.0 if absf(wall_dir.z) > 0.5 else PI * 0.5
					var spec: Array = PROP_SPECS[kind]
					var depth: float = spec[1].z
					props.append(_prop(kind, p + wall_dir * (CELL * 0.5 - depth * 0.5 - 0.15), yaw, spec[1]))
			# A lamp over every few open cells, so lanes are lit but not flat.
			if ch != "#" and (r * 5 + c * 3) % 23 == 0:
				lights.append(Vector3(p.x, 5.0, p.z))
			c += 1
	return {
		"bounds": rows * CELL * 0.5,
		"wall_height": 12.0,
		"floor_color": th["floor"],
		"wall_color": walls[0],
		"accent": th["accent"],
		"lights": lights,
		"boxes": boxes,
		"details": details,
		"props": props,
		"textures": th.get("textures", {}),
		"sun": th.get("sun", Color(1.0, 0.93, 0.8)),
		"sky": th.get("sky", Color(0.28, 0.48, 0.78)),
	}


## Model file + footprint (size used for collision; ZERO = walk-over decoration).
const PROP_SPECS := {
	"crate": ["res://assets/models/crate.glb", Vector3(0.82, 0.82, 0.82)],
	"barrel": ["res://assets/models/barrel.glb", Vector3(1.0, 1.3, 1.0)],
	"sandbags": ["res://assets/models/sandbags.glb", Vector3(2.8, 1.05, 0.7)],
	"tires": ["res://assets/models/tires.glb", Vector3(1.4, 0.95, 1.0)],
	"boxes": ["res://assets/models/boxes.glb", Vector3(1.3, 1.6, 0.9)],
	"gas_tank": ["res://assets/models/gas_tank.glb", Vector3(1.0, 1.35, 1.0)],
	"pallet": ["res://assets/models/pallet.glb", Vector3(1.6, 0.2, 1.4)],
	"planks": ["res://assets/models/planks.glb", Vector3(0.7, 0.15, 1.7)],
}
## Native size of each model (from its bounding box) so it can be scaled to `size`.
const PROP_NATIVE := {
	"crate": Vector3(0.82, 0.82, 0.82), "barrel": Vector3(1.04, 1.35, 1.03),
	"sandbags": Vector3(3.16, 1.19, 0.78), "tires": Vector3(1.76, 1.09, 1.14),
	"boxes": Vector3(1.42, 1.75, 0.99), "gas_tank": Vector3(1.0, 1.39, 1.0),
	"pallet": Vector3(1.7, 0.19, 1.46), "planks": Vector3(0.72, 0.12, 1.73),
}


## A placed model: scaled so its footprint is `size`, solid unless it is flat clutter.
static func _prop(kind: String, pos: Vector3, yaw: float, size: Vector3) -> Dictionary:
	var native: Vector3 = PROP_NATIVE[kind]
	return {
		"scene": PROP_SPECS[kind][0],
		"pos": Vector3(pos.x, pos.y, pos.z),
		"yaw": yaw,
		"scale": Vector3(size.x / native.x, size.y / native.y, size.z / native.z),
		"box": size if size.y > 0.4 else Vector3.ZERO,
	}


## True if a ramp or a deck touches cell (r, c): keep those approaches clear.
static func _near_ramp(grid: Array[String], r: int, c: int) -> bool:
	for d: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var rr := r + d.x
		var cc := c + d.y
		if rr >= 0 and rr < grid.size() and cc >= 0 and cc < grid[rr].length() and "HNSEW".contains(grid[rr][cc]):
			return true
	return false


## Direction (unit, flat) of a building next to cell (r, c), or ZERO if none.
static func _wall_side(grid: Array[String], r: int, c: int) -> Vector3:
	for d: Array in [[-1, 0, Vector3(0, 0, 1)], [1, 0, Vector3(0, 0, -1)], [0, -1, Vector3(-1, 0, 0)], [0, 1, Vector3(1, 0, 0)]]:
		var rr: int = r + int(d[0])
		var cc: int = c + int(d[1])
		if rr >= 0 and rr < grid.size() and cc >= 0 and cc < grid[rr].length() and grid[rr][cc] == "#":
			return d[2]
	return Vector3.ZERO

static func _bazaar() -> Dictionary:
	var m := _grid_map(GRID_BAZAAR, {
		"walls": [Color(0.62, 0.47, 0.33), Color(0.55, 0.40, 0.28), Color(0.66, 0.52, 0.38)],
		"trim": Color(0.70, 0.62, 0.50), "tile": Color(0.15, 0.45, 0.62), "wood": Color(0.42, 0.29, 0.17),
		"floor": Color(0.58, 0.50, 0.40), "accent": Color(1.0, 0.68, 0.38), "site_a": Color(0.75, 0.55, 0.30),
		"textures": {"wall": "Plaster001", "floor": "PavingStones130", "wood": "Wood099", "metal": "CorrugatedSteel005"},
		"sun": Color(1.0, 0.90, 0.74), "sky": Color(0.30, 0.52, 0.85),
		"site_b": Color(0.55, 0.45, 0.35), "containers": [Color(0.55, 0.25, 0.18)], "awning": Color(0.62, 0.20, 0.16),
	})
	m["name"] = "Bazaar"
	m["description"] = "Old clay town. Long A through double doors, catwalk from mid, B tunnels. CT reaches sites first."
	m["spawn_a"] = Vector3(-46.0, 0.1, 0.0)
	m["spawn_b"] = Vector3(48.0, 0.1, 0.0)
	m["site_a"] = Vector3(26.0, 0.0, 34.0)
	m["site_b"] = Vector3(26.0, 0.0, -34.0)
	m["mid"] = Vector3(6.0, 0.0, -2.0)
	m["defend_spots"] = [Vector3(26.0, 0.0, 34.0), Vector3(26.0, 0.0, -34.0), Vector3(34.0, 0.0, -2.0), Vector3(38.0, 0.0, 46.0), Vector3(34.0, 0.0, -46.0)]
	m["routes"] = {
		"A": [[Vector3(-46.0, 0.0, 46.0), Vector3(2.0, 0.0, 46.0)], [Vector3(-46.0, 0.0, 46.0), Vector3(2.0, 0.0, 46.0)], [Vector3(-18.0, 0.0, 10.0), Vector3(2.0, 0.0, -2.0), Vector3(6.0, 0.0, 22.0)]],
		"B": [[Vector3(-46.0, 0.0, -42.0), Vector3(-2.0, 0.0, -42.0)], [Vector3(-46.0, 0.0, -42.0), Vector3(-2.0, 0.0, -42.0)], [Vector3(-18.0, 0.0, 10.0), Vector3(-18.0, 0.0, -22.0), Vector3(-10.0, 0.0, -38.0)]],
	}
	return m

static func _harbor() -> Dictionary:
	var m := _grid_map(GRID_HARBOR, {
		"walls": [Color(0.42, 0.44, 0.47), Color(0.36, 0.38, 0.41), Color(0.48, 0.45, 0.40)],
		"trim": Color(0.62, 0.62, 0.60), "tile": Color(0.90, 0.62, 0.12), "wood": Color(0.40, 0.30, 0.20),
		"floor": Color(0.40, 0.41, 0.42), "accent": Color(0.75, 0.85, 1.0), "site_a": Color(0.55, 0.52, 0.30),
		"textures": {"wall": "Concrete034", "floor": "Asphalt025C", "wood": "Wood099", "metal": "CorrugatedSteel005"},
		"sun": Color(0.95, 0.95, 1.0), "sky": Color(0.42, 0.52, 0.66),
		"site_b": Color(0.45, 0.48, 0.52), "awning": Color(0.20, 0.32, 0.45),
		"containers": [Color(0.62, 0.18, 0.14), Color(0.14, 0.32, 0.55), Color(0.20, 0.45, 0.25), Color(0.75, 0.55, 0.12)],
	})
	m["name"] = "Harbor"
	m["description"] = "Port with a container yard (A) and canal lock to B. Mid gate on the CT side."
	m["spawn_a"] = Vector3(-46.0, 0.1, -2.0)
	m["spawn_b"] = Vector3(46.0, 0.1, 2.0)
	m["site_a"] = Vector3(18.0, 0.0, 34.0)
	m["site_b"] = Vector3(26.0, 0.0, -38.0)
	m["mid"] = Vector3(6.0, 0.0, -14.0)
	m["defend_spots"] = [Vector3(18.0, 0.0, 34.0), Vector3(26.0, 0.0, -38.0), Vector3(26.0, 0.0, -10.0), Vector3(26.0, 0.0, 22.0), Vector3(38.0, 0.0, -30.0)]
	m["routes"] = {
		"A": [[Vector3(-46.0, 0.0, 42.0), Vector3(-10.0, 0.0, 42.0)], [Vector3(-46.0, 0.0, 42.0), Vector3(-10.0, 0.0, 42.0)], [Vector3(-18.0, 0.0, 2.0), Vector3(-10.0, 0.0, 18.0)]],
		"B": [[Vector3(-46.0, 0.0, -46.0), Vector3(2.0, 0.0, -46.0)], [Vector3(-46.0, 0.0, -46.0), Vector3(2.0, 0.0, -46.0)], [Vector3(-18.0, 0.0, -6.0), Vector3(-18.0, 0.0, -26.0), Vector3(2.0, 0.0, -26.0)]],
	}
	return m


static func _outpost() -> Dictionary:
	var m := _grid_map(GRID_OUTPOST, {
		"walls": [Color(0.80, 0.82, 0.85), Color(0.70, 0.73, 0.77), Color(0.62, 0.66, 0.70)],
		"trim": Color(0.92, 0.94, 0.96), "tile": Color(0.20, 0.70, 0.85), "wood": Color(0.42, 0.33, 0.24),
		"floor": Color(0.78, 0.80, 0.84), "accent": Color(0.55, 0.85, 1.0), "site_a": Color(0.70, 0.72, 0.78),
		"site_b": Color(0.62, 0.66, 0.72), "platform": Color(0.55, 0.58, 0.62),
		"containers": [Color(0.35, 0.40, 0.30), Color(0.55, 0.20, 0.16)],
		"textures": {"wall": "Concrete034", "floor": "Asphalt025C", "wood": "Wood099", "metal": "CorrugatedSteel005"},
		"sun": Color(0.92, 0.96, 1.0), "sky": Color(0.62, 0.72, 0.84),
	})
	m["name"] = "Outpost"
	m["description"] = "Snowy outpost with height: A sits on a raised deck, a catwalk over mid leads to it, B has a platform."
	m["spawn_a"] = Vector3(-46.0, 0.1, 0.0)
	m["spawn_b"] = Vector3(48.0, 0.1, 0.0)
	m["site_a"] = Vector3(30.0, 2.2, 38.0)
	m["site_b"] = Vector3(22.0, 0.0, -34.0)
	m["mid"] = Vector3(2.0, 0.0, -2.0)
	m["defend_spots"] = [Vector3(34.0, 2.2, 34.0), Vector3(22.0, 0.0, -34.0), Vector3(34.0, 0.0, -2.0), Vector3(22.0, 2.2, 42.0), Vector3(30.0, 2.2, -38.0)]
	m["routes"] = {
		"A": [[Vector3(-46.0, 0.0, 46.0), Vector3(2.0, 0.0, 46.0)], [Vector3(-46.0, 0.0, 46.0), Vector3(2.0, 0.0, 46.0)], [Vector3(-22.0, 0.0, 6.0), Vector3(-2.0, 2.2, 6.0), Vector3(10.0, 2.2, 18.0)]],
		"B": [[Vector3(-46.0, 0.0, -46.0), Vector3(-2.0, 0.0, -46.0)], [Vector3(-46.0, 0.0, -46.0), Vector3(-2.0, 0.0, -46.0)], [Vector3(-26.0, 0.0, 10.0), Vector3(2.0, 0.0, -2.0), Vector3(2.0, 0.0, -22.0)]],
	}
	return m


## Aim training range: one big open yard, a few crates, the player on the west side.
static func _range() -> Dictionary:
	var rows: Array[String] = []
	for r in 30:
		if r == 0 or r == 29:
			rows.append("#".repeat(30))
		else:
			var line := "#" + ".".repeat(28) + "#"
			if r in [8, 21]:
				line = line.substr(0, 14) + "x" + line.substr(15)
			if r in [12, 17]:
				line = line.substr(0, 20) + "X" + line.substr(21)
			rows.append(line)
	var m := _grid_map(rows, {
		"walls": [Color(0.40, 0.44, 0.50)], "trim": Color(0.8, 0.8, 0.8), "tile": Color(0.95, 0.85, 0.2),
		"wood": Color(0.42, 0.30, 0.18), "floor": Color(0.45, 0.47, 0.5), "accent": Color(1.0, 0.9, 0.4),
		"site_a": Color(0.5, 0.5, 0.5), "site_b": Color(0.5, 0.5, 0.5),
		"textures": {"wall": "Concrete034", "floor": "Concrete034", "wood": "Wood099", "metal": "CorrugatedSteel005"},
	})
	m["name"] = "Range"
	m["description"] = "Aim training"
	m["spawn_a"] = Vector3(-46.0, 0.1, 0.0)
	m["spawn_b"] = Vector3(46.0, 0.1, 0.0)
	m["mid"] = Vector3(0.0, 0.0, 0.0)
	return m

extends RefCounted
## Counter-Strike style weapon tuning shared by the player and the bot.
## Angles here are DEGREES. Actor converts them to radians where needed.
##
## Accuracy model (per shot, radians of cone half-angle):
##   cone = stand(or scoped/unscoped) * crouch_mult + move * speed_factor + air (if airborne)
##          + the accumulated "fire" inaccuracy that grows with every shot and recovers over time.
## Recoil model: every shot adds a deterministic view kick kick(w, shot_index) to the
## camera punch; the punch decays while firing slowly and quickly once you stop, and the
## shot index resets after `reset_time` seconds without shooting (so patterns are learnable).
## Damage: base * range_mod^(distance_in_units / 500) * zone (head x head_mult, stomach 1.25,
## legs 0.75). One metre is about 39.4 CS units.

const AWM := 0
const KNIFE := 1
const GLOCK := 2
const DEAGLE := 3
const SMG := 4
const SHOTGUN := 5
const SCOUT := 6
const RIFLE := 7     # "AK": hard-hitting auto rifle, one-tap headshot, wild learnable spray
const CARBINE := 8   # "M4": faster, softer, more controllable auto rifle

const TABLE := {
	AWM: {
		"name": "AWM", "armor_pen": 0.975, "pen": 1.2, "damage": 115.0, "head_mult": 4.0, "range_mod": 0.99, "range": 400.0,
		"fire_time": 1.45, "pellets": 1,
		"needs_scope": true, "stand": 0.0, "stand_unscoped": 3.0, "stand_scoped": 0.02, "crouch_mult": 0.9,
		"move": 3.0, "air": 6.0, "fire_add": 0.0, "fire_max": 0.0, "fire_recover": 1.0,
		"kick_up": 5.5, "kick_up_late": 5.5, "kick_late_after": 99, "kick_side": 0.0, "kick_side_freq": 0.0,
		"decay_fire": 8.0, "decay_idle": 8.0, "reset_time": 0.5, "unscope_on_shot": true,
	},
	GLOCK: {
		"name": "GLOCK", "armor_pen": 0.47, "pen": 0.2, "damage": 30.0, "head_mult": 4.0, "range_mod": 0.85, "range": 140.0,
		"fire_time": 0.15, "pellets": 1,
		"needs_scope": false, "stand": 0.25, "stand_unscoped": 0.0, "stand_scoped": 0.0, "crouch_mult": 0.65,
		"move": 1.6, "air": 3.5, "fire_add": 0.9, "fire_max": 4.0, "fire_recover": 5.0,
		"kick_up": 1.2, "kick_up_late": 1.2, "kick_late_after": 99, "kick_side": 0.25, "kick_side_freq": 1.7,
		"decay_fire": 4.0, "decay_idle": 9.0, "reset_time": 0.35, "unscope_on_shot": false,
	},
	DEAGLE: {
		"name": "DEAGLE", "armor_pen": 0.93, "pen": 0.55, "damage": 53.0, "head_mult": 4.0, "range_mod": 0.93, "range": 160.0,
		"fire_time": 0.225, "pellets": 1,
		"needs_scope": false, "stand": 0.10, "stand_unscoped": 0.0, "stand_scoped": 0.0, "crouch_mult": 0.6,
		"move": 2.6, "air": 5.0, "fire_add": 2.0, "fire_max": 7.0, "fire_recover": 5.5,
		"kick_up": 4.2, "kick_up_late": 4.2, "kick_late_after": 99, "kick_side": 0.6, "kick_side_freq": 1.3,
		"decay_fire": 3.0, "decay_idle": 7.0, "reset_time": 0.45, "unscope_on_shot": false,
	},
	SMG: {
		"name": "SMG", "armor_pen": 0.6, "pen": 0.3, "damage": 26.0, "head_mult": 4.0, "range_mod": 0.87, "range": 100.0,
		"fire_time": 0.075, "pellets": 1,
		"needs_scope": false, "stand": 0.45, "stand_unscoped": 0.0, "stand_scoped": 0.0, "crouch_mult": 0.6,
		"move": 1.8, "air": 4.0, "fire_add": 0.16, "fire_max": 2.6, "fire_recover": 4.0,
		"kick_up": 0.55, "kick_up_late": 0.24, "kick_late_after": 10, "kick_side": 0.38, "kick_side_freq": 0.6,
		"decay_fire": 1.0, "decay_idle": 7.5, "reset_time": 0.45, "unscope_on_shot": false,
	},
	SHOTGUN: {
		"name": "SHOTGUN", "armor_pen": 0.75, "pen": 0.1, "damage": 20.0, "head_mult": 1.5, "range_mod": 0.72, "range": 35.0,
		"fire_time": 0.88, "pellets": 8,
		"needs_scope": false, "stand": 2.6, "stand_unscoped": 0.0, "stand_scoped": 0.0, "crouch_mult": 0.85,
		"move": 0.6, "air": 1.0, "fire_add": 0.0, "fire_max": 0.0, "fire_recover": 1.0,
		"kick_up": 5.5, "kick_up_late": 5.5, "kick_late_after": 99, "kick_side": 0.0, "kick_side_freq": 0.0,
		"decay_fire": 6.0, "decay_idle": 6.0, "reset_time": 0.6, "unscope_on_shot": false,
	},
	SCOUT: {
		"name": "SCOUT", "armor_pen": 0.85, "pen": 0.6, "damage": 88.0, "head_mult": 4.0, "range_mod": 0.99, "range": 350.0,
		"fire_time": 1.25, "pellets": 1,
		"needs_scope": true, "stand": 0.0, "stand_unscoped": 2.0, "stand_scoped": 0.03, "crouch_mult": 0.85,
		"move": 2.0, "air": 5.0, "fire_add": 0.0, "fire_max": 0.0, "fire_recover": 1.0,
		"kick_up": 3.5, "kick_up_late": 3.5, "kick_late_after": 99, "kick_side": 0.0, "kick_side_freq": 0.0,
		"decay_fire": 8.0, "decay_idle": 8.0, "reset_time": 0.5, "unscope_on_shot": true,
	},
	RIFLE: {
		"name": "AK", "armor_pen": 0.775, "pen": 0.75, "damage": 36.0, "head_mult": 4.0, "range_mod": 0.98, "range": 300.0,
		"fire_time": 0.1, "pellets": 1,
		"needs_scope": false, "stand": 0.12, "stand_unscoped": 0.0, "stand_scoped": 0.0, "crouch_mult": 0.75,
		"move": 7.0, "air": 9.0, "fire_add": 0.09, "fire_max": 1.1, "fire_recover": 3.5,
		"kick_up": 0.0, "kick_up_late": 0.0, "kick_late_after": 99, "kick_side": 0.0, "kick_side_freq": 0.0,
		"decay_fire": 0.0, "decay_idle": 7.0, "reset_time": 0.42, "unscope_on_shot": false,
		"pattern": "ak", "view_frac": 0.5,
	},
	CARBINE: {
		"name": "M4", "armor_pen": 0.7, "pen": 0.65, "damage": 33.0, "head_mult": 4.0, "range_mod": 0.97, "range": 300.0,
		"fire_time": 0.09, "pellets": 1,
		"needs_scope": false, "stand": 0.10, "stand_unscoped": 0.0, "stand_scoped": 0.0, "crouch_mult": 0.75,
		"move": 6.0, "air": 8.5, "fire_add": 0.07, "fire_max": 0.9, "fire_recover": 3.8,
		"kick_up": 0.0, "kick_up_late": 0.0, "kick_late_after": 99, "kick_side": 0.0, "kick_side_freq": 0.0,
		"decay_fire": 0.0, "decay_idle": 7.5, "reset_time": 0.4, "unscope_on_shot": false,
		"pattern": "m4", "view_frac": 0.5,
	},
}

const KNIFE_STATS := {
	"name": "KNIFE", "armor_pen": 0.85, "damage": 40.0, "back_damage": 120.0, "range": 3.6, "fire_time": 0.42,
}


static func get_stats(w: int) -> Dictionary:
	if w == KNIFE:
		return KNIFE_STATS
	return TABLE.get(w, TABLE[AWM])


## Spray patterns for the auto rifles: where the n-th bullet of a spray lands, in degrees
## (x = right, y = up), cumulative from the first shot. Always the same, so it can be learned
## and pulled down: the AK climbs ~9 shots, swings left, then right, then left again.
## Bullets follow the FULL pattern while the crosshair only moves by view_frac of it (as in CS).
const PATTERN_AK: Array[Vector2] = [
	Vector2(0.0, 0.0), Vector2(0.05, 0.45), Vector2(0.1, 1.1), Vector2(0.15, 1.95), Vector2(0.25, 2.95),
	Vector2(0.35, 4.0), Vector2(0.5, 4.95), Vector2(0.55, 5.8), Vector2(0.5, 6.5), Vector2(0.2, 7.05),
	Vector2(-0.4, 7.4), Vector2(-1.1, 7.65), Vector2(-1.8, 7.85), Vector2(-2.4, 7.95), Vector2(-2.8, 8.05),
	Vector2(-2.9, 8.15), Vector2(-2.6, 8.25), Vector2(-1.9, 8.3), Vector2(-1.0, 8.35), Vector2(-0.1, 8.45),
	Vector2(0.7, 8.5), Vector2(1.3, 8.55), Vector2(1.6, 8.6), Vector2(1.5, 8.7), Vector2(1.0, 8.75),
	Vector2(0.3, 8.8), Vector2(-0.5, 8.85), Vector2(-1.2, 8.9), Vector2(-1.7, 8.95), Vector2(-1.9, 9.0),
]


static func pattern_point(name: String, i: int) -> Vector2:
	var p := PATTERN_AK[clampi(i, 0, PATTERN_AK.size() - 1)]
	if name == "m4":
		# Softer climb and the side swings go the other way first.
		return Vector2(-p.x * 0.7, p.y * 0.74)
	return p


## Deterministic view kick (x = pitch up, y = yaw) in radians for the n-th shot of a spray.
static func kick(w: int, shot_index: int) -> Vector2:
	var s: Dictionary = get_stats(w)
	if s.has("pattern"):
		var pn := str(s["pattern"])
		var step := pattern_point(pn, shot_index + 1) - pattern_point(pn, shot_index)
		# Past the end of the pattern the gun keeps jittering sideways a little.
		if shot_index + 1 >= PATTERN_AK.size():
			step = Vector2(randf_range(-0.35, 0.35), 0.05)
		return Vector2(deg_to_rad(step.y), deg_to_rad(-step.x))
	if not s.has("kick_up"):
		return Vector2.ZERO
	var up := float(s["kick_up"]) if shot_index < int(s["kick_late_after"]) else float(s["kick_up_late"])
	var ramp := minf(float(shot_index) / 6.0, 1.0)
	var side := float(s["kick_side"]) * ramp * sin(float(shot_index) * float(s["kick_side_freq"]))
	return Vector2(deg_to_rad(up), deg_to_rad(side))

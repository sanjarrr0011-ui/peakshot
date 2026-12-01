extends Node
## Persistent player profile: Elo, rank and lifetime stats. Autoload singleton.
## Saved to user:// so it survives between sessions.

const SAVE_PATH := "user://peapshot_profile.json"

## Rank ladder. Elo is the minimum required to hold the rank.
const RANKS: Array[Dictionary] = [
	{"name": "Bronze", "elo": 0, "color": Color(0.78, 0.49, 0.24)},
	{"name": "Silver", "elo": 400, "color": Color(0.82, 0.84, 0.88)},
	{"name": "Gold", "elo": 800, "color": Color(0.96, 0.80, 0.28)},
	{"name": "Platinum", "elo": 1200, "color": Color(0.42, 0.90, 0.86)},
	{"name": "Phoenix", "elo": 1600, "color": Color(0.98, 0.47, 0.22)},
	{"name": "Legend", "elo": 2000, "color": Color(0.64, 0.42, 1.00)},
	{"name": "Master", "elo": 2400, "color": Color(1.00, 0.32, 0.52)},
	{"name": "Grand Master", "elo": 2800, "color": Color(0.90, 0.22, 0.92)},
	{"name": "Peak", "elo": 3200, "color": Color(0.52, 1.00, 0.60)},
]

var elo: int = 0
var highest_elo: int = 0
var wins: int = 0
var losses: int = 0
var total_kills: int = 0
var total_deaths: int = 0
var headshots: int = 0
var shots_fired: int = 0
var shots_hit: int = 0
var matches: int = 0

# Progression (account level) and saved preferences.
var level: int = 1
var xp: int = 0
var skin_index: int = 0
var difficulty: String = "Normal"

# --- Settings (pause menu) ---
var sensitivity: float = 1.0      # multiplier on the base mouse sensitivity
var fov: float = 78.0             # hip-fire field of view
var volume: float = 0.8           # master volume 0..1
var crosshair: int = 0            # index into CROSSHAIR_COLORS
const CROSSHAIR_COLORS: Array[Color] = [
	Color(0.12, 1.0, 0.45), Color(0.3, 0.9, 1.0), Color(1.0, 0.95, 0.3),
	Color(1.0, 0.35, 0.9), Color(1.0, 1.0, 1.0), Color(1.0, 0.3, 0.3),
]
const CROSSHAIR_NAMES: Array[String] = ["GREEN", "CYAN", "YELLOW", "PINK", "WHITE", "RED"]

signal settings_changed


func crosshair_color() -> Color:
	return CROSSHAIR_COLORS[clampi(crosshair, 0, CROSSHAIR_COLORS.size() - 1)]


func apply_settings() -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(bus, volume <= 0.001)
	settings_changed.emit()
var mode: String = "Duel"

const DIFFICULTIES: Array[String] = ["Rookie", "Normal", "Hard", "Insane"]
const MODES: Array[String] = ["Duel", "Team DM", "Bomb"]

## How far above/below the player's Elo the matched opponent sits for each difficulty.
const DIFF_OFFSET := {"Rookie": -450, "Normal": -50, "Hard": 250, "Insane": 500}
const OPP_NAMES: Array[String] = [
	"Viper", "Nova", "Ghost", "Raven", "Blitz", "Echo", "Zephyr", "Titan",
	"Havoc", "Pixel", "Saber", "Orbit", "Rogue", "Hex", "Drift", "Vandal",
]
const HISTORY_MAX := 8

## Last finished matches, newest first: {won, map, score, delta, opp_name, opp_rating}.
var history: Array = []

signal changed


func _ready() -> void:
	_setup_inputs()
	load_profile()
	apply_settings()


func _setup_inputs() -> void:
	_bind_key("move_forward", KEY_W)
	_bind_key("move_forward", KEY_UP)
	_bind_key("move_back", KEY_S)
	_bind_key("move_back", KEY_DOWN)
	_bind_key("move_left", KEY_A)
	_bind_key("move_left", KEY_LEFT)
	_bind_key("move_right", KEY_D)
	_bind_key("move_right", KEY_RIGHT)
	_bind_key("jump", KEY_SPACE)
	_bind_key("crouch", KEY_CTRL)
	_bind_key("crouch", KEY_C)
	# `walk` is no longer bound to any key: Shift is now the aim key only.
	# The action stays registered (no events) so Input.is_action_pressed("walk")
	# keeps working instead of logging an unknown-action error.
	if not InputMap.has_action("walk"):
		InputMap.add_action("walk")
	_bind_key("reload", KEY_R)
	_bind_key("quick_switch", KEY_Q)
	_bind_key("weapon_1", KEY_1)
	_bind_key("weapon_2", KEY_2)
	_bind_key("weapon_3", KEY_3)
	_bind_key("weapon_4", KEY_4)
	_bind_key("weapon_5", KEY_5)
	_bind_key("weapon_6", KEY_6)
	_bind_key("weapon_7", KEY_7)
	# Must match player.gd / the HUD loadout bar: 1 AWM, 2 KNIFE, 3 GLOCK ...
	_bind_key("weapon_awm", KEY_1)
	_bind_key("weapon_knife", KEY_2)
	_bind_key("weapon_glock", KEY_3)
	_bind_key("use", KEY_E)
	_bind_key("weapon_deagle", KEY_4)
	_bind_key("weapon_smg", KEY_5)
	_bind_key("weapon_shotgun", KEY_6)
	_bind_key("weapon_scout", KEY_7)
	_bind_mouse("shoot", MOUSE_BUTTON_LEFT)
	_bind_mouse("scope", MOUSE_BUTTON_RIGHT)
	# Legacy binding: holding Shift aims too (as it did originally), alongside RMB.
	_bind_key("scope", KEY_SHIFT)
	_bind_mouse("next_weapon", MOUSE_BUTTON_WHEEL_DOWN)
	_bind_mouse("prev_weapon", MOUSE_BUTTON_WHEEL_UP)


func _bind_key(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _bind_mouse(action: String, button_index: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button_index
	InputMap.action_add_event(action, ev)


func rank_index_for(value: int) -> int:
	var idx := 0
	for i in RANKS.size():
		if value >= int(RANKS[i]["elo"]):
			idx = i
	return idx


func rank_index() -> int:
	return rank_index_for(elo)


func rank_name() -> String:
	return str(RANKS[rank_index()]["name"])


func rank_color() -> Color:
	return RANKS[rank_index()]["color"]


func rank_name_for(value: int) -> String:
	return str(RANKS[rank_index_for(value)]["name"])


func win_rate() -> float:
	if matches <= 0:
		return 0.0
	return float(wins) / float(matches) * 100.0


func accuracy() -> float:
	if shots_fired <= 0:
		return 0.0
	return float(shots_hit) / float(shots_fired) * 100.0


func headshot_pct() -> float:
	if shots_hit <= 0:
		return 0.0
	return float(headshots) / float(shots_hit) * 100.0


func xp_needed_for(lv: int) -> int:
	return 120 + (lv - 1) * 80


func xp_needed() -> int:
	return xp_needed_for(level)


## Adds XP and returns how many levels were gained.
func add_xp(amount: int) -> int:
	xp += amount
	var gained := 0
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		gained += 1
	return gained


## Expected score (0..1) of a player rated `a` against an opponent rated `b`.
func expected_score(a: int, b: int) -> float:
	return 1.0 / (1.0 + pow(10.0, float(b - a) / 400.0))


## Builds the opponent for a match: a named rival whose rating, rank and level
## follow the chosen difficulty relative to the player's own Elo.
func make_opponent(diff: String) -> Dictionary:
	var rating := clampi(elo + int(DIFF_OFFSET.get(diff, 0)) + randi_range(-90, 90), 100, 3500)
	var ri := rank_index_for(rating)
	return {
		"name": OPP_NAMES[randi() % OPP_NAMES.size()],
		"rating": rating,
		"rank_index": ri,
		"rank": str(RANKS[ri]["name"]),
		"color": RANKS[ri]["color"],
		"level": clampi(int(rating / 55.0) + randi_range(1, 8), 1, 99),
	}


## Records a finished match and returns a summary dictionary for the UI.
## Elo uses the standard expected-score model against the opponent's rating; a
## bigger round margin moves the result score towards 1 (win) or 0 (loss).
func record_match(won: bool, fired: int, hit: int, hs: int, kills: int, deaths: int,
		opp_rating: int = -1, rounds_won: int = 0, rounds_lost: int = 0,
		map_name: String = "", opp_name: String = "", mode_name: String = "Duel",
		margin_override: int = -1) -> Dictionary:
	var provisional := matches < 10
	matches += 1
	shots_fired += fired
	shots_hit += hit
	headshots += hs
	total_kills += kills
	total_deaths += deaths

	var old_elo := elo
	var old_rank := rank_index()
	if opp_rating < 0:
		opp_rating = elo
	var expected := expected_score(elo, opp_rating)
	var margin := clampi(absi(rounds_won - rounds_lost), 1, 3)
	if margin_override > 0:
		margin = clampi(margin_override, 1, 3)
	var result_score := (0.7 + 0.1 * margin) if won else (0.3 - 0.1 * margin)
	var k := 64.0 if provisional else 44.0
	var delta := int(round(k * (result_score - expected)))

	if won:
		wins += 1
		delta = maxi(delta, 2)
	else:
		losses += 1
		delta = mini(delta, -2)

	elo = maxi(elo + delta, 0)
	delta = elo - old_elo
	highest_elo = maxi(highest_elo, elo)

	var xp_gain := (120 if won else 60) + mini(kills, 12) * 15
	var levels_gained := add_xp(xp_gain)

	history.push_front({
		"won": won,
		"map": map_name,
		"score": "%d-%d" % [rounds_won, rounds_lost],
		"delta": delta,
		"opp_name": opp_name,
		"opp_rating": opp_rating,
		"mode": mode_name,
	})
	while history.size() > HISTORY_MAX:
		history.pop_back()

	save_profile()
	changed.emit()

	return {
		"won": won,
		"delta": delta,
		"old_elo": old_elo,
		"new_elo": elo,
		"old_rank": str(RANKS[old_rank]["name"]),
		"new_rank": rank_name(),
		"promoted": rank_index() > old_rank,
		"demoted": rank_index() < old_rank,
		"xp_gain": xp_gain,
		"levels_gained": levels_gained,
		"level": level,
		"xp": xp,
		"xp_needed": xp_needed(),
		"opp_rating": opp_rating,
		"opp_name": opp_name,
		"expected": expected,
		"provisional": provisional,
	}


func save_profile() -> void:
	var data := {
		"elo": elo,
		"highest_elo": highest_elo,
		"wins": wins,
		"losses": losses,
		"total_kills": total_kills,
		"total_deaths": total_deaths,
		"headshots": headshots,
		"shots_fired": shots_fired,
		"shots_hit": shots_hit,
		"matches": matches,
		"level": level,
		"xp": xp,
		"skin_index": skin_index,
		"difficulty": difficulty,
		"mode": mode,
		"sensitivity": sensitivity,
		"fov": fov,
		"volume": volume,
		"crosshair": crosshair,
		"history": history,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data))
	f.close()


func load_profile() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed
	elo = int(data.get("elo", 0))
	highest_elo = int(data.get("highest_elo", elo))
	wins = int(data.get("wins", 0))
	losses = int(data.get("losses", 0))
	total_kills = int(data.get("total_kills", 0))
	total_deaths = int(data.get("total_deaths", 0))
	headshots = int(data.get("headshots", 0))
	shots_fired = int(data.get("shots_fired", 0))
	shots_hit = int(data.get("shots_hit", 0))
	matches = int(data.get("matches", 0))
	level = maxi(int(data.get("level", 1)), 1)
	xp = int(data.get("xp", 0))
	skin_index = int(data.get("skin_index", 0))
	difficulty = str(data.get("difficulty", "Normal"))
	if not DIFFICULTIES.has(difficulty):
		difficulty = "Normal"
	sensitivity = clampf(float(data.get("sensitivity", 1.0)), 0.2, 3.0)
	fov = clampf(float(data.get("fov", 78.0)), 65.0, 100.0)
	volume = clampf(float(data.get("volume", 0.8)), 0.0, 1.0)
	crosshair = clampi(int(data.get("crosshair", 0)), 0, CROSSHAIR_COLORS.size() - 1)
	mode = str(data.get("mode", "Duel"))
	if not MODES.has(mode):
		mode = "Duel"
	var saved_history: Variant = data.get("history", [])
	history = saved_history if typeof(saved_history) == TYPE_ARRAY else []
	if not SkinData.is_unlocked(skin_index, level):
		skin_index = 0

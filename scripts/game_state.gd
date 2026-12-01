extends Node
## Global game state: player stats, inventory, story flags and the route taken.
## Registered as an autoload singleton so it survives scene changes.

signal stats_changed

const DEFAULT_MAX_HP := 20

var player_max_hp: int = DEFAULT_MAX_HP
var player_hp: int = DEFAULT_MAX_HP
var lv: int = 1
var xp: int = 0
var gold: int = 0

## Items are dictionaries: {"name": String, "heal": int}
var items: Array[Dictionary] = []

var flags: Dictionary = {}
## "pacifist", "genocide" or "neutral"
var route: String = "neutral"
var kills: int = 0
var spares: int = 0


func reset() -> void:
	player_max_hp = DEFAULT_MAX_HP
	player_hp = player_max_hp
	lv = 1
	xp = 0
	gold = 0
	items = [
		{"name": "Монстр-конфета", "heal": 10},
	]
	flags.clear()
	route = "neutral"
	kills = 0
	spares = 0
	stats_changed.emit()


func set_flag(key: String, value: Variant = true) -> void:
	flags[key] = value


func get_flag(key: String, default: Variant = false) -> Variant:
	return flags.get(key, default)


func damage(amount: int) -> void:
	player_hp = clampi(player_hp - amount, 0, player_max_hp)
	stats_changed.emit()


func heal(amount: int) -> void:
	player_hp = clampi(player_hp + amount, 0, player_max_hp)
	stats_changed.emit()


func gain_exp(amount: int) -> void:
	xp += amount
	while xp >= lv * 10:
		xp -= lv * 10
		lv += 1
		player_max_hp += 4
		player_hp = player_max_hp
	stats_changed.emit()


func is_dead() -> bool:
	return player_hp <= 0
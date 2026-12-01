class_name SkinData
extends RefCounted
## Weapon skin definitions shared by the menu (preview) and the view-models.
## "body" tints the polymer/receiver (mixed into dark gunmetal by "mix"), "accent"
## paints the metal parts (barrel, magazine, blade) and "glow" adds emission.
## Skins unlock with the account level; the first six keep their old indices so
## saved profiles stay valid.

const RARITY_COLORS := {
	"Common": Color(0.72, 0.76, 0.82),
	"Rare": Color(0.32, 0.62, 1.00),
	"Epic": Color(0.70, 0.40, 1.00),
	"Legendary": Color(1.00, 0.62, 0.15),
}

const SKINS: Array[Dictionary] = [
	{"name": "Graphite", "body": Color(0.11, 0.12, 0.15), "accent": Color(0.38, 0.41, 0.48), "glow": 0.0, "mix": 0.35, "metal": 0.95, "level": 1, "rarity": "Common"},
	{"name": "Neon", "body": Color(0.05, 0.07, 0.11), "accent": Color(0.20, 0.95, 0.95), "glow": 1.6, "mix": 0.35, "metal": 0.9, "level": 1, "rarity": "Rare"},
	{"name": "Crimson", "body": Color(0.30, 0.05, 0.07), "accent": Color(0.95, 0.18, 0.24), "glow": 0.9, "mix": 0.55, "metal": 0.9, "level": 2, "rarity": "Rare"},
	{"name": "Gold", "body": Color(0.30, 0.22, 0.07), "accent": Color(1.00, 0.82, 0.30), "glow": 0.6, "mix": 0.5, "metal": 1.0, "level": 4, "rarity": "Epic"},
	{"name": "Ice", "body": Color(0.60, 0.72, 0.86), "accent": Color(0.35, 0.70, 1.00), "glow": 0.4, "mix": 0.6, "metal": 0.8, "level": 6, "rarity": "Rare"},
	{"name": "Digital", "body": Color(0.07, 0.20, 0.10), "accent": Color(0.30, 0.92, 0.40), "glow": 0.8, "mix": 0.55, "metal": 0.9, "level": 8, "rarity": "Epic"},
	{"name": "Carbon", "body": Color(0.03, 0.03, 0.04), "accent": Color(0.86, 0.12, 0.14), "glow": 0.5, "mix": 0.7, "metal": 0.6, "level": 10, "rarity": "Epic"},
	{"name": "Toxic", "body": Color(0.10, 0.22, 0.04), "accent": Color(0.70, 1.00, 0.10), "glow": 1.4, "mix": 0.6, "metal": 0.85, "level": 13, "rarity": "Epic"},
	{"name": "Sunset", "body": Color(0.34, 0.10, 0.18), "accent": Color(1.00, 0.52, 0.18), "glow": 1.0, "mix": 0.6, "metal": 0.9, "level": 16, "rarity": "Epic"},
	{"name": "Royal", "body": Color(0.20, 0.08, 0.34), "accent": Color(0.86, 0.66, 1.00), "glow": 0.9, "mix": 0.65, "metal": 1.0, "level": 20, "rarity": "Legendary"},
	{"name": "Phantom", "body": Color(0.82, 0.84, 0.88), "accent": Color(0.10, 0.10, 0.12), "glow": 0.0, "mix": 0.7, "metal": 0.7, "level": 25, "rarity": "Legendary"},
	{"name": "Inferno", "body": Color(0.28, 0.04, 0.02), "accent": Color(1.00, 0.34, 0.05), "glow": 2.2, "mix": 0.7, "metal": 0.9, "level": 30, "rarity": "Legendary"},
]


static func count() -> int:
	return SKINS.size()


static func get_skin(index: int) -> Dictionary:
	return SKINS[clampi(index, 0, SKINS.size() - 1)]


static func skin_name(index: int) -> String:
	return str(get_skin(index)["name"])


static func accent_color(index: int) -> Color:
	return get_skin(index)["accent"]


static func body_color(index: int) -> Color:
	return get_skin(index)["body"]


static func unlock_level(index: int) -> int:
	return int(get_skin(index)["level"])


static func is_unlocked(index: int, account_level: int) -> bool:
	return account_level >= unlock_level(index)


static func rarity(index: int) -> String:
	return str(get_skin(index)["rarity"])


static func rarity_color(index: int) -> Color:
	return RARITY_COLORS.get(rarity(index), Color.WHITE)

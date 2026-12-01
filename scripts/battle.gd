extends Control
## Undertale-style battle: a SOUL in a box, the FIGHT/ACT/ITEM/MERCY menu,
## a timing-bar attack and a bullet-hell enemy turn.

signal battle_finished(result: String)

const BulletScript := preload("res://scripts/bullet.gd")
const BOX_RECT := Rect2(150.0, 170.0, 340.0, 180.0)
const SOUL_SPEED := 150.0
const ENEMY_DAMAGE := 3
const TURN_DURATION := 6.0
const SPARE_ACTS_NEEDED := 3

const M_FIGHT := 0
const M_ACT := 1
const M_ITEM := 2
const M_MERCY := 3

@onready var enemy_sprite: Sprite2D = $Enemy
@onready var enemy_name_label: Label = $EnemyName
@onready var text_label: Label = $Box/Text
@onready var soul: Sprite2D = $Soul
@onready var bullets_root: Node2D = $Bullets
@onready var hp_bg: ColorRect = $HPBg
@onready var hp_fill: ColorRect = $HPFill
@onready var hp_numbers: Label = $HPNumbers
@onready var lv_label: Label = $LVLabel
@onready var buttons: Array = [$Btn0, $Btn1, $Btn2, $Btn3]
@onready var option_labels: Array = [$Opt0, $Opt1, $Opt2, $Opt3]

var enemy_hp: int = 30
var mercy_count: int = 0
var spareable: bool = false
var finished: bool = false

var _confirm_edge: bool = false
var _fight_bg: ColorRect
var _fight_zone: ColorRect
var _fight_marker: ColorRect
var _invuln: float = 0.0


func _ready() -> void:
	enemy_name_label.text = "Слайм"
	lv_label.text = "УР %d" % GameState.lv
	_build_fight_ui()
	_hide_options()
	_set_buttons_visible(false)
	soul.visible = false
	GameState.stats_changed.connect(_update_hp)
	_update_hp()
	_run()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("confirm"):
		_confirm_edge = true


# ---------------------------------------------------------------- flow

func _run() -> void:
	await get_tree().create_timer(0.4).timeout
	await _say("* Слайм преграждает путь!")

	while not finished:
		var outcome := await _player_menu()
		if outcome == "spared":
			finished = true
			GameState.spares += 1
			GameState.route = "pacifist"
			enemy_sprite.visible = false
			await get_tree().create_timer(0.3).timeout
			battle_finished.emit("spared")
			return
		if outcome == "killed":
			finished = true
			GameState.kills += 1
			GameState.route = "genocide"
			enemy_sprite.visible = false
			GameState.gain_exp(20)
			await get_tree().create_timer(0.3).timeout
			battle_finished.emit("killed")
			return

		await _enemy_turn()
		if GameState.is_dead():
			finished = true
			await _say("* Твоя душа разбита...")
			battle_finished.emit("dead")
			return


func _player_menu() -> String:
	while true:
		var choice := await _choose_button()
		match choice:
			M_FIGHT:
				var dmg := await _fight_minigame()
				enemy_hp = maxi(0, enemy_hp - dmg)
				_enemy_hit_flash()
				if enemy_hp <= 0:
					await _say("* Ты победил Слайма!\n* Получено 20 ОП и 15 золота.")
					return "killed"
				await _say("* Ты нанёс %d урона!" % dmg)
				return ""
			M_ACT:
				var act := await _act_menu()
				if act == "back":
					continue
				return act
			M_ITEM:
				if await _item_menu() == "back":
					continue
				return ""
			M_MERCY:
				if spareable:
					await _say("* Ты щадишь Слайма...")
					return "spared"
				await _say("* Слайм ещё не готов к пощаде.")
				return ""
	return ""


# ---------------------------------------------------------------- menus

func _choose_button() -> int:
	_confirm_edge = false
	_clear_text()
	_set_buttons_visible(true)
	soul.visible = true
	var sel := 0
	_soul_to_button(sel)
	while true:
		await get_tree().process_frame
		if Input.is_action_just_pressed("ui_right"):
			sel = (sel + 1) % buttons.size()
			_soul_to_button(sel)
		elif Input.is_action_just_pressed("ui_left"):
			sel = (sel - 1 + buttons.size()) % buttons.size()
			_soul_to_button(sel)
		elif _confirm_edge:
			_confirm_edge = false
			_set_buttons_visible(false)
			return sel
	return M_FIGHT


func _choose_option(count: int) -> int:
	_confirm_edge = false
	var sel := 0
	_soul_to_option(sel)
	while true:
		await get_tree().process_frame
		if Input.is_action_just_pressed("ui_down"):
			sel = (sel + 1) % count
			_soul_to_option(sel)
		elif Input.is_action_just_pressed("ui_up"):
			sel = (sel - 1 + count) % count
			_soul_to_option(sel)
		elif Input.is_action_just_pressed("cancel"):
			_confirm_edge = false
			return -1
		elif _confirm_edge:
			_confirm_edge = false
			return sel
	return -1


func _act_menu() -> String:
	_clear_text()
	_show_options(["Похвалить", "Проверить"])
	soul.visible = true
	var sel := await _choose_option(2)
	_hide_options()
	if sel == -1:
		return "back"
	if sel == 0:
		mercy_count += 1
		if mercy_count >= SPARE_ACTS_NEEDED:
			spareable = true
			await _say("* Ты похвалил Слайма.\n* Слайм смущён и уже не хочет драться!")
		else:
			await _say("* Ты похвалил Слайма.\n* Слайм выглядит довольным.")
		return ""
	await _say("* Слайм - АТК 4  ЗЩТ 0.\n* Любит комплименты и дождь.")
	return "back"


func _item_menu() -> String:
	_clear_text()
	if GameState.items.is_empty():
		await _say("* У тебя нет предметов.")
		return "back"
	var names: Array = []
	for it: Dictionary in GameState.items:
		names.append(it["name"])
	_show_options(names)
	soul.visible = true
	var sel := await _choose_option(names.size())
	_hide_options()
	if sel == -1:
		return "back"
	var item: Dictionary = GameState.items[sel]
	GameState.heal(item["heal"])
	GameState.items.remove_at(sel)
	_update_hp()
	await _say("* Ты использовал %s.\n* Восстановлено %d HP." % [item["name"], item["heal"]])
	return ""


# ---------------------------------------------------------------- fight

func _fight_minigame() -> int:
	_clear_text()
	_show_fight_ui(true)
	soul.visible = false
	_confirm_edge = false
	var t := 0.0
	var sweep := 0.0
	var hit_value := 0.5
	while true:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		sweep += dt * 1.35
		var norm := 1.0 - absf(fposmod(sweep, 2.0) - 1.0)
		_fight_marker.position.x = _fight_bg.position.x + norm * (_fight_bg.size.x - _fight_marker.size.x)
		if _confirm_edge:
			_confirm_edge = false
			hit_value = norm
			break
		if t >= 3.0:
			hit_value = norm
			break
	_show_fight_ui(false)
	soul.visible = true
	var accuracy := 1.0 - absf(hit_value - 0.5) * 2.0
	return maxi(1, int(round(lerpf(2.0, 14.0, accuracy))))


# ---------------------------------------------------------------- enemy turn

func _enemy_turn() -> void:
	_clear_text()
	_set_buttons_visible(false)
	_hide_options()
	soul.visible = true
	soul.modulate.a = 1.0
	soul.position = BOX_RECT.position + BOX_RECT.size * 0.5
	_invuln = 0.0
	var elapsed := 0.0
	var spawn_timer := 0.2
	while elapsed < TURN_DURATION:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		elapsed += dt
		_move_soul(dt)
		spawn_timer -= dt
		if spawn_timer <= 0.0:
			spawn_timer = _spawn_wave(elapsed)
		_invuln = maxf(0.0, _invuln - dt)
		if _invuln > 0.0:
			soul.modulate.a = 0.3 + 0.7 * absf(sin(Time.get_ticks_msec() / 60.0))
		else:
			soul.modulate.a = 1.0
			if _soul_hit():
				_invuln = 0.9
				GameState.damage(ENEMY_DAMAGE)
				_update_hp()
				if GameState.is_dead():
					break
	for b: Node in bullets_root.get_children():
		b.queue_free()
	soul.modulate.a = 1.0


func _move_soul(dt: float) -> void:
	var dir := Vector2.ZERO
	if Input.is_action_pressed("ui_left"):
		dir.x -= 1.0
	if Input.is_action_pressed("ui_right"):
		dir.x += 1.0
	if Input.is_action_pressed("ui_up"):
		dir.y -= 1.0
	if Input.is_action_pressed("ui_down"):
		dir.y += 1.0
	soul.position += dir.normalized() * SOUL_SPEED * dt
	var m := 14.0
	soul.position.x = clampf(soul.position.x, BOX_RECT.position.x + m, BOX_RECT.position.x + BOX_RECT.size.x - m)
	soul.position.y = clampf(soul.position.y, BOX_RECT.position.y + m, BOX_RECT.position.y + BOX_RECT.size.y - m)


func _spawn_wave(elapsed: float) -> float:
	var phase := int(elapsed / 2.0) % 3
	var left := BOX_RECT.position.x + 16.0
	var right := BOX_RECT.position.x + BOX_RECT.size.x - 16.0
	var top := BOX_RECT.position.y + 16.0
	var bottom := BOX_RECT.position.y + BOX_RECT.size.y - 16.0
	match phase:
		0:
			# rain from the top
			for i in 3:
				var x := randf_range(left, right)
				_spawn_bullet(Vector2(x, BOX_RECT.position.y - 10.0), Vector2(0.0, randf_range(75.0, 115.0)))
			return 0.35
		1:
			# volley from the sides
			var y := randf_range(top, bottom)
			_spawn_bullet(Vector2(BOX_RECT.position.x - 10.0, y), Vector2(randf_range(95.0, 135.0), 0.0))
			_spawn_bullet(Vector2(BOX_RECT.position.x + BOX_RECT.size.x + 10.0, y), Vector2(-randf_range(95.0, 135.0), 0.0))
			return 0.5
		_:
			# diagonal scatter
			var x2 := randf_range(left, right)
			_spawn_bullet(Vector2(x2, BOX_RECT.position.y - 10.0), Vector2(randf_range(-35.0, 35.0), randf_range(85.0, 125.0)))
			return 0.4
	return 0.5


func _spawn_bullet(pos: Vector2, vel: Vector2) -> void:
	var b = BulletScript.new()
	b.position = pos
	b.velocity = vel
	b.radius = 5.0
	bullets_root.add_child(b)


func _soul_hit() -> bool:
	for b in bullets_root.get_children():
		if soul.position.distance_to(b.position) < b.radius + 5.0:
			return true
	return false


# ---------------------------------------------------------------- text

func _say(text: String) -> void:
	text_label.text = text
	text_label.visible_characters = 0
	_confirm_edge = false
	var total := text.length()
	var t := 0.0
	while text_label.visible_characters < total:
		await get_tree().process_frame
		t += get_process_delta_time()
		text_label.visible_characters = int(t / 0.026)
		if _confirm_edge:
			_confirm_edge = false
			text_label.visible_characters = -1
			break
	_confirm_edge = false
	while not _confirm_edge:
		await get_tree().process_frame


func _clear_text() -> void:
	text_label.text = ""


# ---------------------------------------------------------------- ui helpers

func _build_fight_ui() -> void:
	_fight_bg = ColorRect.new()
	_fight_bg.color = Color(0.16, 0.16, 0.16, 1.0)
	_fight_bg.position = Vector2(180.0, 250.0)
	_fight_bg.size = Vector2(280.0, 22.0)
	add_child(_fight_bg)

	_fight_zone = ColorRect.new()
	_fight_zone.color = Color(0.95, 0.9, 0.25, 0.55)
	_fight_zone.position = Vector2(180.0 + 140.0 - 14.0, 250.0)
	_fight_zone.size = Vector2(28.0, 22.0)
	add_child(_fight_zone)

	_fight_marker = ColorRect.new()
	_fight_marker.color = Color(1, 1, 1, 1)
	_fight_marker.position = Vector2(180.0, 244.0)
	_fight_marker.size = Vector2(4.0, 34.0)
	add_child(_fight_marker)

	_show_fight_ui(false)


func _show_fight_ui(v: bool) -> void:
	_fight_bg.visible = v
	_fight_zone.visible = v
	_fight_marker.visible = v


func _set_buttons_visible(v: bool) -> void:
	for b: Node in buttons:
		b.visible = v


func _show_options(options: Array) -> void:
	for i in option_labels.size():
		var o: Label = option_labels[i]
		if i < options.size():
			o.text = options[i]
			o.visible = true
		else:
			o.visible = false


func _hide_options() -> void:
	for o: Node in option_labels:
		o.visible = false


func _soul_to_button(i: int) -> void:
	for j in buttons.size():
		var b: Label = buttons[j]
		b.modulate = Color(1, 1, 0.35) if j == i else Color(1, 1, 1)
	var b: Label = buttons[i]
	soul.position = Vector2(b.position.x + b.size.x * 0.5, 306.0)


func _soul_to_option(i: int) -> void:
	var o: Label = option_labels[i]
	soul.position = Vector2(o.position.x - 14.0, o.position.y + o.size.y * 0.5)


func _enemy_hit_flash() -> void:
	enemy_sprite.modulate = Color(1, 0.4, 0.4)
	var tw := create_tween()
	tw.tween_property(enemy_sprite, "modulate", Color(1, 1, 1), 0.3)


func _update_hp() -> void:
	var ratio := float(GameState.player_hp) / float(GameState.player_max_hp)
	hp_fill.size.x = hp_bg.size.x * clampf(ratio, 0.0, 1.0)
	hp_numbers.text = "%d / %d" % [GameState.player_hp, GameState.player_max_hp]
extends Node2D
## t53 (30.11) — НЕЗАВИСИМЫЙ симулятор баланса маны мага (qa-gate, проверка t52).
##
## Правила независимости, которые я себе ставила:
##   1. сюда не перенесён ни один код из стенда исполнителя (qa_gear G11) — сценарии
##      переписаны с нуля, ожидания взяты из docs/BALANCE.md (целевые числа волны),
##      а не из чужих проверок;
##   2. «до» и «после» меряются ОДНИМ и тем же симулятором на двух стейджах:
##      чистый HEAD и HEAD + файлы t52 (см. run_sim.py) — никакой арифметики «на
##      глазок»;
##   3. бой ведут настоящие функции игры: GameState.try_spend_mana, player.cast_skill
##      с гейтом кулдауна, campfire._finish, GameState.load_game/save_game.
##
## Часы: прямой вызов GameState._process(1/60). В headless реальное время равно
## реальному, игровые 120 с кадров не дождаться. Кулдаун скилла снимается той же
## строкой, что в player._physics_process (player.gd:168) — физического шага в
## симуляции нет; это СОГЛАСИЕ мерки проверяется отдельно (S0): те же 2 с отсчёта
## на живых кадрах движка обязаны совпасть с ручным.

const MAIN := "res://scenes/main.tscn"
const DT := 1.0 / 60.0
const CD_FIREBOLT := 4.0        # из BALANCE.md, не из кода исполнителя
const PRICE_FIREBOLT := 6       # из BALANCE.md

var world: Node = null
var player: Node = null
var hud = null
var out := {}


func _fr(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _boot() -> bool:
	var da := DirAccess.open("user://")
	if da != null:
		for f: String in da.get_files():
			if f.ends_with(".json"):
				da.remove(f)
	add_child(load(MAIN).instantiate())
	await _fr(30)
	for n in _descendants(get_tree().current_scene):
		if world == null and n.has_method("drink_potion") and n.get("player") != null:
			world = n
		if player == null and n.is_in_group("player"):
			player = n
	if world == null or player == null:
		return false
	hud = world.hud
	if hud != null and hud.is_modal_open():
		hud._pick_class("mage")
	# интро-диалог после выбора класса (канон qa_dn: пролистать advance());
	# пока он открыт, drink_potion отказывается работать — без этого замера
	# проверка травок была бы ложной (первый прогон 30.11: hp остался 1).
	for i: int in 60:
		if hud == null or not hud.is_dialog_open():
			break
		hud.advance()
		await _fr(2)
	out["boot_modal"] = hud != null and hud.is_modal_open()
	out["boot_dialog"] = hud != null and hud.is_dialog_open()
	return GameState.class_id == "mage"


func _descendants(root: Node) -> Array:
	var res: Array = []
	var stack: Array = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		res.append(n)
		for c in n.get_children():
			stack.append(c)
	return res


## Чистый маг без вещей: потолок = классовая база.
func _mage_naked() -> void:
	GameState.class_id = ""
	GameState.set_class("mage")
	for slot in ["weapon", "armor", "shield", "relic"]:
		GameState.equip_item(slot, "")
	GameState.hp = GameState.max_hp
	GameState.input_locked = false
	GameState.level = maxi(1, GameState.level)
	GameState.combat_t = 0.0
	GameState._mana_regen_t = 0.0
	for i: int in player.skill_cd.size():
		player.skill_cd[i] = 0.0


## Один кадр симуляции: бой держим горячим, реген считает сама игра.
func _tick(combat: bool) -> void:
	if combat:
		GameState.entered_combat()
	GameState._process(DT)
	for i: int in player.skill_cd.size():
		player.skill_cd[i] = maxf(0.0, float(player.skill_cd[i]) - DT)


## Непрерывный бой длительностью `sec`: стреляем при каждом готовом кулдауне.
func _fight(sec: float) -> Dictionary:
	_mage_naked()
	GameState.mana = GameState.max_mana
	var shots := 0
	var dry_t := -1.0
	var min_before := 9999
	var wasted_cd := 0
	for i: int in int(round(sec / DT)):
		var t := float(i) * DT
		_tick(true)
		if float(player.skill_cd[0]) > 0.0:
			continue
		if GameState.mana < PRICE_FIREBOLT:
			wasted_cd += 1
			if dry_t < 0.0:
				dry_t = t
			continue
		min_before = mini(min_before, GameState.mana)
		if player.cast_skill(0):
			shots += 1
	return {"sec": sec, "shots": shots, "dry_t": dry_t, "min_before": min_before,
			"wasted_cd": wasted_cd, "end_mana": GameState.mana,
			"pool": GameState.max_mana}


## Три стычки по 20 с с паузами по 25 с: как мана ведёт себя между боями.
func _skirmishes() -> Dictionary:
	_mage_naked()
	GameState.mana = GameState.max_mana
	var shots: Array = []
	var lows: Array = []
	var highs: Array = []
	for k: int in 3:
		var r := _fight_scoped(20.0)
		shots.append(r["shots"])
		lows.append(r["end"])
		# пауза: тишина, боя нет
		for i: int in int(round(25.0 / DT)):
			_tick(false)
		highs.append(GameState.mana)
	return {"shots": shots, "low_after_fight": lows, "after_pause": highs,
			"pool": GameState.max_mana}


## Бой длиной `sec` без сброса состояния между стычками.
func _fight_scoped(sec: float) -> Dictionary:
	var shots := 0
	var end: int = GameState.mana
	for i: int in int(round(sec / DT)):
		_tick(true)
		if float(player.skill_cd[0]) > 0.0:
			continue
		if GameState.mana >= PRICE_FIREBOLT and player.cast_skill(0):
			shots += 1
		end = GameState.mana
	return {"shots": shots, "end": end}


## Прирост маны за `sec` в бою или в тишине (с нуля).
func _gain(sec: float, combat: bool) -> int:
	_mage_naked()
	GameState.mana = 0
	for i: int in int(round(sec / DT)):
		_tick(combat)
	return GameState.mana


## S0: согласие ручных часов с живыми кадрами движка на отсчёте кулдауна.
func _clock_agreement() -> Dictionary:
	_mage_naked()
	GameState.mana = GameState.max_mana
	var ok: bool = player.cast_skill(0)
	var cd0 := float(player.skill_cd[0])
	await _fr(120)
	return {"cast_ok": ok, "cd_after_cast": cd0, "cd_after_120_frames": float(player.skill_cd[0])}


func _ready() -> void:
	if not await _boot():
		print("T53FAIL boot: мир/игрок не найдены или класс не маг")
		print("T53JSON " + JSON.stringify({"boot": false}))
		get_tree().quit(2)
		return
	out["boot"] = true
	out["head"] = "см. тег стейджа в имени артефакта"

	# S0 — часы
	out["clock"] = await _clock_agreement()

	# S1/S2 — непрерывный бой 60 и 120 с
	out["fight_60"] = _fight(60.0)
	out["fight_120"] = _fight(120.0)

	# S3 — стычки и восстановление между ними
	out["skirmishes"] = _skirmishes()

	# S4 — скорости регена за длинное окно (20 с, старт с нуля)
	out["gain_combat_20"] = _gain(20.0, true)
	out["gain_peace_20"] = _gain(20.0, false)

	# S5 — костёр: реальный вызов _finish()
	_mage_naked()
	GameState.mana = 3
	if world.campfires.is_empty():
		out["campfire"] = -1
	else:
		(world.campfires[0] as Node).call("_finish")
		out["campfire"] = GameState.mana
		out["campfire_pool"] = GameState.max_mana

	# S6 — зелье: лечит HP и не трогает ману
	_mage_naked()
	GameState.mana = GameState.max_mana - 12
	GameState.hp = 1
	GameState.herbs = 2
	world.call("drink_potion")
	out["potion"] = {"hp": GameState.hp, "mana": GameState.mana,
			"pool": GameState.max_mana, "herbs": GameState.herbs}

	# S7 — аффикс «Глубокий колодец» на надетом посохе: +15% от (база + посох)
	_mage_naked()
	GameState.equip_item("weapon", "staff_oak")
	var base_staff: int = GameState.max_mana
	GameState.affixes[GearData.equipped_id(GameState, "weapon")] = ["deepwell"]
	GameState.recalc_max_mana()
	out["deepwell"] = {"pool_no_affix": base_staff, "pool_with_affix": GameState.max_mana,
			"expected": int(round(float(base_staff) * 1.15))}

	# S8 — не-маг: воину мана не положена ни в бою, ни в тишине.
	# Важно: перед сменой класса СНИМАЕМ вещь и гасим афиксы, иначе остаток
	# посоха из S7 даёт воину пул (проверка первого прогона 30.11: воин с
	# надетым mage-посохом и «Колодцем» получил 12 — в живой игре недостижимо,
	# equip_item не пускает посох воину, но мерка обязана быть чистой).
	for slot in ["weapon", "armor", "shield", "relic"]:
		GameState.equip_item(slot, "")
	GameState.affixes = {}
	GameState.class_id = ""
	GameState.set_class("warrior")
	GameState.recalc_max_mana()
	out["warrior_clean"] = {"max_mana": GameState.max_mana, "mana": GameState.mana}
	GameState.mana = 0
	for i: int in int(round(20.0 / DT)):
		_tick(true)
	for i: int in int(round(20.0 / DT)):
		_tick(false)
	out["warrior"] = {"max_mana": GameState.max_mana, "mana": GameState.mana}

	# S9 — легаси-сейв мага без ключа max_mana и с завышенной маной
	var save_path := "user://save_morkheim.json"
	var raw := {
		"v": 4, "class_id": "mage", "level": 3, "seen_intro": true,
		"hp": 6, "max_hp": 6, "mana": 999, "gold": 10, "xp": 0, "xp_next": 60,
	}
	var fa := FileAccess.open(save_path, FileAccess.WRITE)
	if fa != null:
		fa.store_string(JSON.stringify(raw))
		fa.close()
	var loaded: bool = GameState.load_game()
	out["legacy"] = {"loaded": loaded, "class": GameState.class_id,
			"mana": GameState.mana, "max_mana": GameState.max_mana}

	print("T53JSON " + JSON.stringify(out))
	get_tree().quit(0)

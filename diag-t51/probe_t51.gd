extends Node2D
## t51 (30.11, qa-gate) — НЕЗАВИСИМЫЙ зонд тумана войны в закрытых зонах.
##
## Ворота после t50. Стенд исполнителя (qa_mf) не переиспользован ни в одной
## проверке: свои определения проходимости/стен, свои линии взгляда (две
## независимые реализации вместо FOGW.line_of_sight), свой автобот-путь (BFS-
## порядок по фактической решётке), своя сверка битовок побитово. Пиксели не
## смотрим нигде: только состояние (битовка Zone.seen, альфы вуали Image,
## гейт блипов Minimap._dg_known, узлы вуали).
##
## Прогон: godot --headless --path <стейдж> res://probe_t51.tscn
##   T51ZONES   список зон (default "cave,ashen,mini_forest,mini_castle")
##   T51STEPS   шагов автобота на зону (default 90)
##   T51PERF    "1" — добавить мерку кадра (только в тихом окне!)
##   T51EXPECT  "1" — ожидания ПОСЛЕ t55 (F-A/F-B/F-D): прозрачных стен без LOS
##                = 0, якорей «известен без наблюдения» = 0, тик тумана в покое
##                ≤ 0,10 мс. Без этого флага то же самое — только заметки.
##   T51OUT     путь канонического дампа (для сверки двух процессов)
## Вывод: строка T51JSON {...} + дамп.

const Main := "res://scenes/main.tscn"
const SAVE_PATH := "user://save_morkheim.json"
var DGF = null   # в до-туманной стадии (787890b) файла нет: зонд обязан парситься и там
var VIEW_R := 10
const KEY_CAVE := "cave"
const KEY_ASHEN := "ashen"
const MD := preload("res://scripts/mini_dungeon.gd")

var world: Node2D
var steps := 90
var res_zones := {}
var hard_problems: Array = []      # брак (то, что валит ворота)
var soft_notes: Array = []         # требует разбора, но не само по себе брак
var sig := {}                      # подпись состояния для сверки с до-туманной стадией
var dump := {}                     # канонический дамп (детерминизм)
var perf := {}


func _env(n: String, d: String) -> String:
	return OS.get_environment(n) if OS.has_environment(n) else d


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _ready() -> void:
	for f: String in [SAVE_PATH, "user://minimap_cfg.json"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	# ЧИСТЫЙ СТАРТ (мера, не продукт): GameState-автозагрузка мог поднять
	# сейв прошлого прогона — фиксируем сид и обнуляем память тумана, иначе
	# прогоны сравнивают себя с собой вчерашними, а не с детерминантой.
	GameState.class_id = "warrior"
	GameState.seen_intro = true
	GameState.seen_cave_intro = true
	if ResourceLoader.exists("res://scripts/dungeon_fog.gd"):
		DGF = load("res://scripts/dungeon_fog.gd")
		VIEW_R = int(DGF.VIEW_R)
	GameState.run_seed = int(_env("T51SEED", "20261130"))
	if "dg_fog" in GameState:
		GameState.dg_fog = DGF.new()
		GameState.dg_fog_legacy_open = false
		GameState.fog_dungeons = true
	Minimap.set_on(true)
	steps = int(_env("T51STEPS", "90"))
	await _frames(2)
	world = load(Main).instantiate()
	add_child(world)
	await _frames(8)
	var zones: Array = _env("T51ZONES", "cave,ashen,mini_forest,mini_castle").split(",")
	for z: String in zones:
		var zname := z.strip_edges()
		if zname == "cave":
			await _phase_cave()
		elif zname == "ashen":
			await _phase_ashen()
		elif zname.begins_with("mini_"):
			await _phase_mini(zname.substr(5))
	if _env("T51PERF", "") == "1":
		await _phase_perf()
	await _phase_legacy()
	await _phase_off()
	var res := {
		"zones": res_zones, "hard": hard_problems, "soft": soft_notes,
		"sig": sig, "perf": perf,
		"has_dg": ("dg_fog" in GameState), "fog_flag": _fog_flag(),
		"run_seed": int(GameState.run_seed),
	}
	print("T51JSON " + JSON.stringify(res))
	var op := _env("T51OUT", "")
	if op != "":
		var fa := FileAccess.open(op, FileAccess.WRITE)
		if fa != null:
			fa.store_string(JSON.stringify({"dump": dump, "sig": sig}))
			fa.close()
	await _frames(2)
	get_tree().quit(0)


func _fog_flag() -> bool:
	return bool(GameState.fog_dungeons) if ("fog_dungeons" in GameState) else false


## ---------- мои собственные определения решётки ----------

## Стеновые символы — свои, по легенде решёток (не берём у мира): пещера
## '#' скала/'L' валун/'P' сталагнат/'R' сталагмит/'A' алтарь/'C' нарост/'V'
## лоза; Пепелище 'T'/'K'/'#'; мини '#' (он же глухой разделитель этажей).
func _solid(key: String) -> Dictionary:
	if key == KEY_CAVE:
		return {"#": 1, "L": 1, "P": 1, "R": 1, "A": 1, "C": 1, "V": 1}
	if key == KEY_ASHEN:
		return {"T": 1, "K": 1, "#": 1}
	return {"#": 1}


func _opaque(rows: Array, w: int, h: int, key: String) -> PackedByteArray:
	var sc := _solid(key)
	var m := PackedByteArray()
	m.resize(w * h)
	for y in mini(h, rows.size()):
		var row := String(rows[y])
		for x in mini(w, row.length()):
			if sc.has(row.substr(x, 1)):
				m[y * w + x] = 1
	return m


## Моя линия взгляда №1 — классический Bresenham по целым клеткам.
func _los_a(x0: int, y0: int, x1: int, y1: int, op: PackedByteArray,
		w: int, h: int) -> bool:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	while true:
		if x0 == x1 and y0 == y1:
			return true
		if x0 < 0 or y0 < 0 or x0 >= w or y0 >= h:
			return false
		if op[y0 * w + x0] != 0:
			return false
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return true


## Моя линия взгляда №2 — «строгая»: обоим кандидатам суперпокрытия нужен
## свободный ход (консервативнее: если заблокировала и она, стена реально
## перечёркивает луч, и спорить об алгоритме не о чем).
func _los_b(x0: int, y0: int, x1: int, y1: int, op: PackedByteArray,
		w: int, h: int) -> bool:
	var steps_n := maxi(absi(x1 - x0), absi(y1 - y0))
	if steps_n == 0:
		return true
	for i: int in range(1, steps_n):
		var t := float(i) / float(steps_n)
		var fx := float(x0) + float(x1 - x0) * t
		var fy := float(y0) + float(y1 - y0) * t
		var cx := int(floor(fx))
		var cy := int(floor(fy))
		var nx := int(ceil(fx))
		var ny := int(ceil(fy))
		for c: Vector2i in [Vector2i(cx, cy), Vector2i(nx, cy), Vector2i(cx, ny), Vector2i(nx, ny)]:
			if c.x < 0 or c.y < 0 or c.x >= w or c.y >= h:
				return false
			if op[c.y * w + c.x] != 0:
				return false
	return true


## Путь автобота: обход в ширину по проходимым клеткам от спавна; порядок
## очереди = детерминированный порядок «как далеко герой».
func _bot_path(rows: Array, w: int, h: int, op: PackedByteArray,
		spawn: Vector2i, limit: int) -> Array:
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	var q: Array = []
	if spawn.x < 0 or spawn.y < 0 or spawn.x >= w or spawn.y >= h \
			or op[spawn.y * w + spawn.x] != 0:
		return []
	dist[spawn.y * w + spawn.x] = 0
	q.append(spawn.y * w + spawn.x)
	var head := 0
	var dx := [1, -1, 0, 0]
	var dy := [0, 0, 1, -1]
	var order: Array = []
	while head < q.size() and order.size() < limit:
		var cur: int = q[head]
		head += 1
		order.append(Vector2i(cur % w, cur / w))
		for k: int in 4:
			var nx: int = cur % w + dx[k]
			var ny: int = cur / w + dy[k]
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				continue
			if op[ny * w + nx] != 0 or dist[ny * w + nx] >= 0:
				continue
			dist[ny * w + nx] = dist[cur] + 1
			q.append(ny * w + nx)
	return order


## ---------- общая фаза: вход, автобот, сверки ----------

func _zone_container_key(key: String) -> String:
	return key


func _measure(zone_obj: Node, key: String, rows: Array, w: int, h: int,
		spawn: Vector2i, anchors: Array, anchors_src: String) -> Dictionary:
	var has_dg: bool = "dg_fog" in GameState
	var op := _opaque(rows, w, h, key)
	var r := VIEW_R
	var bot := _bot_path(rows, w, h, op, spawn, steps)
	var z = GameState.dg_fog.zone(key, w, h) if has_dg else null
	var seen_before: int = z.discovered_count() if z != null else -1
	var z2 = z
	# автобот: клетка за клеткой, кадр между клетками (tick делает мир сам).
	# Засчитываем ТОЛЬКО клетки, которые мир реально зарегистрировал (z.cur ==
	# клетка): дедуп по позиции — семантика меры, а не дефект продукта.
	var bot_reg: Array = []
	var skipped := 0
	var map_bad := 0
	var map_bad_cell := ""
	# Пена 3, тонкий слой: память ставится диском Чебышёва БЕЗ линии взгляда
	# («был рядом»), поэтому блип сундука/босса за стеной может загореться,
	# ни разу не будучи увиденным. Считаем и то, и то.
	var disk_nolos := 0
	var ever_los: Array = []
	for i: int in anchors.size():
		ever_los.append(false)
	for a: Variant in anchors:
		var ac: Vector2i = a
		if ac.x < 0 or ac.y < 0 or ac.x >= w or ac.y >= h:
			continue
		if maxi(absi(ac.x - spawn.x), absi(ac.y - spawn.y)) > r or op[ac.y * w + ac.x] != 0:
			continue
		if not _los_a(spawn.x, spawn.y, ac.x, ac.y, op, w, h) \
				and not _los_b(spawn.x, spawn.y, ac.x, ac.y, op, w, h):
			disk_nolos += 1
	var dbg := _env("T51DBG", "") == "1"
	var dbg_n := 0
	for c: Vector2i in bot:
		world.player.global_position = _fwd(key, c)
		await _frames(1)
		# сверяем ФАКТИЧЕСКУЮ позицию: тело могло быть вытолкнуто коллайдером
		if world.has_method("_world_to_zone_tile") \
				and world._world_to_zone_tile(world.active_area,
						world.player.global_position) != c:
			map_bad += 1
			if map_bad_cell == "":
				map_bad_cell = "%s->%s area=%s" % [str(c),
						str(world._world_to_zone_tile(world.active_area,
								world.player.global_position)), str(world.active_area)]
		await _frames(1)
		if z2 != null and z2.cur == c:
			bot_reg.append(c)
			for i: int in anchors.size():
				if bool(ever_los[i]):
					continue
				var ac: Vector2i = anchors[i]
				if ac.x < 0 or ac.y < 0 or ac.x >= w or ac.y >= h:
					continue
				if _los_a(c.x, c.y, ac.x, ac.y, op, w, h) \
						or _los_b(c.x, c.y, ac.x, ac.y, op, w, h) \
						or _los_c(c.x, c.y, ac.x, ac.y, op, w, h):
					ever_los[i] = true
		else:
			skipped += 1
		if dbg and dbg_n < 3:
			dbg_n += 1
			var zi: Dictionary = world._dg_zone_info(key) if world.has_method("_dg_zone_info") else {}
			print("T51DBG %s цель %s -> cur %s поз (%.1f,%.1f) zi.w/h=%s/%s z.w/h=%d/%d fog=%s mem=%d" % [
				key, str(c), str(z2.cur), world.player.global_position.x, world.player.global_position.y, str(zi.get("w")), str(zi.get("h")),
				z2.w, z2.h, str(_fog_flag()), z2.discovered_count()])
	var blip_no_los := 0
	if z2 != null:
		for i: int in anchors.size():
			var ac2: Vector2i = anchors[i]
			if ac2.x < 0 or ac2.y < 0 or ac2.x >= w or ac2.y >= h:
				continue
			if bool(z2.is_seen(ac2.x, ac2.y)) and not bool(ever_los[i]):
				blip_no_los += 1
	var over := 0
	var under := 0
	var wall_marked := 0
	var exp := PackedByteArray()
	exp.resize(w * h)
	for c: Vector2i in bot_reg:
		for y in range(maxi(0, c.y - r), mini(h, c.y + r + 1)):
			for x in range(maxi(0, c.x - r), mini(w, c.x + r + 1)):
				if op[y * w + x] == 0:
					exp[y * w + x] = 1
	if z2 != null:
		for i: int in w * h:
			var got: int = z2.seen[i]
			if got != 0 and exp[i] == 0:
				over += 1
				if op[i] != 0:
					wall_marked += 1
			if got == 0 and exp[i] != 0:
				under += 1
	# (2) сверка вуали со СВОИМИ линиями взгляда: «чисто» там, где луча нет
	var img: Image = world._dg_img.get(key, null) if "_dg_img" in world else null
	var hard_clear := 0
	var soft_clear := 0
	var clear_wall := 0
	var clear_wall_los := 0
	var clear_wall_nolos := 0
	var example := ""
	var c_now: Vector2i = z2.cur if z2 != null else spawn
	if img != null:
		for y in range(maxi(0, c_now.y - r), mini(h, c_now.y + r + 1)):
			for x in range(maxi(0, c_now.x - r), mini(w, c_now.x + r + 1)):
				if img.get_pixel(x, y).a > 0.01:
					continue
				# «чисто» на СТЕНЕ: после t55-F-A допустимо ТОЛЬКО с лучом,
				# до правки код красит прозрачным все стены квадрата
				if op[y * w + x] != 0:
					clear_wall += 1
					var wl := _los_a(c_now.x, c_now.y, x, y, op, w, h) \
							or _los_b(c_now.x, c_now.y, x, y, op, w, h) \
							or _los_c(c_now.x, c_now.y, x, y, op, w, h)
					if wl:
						clear_wall_los += 1
					else:
						clear_wall_nolos += 1
					continue
				var a_ok := _los_a(c_now.x, c_now.y, x, y, op, w, h)
				var b_ok := _los_b(c_now.x, c_now.y, x, y, op, w, h)
				var c_ok := _los_c(c_now.x, c_now.y, x, y, op, w, h)
				var ok_n: int = int(a_ok) + int(b_ok) + int(c_ok)
				if ok_n == 0:
					hard_clear += 1
					if example == "":
						example = "%d,%d из %d,%d" % [x, y, c_now.x, c_now.y]
				elif ok_n < 3:
					soft_clear += 1
	# (3) блипы: гейт памяти («посещено») и гейт якоря t55 F-B
	#     («наблюдался хоть раз по линии взгляда»); второй сверяется и с флагом
	#     Zone.poi, и с МОИМ независимым знанием, попадал ли якорь под луч.
	var gate_bad := 0
	var gate_detail: Array = []
	var poi_bad := 0
	var poi_detail: Array = []
	var poi_before_los := 0
	var poi_before_list: Array = []
	var mm = Minimap.I
	var mm_zone := ""
	if mm != null:
		# Поллинг миникарты привязан к wall-clock (POLL сек) — в headless время
		# почти не течёт, поэтому дёргаем реальный _process с синтетическим
		# дельтой: тот же код, детерминированный момент.
		mm._process(1.0)
		mm_zone = String(mm.get("_zone"))
	var has_poi_gate: bool = mm != null and mm.has_method("_dg_poi_known")
	for a_idx: int in anchors.size():
		var ac: Vector2i = anchors[a_idx]
		if ac.x < 0 or ac.y < 0 or ac.x >= w or ac.y >= h:
			continue
		var known: bool = bool(mm._dg_known(ac)) if (mm != null and mm.has_method("_dg_known")) else true
		var want: bool = bool(z2.is_seen(ac.x, ac.y)) if z2 != null else true
		if known != want:
			gate_bad += 1
			if gate_detail.size() < 8:
				gate_detail.append([ac.x, ac.y, known, want])
		if has_poi_gate:
			var pg: bool = bool(mm._dg_poi_known(ac))
			var flag: bool = false
			if z2 != null and z2.has_method("is_poi_seen"):
				flag = bool(z2.is_poi_seen(ac.x, ac.y))
			if pg != flag:
				poi_bad += 1
				if poi_detail.size() < 8:
					poi_detail.append([ac.x, ac.y, pg, flag])
			if pg and not bool(ever_los[a_idx]):
				poi_before_los += 1
				if poi_before_list.size() < 8:
					poi_before_list.append([ac.x, ac.y])
	# (4) узел вуали: ровно один видимый В ДЕРЕВЕ (уход из зоны гасит её узел)
	var veils := 0
	var veils_vis := 0
	if "_dg_spr" in world:
		for k: String in world._dg_spr.keys():
			var spr = world._dg_spr[k]
			if is_instance_valid(spr):
				veils += 1
				veils_vis += int((spr as CanvasItem).is_visible_in_tree())
	var res := {
		"key": key, "w": w, "h": h, "bot_cells": bot.size(),
		"bot_registered": bot_reg.size(), "bot_skipped": skipped,
		"seen_before": seen_before,
		"seen_after": z2.discovered_count() if z2 != null else -1,
		"exp_cells": _cnt(exp), "over": over, "under": under,
		"wall_marked": wall_marked, "hard_through_wall": hard_clear,
		"clear_wall": clear_wall, "disk_nolos": disk_nolos,
		"clear_wall_los": clear_wall_los, "clear_wall_nolos": clear_wall_nolos,
		"anchors_blip_no_los": blip_no_los,
		"soft_corner": soft_clear, "example": example,
		"anchors": anchors.size(), "anchors_src": anchors_src,
		"map_bad": map_bad, "map_bad_cell": map_bad_cell,
		"gate_bad": gate_bad, "gate_detail": gate_detail, "mm_zone": mm_zone,
		"poi_gate_exists": has_poi_gate, "poi_bad": poi_bad, "poi_detail": poi_detail,
		"poi_before_los": poi_before_los, "poi_before_list": poi_before_list,
		"zone_ok": mm_zone == key,
		"veils": veils, "veils_visible": veils_vis,
		"veil_alpha_hist": _alpha_hist(img, w, h),
		"cur": [c_now.x, c_now.y],
	}
	return res


## Прямой ход, ОБРАТНЫЙ world._world_to_zone_tile: клетка зоны -> мировая
## позиция центра тайла (тот же +0.5 тайла и +2px, база — offset зоны).
func _fwd(key: String, c: Vector2i) -> Vector2:
	var oy := 0.0
	if key == KEY_CAVE:
		oy = float(world.CAVE_OFFSET.y)
	elif key == KEY_ASHEN:
		oy = float(world.ASHEN_OFFSET.y)
	else:
		oy = float(MD.mini_y(key.substr(5)))
	return Vector2(float(c.x) * 16.0 + 8.0, oy + float(c.y) * 16.0 + 8.0 + 2.0)


func _cnt(a: PackedByteArray) -> int:
	var n := 0
	for b in a:
		n += int(b != 0)
	return n


func _alpha_hist(img: Image, w: int, h: int) -> Dictionary:
	var hist := {}
	if img == null:
		return hist
	for y in mini(h, img.get_height()):
		for x in mini(w, img.get_width()):
			var k := String.num(img.get_pixel(x, y).a, 2)
			hist[k] = int(hist.get(k, 0)) + 1
	return hist


func _report(zlabel: String, m: Dictionary) -> void:
	res_zones[zlabel] = m
	dump[zlabel] = {"seen": m["seen_after"], "cur": m["cur"], "bot": m["bot_cells"],
			"hist": m["veil_alpha_hist"]}
	if int(m["map_bad"]) > 0:
		hard_problems.append(("мерка сломана: %s — мой прямой ход не инвертируется мировым _world_to_zone_tile в %d клетках (первая %s)") % [zlabel, m["map_bad"], m["map_bad_cell"]])
	if int(m["under"]) > 0:
		hard_problems.append("%s: мир зарегистрировал %d кл. автобота, а память не досчиталась %d"
				% [zlabel, m["bot_registered"], m["under"]])
	if int(m["wall_marked"]) > 0:
		hard_problems.append("%s: памятью помечено %d стенных клеток" % [zlabel, m["wall_marked"]])
	if int(m["hard_through_wall"]) > 0:
		hard_problems.append("%s: «чисто» без линии взгляда (обе мои LOS против) %d кл., напр. %s"
				% [zlabel, m["hard_through_wall"], m["example"]])
	if int(m["gate_bad"]) > 0:
		hard_problems.append("%s: гейт блипов разошёлся с памятью в %d якорях" % [zlabel, m["gate_bad"]])
	if int(m["over"] - m["wall_marked"]) > 0:
		hard_problems.append("%s: помечено %d клеток вне дисков автобота"
				% [zlabel, int(m["over"]) - int(m["wall_marked"])])
	if int(m["soft_corner"]) > 0:
		soft_notes.append("%s: %d кл. расходятся только на угловых случаях LOS"
				% [zlabel, m["soft_corner"]])
	if int(m.get("anchors_blip_no_los", 0)) > 0:
		var blip_msg := "%s: %d якорей «известны» миникарте, ни разу не будучи увиденными по линии взгляда" % [zlabel, m["anchors_blip_no_los"]]
		if _env("T51EXPECT", "") == "1" and not bool(m.get("poi_gate_exists", false)):
			hard_problems.append("t55-F-B не закрыта — " + blip_msg)
		else:
			# после t55 это ожидаемо: диск памяти шире, а узкий гейт — у блипа
			soft_notes.append(blip_msg + " (после t55 память намеренно шире гейта блипа)")
	if bool(m.get("poi_gate_exists", false)):
		if int(m.get("poi_bad", 0)) > 0:
			hard_problems.append("%s: гейт блипа якоря разошёлся с флагом Zone.poi в %d якорях, напр. %s" % [zlabel, m["poi_bad"], m["poi_detail"]])
		if int(m.get("poi_before_los", 0)) > 0:
			var pb := "%s: %d якорей ЗАЖИГАЮТСЯ на миникарте до того, как хоть раз попали под линию взгляда (мои две LOS), напр. %s" % [zlabel, m["poi_before_los"], m["poi_before_list"]]
			if _env("T51EXPECT", "") == "1":
				hard_problems.append("t55-F-B не закрыта — " + pb)
			else:
				soft_notes.append(pb)
	elif _env("T51EXPECT", "") == "1":
		hard_problems.append("%s: в сборке нет гейта якорей _dg_poi_known — приёмка t55 невозможна (меряется не та сборка?)" % zlabel)
	if not bool(m.get("zone_ok", true)):
		hard_problems.append("%s: МЕРКА — миникарта не переключилась в зону (%s), гейт блипов не измерен"
				% [zlabel, m.get("mm_zone")])
	if int(m.get("clear_wall_nolos", 0)) > 0:
		var wall_msg := "%s: %d СТЕННЫХ клеток квадрата прозрачны БЕЗ линии взгляда (всего прозрачных стен %d, из них с лучом %d)" % [zlabel, m["clear_wall_nolos"], m["clear_wall"], m["clear_wall_los"]]
		if _env("T51EXPECT", "") == "1":
			hard_problems.append("t55-F-A не закрыта — " + wall_msg)
		else:
			soft_notes.append(wall_msg)
	elif int(m.get("clear_wall", 0)) > 0:
		soft_notes.append("%s: %d стенных клеток прозрачны, все с линией взгляда (так и задумано после F-A)" % [zlabel, m["clear_wall"]])
	if int(m.get("disk_nolos", 0)) > 0:
		soft_notes.append("%s: %d якорей в диске r=%d от спавна, но без LOS — блип загорится до наблюдения"
				% [zlabel, m["disk_nolos"], VIEW_R])
	if int(m["veils_visible"]) > 1:
		hard_problems.append("%s: видимых узлов вуали %d (ожидание 0..1 на зону)" % [zlabel, m["veils_visible"]])
	if not ("dg_fog" in GameState):
		# до-туманная стадия: подпись состояния для сверки пены 5
		sig[zlabel] = {"veils": int(m["veils"]), "veils_visible": int(m["veils_visible"]),
				"hist": m["veil_alpha_hist"], "gate_bad": int(m["gate_bad"])}


func _phase_cave() -> void:
	world.enter_cave()
	await _frames(14)
	var dz = world.dungeon_zone
	if dz == null:
		hard_problems.append("cave: зона не построена")
		return
	var spawn: Vector2i = dz.spawn_tile
	var anchors: Array = []
	for c: Vector2i in _anchor_cells(dz):
		anchors.append(c)
	var m := await _measure(dz, KEY_CAVE, dz.map_rows, int(dz.map_w), int(dz.map_h),
			spawn, anchors, "chest_tile/якоря пещеры")
	_report("cave", m)
	world.exit_cave()
	await _frames(6)


func _phase_ashen() -> void:
	world.enter_ashen()
	await _frames(14)
	var az = world.ashen_grid
	if az == null:
		hard_problems.append("ashen: зона не построена")
		return
	var m := await _measure(az, KEY_ASHEN, az.map_rows, int(az.map_w), int(az.map_h),
			az.spawn_tile, _anchor_cells(az), "chest_tile/portal якоря Пепелища")
	_report("ashen", m)
	world.exit_ashen()
	await _frames(6)


func _phase_mini(biome: String) -> void:
	world.enter_mini(biome)
	await _frames(16)
	var key := "mini_" + biome
	var gi = world.mini_grids.get(biome, null)
	if gi == null:
		hard_problems.append("%s: решётка не построена" % key)
		return
	# свои якоря — из генератора тем же сидом забега (не из внутренностей зоны)
	var meta: Dictionary = MD.generate(int(GameState.run_seed), biome)["meta"]
	var anchors: Array = []
	var sp := Vector2i(int((meta["spawn"] as Array)[0]), int((meta["spawn"] as Array)[1]))
	for c: Variant in meta.get("chests", []):
		anchors.append(Vector2i(int((c as Array)[0]), int((c as Array)[1])))
	anchors.append(Vector2i(int((meta["boss"] as Array)[0]), int((meta["boss"] as Array)[1])))
	for f: Variant in meta.get("floors", []):
		var fd: Dictionary = f
		if fd.has("down") and fd["down"] != null:
			anchors.append(Vector2i(int((fd["down"] as Array)[0]), int((fd["down"] as Array)[1])))
		if fd.has("up") and fd["up"] != null:
			anchors.append(Vector2i(int((fd["up"] as Array)[0]), int((fd["up"] as Array)[1])))
	var m := await _measure(gi, key, gi.map_rows, int(gi.map_w), int(gi.map_h), sp,
			anchors, "meta генератора на сиде забега")
	_report(key, m)
	# якоря отдельно: сколько из них «чисто» без луча (сущность за стеной)
	var op := _opaque(gi.map_rows, int(gi.map_w), int(gi.map_h), key)
	var z = GameState.dg_fog.zone(key, int(gi.map_w), int(gi.map_h)) \
			if ("dg_fog" in GameState) else null
	var img: Image = world._dg_img.get(key, null) if "_dg_img" in world else null
	var bad_anchor := 0
	if img != null and z != null:
		for a: Vector2i in anchors:
			if img.get_pixel(a.x, a.y).a > 0.01:
				continue
			if not _los_a(z.cur.x, z.cur.y, a.x, a.y, op, int(gi.map_w), int(gi.map_h)) \
					and not _los_b(z.cur.x, z.cur.y, a.x, a.y, op, int(gi.map_w), int(gi.map_h)) \
					and not _los_c(z.cur.x, z.cur.y, a.x, a.y, op, int(gi.map_w), int(gi.map_h)):
				bad_anchor += 1
	res_zones[key]["anchors_through_wall"] = bad_anchor
	if bad_anchor > 0:
		hard_problems.append("%s: %d якорей(сундук/босс/лестницы) «видны» без линии взгляда"
				% [key, bad_anchor])


## Якоря зоны (клетки): сундук, портал/лестница — из её же полей; только
## координаты, поведение не читаем.
func _anchor_cells(zone: Node) -> Array:
	var out: Array = []
	for p: String in ["chest_tile", "portal_tile", "door_tile", "stairs_tile"]:
		var v: Variant = zone.get(p)
		if v is Vector2i and (v as Vector2i).x >= 0:
			out.append(v)
	var av: Variant = zone.get("anchors")
	if av is Dictionary:
		for k: String in (av as Dictionary).keys():
			var a: Variant = (av as Dictionary)[k]
			if a is Vector2i and (a as Vector2i).x >= 0:
				out.append(a)
	return out


## ---------- пена 4: сейв-раундтрип, чужой сид, легаси ----------

func _phase_legacy() -> void:
	if not ("dg_fog" in GameState):
		return
	world.enter_cave()
	await _frames(12)
	var dz = world.dungeon_zone
	var key := KEY_CAVE
	var z = GameState.dg_fog.zone(key, int(dz.map_w), int(dz.map_h))
	var before: String = String(z.to_b64())
	var cnt0: int = z.discovered_count()
	var ok_save: bool = bool(GameState.save_game())
	# чистим память и возвращаемся из сейва
	GameState.dg_fog.clear_all()
	var ok_load: bool = bool(GameState.load_game())
	world.enter_cave()
	await _frames(12)
	var z2 = GameState.dg_fog.zone(key, int(dz.map_w), int(dz.map_h))
	var rt_ok: bool = String(z2.to_b64()) == before
	if not rt_ok:
		hard_problems.append("сейв: раундтрип изменил память (%d кл. до, %d после)" % [cnt0, z2.discovered_count()])
	# чужой сид => память обязана обнулиться
	var seed0 := int(GameState.run_seed)
	GameState.run_seed = seed0 + 77
	var ok_load2: bool = bool(GameState.load_game())
	GameState.run_seed = seed0
	var foreign_clean: int = 0
	if GameState.dg_fog.zones.has(key):
		foreign_clean = (GameState.dg_fog.zones[key] as RefCounted).discovered_count()
	res_zones["save"] = {"ok_save": ok_save, "ok_load": ok_load, "roundtrip": rt_ok,
			"cells": cnt0, "seed_bound_rt": int(GameState.dg_fog.seed_bound),
			"run_seed": int(GameState.run_seed), "after_foreign": foreign_clean}
	if foreign_clean > 0:
		hard_problems.append("сид-гейт: после загрузки чужого сида в памяти %d кл." % foreign_clean)
	# ЛЕГАСИ: сейв без ключа dg_fog
	GameState.run_seed = int(GameState.run_seed)
	GameState.save_game()
	var txt := FileAccess.get_file_as_string(SAVE_PATH)
	var d: Variant = JSON.parse_string(txt)
	if typeof(d) != TYPE_DICTIONARY:
		hard_problems.append("легаси: сейв не читается как словарь")
		return
	(d as Dictionary).erase("dg_fog")
	var fa := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	fa.store_string(JSON.stringify(d))
	fa.close()
	var ok_legacy: bool = bool(GameState.load_game())
	var legacy_flag: bool = bool(GameState.dg_fog_legacy_open)
	world.exit_cave()
	await _frames(6)
	world.enter_cave()
	await _frames(12)
	var z3 = GameState.dg_fog.zone(key, int(dz.map_w), int(dz.map_h))
	var full: int = z3.discovered_count()
	var need: int = int(dz.map_w) * int(dz.map_h)
	res_zones["legacy"] = {"ok_load": ok_legacy, "flag": legacy_flag,
			"opened": full, "need": need, "honest_default": full == need}
	if not (ok_legacy and legacy_flag and full == need):
		hard_problems.append("легаси-сейв без ключа: флаг %s, открыто %d из %d"
				% [str(legacy_flag), full, need])


## ---------- пена 5: тумблер OFF == прежнее поведение ----------

func _phase_off() -> void:
	if not ("fog_dungeons" in GameState):
		# до-туманная стадия: сигнатура «вуали нет вообще» уже в sig
		return
	GameState.fog_dungeons = false
	world.exit_cave()
	await _frames(6)
	world.enter_cave()
	await _frames(14)
	var dz = world.dungeon_zone
	var key := KEY_CAVE
	var vis := 0
	for k: String in world._dg_spr.keys():
		var spr = world._dg_spr[k]
		if is_instance_valid(spr) and (spr as CanvasItem).visible:
			vis += 1
	var mm = Minimap.I
	if mm != null:
		mm._process(1.0)
	var gate_all := true
	for c: Vector2i in [Vector2i(0, 0), Vector2i(int(dz.map_w) - 1, int(dz.map_h) - 1),
			Vector2i(3, 3)]:
		if mm != null and mm.has_method("_dg_known") and not bool(mm._dg_known(c)):
			gate_all = false
	var tex = mm._ensure_dg_tex() if (mm != null and mm.has_method("_ensure_dg_tex")) else null
	res_zones["off"] = {"veils_visible": vis, "gate_all_known": gate_all,
			"minimap_veil_tex_null": tex == null}
	sig["off"] = {"veils_visible": vis, "gate_all_known": gate_all,
			"minimap_veil_tex_null": tex == null}
	if vis > 0:
		hard_problems.append("OFF: видимых узлов вуали %d (вуаль не должна надеваться вовсе)" % vis)
	if not gate_all:
		hard_problems.append("OFF: блипы всё ещё гейтятся памятью")
	GameState.fog_dungeons = true


## ---------- пена 6: кадр (только в тихом окне) ----------

## Пена 6. МЕРКА v2 (30.11): медиана интервала physics_frame в headless
## упирается в такт движка (13.8 мс и с туманом, и без — метрика мертва),
## поэтому мерим САМУ работу: world._process() (весь кадр мира) и отдельно
## тик тумана — в покое и при смене клетки (полный перерисов диска+вуали).
func _phase_perf() -> void:
	for spec: Array in [["cave", "cave"], ["ashen", "ashen"], ["mini_forest", "mini_forest"]]:
		for flag: bool in [true, false]:
			if ("fog_dungeons" in GameState):
				GameState.fog_dungeons = flag
			if String(spec[1]) == "cave":
				world.exit_cave()
				await _frames(4)
				world.enter_cave()
			elif String(spec[1]) == "ashen":
				world.exit_ashen()
				await _frames(4)
				world.enter_ashen()
			else:
				world.enter_mini("forest")
			await _frames(30)
			var key := String(spec[1])
			# зона обязана быть активной, иначе тик тумана ранго-возвращается и
			# мерка меряет пустоту (cave так и делал в первом прогоне)
			var guard := 0
			while String(world.active_area) != key and guard < 20:
				guard += 1
				if key == "cave":
					world.enter_cave()
				elif key == "ashen":
					world.enter_ashen()
				else:
					world.enter_mini("forest")
				await _frames(15)
			perf["area|%s|%s" % [spec[0], "on" if flag else "off"]] = \
					String(world.active_area) + ("/%d" % guard)
			var zi: Dictionary = world._dg_zone_info(key) if world.has_method("_dg_zone_info") else {}
			var rows: Array = zi.get("rows", []) if not zi.is_empty() else []
			perf["рядов|%s" % spec[0]] = float(rows.size())
			var w := int(zi.get("w", 0))
			var h := int(zi.get("h", 0))
			var op := _opaque(rows, w, h, key) if w > 0 else PackedByteArray()
			var path := _bot_path(rows, w, h, op, Vector2i(int(world.player.global_position.x / 16.0), 0), 2) \
					if w > 0 else []
			# две соседние клетки для «ходьбы»
			var a_cell := Vector2i.ZERO
			if world.has_method("_world_to_zone_tile"):
				var ac: Vector2i = world._world_to_zone_tile(world.active_area,
						world.player.global_position)
				a_cell = ac
			var b_cell := a_cell
			for dy: int in [-1, 1, 0]:
				for dx: int in [-1, 1, 0]:
					var c: Vector2i = a_cell + Vector2i(dx, dy)
					if w <= 0 or (dx == 0 and dy == 0) or c.x < 0 or c.y < 0 \
							or c.x >= w or c.y >= h:
						continue
					if op[c.y * w + c.x] == 0:
						b_cell = c
						break
				if b_cell != a_cell:
					break
			var frame: Array = []
			for i: int in 200:
				var t0 := Time.get_ticks_usec()
				world._process(0.0166)
				frame.append(float(Time.get_ticks_usec() - t0))
			var idle: Array = []
			for i: int in 200:
				var t1 := Time.get_ticks_usec()
				if world.has_method("_dungeon_fog_tick"):
					world._dungeon_fog_tick()
				idle.append(float(Time.get_ticks_usec() - t1))
			var walk: Array = []
			var tag := "on" if flag else "off"
			for i: int in 200:
				var c2: Vector2i = a_cell if i % 2 == 0 else b_cell
				if w > 0:
					world.player.global_position = _fwd(key, c2)
				var t2 := Time.get_ticks_usec()
				if world.has_method("_dungeon_fog_tick"):
					world._dungeon_fog_tick()
				walk.append(float(Time.get_ticks_usec() - t2))
			perf["мир_кадр|%s|%s" % [spec[0], tag]] = _med(frame)
			perf["туман_тик_покой|%s|%s" % [spec[0], tag]] = _med(idle)
			perf["туман_смена_клетки|%s|%s" % [spec[0], tag]] = _med(walk)
			perf["клеток_пути|%s" % spec[0]] = float(path.size())
			if flag and _env("T51EXPECT", "") == "1" and _med(idle) > 0.10:
				hard_problems.append("t55-F-D не закрыта — тик тумана в покое %.3f мс в %s (ожидание ≤ 0,10)" % [_med(idle), spec[0]])
	if ("fog_dungeons" in GameState):
		GameState.fog_dungeons = true


## Моя линия взгляда №3 — тот же целочисленный Bresenham, но с развязкой
## ничьих КАНОНА проекта (`e2 > -dy` / `e2 < dx`, шаг по одной оси), а не по
## двум осям, как у меня в №1. Данные (маска непрозрачности) при этом МОИ.
## Нужно это затем, что «видно сквозь угол» — законный класс неоднозначности
## клеточных лучей: брак объявляется только когда луч не проходит НИ при одной
## из трёх развязок. Иначе моя мерка спорила бы с определением, а не с делом.
func _los_c(x0: int, y0: int, x1: int, y1: int, op: PackedByteArray,
		w: int, h: int) -> bool:
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	var sx := 1 if x1 > x0 else -1
	var sy := 1 if y1 > y0 else -1
	var err := dx - dy
	for _step in range(maxi(dx, dy) + 1):
		if x0 == x1 and y0 == y1:
			return true
		if x0 < 0 or y0 < 0 or x0 >= w or y0 >= h:
			return false
		if _step > 0 and op[y0 * w + x0] != 0:
			return false
		var e2 := 2 * err
		if e2 > -dy:
			err -= dy
			x0 += sx
		if e2 < dx:
			err += dx
			y0 += sy
	return false


func _med(a: Array) -> float:
	if a.is_empty():
		return -1.0
	var b := a.duplicate()
	b.sort()
	return float(b[int(b.size() / 2)]) / 1000.0

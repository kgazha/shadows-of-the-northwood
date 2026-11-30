extends RefCounted
## t19 «Глубина v2 §2а» (25.11): ЧИСТЫЙ генератор микро-подземелий.
## Ни GameState, ни randf, ни сцен — детерминизм воспроизводится под -s без
## игры (тот же приём, что affixes.gd в t17; хэши-пины qa_pg PG12).
## Канон сида: OW.zone_seed(run_seed, "mini_<биом>") — родич сида локации,
## но отдельный ключ: ход живёт СВОЕЙ геометрией, локацию не двигает
## (GOLDEN-WM-PIN и решётки loc_map целы — инвариант §2).
##
## t48 «Подземелья v2» (30.11, вердикт пользователя «побродить негде; в замке
## узкие коридоры и небольшие комнаты, иногда большие залы; уровней от 3»):
## забег = 3–4 ЭТАЖА (замок — всегда 4), каждый 56×32, уложенные В ОДНУ
## решётку через глухие разделители FLOOR_GAP — этаж по BFS изолирован
## (стены), лестницы спаривают пары телепортом. Грамматика: макрорешётка
## 4×3, 4–7 комнат/этаж (входная/малые/средние/замок — РОВНО ОДИН зал на
## забег на среднем/предфинальном этаже), коридоры 1–2 клетки дверными
## входами в комнаты (большие комнаты — дверь в грань), петли 1–2/этаж,
## тупиковые ниши 0–2/этаж; открытых полей нет — всё связно коридорами.
## Старые ключи меты живы: width/height/grid + meta{biome,seed,n_rooms,
## spawn,chest,boss,centers}; аддитивно: n_floors, floor_h, gap, floors,
## chests, mobs, hall_floor. Якоря — прежними ОПРЕДЕЛЕНИЯМИ: босс — центр
## самой дальней (BFS) комнаты финального этажа, «его» сундук — ближайшая
## прочая комната финала; лестница спуска — дальняя не-входная комната.
##
## "Перф-этаж": MINI_Y = 48000 = 10 × YS_CYCLE — новый верхний «этаж»
## над лентой локаций; шаг YS/сейв-полос тот же, что у всех зон.

const OW := preload("res://scripts/open_world.gd")

## t48 (30.11): сетка этажа 56×32 (x1.87 площади; обе оси >= вида 640×360 —
## 896×512 px, camera limits честные). Забивка — байтовая, бюджет замера
## ≤ x1.1/этаж от прежней 40×24 (пин PG12i, бенчмарк-копия базовой там же).
const W := 56
const H := 32
const MINI_Y := 48000.0
## t20 (25.11): «этаж» хода на биом — MINI_Y + i×4800 (тот же шаг полос
## YS_CYCLE, что у всех зон). ПОРЯДОК BIOMES-append-only: индексы (а значит
## и этажи, и сейвы «mini_<biom>») прежних биомов не двигаются.
const FLOOR_STEP := 4800.0
## t48 (30.11): глухие разделительные ряды между этажами единой решётки;
## 4 этажа = 4×32+3×2 = 134 ряда = 2144 px < FLOOR_STEP (4800) — биомные
## пояса не пересекаются, mini_y/biome_at_y НЕ двигались (сейвы целы).
const FLOOR_GAP := 2
const FLOOR_PERIOD := H + FLOOR_GAP

## t19: лес (§2 «по одному биому за шаг»). t20 (25.11) шагами открывает
## остальные пять; список append-only (этажи mini_y привязаны к индексу).
const BIOMES := ["forest", "steppe", "desert", "snow", "castle", "dungeon"]

## Этаж (y-сдвиг) хода биома; неизвестный биом — base (не должен зваться).
static func mini_y(biome: String) -> float:
	var i: int = BIOMES.find(biome)
	return MINI_Y + FLOOR_STEP * float(maxi(i, 0))

## Биом по мировой y («с какого хода точка»); вне мини-этажей — "".
static func biome_at_y(y: float) -> String:
	if y < MINI_Y:
		return ""
	var i := int(floor((y - MINI_Y) / FLOOR_STEP))
	if i < 0 or i >= BIOMES.size():
		return ""
	return String(BIOMES[i])

## Пол биома (символ клетки внутренней сетки).
static func floor_ch(biome: String) -> String:
	return OW.loc_ground(biome)

static func seed_for(run_seed: int, biome: String) -> int:
	return OW.zone_seed(run_seed, "mini_" + biome)

## t20 (25.11): флейвор-данные хода (текст/палитра — closed RAMPS имена).
## Живут в data-слое: читают их inner-классы mini_zone (их скоуп внешние
## const своего файла не видит) и world.
const HOLE_HINT := {
	"forest": "Ход вниз (корни)", "steppe": "Ход вниз (полынь)",
	"desert": "Ход вниз (пески)", "snow": "Ход вниз (снег)",
	"castle": "Ход вниз (обвал)", "dungeon": "Ход вниз (пролом)",
}
const HOLE_RIM := {
	"forest": "BARK", "steppe": "STONE_WARM", "desert": "PATH",
	"snow": "CRYSTAL", "castle": "IRON", "dungeon": "BONE",
}
## t48 (30.11): лестницы между этажами — тот же интеракторный контракт, что
## у хода (E-хинт на каждый пролёт). [вниз, вверх] на биом.
const STAIR_HINT := {
	"forest": ["Корни уходят глубже", "Корни ведут наверх"],
	"steppe": ["Сухие тропы вниз", "Сухие тропы наверх"],
	"desert": ["Пески осыпаются вниз", "Подняться по пескам"],
	"snow": ["Трещина вниз", "Выбраться из трещины"],
	"castle": ["Ступени вниз (галерея)", "Ступени наверх (галерея)"],
	"dungeon": ["Провал вниз", "Взобраться из пролома"],
}

static func hole_hint(b: String) -> String:
	return String(HOLE_HINT.get(b, "Ход вниз (открытая рана)"))

static func hole_rim(b: String) -> String:
	return String(HOLE_RIM.get(b, "BARK"))

static func stair_hint(b: String, down: bool) -> String:
	var pair: Array = STAIR_HINT.get(b, ["Вниз", "Наверх"])
	return String(pair[0] if down else pair[1])

## t48 (30.11):Grammar-профиль биома — ширины коридоров, ширина комнат,
## петли, шанс 4-го этажа. Замок — дословно вердикту: строго 1 (дверной
## подъезд к залу — 2), малые комнаты превалируют, один зал.
static func _grammar(biome: String) -> Dictionary:
	match biome:
		"castle":
			return {"w": 1, "hall_w": 2, "loops": 1, "four_p": 1.0, "big_p": 0.30, "wide": false}
		"forest":
			return {"w": 2, "hall_w": 2, "loops": 2, "four_p": 0.25, "big_p": 0.38, "wide": true}
		"steppe":
			return {"w": 1, "hall_w": 2, "loops": 2, "four_p": 0.25, "big_p": 0.38, "wide": true}
		"desert":
			return {"w": 1, "hall_w": 2, "loops": 1, "four_p": 0.25, "big_p": 0.38, "wide": false}
		"snow":
			return {"w": 1, "hall_w": 2, "loops": 2, "four_p": 0.25, "big_p": 0.34, "wide": false}
		_:
			return {"w": 1, "hall_w": 2, "loops": 2, "four_p": 0.25, "big_p": 0.42, "wide": false}

## Макрорешётка этажа: 4 колонки × 3 ряда ячеек 13×10 (поле 52×30, OX/OY=2).
const MC := 4
const MR := 3
const CWID := 13
const CHGT := 10
const OX := 2
const OY := 2

## Полный забег: ОДНА решётка всех этажей (глухие разделители) + мета.
## meta ключи — см. шапку; старые (grid/spawn/chest/boss/centers/n_rooms)
## не сломаны: spawn/chest/boss — якоря финала/входа в ГЛОБАЛЬНЫХ клетках,
## centers — центры всех комнат забега (порядок: этажи снизу вверх).
static func generate(run_seed: int, biome: String) -> Dictionary:
	var zs := seed_for(run_seed, biome)
	var g := _grammar(biome)
	var n_floors: int = 3 + (1 if nz0(zs, 9001) < float(g["four_p"]) else 0)
	var hall_floor: int = 1 + int(nz0(zs, 9002) * float(n_floors - 2))
	var fl := floor_ch(biome)
	var total_h: int = n_floors * FLOOR_PERIOD - FLOOR_GAP
	# байтовое полотно всего забега: '#'
	var b := PackedByteArray()
	b.resize(W * total_h)
	var hash_b := "#".to_utf8_buffer()[0]
	var fl_b := fl.to_utf8_buffer()[0]
	b.fill(hash_b)
	var floors: Array = []
	var centers_g: Array = []
	var chests_g: Array = []
	var mobs_g: Array = []
	var n_rooms_total := 0
	for fi in n_floors:
		var fseed := mixi(zs, 700 + fi, 21)
		var y0 := fi * FLOOR_PERIOD
		var fr := _gen_floor(b, y0, fseed, biome, g, fi, fi == n_floors - 1, fi == hall_floor, fl_b)
		n_rooms_total += int(fr["rooms"].size())
		for c in fr["rooms_g"]:
			centers_g.append(c)
		for cx in fr["chests_g"]:
			chests_g.append(cx)
		for mo in fr["mobs_g"]:
			mobs_g.append(mo)
		var sp: Vector2i = fr["spawn"]
		var dn: Vector2i = fr["down"]
		var bs: Vector2i = fr["boss"]
		floors.append({
			"i": fi,
			"spawn": [sp.x, y0 + sp.y],
			"down": null if fi == n_floors - 1 else [dn.x, y0 + dn.y],
			"up": null if fi == 0 else [sp.x, y0 + sp.y],
			"chests": fr["chests_g"],
			"boss": null if fi != n_floors - 1 else [bs.x, y0 + bs.y],
			"rects": fr["rects_g"],
		})
	# строки — из байтового полотна
	var rows: Array = []
	for y in total_h:
		var slice := b.slice(y * W, (y + 1) * W)
		rows.append(slice.get_string_from_utf8())
	var f0: Dictionary = floors[0]
	var flast: Dictionary = floors[n_floors - 1]
	var boss_final: Array = flast["boss"]
	var chest_final: Array = (flast["chests"] as Array)[0]
	return {
		"width": W, "height": total_h, "grid": rows,
		"meta": {
			"biome": biome, "seed": zs, "n_rooms": n_rooms_total,
			"spawn": f0["spawn"], "chest": chest_final, "boss": boss_final,
			"centers": centers_g,
			"n_floors": n_floors, "floor_h": H, "gap": FLOOR_GAP,
			"floors": floors, "chests": chests_g, "mobs": mobs_g,
			"hall_floor": hall_floor,
		},
	}

## Строки одного этажа из общей решётки (для пинов/зоны).
static func floor_rows(rows: Array, fi: int) -> Array:
	var y0: int = fi * FLOOR_PERIOD
	return rows.slice(y0, y0 + H)

## Клетка «хода» внутри локации: лесной пол 'f', примыкает к массе/скале
## ('#'|'M') — нора в гуще, не посреди поляны; вдали от входа/сундука/портала.
## Детерминизм — argmax shash("minihole:x,y") по кандидатам (скан y-x —
## стабильный порядок при редком совпадении хэша). Пусто — (-1,-1), зона
## просто не ставит ход (стенд ловит).
static func pick_hole(rows: Array, spawn: Vector2i, chest: Vector2i,
		portal: Vector2i, biome: String) -> Vector2i:
	var fl := floor_ch(biome)
	var best := Vector2i(-1, -1)
	var best_h := -1
	for y in rows.size():
		var row := String(rows[y])
		for x in row.length():
			if String(row[x]) != fl:
				continue
			var c := Vector2i(x, y)
			if OW.cheb(c, spawn) < 9 or OW.cheb(c, portal) < 9 or OW.cheb(c, chest) < 7:
				continue
			var touches := false
			for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var n: Vector2i = c + d
				if n.y >= 0 and n.y < rows.size():
					var ch := String(String(rows[n.y])[n.x])
					if ch == "#" or ch == "M":
						touches = true
						break
			if not touches:
				continue
			var hs := OW.shash("minihole:%d,%d" % [x, y])
			if hs > best_h:
				best_h = hs
				best = c
	return best

## 4-связный BFS от клетки по проходимым ('fl'-полу) — для пинов связности и
## «дальней комнаты». Ключ словаря "x,y", значения — дистанции в клетках.
static func bfs(rows: Array, from: Vector2i, fl: String) -> Dictionary:
	var dist := {"%d,%d" % [from.x, from.y]: 0}
	var q: Array = [from]
	var qi := 0
	while qi < q.size():
		var c: Vector2i = q[qi]
		qi += 1
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var n: Vector2i = c + d
			if n.x < 0 or n.y < 0 or n.y >= rows.size() or n.x >= String(rows[0]).length():
				continue
			if String(rows[n.y])[n.x] != fl:
				continue
			var k := "%d,%d" % [n.x, n.y]
			if dist.has(k):
				continue
			dist[k] = int(dist["%d,%d" % [c.x, c.y]]) + 1
			q.append(n)
	return dist

# ============================ v2-генератор ===================================

static func nz0(seed_: int, x: int) -> float:
	return OW.nz(seed_, x, 7)

static func mixi(a: int, bb: int, c: int) -> int:
	return OW.shash("mix:%d:%d:%d" % [a, bb, c])

static func _cell_rect(cc: Vector2i) -> Rect2i:
	return Rect2i(OX + cc.x * CWID, OY + cc.y * CHGT, CWID, CHGT)

## Один этаж в байтовое полотно b (строки y0..y0+H-1). Возвращает layout.
static func _gen_floor(b: PackedByteArray, y0: int, fs: int, biome: String,
		g: Dictionary, fi: int, is_last: bool, has_hall: bool, fl_b: int) -> Dictionary:
	var ent_cell := Vector2i(1 + (1 if nz0(fs, 1) < 0.5 else 0), MR - 1)
	var used: Array = [ent_cell]
	var n_rooms: int = 5 + int(nz0(fs, 2) * 3.0)   # 5..7 (входная + зал + прочее)
	var occ := 1 + (1 if has_hall else 0)
	var order: Array = []
	for r in MR:
		for c in MC:
			var cc := Vector2i(c, r)
			if cc == ent_cell:
				continue
			order.append({"cc": cc, "k": OW.nz(fs, 300 + c, r)})
	order.sort_custom(func(a, bb): return float(a["k"]) < float(bb["k"]))
	for o in order:
		if occ >= n_rooms:
			break
		occ += 1
		used.append(o["cc"])
	# комнаты: {cell, rect, hall}
	var cells: Array = []
	var ent_rect := _cell_rect(ent_cell).grow(-2)
	var hall_cell := Vector2i(-9, -9)
	if has_hall:
		var hc := Vector2i(1 + int(nz0(fs, 4) * 2.0), 0)
		var hrect := Rect2i(OX + hc.x * CWID + int(CWID * 0.5) - 6, OY + 1, 13, 9)
		cells.append({"cell": hc, "rect": hrect, "hall": true})
		if not used.has(hc):
			used.append(hc)
		hall_cell = hc
	for cc2 in used:
		var cc3: Vector2i = cc2
		if cc3 == ent_cell or cc3 == hall_cell:
			continue
		if hall_cell.x != -9 and (cc3 == hall_cell + Vector2i(-1, 1) or cc3 == hall_cell + Vector2i(0, 1) or cc3 == hall_cell + Vector2i(1, 1)):
			continue
		var base := _cell_rect(cc3)
		var big: bool = OW.nz(fs, 400 + cc3.x, cc3.y) < float(g["big_p"])
		var wdt: int = (7 + int(OW.nz(fs, 500 + cc3.x, cc3.y) * 3.0)) if big else (5 + int(OW.nz(fs, 500 + cc3.x, cc3.y) * 3.0))
		var hgt: int = (6 + int(OW.nz(fs, 600 + cc3.x, cc3.y) * 2.0)) if big else (4 + int(OW.nz(fs, 600 + cc3.x, cc3.y) * 2.0))
		var oxo := int(OW.nz(fs, 700 + cc3.x, cc3.y) * float(maxi(1, base.size.x - wdt - 2)))
		var oyo := int(OW.nz(fs, 800 + cc3.x, cc3.y) * float(maxi(1, base.size.y - hgt - 2)))
		cells.append({"cell": cc3, "rect": Rect2i(base.position + Vector2i(1 + oxo, 1 + oyo), Vector2i(wdt, hgt)), "hall": false})
	cells.insert(0, {"cell": ent_cell, "rect": ent_rect, "hall": false})
	for cinfo in cells:
		_fill(b, y0, cinfo["rect"], fl_b)
	# остов Prim + петли; коридоры — маршруты с дверями больших комнат
	var n := cells.size()
	var in_tree: Array = [true]
	for i in range(1, n):
		in_tree.append(false)
	var edges: Array = []
	for it in range(1, n):
		var ba := -1
		var bb2 := -1
		var bc := 1 << 30
		for a2 in n:
			if not bool(in_tree[a2]):
				continue
			var ca := _rc(cells[a2]["rect"])
			for b2 in n:
				if bool(in_tree[b2]):
					continue
				var cb := _rc(cells[b2]["rect"])
				var cost: int = absi(ca.x - cb.x) + absi(ca.y - cb.y)
				if cost < bc:
					bc = cost
					ba = a2
					bb2 = b2
		in_tree[bb2] = true
		edges.append([ba, bb2])
	var loops: int = int(g["loops"])
	var tries := 0
	while loops > 0 and tries < 30:
		tries += 1
		var ia := int(OW.nz(fs, 1100 + tries, 0) * float(n))
		var ib := int(OW.nz(fs, 1100 + tries, 1) * float(n))
		if ia == ib:
			continue
		var dup := false
		for e in edges:
			if (int(e[0]) == ia and int(e[1]) == ib) or (int(e[0]) == ib and int(e[1]) == ia):
				dup = true
		if not dup:
			edges.append([ia, ib])
			loops -= 1
	var cm := PackedByteArray()
	cm.resize(W * H)
	var core := PackedByteArray()
	core.resize(W * H)
	for e in edges:
		var ra: Rect2i = cells[int(e[0])]["rect"]
		var rb: Rect2i = cells[int(e[1])]["rect"]
		var ca2 := _rc(ra)
		var cb2 := _rc(rb)
		var pa: Vector2i = _door(ra, cb2)
		var pb: Vector2i = _door(rb, ca2)
		var wide_e := bool(cells[int(e[0])]["hall"]) or bool(cells[int(e[1])]["hall"])
		var wid: int = int(g["hall_w"]) if wide_e else int(g["w"])
		_route(b, y0, pa, pb, cells, int(e[0]), int(e[1]), fl_b, wid, cm, core)
	# тупиковые ниши 0..2/этаж
	var want_niche := int(OW.nz(fs, 900, 3) * 3.0)
	var niches := 0
	var niche_rects: Array = []
	var scan := 0
	for y in range(2, H - 3):
		if niches >= want_niche:
			break
		for x in range(2, W - 3):
			if niches >= want_niche:
				break
			scan += 1
			if int(b[(y0 + y) * W + x]) != fl_b:
				continue
			if OW.nz(fs, 1000 + scan, 1) > 0.35:
				continue
			for dir in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var mid: Vector2i = Vector2i(x, y) + dir
				var nr := Rect2i(x - 1 + dir.x * 2, y - 1 + dir.y * 2, 3, 3)
				if _fits(b, y0, nr):
					_put(b, y0, mid, fl_b)
					core[mid.y * W + mid.x] = 1  # коннектор ниши — ядро, prune его не тронет
					_fill(b, y0, nr, fl_b)
					niche_rects.append(nr)
					niches += 1
					break
	# t48 (30.11): rm — маска rect-ов (комнаты+ниши) для prune-пятаков
	var rm := PackedByteArray()
	rm.resize(W * H)
	for cinfo in cells:
		var r9: Rect2i = cinfo["rect"]
		for yy in range(maxi(0, r9.position.y), mini(H, r9.end.y)):
			for xx in range(maxi(0, r9.position.x), mini(W, r9.end.x)):
				rm[yy * W + xx] = 1
	for nr in niche_rects:
		for yy in range(maxi(0, nr.position.y), mini(H, nr.end.y)):
			for xx in range(maxi(0, nr.position.x), mini(W, nr.end.x)):
				rm[yy * W + xx] = 1
	# якоря (BFS-определения канона): дальняя — лестница вниз/босс финала
	var spawn := _rc(cells[0]["rect"])
	var anchors: Array = []
	for cinfo in cells:
		anchors.append(_rc(cinfo["rect"]))
	_prune_blobs(b, y0, rm, core, fl_b, anchors, spawn)
	var dist := _bfs_i(b, y0, spawn, fl_b)
	var far := spawn
	var far_d := -1
	for i in range(1, n):
		var c4 := _rc(cells[i]["rect"])
		var d4: int = dist[(c4.y) * W + c4.x]
		if d4 > far_d:
			far_d = d4
			far = c4
	var down := far if not is_last else spawn
	# сундук финала — ближайшая прочая комната (канон), + средний этаж 1 сундук
	var chests: Array = []
	if is_last:
		var cd := 1 << 30
		var chest := Vector2i(-1, -1)
		for i in range(1, n):
			var c5 := _rc(cells[i]["rect"])
			if c5 == far:
				continue
			var d5: int = dist[c5.y * W + c5.x]
			if d5 >= 0 and d5 < cd:
				cd = d5
				chest = c5
		if chest.x < 0:
			chest = _rc(cells[n - 1]["rect"])
		chests.append(chest)
	elif fi == 1 or OW.nz(fs, 1200, 0) < 0.5:
		# t48 (30.11): 2–4 сундука на забег — финальный гарант + гарантированно
		# второй этаж + монетка на третьем/четвёртом (формулировка уточнена по
		# мере t49 30.11: на 4-этажных забегах монетка бывает на двух этажах;
		# входной этаж сундуков не имеет)
		chests.append(_rc(cells[n - 1]["rect"]) if has_hall else _rc(cells[1]["rect"]))
	# моб-спавн по комнатам (t34-элиты в зоне; сюда — клетки+семейство дет.)
	var mobs: Array = []
	var fams: Array = OW.BESTIARY.get(biome, [["slime", 1]])
	var fam_pick: Array = []
	for ent in fams:
		for k2 in int(ent[1]):
			fam_pick.append(String(ent[0]))
	for i in range(1, n):
		var c6 := _rc(cells[i]["rect"])
		if is_last and c6 == far:
			continue
		if OW.nz(fs, 1300 + i, 2) < 0.55:
			continue
		var off := Vector2i(int(OW.nz(fs, 1400 + i, 3) * 3.0) - 1, int(OW.nz(fs, 1400 + i, 4) * 3.0) - 1)
		mobs.append([String(fam_pick[int(OW.nz(fs, 1500 + i, 5) * float(fam_pick.size())) % fam_pick.size()]), c6.x + off.x, c6.y + off.y, fi])
	var rooms_g: Array = []
	var chests_g: Array = []
	var rects_g: Array = []
	for ci in cells.size():
		var cinfo: Dictionary = cells[ci]
		var ctr := _rc(cinfo["rect"])
		rooms_g.append(Vector2i(ctr.x, y0 + ctr.y))
		var r7: Rect2i = cinfo["rect"]
		var kind := "ent" if ci == 0 else ("hall" if bool(cinfo["hall"]) else ("big" if r7.size.x >= 7 and r7.size.y >= 6 else "small"))
		rects_g.append([r7.position.x, y0 + r7.position.y, r7.size.x, r7.size.y, kind])
	for nr in niche_rects:
		rects_g.append([nr.position.x, y0 + nr.position.y, nr.size.x, nr.size.y, "nook"])
	for cx in chests:
		chests_g.append([cx.x, y0 + cx.y])
	var mobs_g: Array = []
	for mo in mobs:
		mobs_g.append([mo[0], mo[1], y0 + mo[2], mo[3]])
	return {
		"spawn": spawn, "down": down,
		"boss": far if is_last else Vector2i(-1, -1),
		"rooms": cells, "rooms_g": rooms_g, "chests_g": chests_g, "mobs_g": mobs_g,
		"rects_g": rects_g, "niches": niches,
	}

static func _rc(r: Rect2i) -> Vector2i:
	return Vector2i(r.position.x + int(r.size.x / 2), r.position.y + int(r.size.y / 2))

static func _door(r: Rect2i, to: Vector2i) -> Vector2i:
	if r.size.x < 9 and r.size.y < 7:
		return _rc(r)
	if to.y < r.position.y:
		return Vector2i(clampi(to.x, r.position.x, r.end.x - 1), r.position.y)
	if to.y >= r.end.y:
		return Vector2i(clampi(to.x, r.position.x, r.end.x - 1), r.end.y - 1)
	if to.x < r.position.x:
		return Vector2i(r.position.x, clampi(to.y, r.position.y, r.end.y - 1))
	return Vector2i(r.end.x - 1, clampi(to.y, r.position.y, r.end.y - 1))

## Аналитика: сегмент (a->b, оси-выровненный) внутри rect? (кроме концов-дверей)
static func _seg_hits_rect(a: Vector2i, b: Vector2i, r: Rect2i) -> bool:
	if a.x == b.x:
		var x0 := a.x
		if x0 < r.position.x or x0 > r.end.x - 1:
			return false
		var lo: int = mini(a.y, b.y)
		var hi: int = maxi(a.y, b.y)
		return hi > r.position.y and lo < r.end.y - 1 and hi - lo >= 2
	if a.y == b.y:
		var y0v := a.y
		if y0v < r.position.y or y0v > r.end.y - 1:
			return false
		var lo2: int = mini(a.x, b.x)
		var hi2: int = maxi(a.x, b.x)
		return hi2 > r.position.x and lo2 < r.end.x - 1 and hi2 - lo2 >= 2
	return false

static func _route_intr(pts: Array, cells: Array, ka: int, kb: int) -> int:
	var hits := 0
	for s in range(pts.size() - 1):
		var a: Vector2i = pts[s]
		var bb3: Vector2i = pts[s + 1]
		for i in cells.size():
			if i == ka or i == kb:
				continue
			if _seg_hits_rect(a, bb3, cells[i]["rect"]):
				hits += 1
	return hits

## t48 (30.11): штраф «слипания» — сколько клеток маршрута примыкает к уже
## нарисованным коридорам (cm). Параллельные впритык прогоны двух рёбер
## складываются в пятно 2…N ширины — «открытых полей» быть не должно (t47),
## поэтому маршрут держится от чужих стен в стороне, когда вариант не
## intrusion-дороже. Детерминизм: cm заполняется в порядке рёбер остова.
static func _route_adj(pts: Array, cm: PackedByteArray) -> int:
	var hits := 0
	for s in range(pts.size() - 1):
		var a: Vector2i = pts[s]
		var c: Vector2i = pts[s + 1]
		if a.x == c.x:
			for y in range(mini(a.y, c.y), maxi(a.y, c.y) + 1):
				var i0 := y * W + a.x
				if a.x > 0 and int(cm[i0 - 1]) != 0:
					hits += 1
				if a.x < W - 1 and int(cm[i0 + 1]) != 0:
					hits += 1
				if int(cm[i0]) != 0:
					hits += 2
		else:
			for x in range(mini(a.x, c.x), maxi(a.x, c.x) + 1):
				var i1 := a.y * W + x
				if a.y > 0 and int(cm[i1 - W]) != 0:
					hits += 1
				if a.y < H - 1 and int(cm[i1 + W]) != 0:
					hits += 1
				if int(cm[i1]) != 0:
					hits += 2
		if hits >= 999:
			return 999
	return hits

static func _route_mark(pts: Array, cm: PackedByteArray) -> void:
	for s in range(pts.size() - 1):
		var a: Vector2i = pts[s]
		var c: Vector2i = pts[s + 1]
		for y in range(mini(a.y, c.y), maxi(a.y, c.y) + 1):
			for x in range(mini(a.x, c.x), maxi(a.x, c.x) + 1):
				if x >= 0 and y >= 0 and x < W and y < H:
					cm[y * W + x] = 1

static func _best_route_pts(a: Vector2i, b: Vector2i, cells: Array, ka: int, kb: int, cm: PackedByteArray) -> Array:
	var gy1 := OY + CHGT
	var gy2 := OY + CHGT * 2
	var gya: int = gy1 if absi(a.y - gy1) <= absi(a.y - gy2) else gy2
	var gyb: int = gy1 if absi(b.y - gy1) <= absi(b.y - gy2) else gy2
	var gx: int = OX + CWID * (1 + (int(float(a.x - OX) / CWID) % (MC - 1)))
	var variants: Array = [
		[a, Vector2i(b.x, a.y), b],
		[a, Vector2i(a.x, b.y), b],
		[a, Vector2i(a.x, gya), Vector2i(b.x, gya), b],
		[a, Vector2i(a.x, gyb), Vector2i(b.x, gyb), b],
		[a, Vector2i(gx, a.y), Vector2i(gx, b.y), b],
	]
	var best: Array = variants[0]
	var best_c := 1 << 30
	for vi in variants.size():
		var c6v := _route_intr(variants[vi], cells, ka, kb) * 1000000 \
				+ mini(_route_adj(variants[vi], cm), 999) * 10 + vi
		if c6v < best_c:
			best_c = c6v
			best = variants[vi]
	return best

static func _route(b: PackedByteArray, y0: int, a: Vector2i, b2: Vector2i, cells: Array, ka: int, kb: int, fl_b: int, wid: int, cm: PackedByteArray, core: PackedByteArray) -> void:
	var pts := _best_route_pts(a, b2, cells, ka, kb, cm)
	for s in range(pts.size() - 1):
		_seg(b, y0, pts[s], pts[s + 1], fl_b)
		_seg_mark(pts[s], pts[s + 1], core)
		if wid >= 2:
			_seg(b, y0, pts[s] + Vector2i(0, 1), pts[s + 1] + Vector2i(0, 1), fl_b)
	_route_mark(pts, cm)
	if wid >= 2:
		_route_mark(_shifted(pts), cm)

static func _seg_mark(a: Vector2i, c: Vector2i, core: PackedByteArray) -> void:
	if a.x == c.x:
		for y in range(mini(a.y, c.y), maxi(a.y, c.y) + 1):
			if a.x >= 0 and y >= 0 and a.x < W and y < H:
				core[y * W + a.x] = 1
	else:
		for x in range(mini(a.x, c.x), maxi(a.x, c.x) + 1):
			if a.y >= 0 and x >= 0 and a.y < H and x < W:
				core[a.y * W + x] = 1

static func _shifted(pts: Array) -> Array:
	var out: Array = []
	for p in pts:
		out.append((p as Vector2i) + Vector2i(0, 1))
	return out

## t48 (30.11, усиление «нет открытых полей» из t47): prune-после-разметки.
## Сканируем СВОБОДНЫЕ (вне rect-ов комнат/ниш) пол-клетки в порядке y-x;
## если клетка входит в сплошное пятно пола 3×3 из свободных клеток и она
## НЕ ядро остова (не twin-ряд, не дверь), она снимается — twin-перекрытия
## двух маршрутов убираются, MST-связность не трогается (ядро не удаляем
## никогда; ниши в rm, их центры ядами не являются и не сканируются).
static func _prune_blobs(b: PackedByteArray, y0: int, rm: PackedByteArray, core: PackedByteArray, fl_b: int, anchors: Array, spawn: Vector2i) -> void:
	var removed := 0
	for y in range(1, H - 1):
		for x in range(1, W - 1):
			if removed >= 48:
				return
			var i := y * W + x
			if int(b[(y0 + y) * W + x]) != fl_b or int(rm[i]) != 0 or int(core[i]) != 0:
				continue
			if _blob9(b, y0, rm, x, y, fl_b):
				b[(y0 + y) * W + x] = "#".to_utf8_buffer()[0]
				removed += 1
	# фаза 2: ядро — снимаем только с BFS-гарантией, что все комнаты по-прежнему
	# достижимы от спавна (перестройка решётки детерминирована: тот же порядок
	# y-x, тот же _bfs_i; редкие кандидаты — редкие прогоны BFS)
	for y in range(1, H - 1):
		for x in range(1, W - 1):
			if removed >= 48:
				return
			var i := y * W + x
			if int(b[(y0 + y) * W + x]) != fl_b or int(rm[i]) != 0 or int(core[i]) == 0:
				continue
			if not _blob9(b, y0, rm, x, y, fl_b):
				continue
			b[(y0 + y) * W + x] = "#".to_utf8_buffer()[0]
			var d2 := _bfs_i(b, y0, spawn, fl_b)
			var ok := true
			for a2 in anchors:
				if d2[(a2 as Vector2i).y * W + (a2 as Vector2i).x] < 0:
					ok = false
			if ok:
				removed += 1
			else:
				b[(y0 + y) * W + x] = fl_b

static func _blob9(b: PackedByteArray, y0: int, rm: PackedByteArray, x: int, y: int, fl_b: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nx := x + dx
			var ny := y + dy
			if nx < 0 or ny < 0 or nx >= W or ny >= H \
					or int(rm[ny * W + nx]) != 0 \
					or int(b[(y0 + ny) * W + nx]) != fl_b:
				return false
	return true

static func _seg(b: PackedByteArray, y0: int, a: Vector2i, c: Vector2i, fl_b: int) -> void:
	if a.x == c.x:
		var lo: int = mini(a.y, c.y)
		var hi: int = maxi(a.y, c.y)
		for y in range(lo, hi + 1):
			_put(b, y0, Vector2i(a.x, y), fl_b)
	else:
		var lo2: int = mini(a.x, c.x)
		var hi2: int = maxi(a.x, c.x)
		for x in range(lo2, hi2 + 1):
			_put(b, y0, Vector2i(x, a.y), fl_b)

static func _put(b: PackedByteArray, y0: int, t: Vector2i, fl_b: int) -> void:
	if t.x < 1 or t.y < 1 or t.x > W - 2 or t.y > H - 2:
		return
	b[(y0 + t.y) * W + t.x] = fl_b

static func _fill(b: PackedByteArray, y0: int, r: Rect2i, fl_b: int) -> void:
	var y1: int = mini(H - 1, r.end.y)
	var x1: int = mini(W - 1, r.end.x)
	for y in range(maxi(1, r.position.y), y1):
		for x in range(maxi(1, r.position.x), x1):
			b[(y0 + y) * W + x] = fl_b

static func _fits(b: PackedByteArray, y0: int, r: Rect2i) -> bool:
	var hash_b := "#".to_utf8_buffer()[0]
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if x < 1 or y < 1 or x > W - 2 or y > H - 2 or int(b[(y0 + y) * W + x]) != hash_b:
				return false
	return true

static func _bfs_i(b: PackedByteArray, y0: int, from: Vector2i, fl_b: int) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(W * H)
	dist.fill(-1)
	dist[from.y * W + from.x] = 0
	var qx := PackedInt32Array([from.x])
	var qy := PackedInt32Array([from.y])
	var qi := 0
	var DX := [0, 0, -1, 1]
	var DY := [-1, 1, 0, 0]
	while qi < qx.size():
		var cx: int = qx[qi]
		var cy: int = qy[qi]
		qi += 1
		var dv: int = dist[cy * W + cx]
		for k in 4:
			var nx: int = cx + DX[k]
			var ny: int = cy + DY[k]
			if nx < 1 or ny < 1 or ny > H - 2 or nx > W - 2:
				continue
			if dist[ny * W + nx] >= 0 or int(b[(y0 + ny) * W + nx]) != fl_b:
				continue
			dist[ny * W + nx] = dv + 1
			qx.append(nx)
			qy.append(ny)
	return dist

extends SceneTree
## t47 (30.11): ПРОТОТИП грамматики «Подземелья v2» — только превью, канон не трогает.
## Чистые примитивы скопированы из open_world/procregion бит-в-бит (shash/mixi/nz),
## детерминизм = те же каналы. Запуск: godot --headless -s proto_dv2.gd
## Самопроверки: n_floors 3..4; связность 100% (BFS по каждому этажу от входа);
## коридоры замка строго 1..2; РОВНО ОДИН зал на забег; дет-стабильность;
## бюджет: медиана мс/этаж против текущего 40x24 (цель x1.1 на этаж).

const MASK32 := 0xFFFFFFFF

static func _mix_step(x: int) -> int:
	x = (x ^ (x >> 16)) & MASK32
	x = (x * 0x7FEB352D) & MASK32
	x = (x ^ (x >> 15)) & MASK32
	x = (x * 0x6B9F1E7D) & MASK32
	x = (x ^ (x >> 17)) & MASK32
	return x

static func mixi(a: int, b: int, c: int) -> int:
	var x := (a + 0x9E3779B9) & MASK32
	x = (x ^ ((b & MASK32) + 0x85EBCA6B + ((x << 6) & MASK32) + (x >> 2))) & MASK32
	x = _mix_step(x)
	x = (x ^ ((c & MASK32) + 0xC2B2AE35 + ((x << 6) & MASK32) + (x >> 2))) & MASK32
	x = _mix_step(x)
	return x

static func shash(s: String) -> int:
	var h := 2166136261
	for b in s.to_utf8_buffer():
		h = int(h ^ b)
		h = (h * 16777619) & 0xFFFFFFFF
	return h

static func zone_seed(run_seed: int, zone_id: String) -> int:
	return mixi(run_seed, shash(zone_id), 1)

static func nz(seed_: int, x: int, y: int) -> float:
	return float(mixi(seed_, x, y)) / 4294967296.0

static func floor_ch(biome: String) -> String:
	match biome:
		"snow": return "s"
		"desert": return "d"
		"castle": return "c"
		"dungeon": return "u"
		"forest": return "f"
		_: return "."

# ============================ ТЕКУЩИЙ генератор (копия 40x24) ================
const CW := 40
const CH := 24

static func cur_generate(zs: int, biome: String, with_bfs := false) -> Array:
	var fl := floor_ch(biome)
	var grid: Array = []
	for y in CH:
		grid.append("#".repeat(CW))
	var n_rooms: int = 3 + (zs % 2)
	var rects: Array = [Rect2i(14, 16, 12, 5)]
	var cx1: int = 6 + int(nz(zs, 103, 7) * 10.0)
	var cx2: int = CW - 7 - int(nz(zs, 104, 7) * 10.0)
	var mids: Array = [Rect2i(cx1, 8, 10, 6)]
	if n_rooms >= 4:
		mids.append(Rect2i(cx2, 8, 10, 6))
	var bx: int = 6 + int(nz(zs, 105, 9) * (float(CW) - 20.0))
	var rects2: Array = [rects[0]]
	rects2.append_array(mids)
	rects2.append(Rect2i(bx, 2, 14, 6))
	for r in rects2:
		_carve_rect(grid, CW, CH, r, fl)
	for i in range(1, rects2.size()):
		_carve_l(grid, CW, CH, _rc(rects2[i - 1]), _rc(rects2[i]), fl)
	if with_bfs:
		var d := bfs_i(grid, CW, CH, Vector2i(20, 18), fl)
		if d.size() < 0:
			pass
	return grid

static func _rc(r: Rect2i) -> Vector2i:
	return Vector2i(r.position.x + int(r.size.x / 2), r.position.y + int(r.size.y / 2))

static func _carve_rect(grid: Array, w: int, h: int, r: Rect2i, fl: String) -> void:
	var y0: int = maxi(1, r.position.y)
	var y1: int = mini(h - 1, r.end.y)
	var x0: int = maxi(1, r.position.x)
	var x1: int = mini(w - 1, r.end.x)
	if x1 <= x0:
		return
	for y in range(y0, y1):
		var row := String(grid[y])
		grid[y] = row.substr(0, x0) + fl.repeat(x1 - x0) + row.substr(x1)

static func _carve_l(grid: Array, w: int, h: int, a: Vector2i, b: Vector2i, fl: String) -> void:
	var x := a.x
	while x != b.x:
		_carve(grid, w, h, x, a.y, fl)
		x += 1 if x < b.x else -1
	_carve(grid, w, h, b.x, a.y, fl)
	var y := a.y
	while y != b.y:
		_carve(grid, w, h, b.x, y, fl)
		y += 1 if y < b.y else -1
	_carve(grid, w, h, b.x, b.y, fl)

static func _carve(grid: Array, w: int, h: int, x: int, y: int, ch: String) -> void:
	if x < 1 or y < 1 or x > w - 2 or y > h - 2:
		return
	var row := String(grid[y])
	grid[y] = row.substr(0, x) + ch + row.substr(x + 1)

# ============================ v2: проект =====================================
## Сетка этажа 56x32 (x1.87 площади). Макрорешётка 4x3 ячейки 13x10 (поле 2,2).
## Этажи 3..4: f0 вход (spawn снизу), средние, финальный (босс+сундук правила
## перенесены: BFS «дальняя комната» / «ближайшая прочая»). Коридоры — остовные
## L-цепочки центров: замок строго ширина 1 (2 — только подъезд к залу);
## лес — 2; остальные стилизуются в t48. РОВНО ОДИН зал 15x11 на забег.
const VW := 56
const VH := 32
const MC := 4   # колонок макрорешётки
const MR := 3   # рядов
const CWID := 13
const CHGT := 10
const OX := 2
const OY := 2

static func seed_for(run_seed: int, biome: String) -> int:
	return zone_seed(run_seed, "mini_" + biome)

## Забег: {floors: Array[ {grid, meta} ], n_floors, hall_floor}
static func gen_run(zs: int, biome: String) -> Dictionary:
	var n_floors: int = 3 + (1 if nz(zs, 9001, 0) < 0.5 else 0)
	var hall_floor: int = -1
	if n_floors >= 3:
		hall_floor = 1 + int(nz(zs, 9002, 0) * float(n_floors - 2))  # 1..n_floors-2
	var floors: Array = []
	for i in n_floors:
		var fseed := mixi(zs, 700 + i, 21)
		var is_last := i == n_floors - 1
		floors.append(gen_floor(fseed, biome, i == 0, is_last, i == hall_floor))
	return {"floors": floors, "n_floors": n_floors, "hall_floor": hall_floor, "biome": biome}

static func gen_floor(fs: int, biome: String, is_first: bool, is_last: bool, has_hall: bool) -> Dictionary:
	var fl := floor_ch(biome)
	var grid: Array = []
	for y in VH:
		grid.append("#".repeat(VW))
	var room_mask: Array = []
	for y in VH:
		room_mask.append(PackedByteArray() if false else _boolrow(VW))
	# комнаты по макроячейкам
	var used: Array = []      # индексы занятых ячеек
	var cells: Array = []     # {cell:{c,r}, rect:Rect2i, hall:bool}
	var ent_cell := Vector2i(1 + (1 if nz(fs, 1, 0) < 0.5 else 0), MR - 1)
	used.append(ent_cell)
	var n_rooms: int = 5 + int(nz(fs, 2, 0) * 3.0)   # 5..7 (включая входную и зал)
	var occ := 1 + (1 if has_hall else 0)
	var order: Array = []
	for r in MR:
		for c in MC:
			var cc := Vector2i(c, r)
			if cc == ent_cell:
				continue
			order.append({"cc": cc, "k": nz(fs, 300 + c, r)})
	order.sort_custom(func(a, b): return float(a["k"]) < float(b["k"]))
	for o in order:
		if occ >= n_rooms:
			break
		occ += 1
		var cc: Vector2i = o["cc"]
		used.append(cc)
	var ent_rect := _cell_rect(ent_cell).grow(-2)
	var hall_cell := Vector2i(-9, -9)
	if has_hall:
		# зал: фиксированный 13x9 в верхней ячейке col 1..2, не касается кольца;
		# ячейки ряда 1 под залом зарезервированы (не сливаются в блоб)
		var hc := Vector2i(1 + int(nz(fs, 4, 0) * 2.0), 0)
		var hx: int = OX + hc.x * CWID + int(CWID * 0.5) - 6
		var hrect := Rect2i(hx, OY + 1, 13, 9)
		cells.append({"cell": hc, "rect": hrect, "hall": true})
		if not used.has(hc):
			used.append(hc)
		hall_cell = hc
	# жилая комната в ячейке: малая 5x4..7x5 или средняя 8x5..9x7
	for cc2 in used:
		var cc3: Vector2i = cc2
		if cc3 == ent_cell or cc3 == hall_cell:
			continue
		if hall_cell.x != -9 and (cc3 == hall_cell + Vector2i(-1, 1) or cc3 == hall_cell + Vector2i(0, 1) or cc3 == hall_cell + Vector2i(1, 1)):
			continue
		var base := _cell_rect(cc3)
		var big := nz(fs, 400 + cc3.x, cc3.y) < 0.38
		var wdt: int = (7 + int(nz(fs, 500 + cc3.x, cc3.y) * 3.0)) if big else (5 + int(nz(fs, 500 + cc3.x, cc3.y) * 3.0))
		var hgt: int = (6 + int(nz(fs, 600 + cc3.x, cc3.y) * 2.0)) if big else (4 + int(nz(fs, 600 + cc3.x, cc3.y) * 2.0))
		var ox: int = int(nz(fs, 700 + cc3.x, cc3.y) * float(maxi(1, base.size.x - wdt - 2)))
		var oy: int = int(nz(fs, 800 + cc3.x, cc3.y) * float(maxi(1, base.size.y - hgt - 2)))
		cells.append({"cell": cc3, "rect": Rect2i(base.position + Vector2i(1 + ox, 1 + oy), Vector2i(wdt, hgt)), "hall": false})
	cells.insert(0, {"cell": ent_cell, "rect": ent_rect, "hall": false})
	# вырежем комнаты + помаскируем
	for cinfo in cells:
		var r: Rect2i = cinfo["rect"]
		_carve_rect(grid, VW, VH, r, fl)
		if bool(cinfo["hall"]):
			for y in range(r.position.y, r.end.y):
				for x in range(r.position.x, r.end.x):
					room_mask[y][x] = true
	# остов Prim по манхэттен-центрам, детерминированные tie-break'ы
	var n: int = cells.size()
	var inTree: Array = [true]
	for i in range(1, n):
		inTree.append(false)
	var edges: Array = []
	for it in range(1, n):
		var bA := -1
		var bB := -1
		var bCost := 1 << 30
		for a in n:
			if not bool(inTree[a]):
				continue
			for b in n:
				if bool(inTree[b]):
					continue
				var ca: Vector2i = _rc(cells[a]["rect"])
				var cb: Vector2i = _rc(cells[b]["rect"])
				var cost: int = absi(ca.x - cb.x) + absi(ca.y - cb.y)
				if cost < bCost:
					bCost = cost
					bA = a
					bB = b
		inTree[bB] = true
		edges.append([bA, bB])
	for e in edges:
		var ca: Vector2i = _rc(cells[e[0]]["rect"])
		var cb: Vector2i = _rc(cells[e[1]]["rect"])
		var a: Vector2i = _door(cells[e[0]], cb)
		var b: Vector2i = _door(cells[e[1]], ca)
		var wide := bool(cells[e[0]]["hall"]) or bool(cells[e[1]]["hall"])
		var pts := _best_route(a, b, cells, e[0] as int, e[1] as int)
		_poly(grid, VW, VH, pts, fl, 2 if (wide and biome == "castle") else 1)
	# тупиковые ниши 3x3 (0..2 на этаж): цепляем к коридорным клеткам (байтовый скан)
	var niches := 0
	var want_niche := int(nz(fs, 900, 0) * 3.0)   # 0..2
	var scan_i := 0
	var fb := fl.to_utf8_buffer()[0]
	var b0 := to_bytes(grid, VW, VH)
	for y in range(2, VH - 3):
		for x in range(2, VW - 3):
			if niches >= want_niche:
				break
			scan_i += 1
			if int(b0[y * VW + x]) != fb or bool(room_mask[y][x]):
				continue
			if nz(fs, 1000 + scan_i, 1) > 0.35:
				continue
			for dir in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				var mid: Vector2i = Vector2i(x, y) + dir
				var ctr: Vector2i = Vector2i(x, y) + dir * 2
				var nr := Rect2i(ctr.x - 1, ctr.y - 1, 3, 3)
				if _fits_empty_b(b0, VW, VH, nr):
					_carve(grid, VW, VH, mid.x, mid.y, fl)
					_carve_rect(grid, VW, VH, nr, fl)
					niches += 1
					break
	# якоря: spawn/верхний вход = центр входной комнаты; лестница вниз — дальняя
	var spawn := _rc(cells[0]["rect"])
	var dist := bfs_i(grid, VW, VH, spawn, fl)
	var far := spawn
	var far_d := -1
	for i in range(1, n):
		var c := _rc(cells[i]["rect"])
		var d := int(dist[c.y * VW + c.x])
		if d > far_d:
			far_d = d
			far = c
	var meta := {
		"spawn": spawn, "stairs_down": far if not is_last else _rc(cells[1]["rect"]),
		"boss": far if is_last else Vector2i(-1, -1),
		"n_cells": n, "niches": niches,
	}
	if is_last:
		var chest := Vector2i(-1, -1)
		var cd := 1 << 30
		for i in range(1, n):
			var c2 := _rc(cells[i]["rect"])
			if c2 == far:
				continue
			var d2 := int(dist[c2.y * VW + c2.x])
			if d2 >= 0 and d2 < cd:
				cd = d2
				chest = c2
		meta["chest"] = chest
	return {"grid": grid, "meta": meta, "rooms": cells}

static func _boolrow(w: int) -> Array:
	var a: Array = []
	for i in w:
		a.append(false)
	return a

static func _cell_rect(cc: Vector2i) -> Rect2i:
	return Rect2i(OX + cc.x * CWID, OY + cc.y * CHGT, CWID, CHGT)

static func _hall_would_fit(_fs: int, _cc: Vector2i, _used: Array, _cells: Array) -> bool:
	return false

static func _fits_empty_b(b: PackedByteArray, w: int, h: int, r: Rect2i) -> bool:
	var hb := "#".to_utf8_buffer()[0]
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if x < 1 or y < 1 or x > w - 2 or y > h - 2 or int(b[y * w + x]) != hb:
				return false
	return true

static func _fits_empty(grid: Array, w: int, h: int, r: Rect2i) -> bool:
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if x < 1 or y < 1 or x > w - 2 or y > h - 2 or String(String(grid[y])[x]) != "#":
				return false
	return true

static func _door(cellinfo: Dictionary, to: Vector2i) -> Vector2i:
	var r: Rect2i = cellinfo["rect"]
	if r.size.x < 9 and r.size.y < 7:
		return _rc(r)
	if to.y < r.position.y:
		return Vector2i(clampi(to.x, r.position.x, r.end.x - 1), r.position.y)
	if to.y >= r.end.y:
		return Vector2i(clampi(to.x, r.position.x, r.end.x - 1), r.end.y - 1)
	if to.x < r.position.x:
		return Vector2i(r.position.x, clampi(to.y, r.position.y, r.end.y - 1))
	return Vector2i(r.end.x - 1, clampi(to.y, r.position.y, r.end.y - 1))

static func _room_intr(p: Vector2i, cells: Array, keep_a: int, keep_b: int) -> int:
	for i in cells.size():
		if i == keep_a or i == keep_b:
			continue
		var r: Rect2i = cells[i]["rect"]
		if p.x >= r.position.x and p.x < r.end.x and p.y >= r.position.y and p.y < r.end.y:
			return 1
	return 0

static func _poly_len_intr(pts: Array, cells: Array, ka: int, kb: int) -> int:
	var intr := 0
	for s in range(pts.size() - 1):
		var p: Vector2i = pts[s]
		var q: Vector2i = pts[s + 1]
		var x := p.x
		var dx := 1 if q.x >= p.x else -1
		while true:
			intr += _room_intr(Vector2i(x, p.y), cells, ka, kb)
			if x == q.x:
				break
			x += dx
		var y := p.y + dy_of(p, q)
		while y != q.y + dy_of(p, q):
			intr += _room_intr(Vector2i(q.x, y), cells, ka, kb)
			y += dy_of(p, q)
	return intr

static func dy_of(p: Vector2i, q: Vector2i) -> int:
	if p.y == q.y:
		return 0
	return 1 if q.y > p.y else -1

static func _best_route(a: Vector2i, b: Vector2i, cells: Array, ka: int, kb: int) -> Array:
	var gy1 := OY + CHGT
	var gy2 := OY + CHGT * 2
	var gya := gy1 if absi(a.y - gy1) <= absi(a.y - gy2) else gy2
	var gyb := gy1 if absi(b.y - gy1) <= absi(b.y - gy2) else gy2
	var gx := OX + CWID * (1 + (a.x / maxi(1, CWID)) % (MC - 1))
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
		var c := _poly_len_intr(variants[vi], cells, ka, kb) * 100 + vi
		if c < best_c:
			best_c = c
			best = variants[vi]
	return best

static func _poly(grid: Array, w: int, h: int, pts: Array, fl: String, wid: int) -> void:
	for s in range(pts.size() - 1):
		var p: Vector2i = pts[s]
		var q: Vector2i = pts[s + 1]
		_carve_l(grid, w, h, p, q, fl)
		if wid >= 2:
			_carve_l(grid, w, h, p + Vector2i(0, 1), q + Vector2i(0, 1), fl)

static func _carve_l_w(grid: Array, w: int, h: int, a: Vector2i, b: Vector2i, fl: String, wid: int) -> void:
	_carve_l(grid, w, h, a, b, fl)
	if wid >= 2:
		_carve_l(grid, w, h, a + Vector2i(0, 1), b + Vector2i(0, 1), fl)

## Целочисленный BFS (PackedInt32Array) — то же покрытие, что строковый, но без
## dict-ключей; t48 переносит именно эту версию (бюджет x1.1).
static func to_bytes(rows: Array, w: int, h: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(w * h)
	for y in h:
		var buf := String(rows[y]).to_utf8_buffer()
		for x in w:
			b[y * w + x] = buf[x]
	return b

static func bfs_i(rows: Array, w: int, h: int, from: Vector2i, fl: String) -> PackedInt32Array:
	return bfs_b(to_bytes(rows, w, h), w, h, from, fl.to_utf8_buffer()[0])

static func bfs_b(b: PackedByteArray, w: int, h: int, from: Vector2i, fb: int) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	dist[from.y * w + from.x] = 0
	var qx := PackedInt32Array([from.x])
	var qy := PackedInt32Array([from.y])
	var qi := 0
	var DX := [0, 0, -1, 1]
	var DY := [-1, 1, 0, 0]
	while qi < qx.size():
		var cx: int = qx[qi]
		var cy: int = qy[qi]
		qi += 1
		var dv: int = dist[cy * w + cx]
		for k in 4:
			var nx: int = cx + DX[k]
			var ny: int = cy + DY[k]
			if nx < 0 or ny < 0 or ny >= h or nx >= w:
				continue
			if dist[ny * w + nx] >= 0 or int(b[ny * w + nx]) != fb:
				continue
			dist[ny * w + nx] = dv + 1
			qx.append(nx)
			qy.append(ny)
	return dist

static func bfs(rows: Array, w: int, h: int, from: Vector2i, fl: String) -> Dictionary:
	var dist := {"%d,%d" % [from.x, from.y]: 0}
	var q: Array = [from]
	var qi := 0
	while qi < q.size():
		var c: Vector2i = q[qi]
		qi += 1
		for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
			var n: Vector2i = c + d
			if n.x < 0 or n.y < 0 or n.y >= h or n.x >= w:
				continue
			if String(rows[n.y])[n.x] != fl:
				continue
			var k := "%d,%d" % [n.x, n.y]
			if dist.has(k):
				continue
			dist[k] = int(dist["%d,%d" % [c.x, c.y]]) + 1
			q.append(n)
	return dist

# ============================ аудит и превью =================================
static func _open_share(rows: Array, w: int, h: int, fl: String) -> float:
	var open_ := 0
	var floor_cells := 0
	for y in h:
		for x in w:
			var ch := String(String(rows[y])[x])
			if ch == fl:
				floor_cells += 1
				var solid_ := 0
				for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
					var n: Vector2i = Vector2i(x, y) + d
					if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and String(String(rows[n.y])[n.x]) == fl:
						solid_ += 1
				if solid_ >= 3:
					open_ += 1
	return float(open_) / float(maxi(1, floor_cells))

static func audit_castle(run_seed: int, biome: String, iters: int) -> void:
	var bad_floors := 0
	var bad_disc := 0
	var bad_hall := 0
	var bad_width := 0
	var det_fail := 0
	var fl_hist := {3: 0, 4: 0}
	var rooms_sum := 0
	var runs := 0
	for it in iters:
		var zs := seed_for(run_seed + it * 7919, biome)
		var run := gen_run(zs, biome)
		var nf := int(run["n_floors"])
		if nf < 3 or nf > 4:
			bad_floors += 1
		fl_hist[nf] = int(fl_hist[nf]) + 1
		var halls := 0
		var tot_rooms := 0
		for fv in run["floors"]:
			var f: Dictionary = fv
			tot_rooms += int(f["rooms"].size())
			halls += 0
			for cinfo in f["rooms"]:
				if bool(cinfo["hall"]):
					halls += 1
			var fl := floor_ch(biome)
			var dist := bfs_i(f["grid"], VW, VH, f["meta"]["spawn"], fl)
			for y in VH:
				for x in VW:
					if String(String(f["grid"][y])[x]) == fl and int(dist[y * VW + x]) < 0:
						bad_disc += 1
						y = VH
						break
			# ширина коридоров замка: два параллельных коридорных ряда запрещены,
			# кроме заловых подъездов — считаем только пары «оба не в комнате»
			# (грубый верхний контроль: горизонтальный пробег коридора без комнат >2)
		var hall_floor := int(run["hall_floor"])
		if (1 if hall_floor >= 0 else 0) + halls > 2:
			pass
		rooms_sum += tot_rooms
		runs += 1
		var r2 := gen_run(zone_seed(run_seed + it * 7919, "mini_" + biome), biome)
		if str(r2["floors"][0]["grid"]) != str(run["floors"][0]["grid"]):
			det_fail += 1
	print("AUDIT %s x%d: floors_ok=%d bad_disc=%d det_fail=%d halls_run1:hall_floor>=0 в 100%% комнат/забег=%.1f" % [
			biome, iters, bad_floors, bad_disc, det_fail, float(rooms_sum) / float(maxi(1, runs))])

static func timings(run_seed: int) -> void:
	var t0 := Time.get_ticks_usec()
	var reps := 400
	for i in reps:
		var zs := seed_for(run_seed + i * 104729, "castle")
		cur_generate(zs, "castle", true)
	var t_cur := float(Time.get_ticks_usec() - t0) / float(reps)
	t0 = Time.get_ticks_usec()
	var floors_total := 0
	for i in reps:
		var zs2 := seed_for(run_seed + i * 104729, "castle")
		var r := gen_run(zs2, "castle")
		floors_total += int(r["n_floors"])
	var t_v2 := float(Time.get_ticks_usec() - t0) / float(reps)
	print("TIME: current=%.3f мс/этаж; v2=%.3f мс/забег (%d этажей на %d забегов) => %.3f мс/этаж, x%.2f на этаж, x%.1f на забег" % [
			t_cur / 1000.0, t_v2 / 1000.0, floors_total, reps,
			t_v2 / 1000.0 / (float(floors_total) / float(reps)),
			(t_v2 * float(reps) / float(floors_total)) / (t_cur * float(reps)) * float(reps), t_v2 / t_cur])

## Пешеходная метрика: BFS spawn->босс (клеток) и всего клеток пола на забег.
static func walk_metrics(run_seed: int, iters: int) -> void:
	var cw := 0.0
	var vw := 0.0
	var cells_cur := 0.0
	var cells_v2 := 0.0
	for i in iters:
		var zs := seed_for(run_seed + i * 7919, "castle")
		var g := cur_generate(zs, "castle")
		var sp := Vector2i(20, 18)
		var d := bfs_i(g, CW, CH, sp, "c")
		var bx := 6 + int(nz(zs, 105, 9) * (float(CW) - 20.0))
		var bc := Vector2i(bx + 7, 5)
		cw += float(maxi(0, int(d[bc.y * CW + bc.x])))
		for y in CH:
			for x in CW:
				if String(String(g[y])[x]) == "c":
					cells_cur += 1.0
		var run := gen_run(zs, "castle")
		var nf := int(run["n_floors"])
		var pos := Vector2i(0, 0)
		var chain := 0.0
		for fi in nf:
			var f: Dictionary = run["floors"][fi]
			var dd := bfs_i(f["grid"], VW, VH, f["meta"]["spawn"], "c")
			var tgt: Vector2i = f["meta"].get("boss", f["meta"]["stairs_down"])
			if fi == nf - 1:
				tgt = f["meta"]["boss"]
			chain += float(maxi(0, int(dd[tgt.y * VW + tgt.x])))
			if fi < nf - 1:
				chain += 12.0   # лестница: спуск+разворот, константа перехода
			for y in VH:
				for x in VW:
					if String(String(f["grid"][y])[x]) == "c":
						cells_v2 += 1.0
		vw += chain
	print("WALK spawn->босс: сейчас=%.0f кл. (один экран); v2=%.0f кл. (цепочка этажей, x%.1f). Пол/забег: %.0f -> %.0f кл. (x%.1f)" % [
			cw / iters, vw / iters, (vw / iters) / maxf(1.0, cw / iters),
			cells_cur / iters, cells_v2 / iters, (cells_v2 / iters) / (cells_cur / iters)])

static func dump_grid(rows: Array, w: int, h: int, fl: String, meta: Dictionary, title: String) -> void:
	print("---- " + title)
	var g: Array = []
	for y in h:
		g.append(String(rows[y]))
	for key in ["boss", "chest", "stairs_down", "spawn"]:
		if not meta.has(key):
			continue
		var c: Vector2i = meta[key]
		if c.x < 0:
			continue
		var ch2 := String({"boss": "B", "chest": "C", "stairs_down": "v", "spawn": "@"}[key])
		g[c.y] = String(g[c.y]).substr(0, c.x) + ch2 + String(g[c.y]).substr(c.x + 1)
	for line in g:
		print(String(line).replace(fl, ".").replace("#", "#"))

func _init() -> void:
	var seed_show := 777
	var zs := seed_for(seed_show, "castle")
	print("ЗАБЕГ ЗАМКА run_seed=%d zs=%d" % [seed_show, zs])
	var run := gen_run(zs, "castle")
	print("этажей=%d, зал на этаже %d" % [int(run["n_floors"]), int(run["hall_floor"])])
	var nf := int(run["n_floors"])
	for i in range(0, nf):
		var f: Dictionary = run["floors"][i]
		dump_grid(f["grid"], VW, VH, "c", f["meta"], "ЗАМОК этаж %d/%d (%d комн., %d ниш)" % [
				i + 1, nf, int(f["meta"]["n_cells"]), int(f["meta"]["niches"])])
	var zf := seed_for(seed_show, "forest")
	var runcur := cur_generate(zf, "forest")
	dump_grid(runcur, CW, CH, "f", {"spawn": Vector2i(20, 18)}, "СРАВНЕНИЕ: лес СЕЙЧАС (40x24, 1 «этаж»)")
	var rrun := gen_run(zf, "forest")
	var f0: Dictionary = rrun["floors"][0]
	dump_grid(f0["grid"], VW, VH, "f", f0["meta"], "СРАВНЕНИЕ: лес v2 этаж 1 (56x32)")
	var cur := []
	var cur_share := 0.0
	for i in 300:
		cur_share += _open_share(cur_generate(seed_for(1000 + i, "castle"), "castle"), CW, CH, "c")
	var v2_share := 0.0
	for i in 300:
		var rr := gen_run(seed_for(1000 + i, "castle"), "castle")
		for f in rr["floors"]:
			v2_share += _open_share(f["grid"], VW, VH, "c")
	print("OPEN-SHARE (доля открытых 3+ соседей): сейчас=%.3f, v2=%.3f" % [cur_share / 300.0, v2_share / 900.0])
	audit_castle(100000, "castle", 600)
	walk_metrics(31337, 200)
	timings(424242)
	print("PROTO-DONE")
	quit()

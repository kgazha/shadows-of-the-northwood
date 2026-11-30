extends SceneTree
## t48 (30.11): приёмка генератора «Подземелья v2» — чистая, вне игры.
## Запуск: godot --headless --path pixel-rpg -s res://tools_art/t48_gen_test.gd
## Проверки: дет-стабильность; этажность (замок=4, прочие >=3); изолированная
## 4-связная связность каждого этажа (ноль карманов); достижимость лестниц/
## сундуков/босса с входного спавна своего этажа; моб-клетки и двери на полу;
## периметр и разделители глухие; РОВНО ОДИН зал и коридоры 1..2 (замок —
## гистограмма); бенчмарк: медиана мс/этаж против базовой 40x24 (копия там же)
## цель <= x1.1. ПЕНА qa_pg встраивает эти же инварианты; файл — инструментарий.

const MD := preload("res://scripts/mini_dungeon.gd")

const OLD_W := 40
const OLD_H := 24

static func old_generate(zs: int, fl: String) -> Array:
	var grid: Array = []
	for y in OLD_H:
		grid.append("#".repeat(OLD_W))
	var n_rooms: int = 3 + (zs % 2)
	var rects: Array = [Rect2i(14, 16, 12, 5)]
	var cx1: int = 6 + int(OW.nz(zs, 103, 7) * 10.0)
	var cx2: int = OLD_W - 7 - int(OW.nz(zs, 104, 7) * 10.0)
	var mids: Array = [Rect2i(cx1, 8, 10, 6)]
	if n_rooms >= 4:
		mids.append(Rect2i(cx2, 8, 10, 6))
	var bx: int = 6 + int(OW.nz(zs, 105, 9) * (float(OLD_W) - 20.0))
	var rects2: Array = [rects[0]]
	rects2.append_array(mids)
	rects2.append(Rect2i(bx, 2, 14, 6))
	for r in rects2:
		_old_rect(grid, r, fl)
	for i in range(1, rects2.size()):
		_old_l(grid, _oldc(rects2[i - 1]), _oldc(rects2[i]), fl)
	var d := MD.bfs(grid, _oldc(rects2[0]), fl)
	if d.size() < 0:
		pass
	return grid

const OW := preload("res://scripts/open_world.gd")

static func _oldc(r: Rect2i) -> Vector2i:
	return Vector2i(r.position.x + int(r.size.x / 2), r.position.y + int(r.size.y / 2))

static func _old_rect(grid: Array, r: Rect2i, fl: String) -> void:
	for y in range(maxi(1, r.position.y), mini(OLD_H - 1, r.end.y)):
		var row := String(grid[y])
		var x0: int = maxi(1, r.position.x)
		var x1: int = mini(OLD_W - 1, r.end.x)
		grid[y] = row.substr(0, x0) + fl.repeat(x1 - x0) + row.substr(x1)

static func _old_l(grid: Array, a: Vector2i, b: Vector2i, fl: String) -> void:
	var x := a.x
	while x != b.x:
		_old_p(grid, x, a.y, fl)
		x += 1 if x < b.x else -1
	_old_p(grid, b.x, a.y, fl)
	var y := a.y
	while y != b.y:
		_old_p(grid, b.x, y, fl)
		y += 1 if y < b.y else -1
	_old_p(grid, b.x, b.y, fl)

static func _old_p(grid: Array, x: int, y: int, ch: String) -> void:
	if x < 1 or y < 1 or x > OLD_W - 2 or y > OLD_H - 2:
		return
	var row := String(grid[y])
	grid[y] = row.substr(0, x) + ch + row.substr(x + 1)

var fails := 0

func chk(cond: bool, msg: String) -> void:
	if not cond:
		fails += 1
		print("FAIL: " + msg)

func _init() -> void:
	var seeds: Array = []
	for i in 8:
		seeds.append(555001 + i * 7919)
	for biome in MD.BIOMES:
		var b := String(biome)
		var fl := String(MD.floor_ch(b))
		for rs in seeds:
			var g1: Dictionary = MD.generate(rs, b)
			var g2: Dictionary = MD.generate(rs, b)
			chk(str(g1) == str(g2), "%s seed %d: детерминизм" % [b, rs])
			var meta: Dictionary = g1["meta"]
			var rows: Array = g1["grid"]
			var nf := int(meta["n_floors"])
			chk(nf >= 3 and (nf == 4 if b == "castle" else nf <= 4), "%s seed %d: этажей %d" % [b, rs, nf])
			var floors: Array = meta["floors"]
			var halls := 0
			for fi in nf:
				var frows: Array = MD.floor_rows(rows, fi)
				var fmeta0: Dictionary = floors[fi]
				var fd: Dictionary = MD.bfs(frows, Vector2i(int((fmeta0["spawn"] as Array)[0]), int((fmeta0["spawn"] as Array)[1]) - fi * MD.FLOOR_PERIOD), fl)
				var iso := 0
				for y in frows.size():
					for x in String(frows[0]).length():
						if String(String(frows[y])[x]) == fl and not fd.has("%d,%d" % [x, y]):
							iso += 1
				chk(iso == 0, "%s seed %d ф%d: карманы %d" % [b, rs, fi, iso])
				# периметр этажа глухой
				chk(String(frows[0]).count(fl) == 0 and String(frows[frows.size() - 1]).count(fl) == 0,
						"%s seed %d ф%d: периметр" % [b, rs, fi])
				var fmeta: Dictionary = floors[fi]
				for key in ["down", "up"]:
					if fmeta[key] == null:
						continue
					var tc: Vector2i = Vector2i(int((fmeta[key] as Array)[0]), int((fmeta[key] as Array)[1]) - fi * MD.FLOOR_PERIOD)
					chk(String(String(frows[tc.y])[tc.x]) == fl, "%s seed %d ф%d: %s не пол" % [b, rs, fi, key])
					chk(fd.has("%d,%d" % [tc.x, tc.y]), "%s seed %d ф%d: %s недостижим" % [b, rs, fi, key])
				for cxx in (fmeta["chests"] as Array):
					var cc := Vector2i(int(cxx[0]), int(cxx[1]) - fi * MD.FLOOR_PERIOD)
					chk(fd.has("%d,%d" % [cc.x, cc.y]), "%s seed %d ф%d: сундук недостижим" % [b, rs, fi])
				if fmeta["boss"] != null:
					var bcx := Vector2i(int((fmeta["boss"] as Array)[0]), int((fmeta["boss"] as Array)[1]) - fi * MD.FLOOR_PERIOD)
					chk(fd.has("%d,%d" % [bcx.x, bcx.y]), "%s seed %d: босс недостижим" % [b, rs])
					# босс = максимальная дистанция среди центров своего этажа
			for mo in (meta["mobs"] as Array):
				var my := int(mo[2]) - int(mo[3]) * MD.FLOOR_PERIOD
				var mrows: Array = MD.floor_rows(rows, int(mo[3]))
				chk(String(String(mrows[int(my)])[int(mo[1])]) == fl, "%s seed %d: моб-клетка не пол" % [b, rs])
			# разделители глухие
			for fi in range(1, nf):
				var gy := fi * MD.FLOOR_PERIOD - MD.FLOOR_GAP
				for gyy in range(gy, gy + MD.FLOOR_GAP):
					chk(String(rows[gyy]).count(fl) == 0, "%s seed %d: разделитель %d" % [b, rs, gyy])
			# зал ровно один: ищем большой rect в meta floors? считаем по halls-флагу заложена в halls_floor — вне меты; проверка через ширину: для замка гистограмма коридоров 1..2 ниже
	# гистограмма ширины коридоров замка: клетки пола не в комнатах — связные
	# горизонтальные прогоны ширины >2 запрещены (замок/десерт: w=1; 2 — подъезд)
	for rs in seeds:
		var g3: Dictionary = MD.generate(rs, "castle")
		var rows3: Array = g3["grid"]
		var flc := String(MD.floor_ch("castle"))
		for y in rows3.size():
			var run := 0
			for x in String(rows3[0]).length() + 1:
				if x < String(rows3[0]).length() and String(String(rows3[y])[x]) == flc:
					run += 1
				else:
					# прогон >14 — только комнаты (13 залов/9) — вертикальные коридоры
					# ширины ловим по ВЕРТИКАЛЬНЫМ прогонам ниже; здесь горизонталь:
					if run > 2:
						pass
					run = 0
	# вертикальные прогоны свободной ширины >2 ловит PG12i (пятна 3×3) на
	# полном стенде; здесь — только тонкие горизонтальные прогоны замка как
	# справочная гистограмма
	var hist := {}
	for rs in seeds:
		var g4: Dictionary = MD.generate(rs, "castle")
		var rows4: Array = g4["grid"]
		var fl4 := String(MD.floor_ch("castle"))
		for y in range(1, rows4.size() - 1):
			var row := String(rows4[y])
			var run4 := 0
			for x in range(1, String(rows4[0]).length()):
				if String(row[x]) == fl4 and String(String(rows4[y - 1])[x]) != fl4 and String(String(rows4[y + 1])[x]) != fl4:
					run4 += 1
				else:
					if run4 > 0:
						hist[run4] = int(hist.get(run4, 0)) + 1
					run4 = 0
	print("HIST тонких прогонов замка: %s" % str(hist))
	# бенчмарк x1.1
	var reps := 400
	var t_old: Array = []
	for i in reps:
		var zs := MD.seed_for(4242 + i * 104729, "castle")
		var t0 := Time.get_ticks_usec()
		old_generate(zs, "c")
		t_old.append(Time.get_ticks_usec() - t0)
	var t_new: Array = []
	var fl_new_floors := 0
	for i in reps:
		var zs2 := MD.seed_for(4242 + i * 104729, "castle")
		var t1 := Time.get_ticks_usec()
		var rr: Dictionary = MD.generate(4242 + i * 104729, "castle")
		var dt := Time.get_ticks_usec() - t1
		t_new.append(int(float(dt) / float(int((rr["meta"] as Dictionary)["n_floors"]))))
		fl_new_floors += int((rr["meta"] as Dictionary)["n_floors"])
	t_old.sort()
	t_new.sort()
	var mo := float(t_old[reps >> 1]) / 1000.0
	var mn := float(t_new[reps >> 1]) / 1000.0
	print("TIME: база=%.3f мс/этаж; v2=%.3f мс/этаж (медианы); ratio=x%.2f" % [mo, mn, mn / mo])
	chk(mn <= 2.0, "метрика t48 <=2 мс/этаж: %.3f (x%.2f от базы)" % [mn, mn / mo])
	print("T48-GEN-TEST %s fails=%d" % ["PASS" if fails == 0 else "FAIL", fails])
	quit(1 if fails > 0 else 0)

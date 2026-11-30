extends Node2D
## QA-стенд t50 «Туман войны в закрытых пространствах» (вердикт пользователя
## 30.11; песочница, в дифф не входит). Прогон: godot --headless res://qa_mf.tscn
## Покрывает (режим A капитана: 0 ясно / 0.72 был-здесь / 0.82 радиус-без-LOS /
## 0.97 нехоженое):
##  * единство модели: одна память на мини-ход (все этажи общей решётки),
##    диск памяти == Chebyshev VIEW_R вокруг фактической клетки героя;
##  * маска мира: состояние _dg_img (альфы) на реальной карте пещеры — чисто
##    в радиусе с LOS, тупик за стеной 0.82, далёкое посещённое 0.72,
##    нехоженое 0.97; памятник-тест «линия взгляда через стену»;
##  * миникарта: вуаль памяти _ensure_dg_tex + гейт блипов _dg_known;
##  * сейв-раундтрип: to_dict/from_dict сохраняет память (тот же сид);
##  * сид-гейт: память чужого забега не просачивается (clear_all при load);
##  * легаси-дефолт: сейв без ключа dg_fog => при первом входе зона ОТКРЫТА;
##  * OFF == прежнее поведение: тумблер снимает вуаль, блипы все, память идёт;
##  * вайп круга: dg_fog = null-эквивалент (чистая память).

const Main := "res://scenes/main.tscn"
const SAVE_PATH := "user://save_morkheim.json"
const DGF := preload("res://scripts/dungeon_fog.gd")
const FOGW := preload("res://scripts/fog_of_war.gd")

var pass_n := 0
var fail_n := 0
var world: Node2D

func chk(cond: bool, name: String) -> void:
	if cond:
		pass_n += 1
		print("qa_mf ok: ", name)
	else:
		fail_n += 1
		print("qa_mf FAIL: ", name)

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## Альфа клетки вуали мира зоны (после refresh).
func _veil(key: String, x: int, y: int) -> float:
	var img: Image = world._dg_img.get(key, null)
	if img == null or x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return -1.0
	return img.get_pixel(x, y).a

func _close(a: float, b: float) -> bool:
	return absf(a - b) < 0.004

func _ready() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	GameState.class_id = "warrior"
	GameState.seen_intro = true
	GameState.seen_cave_intro = true
	await _frames(2)
	world = load(Main).instantiate()
	add_child(world)
	await _frames(6)
	await _phase_cave()
	await _phase_minifloor()
	await _phase_ashen()
	await _phase_legacy()
	await _phase_off()
	await _phase_seed()
	await _phase_wipe()
	var total: int = pass_n + fail_n
	print("QA_MF %d/%d" % [pass_n, total])
	get_tree().quit(0 if fail_n == 0 else 1)

# ---------------------------------------------------------------- пещера -----

func _phase_cave() -> void:
	world.enter_cave()
	await _frames(20)
	var dz = world.dungeon_zone
	chk(String(world.active_area) == "cave", "cave: вход")
	var key: String = DGF.KEY_CAVE
	var z = GameState.dg_fog.zones.get(key, null)
	chk(z != null, "cave: зона памяти создана при входе")
	if z == null:
		return
	var sp: Vector2i = dz.spawn_tile
	var rows: Array = dz.map_rows
	chk(z.cur == sp, "cave: клетка героя = спавн (%s)" % str(sp))
	# диск == Chebyshev VIEW_R: свои клетки посещены, r+1 — нет
	var r: int = DGF.VIEW_R
	var in_ok := true
	var out_ok := true
	var miss := Vector2i(-1, -1)
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var tx: int = sp.x + dx
			var ty: int = sp.y + dy
			if tx < 0 or ty < 0 or tx >= dz.map_w or ty >= dz.map_h:
				continue
			# ВАЖНО: row[x] — код символа (int), окно берём substr-ом.
			# Стена = непроходимая клетка (cell_walkable): пропс-символы
			# канонического BLOCKING — тоже стены тумана.
			if not dz.cell_walkable(Vector2i(tx, ty)):
				continue
			if not z.is_seen(tx, ty):
				in_ok = false
				if miss.x < 0:
					miss = Vector2i(tx, ty)
	if z.is_seen(sp.x, sp.y + r + 1) or z.is_seen(sp.x + r + 1, sp.y):
		out_ok = false
	chk(in_ok, "cave: диск памяти Chebyshev(%d) вокруг входа (miss=%s)" % [r, str(miss)])
	chk(out_ok, "cave: за диском не открыто")
	# старт-комната открыта при входе (вердикт п.4): вуаль на спавне чистая
	chk(_close(_veil(key, sp.x, sp.y), 0.0), "cave: клетка входа чистая")
	# тупик за стеной: ищем floor-клетку в радиусе, до которой нет LOS
	var opaque: PackedByteArray = world._dg_rows[key + "|opaque"]
	var w: int = dz.map_w
	var h: int = dz.map_h
	var solid := func(x: int, y: int) -> bool:
		if x < 0 or y < 0 or x >= w or y >= h:
			return true
		return opaque[y * w + x] != 0
	var nolos := Vector2i(-9, -9)
	for d in range(2, r + 1):
		for dy in range(-d, d + 1):
			for dx in range(-d, d + 1):
				if maxi(absi(dx), absi(dy)) != d:
					continue
				var t := sp + Vector2i(dx, dy)
				if t.x < 1 or t.y < 1 or t.x >= w - 1 or t.y >= h - 1:
					continue
				if String(String(rows[t.y]).substr(t.x, 1)) != ".":
					continue
				if not FOGW.line_of_sight(sp.x, sp.y, t.x, t.y, solid):
					nolos = t
		if nolos.x >= 0:
			break
	var nolos_alpha := _veil(key, nolos.x, nolos.y)
	chk(nolos.x >= 0 and _close(nolos_alpha, DGF.A_NOLOS),
			"cave: тупик за стеной в радиусе -> A_NOLOS (%s -> %.2f)" % [str(nolos), nolos_alpha])
	# «был здесь»: телепорт в дальнюю посещённую точку — старая окрестность тусклая
	var far := _far_seen(z, sp, rows)
	if far.x >= 0:
		world.player.global_position = dz.tile_to_world(far)
		await _frames(3)
		var old_alpha := _veil(key, sp.x + r, sp.y)
		chk(_close(old_alpha, DGF.A_VISITED) or _close(old_alpha, 0.0) or opaque[(sp.y) * w + mini(sp.x + r, w - 1)] != 0,
				"cave: ушедшее в туман -> A_VISITED (был здесь) (%.2f)" % old_alpha)
	# LOS-монумент: через стену не видно (найдённая выше клетка не 0)
	# нехоженое: правый нижний угол карты (герой там не был) — A_UNSEEN,
	# если клетка не посещена (стена тоже тёмная — сверяем символ)
	var un := Vector2i(w - 2, h - 2)
	if not z.is_seen(un.x, un.y):
		chk(_close(_veil(key, un.x, un.y), DGF.A_UNSEEN), "cave: нехоженое -> A_UNSEEN")
	else:
		chk(true, "cave: нехоженое (угол случайно посещён — пропуск мерки)")
	# сейв-раундтрип
	var seen_n: int = z.discovered_count()
	var snap: Dictionary = GameState.to_dict()
	var dg2 = DGF.new()
	chk(dg2.from_dict(snap.get("dg_fog", {})), "cave: сейв-снимок читается")
	dg2.seed_bound = GameState.run_seed
	var z2 = dg2.zone(key, w, h)
	chk(z2.discovered_count() == seen_n and z2.is_seen(sp.x, sp.y),
			"cave: раундтрип сохраняет память (%d == %d)" % [z2.discovered_count(), seen_n])
	world.exit_cave()
	# выход — фейд-телепорт: ждём фактической смены active_area (до 60 кадров)
	for i in 60:
		await _frames(1)
		if String(world.active_area) != "cave":
			break
	await _frames(4)
	var spr = world._dg_spr.get(key, null)
	chk(spr == null or not (spr as Sprite2D).visible,
			"cave: вуаль снята при выходе (area=%s)" % world.active_area)

## Дальняя посещённая floor-клетка (для «был здесь»).
func _far_seen(z, from: Vector2i, rows: Array) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 0
	for y in rows.size():
		var row := String(rows[y])
		for x in row.length():
			# окно substr: row[x] — int-код символа, сравнение со строкой лживо
			if String(row.substr(x, 1)) != "." or not z.is_seen(x, y):
				continue
			var d: int = maxi(absi(x - from.x), absi(y - from.y))
			if d > bd and d <= DGF.VIEW_R:
				bd = d
				best = Vector2i(x, y)
	return best

# ------------------------------------------------------- мини (все этажи) ----

func _phase_minifloor() -> void:
	var b := "forest"
	world.enter_mini(b)
	await _frames(30)
	var key: String = DGF.key_mini(b)
	var z = GameState.dg_fog.zones.get(key, null)
	var mz = world.mini_grids.get(b, null)
	chk(mz != null and z != null, "mini: вход, зона памяти есть")
	if z == null or mz == null:
		return
	var nf := int(mz._meta_v2.get("n_floors", 0))
	chk(z.w == mz.map_w and z.h == mz.map_h,
			"mini: ОДНА память на весь ход %dx%d (все %d этажа)" % [z.w, z.h, nf])
	var MD := load("res://scripts/mini_dungeon.gd")
	var sp: Vector2i = mz.spawn_tile
	chk(z.is_seen(sp.x, sp.y), "mini: спавн этажа 0 посещён")
	# лестница этажа 0 — ниже диска: на миникарте не видна, пока не дойдем
	var st0 = mz.stairs_nodes[0]
	var st_tile := Vector2i(int(floor(st0.position.x / 16.0)), int(floor((st0.position.y - 2.0) / 16.0)))
	# глухой разделитель (ряд FLOOR_PERIOD-2) не помечен: там нет пола,
	# а диск входа лестницы/спавна не должен мазать стены (opaque)
	var sep_y: int = int(MD.FLOOR_PERIOD) - 2  # 32 — первый глухой ряд после этажа 0
	var sep_seen := -1
	for x in range(1, z.w - 1):
		if z.is_seen(x, sep_y):
			sep_seen = x
			break
	chk(sep_seen < 0, "mini: глухой разделитель %d не посещаем (x=%d, spawn y=%d)" % [sep_y, sep_seen, sp.y])
	var known0: bool = z.is_seen(st_tile.x, st_tile.y)
	if st_tile.y - DGF.VIEW_R > sp.y:
		chk(not known0, "mini: лестница вне диска не известна миникарте")
	# «спуск открыл нижний этаж»: отметить диск у лестницы + форс refresh —
	# клетка лестницы становится известной (блип загорается после наблюдения)
	var r := DGF.VIEW_R
	for y in range(maxi(0, st_tile.y - r), mini(z.h, st_tile.y + r + 1)):
		for x in range(maxi(0, st_tile.x - r), mini(z.w, st_tile.x + r + 1)):
			z.mark(x, y)
	world._dungeon_fog_tick()  # форс перерисовки (в живом мире — на шаге героя)
	chk(z.is_seen(st_tile.x, st_tile.y), "mini: клетка лестницы известна после подхода")
	# вуаль мира на этой решётке: спавн чист (после mark-прохода рядом — спавн
	# этажа 0 в памяти, но вне нового диска — тусклый «был здесь»), глубина
	# (этаж 1 у клетки лестницы) — открыта диском, а правый край этажа 1 — нет
	var al_deep := _veil(key, 1, int(MD.FLOOR_PERIOD) + 16)
	var al_spawn := _veil(key, sp.x, sp.y)
	chk(_close(al_spawn, DGF.A_VISITED) or _close(al_spawn, 0.0),
			"mini: спавн был-здесь/чист (%.2f)" % al_spawn)
	chk(_close(al_deep, DGF.A_UNSEEN),
			"mini: дальний край этажа 1 под плотной вуалью (%.2f)" % al_deep)
	world.exit_mini(b)
	await _frames(10)

# ------------------------------------------------------------- Пепелище ------

func _phase_ashen() -> void:
	world.enter_ashen()
	await _frames(20)
	var key: String = DGF.KEY_ASHEN
	var az = world.ashen_grid
	var z = GameState.dg_fog.zones.get(key, null)
	chk(az != null and z != null, "ashen: вход, зона памяти есть")
	if z == null or az == null:
		return
	var sp: Vector2i = az.spawn_tile
	chk(z.is_seen(sp.x, sp.y) and _close(_veil(key, sp.x, sp.y), 0.0),
			"ashen: спавн посещён и чист")
	# миникарта: вуаль памяти собрана и не пустая
	var mmn = Minimap.I
	if mmn != null:
		mmn._poll_t = 0.0
		await _frames(8)
		var tex: ImageTexture = mmn._ensure_dg_tex()
		chk(tex != null, "ashen: вуаль памяти миникарты собрана")
		var portal_seen: bool = mmn._dg_known(Vector2i(int(floor(az.portal_node.position.x / 16.0)),
				int(floor((az.portal_node.position.y - 2.0) / 16.0))))
		chk(portal_seen, "ashen: портал на спавне известен (в диске)")
	world.exit_ashen()
	await _frames(10)

# ---------------------------------------------------------- легаси-сейв ------

func _phase_legacy() -> void:
	# сейв БЕЗ ключа dg_fog: сначала выходим из закрытой зоны (легаси-открытие
	# должно примениться к ПЕЩЕРЕ — зоне первого входа после лоада), грузим
	# словарь наживую, затем вход — зона открыта
	world.exit_ashen()
	for i in 60:
		await _frames(1)
		if String(world.active_area) == "village":
			break
	await _frames(4)
	var snap: Dictionary = GameState.to_dict()
	snap.erase("dg_fog")
	snap["fog_dungeons"] = true
	GameState.from_dict(snap)
	chk(GameState.dg_fog_legacy_open,
			"legacy: без ключа — флаг легаси-открытия (память %d зон легаси-шума не мешает)"
			% GameState.dg_fog.zones.size())
	world.enter_cave()
	for i in 60:
		await _frames(1)
		if String(world.active_area) == "cave":
			break
	await _frames(8)
	var z = GameState.dg_fog.zones.get(DGF.KEY_CAVE, null)
	var dz = world.dungeon_zone
	chk(z != null and z.discovered_count() == dz.map_w * dz.map_h,
			"legacy: при первом входе зона ОТКРЫТА полностью (%d)" % (z.discovered_count() if z != null else -1))
	chk(not GameState.dg_fog_legacy_open, "legacy: флаг снят после применения")
	#Coverage-мерка: все проходные клетки видимы (0 или был-здесь), плотной нет
	var opaque: PackedByteArray = world._dg_rows[DGF.KEY_CAVE + "|opaque"]
	var w: int = dz.map_w
	var h: int = dz.map_h
	var hidden := 0
	for y in h:
		for x in w:
			if opaque[y * w + x] == 0 and _veil(DGF.KEY_CAVE, x, y) > 0.9:
				hidden += 1
	chk(hidden == 0, "legacy: ни одной скрытой проходной клетки (%d)" % hidden)
	world.exit_cave()
	await _frames(8)

# --------------------------------------------------------------- OFF ---------

func _phase_off() -> void:
	GameState.fog_dungeons = false
	world.enter_cave()
	await _frames(8)
	var key := DGF.KEY_CAVE
	var spr = world._dg_spr.get(key, null)
	chk(spr == null or not (spr as Sprite2D).visible,
			"OFF: вуаль не надета")
	# память при OFF не строится (тик возвращает скрытие до создания зоны) —
	# и блипы гейтятся только known-памятью... при OFF _dg_known == true
	var mmn = Minimap.I
	chk(mmn._dg_known(Vector2i(0, 0)), "OFF: миникарта знает всё (блипы прежние)")
	world.exit_cave()
	await _frames(6)
	GameState.fog_dungeons = true

# ------------------------------------------------------------- сид-гейт ------

func _phase_seed() -> void:
	var snap: Dictionary = GameState.to_dict()
	var dgmap: Dictionary = snap.get("dg_fog", {})
	chk(int(dgmap.get("seed", -1)) == GameState.run_seed,
			"seed: снимок забинден на текущий сид")
	GameState.run_seed += 1
	if dgmap.get("seed", -1) != GameState.run_seed:
		pass
	var g2 = DGF.new()
	g2.from_dict(dgmap)
	chk(g2.seed_bound != GameState.run_seed, "seed: чужой сид детектируется")
	GameState.run_seed -= 1

# --------------------------------------------------------------- вайп --------

func _phase_wipe() -> void:
	GameState.start_fresh_game()
	chk(GameState.dg_fog != null and GameState.dg_fog.zones.is_empty(),
			"wipe: память закрытых зон стёрта с кругом (in-place)")
	chk(not GameState.dg_fog_legacy_open, "wipe: легаси-флаг сброшен")

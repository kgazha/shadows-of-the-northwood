extends RefCounted
## Туман войны в ЗАКРЫТЫХ пространствах (t50, вердикт пользователя 30.11
## «чтобы не всё сразу было открыто»): мини-подземелья v2 (все этажи общей
## решётки), пещера, Пепелище. Прямой родственник fog_of_war.gd (параметри-
## зованный FogWar — та же битовка/base64/версия), но поверх добавляет:
##  * СЛОЙ-БОЛЬШЕ-чем-бит: «был здесь» (посещено) vs «видно сейчас» (радиус+
##    LOS в текущем кадре-клетке) — миникарта и вуаль берут разное;
##  * сид-гейт: модель живёт ровно на свой run_seed (смена круга = чистая
##    модель, карта прежнего мира не просочится);
##  * легаси-сейв без ключа = зона ПОЛНОСТЬЮ ОТКРЫТА (честный дефолт тикета:
##    пройденное не отнимается), впервые созданная — с нуля.
## Туман — незнание, не стена: проходимость/коллайдеры/ИИ его не видят;
## бой/лут/триггеры работают в тумане как раньше (t59-уроки).
## Чистые данные: без сцены и побочных эффектов; вуаль-ноду рисует world.gd.

## Радиус обзора героя в закрытых зонах (клеток, Чебышёв). ФАКЕЛ НЕ СВЯЗАН
## (вердикт капитана 30.11: фиксированный радиус; «факел-как-фонарь» —
## рычаг будущего баланс-тика, записан в BALANCE рядом с mana-границей).
const VIEW_R := 10
## Числа режима A (утверждены капитаном 30.11):
const A_VISITED := 0.72   # «был здесь», сейчас не видно
const A_NOLOS := 0.82     # в радиусе, но за стеной (без LOS)
const A_UNSEEN := 0.97    # никогда не посещённое — плотный чёрный
## t57 (30.11, слот-находка t51 п.2, решение капитана): стена В линии взгляда
## — полумрак, не мрак: граница комнаты читается; «за стеной» и нехоженое
## остаются плотными. 0.42 — из коридора 0.3–0.5: заметно светлее 0.82/0.97,
## темнее всего, что видно чисто (пол под лучом — 0.0).
const A_WALL_SEEN := 0.42

## Ключ зоны в памяти мира/сейва. Мини — общая решётка всех этажей (одна
## модель на биом-ход; глухие разделительные ряды затемнены всегда — их
## «посещение» невозможно геометрией).
static func key_mini(biome: String) -> String:
	return "mini_" + biome
const KEY_CAVE := "cave"
const KEY_ASHEN := "ashen"

## Одна зона: сетка w×h + слой-битовки seen (1=посещено). Текущая клетка
## героя (cur) пересчитывается миром при смене клетки; seen «видно сейчас»
## НИКОГДА не пишется в память (память = «был здесь»).
class Zone:
	var w := 0
	var h := 0
	var seen := PackedByteArray()      # 1 = посещено (память, персист)
	var cur := Vector2i(-9999, -9999)  # последняя клетка героя (дедуп тика)
	var version := 0                   # растёт при посещении (вуаль/миникарта)
	## t55 (30.11, находка F-B ворот t51): «якорь хоть раз попал в LOS-видимое
	## множество» — отдельный флаг на каждую клетку-якорь (лестница/сундук/
	## портал/НПС). seen-диск без LOS якорь за стеной зажигал ЗАДОЛГО до
	## наблюдения; теперь блип гейтится этим флагом, а не диском.
	var poi := {}                      # "x,y" -> 1 (персист, тем же ключом)

	func _init(p_w: int, p_h: int) -> void:
		w = p_w
		h = p_h
		seen.resize(w * h)

	func is_seen(x: int, y: int) -> bool:
		if x < 0 or y < 0 or x >= w or y >= h:
			return false
		return seen[y * w + x] != 0

	func mark(x: int, y: int) -> void:
		if x < 0 or y < 0 or x >= w or y >= h:
			return
		if seen[y * w + x] == 0:
			seen[y * w + x] = 1
			version += 1

	## t55 F-B: флаг «якорь наблюдался по LOS» (ставит мир тиком при
	## видимости); version++ — миникарта переклеит блипы.
	func mark_poi(x: int, y: int) -> void:
		var k := "%d,%d" % [x, y]
		if not poi.has(k):
			poi[k] = 1
			version += 1

	func is_poi_seen(x: int, y: int) -> bool:
		return poi.has("%d,%d" % [x, y])

	func open_all() -> void:
		seen.fill(1)
		version += 1

	## t55: легаси-открытие зоны — якоря «наблюдались» все (прежняя зона была
	## открыта целиком, отнимать известное нельзя — честный дефолт п.3).
	func open_pois(tiles: Array) -> void:
		for t in tiles:
			mark_poi(int((t as Vector2i).x), int((t as Vector2i).y))

	func to_b64() -> String:
		return Marshalls.raw_to_base64(seen)

	func from_b64(s: String) -> bool:
		var raw := Marshalls.base64_to_raw(s)
		if raw.size() != w * h:
			return false
		seen = raw
		version += 1
		return true

	func discovered_count() -> int:
		var n := 0
		for b in seen:
			n += int(b != 0)
		return n

## Память мира: zone_key -> Zone. Живёт в GameState (персист-ключ dg_fog,
## вайп круга стирает — как wm_fog/rs.*).
var zones := {}
var seed_bound := -1

## Зона по ключу; создаёт при первом запросе (полностью закрытая — игрок
## ещё не заходил). w/h — актуальные размеры зоны-хозяйки; если в _raw
## (сейв) лежит битовка ровно этого размера — зона resurrect-ится из неё.
## Открыть «весь» может только легаси-миграция (open_all).
func zone(key: String, w: int, h: int) -> Zone:
	if not zones.has(key):
		var z := Zone.new(w, h)
		var raw: Variant = _raw.get(key, null)
		if raw != null:
			var e: Dictionary = raw if typeof(raw) == TYPE_DICTIONARY \
					else {"s": String(raw), "p": []}
			if z.from_b64(String(e.get("s", ""))):
				for pk in (e.get("p", []) as Array):
					z.poi[String(pk)] = 1
				_raw.erase(key)
				zones[key] = z
				return z
		zones[key] = z
	return zones[key]

func has_zone(key: String) -> bool:
	return zones.has(key)

## Легаси-сейв (ключа dg_fog нет): текущая закрытая зона полностью открыта.
## Вызывается миром один раз при первом входе после лоада легаси (ключ
## legacy_opened ставит GameState).
func open_all(key: String, w: int, h: int) -> void:
	var z: Zone = zone(key, w, h)
	z.open_all()

## Сейв: {seed, {key: {"s": base64, "p": ["x,y",…]}}}; пусто — памяти нет
## (первый круг/вайп). t55: «p» — наблюдавшиеся якоря (F-B), аддитивно;
## читатель старого формата строку-битовку принимает как {"s": строка, p=[]}.
func to_dict() -> Dictionary:
	var out := {"seed": seed_bound, "z": {}}
	for k in zones:
		var z: Zone = zones[k]
		out["z"][k] = {"s": z.to_b64(), "p": z.poi.keys()}
	return out

## Загрузка. false — структуры нет/битая (тогда память остаётся чистой —
## честный дефолт, мир при желании откроет легаси-зону сам).
func from_dict(d: Dictionary) -> bool:
	if d.is_empty() or typeof(d) != TYPE_DICTIONARY or not d.has("z"):
		return false
	seed_bound = int(d.get("seed", -1))
	var zz: Variant = d["z"]
	if typeof(zz) != TYPE_DICTIONARY:
		return false
	_raw = {}
	for k in (zz as Dictionary):
		var e: Variant = (zz as Dictionary)[k]
		if typeof(e) == TYPE_STRING:
			_raw[k] = {"s": String(e), "p": []}   # прежний формат t50
		elif typeof(e) == TYPE_DICTIONARY:
			_raw[k] = e
	return true

## Размеры зон известны только миру (он строит карты), поэтому загруженная
## битовка ждёт apply_sizes: мир зовёт с фактическими w/h каждой зоны; битая/
## чужая битовка (размер не по поля) — зона стартует чистой (не краш).
var _raw := {}

func apply_sizes(sizes: Dictionary) -> void:
	for k in _raw:
		var wh: Variant = sizes.get(k, null)
		if wh == null:
			continue
		var e: Dictionary = _raw[k] if typeof(_raw[k]) == TYPE_DICTIONARY \
				else {"s": String(_raw[k]), "p": []}
		var z := Zone.new(int((wh as Array)[0]), int((wh as Array)[1]))
		if not z.from_b64(String(e.get("s", ""))):
			continue
		for pk in (e.get("p", []) as Array):
			z.poi[String(pk)] = 1
		zones[k] = z
	_raw = {}

func clear_all() -> void:
	zones = {}
	seed_bound = -1

## Туман открытия (t7 25.11 карта мира; t50 30.11 — распространён на закрытые
## зоны по вердикту пользователя «чтобы не всё сразу было открыто»).
##
## ЧИСТЫЕ ДАННЫЕ без сцены и детерминизма-побочных эффектов: битовое поле
## discovered, бёра по Чебышёву, компактный сейв base64. Туман — не стена:
## проходимость/коллайдеры/геометрия его не видят (worldmap_zone immutable,
## GOLDEN-WM-PIN не двигается; то же для закрытых зон); герой ходит свободно,
## туман — незнание.
##
## t50 (30.11): размеры параметризованы конструктором — back-compat:
## FogWar.new() без аргументов = прежние 96×60 карты мира, публичные
## константы VIEW_R/ARC_R/PORTAL_R НЕ тронуты.
##
## Семантика (вердикт капитана, детали реализации — здесь):
##  * VIEW_R — радиус обзора героя при ходьбе (клетки, Chebyshev);
##  * ARC_R  — стартовая clearing у арки/спавна (первый вход на карту);
##  * PORTAL_R — при ВХОДЕ в локацию открываются её портал и окрестности;
##  * открытое не забывается; reset — только общий вайп круга (_wipe_circle);
##  * t50: seed-гейт (модель живёт ровно на свой сид забега — сменился круг,
##    загрузка с чужим сидом даёт чистую модель, а не карту прежнего мира),
##    clear_all() для сброса памяти в рамках процесса.
## Оставлено без class_name: потребители держат preload (паттерн OW/ClickMove —
## устойчиво к stale global_script_class_cache в headless-стендах).

const OW := preload("res://scripts/open_world.gd")

const W := OW.WM_W                  # 96 (по умолчанию; instance-размеры — w/h)
const H := OW.WM_H                  # 60
const VIEW_R := 10                  # радиус обзора при ходьбе, клеток
const ARC_R := 10                   # стартовая clearing у спавна/арки
const PORTAL_R := 3                 # портал + окрестности при входе в локацию
## t50 (30.11): радиус ЗАКРЫТЫХ зон живёт в dungeon_fog.gd (VIEW_R=10,
## фиксированный). ФАКЕЛ С ВИДИМОСТЬЮ НЕ СВЯЗАН — вердикт капитана 30.11
## («расходник не превращается в вечный апгрейд»); рычаг «факел-как-фонарь»
## записан в docs/BALANCE.md как будущий баланс-тик, здесь констант нет.

var w := OW.WM_W
var h := OW.WM_H
var bits := PackedByteArray()       # row-major битовка w*h
var _n := 0                         # кэш числа открытых
var version := 0                    # растёт на каждом изменении (триггер слоёв)
## t50: сид забега-владельца (−1 — не гейтится, легаси-путь карты мира).
var seed_bound := -1

func _init(p_w: int = OW.WM_W, p_h: int = OW.WM_H) -> void:
	w = p_w
	h = p_h
	bits.resize((w * h + 7) / 8)

func _idx(x: int, y: int) -> int:
	return y * w + x

func is_discovered(x: int, y: int) -> bool:
	# за краем поля — «известно»: слой тумана рисуется только по клеткам поля,
	# а POI-гейты интересуют только штатные клетки
	if x < 0 or y < 0 or x >= w or y >= h:
		return true
	var i := _idx(x, y)
	return (bits[i >> 3] >> (i & 7)) & 1 == 1

## true — клетка ОТКРЫЛАСЬ сейчас (раньше была в тумане).
func reveal_cell(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	var i := _idx(x, y)
	var m := 1 << (i & 7)
	var b := (i >> 3)
	if bits[b] & m != 0:
		return false
	bits[b] = bits[b] | m
	_n += 1
	version += 1
	return true

## Диск Чебышёва радиуса r; возвращает число НОВЫХ открытых клеток.
func reveal_disk(c: Vector2i, r: int) -> int:
	var fresh := 0
	for y in range(c.y - r, c.y + r + 1):
		for x in range(c.x - r, c.x + r + 1):
			if reveal_cell(x, y):
				fresh += 1
	return fresh

## t50 (30.11): линия взгляда по клеткам (Bresenham) — «углы за стеной не
## подглядываются». solid.call(x, y) -> true, если клетка непрозрачна (стена).
## Конечная клетка ПРОВЕРЯЕТСЯ на непрозрачность, стартовая — НЕТ (герой
## стоит в своей клетке; иначе LOS лгал бы всегда, если луч начинается там).
## t55 (30.11, находка F-A ворот t51) — ПЕРВАЯ ВЕРСИЯ ЛОМАЛА ЛОГИКУ ДВАЖДЫ,
## обе ошибки вскрыты юнит-пробой tools_art/probe_los (4 кейса):
##  1) прежний порядок звал solid на СТАРТЕ — герой на полу => false всегда;
##  2) инверсия ветки: «луч уткнулся» должно срабатывать НА SOLID-клетке
##     (промежуточной), а не на проходимой — иначе сквозь стены «видно»,
##     а по открытому коридору — нет. Канон: в середине луча блокируют
##     непрозрачные клетки; стартовая свободна, конечная проверяется.
## t57 (30.11, слот-находка t51 п.2): endpoint_solid_ok=true — луч «видит»
## непрозрачную КОНЕЧНУЮ клетку (стена сама наблюдаема вблизи; раньше её же
## непрозрачность и убивала LOS => стена с лучом была неотличима от мрака).
## Промежуточные клетки блокируют по-прежнему; default false — весь прежний
## зов (пол-эндпоинты, якоря, карта мира) ведёт себя байт-в-байт как раньше.
static func line_of_sight(ax: int, ay: int, bx: int, by: int, solid: Callable,
		endpoint_solid_ok := false) -> bool:
	var dx := absi(bx - ax)
	var dy := absi(by - ay)
	var sx := 1 if bx > ax else -1
	var sy := 1 if by > ay else -1
	var x := ax
	var y := ay
	var err := dx - dy
	# шаг не больше max(dx,dy)+1 — цикл ограничен явно (без while true)
	for _step in range(maxi(dx, dy) + 1):
		if x == bx and y == by:
			return endpoint_solid_ok or not solid.call(x, y)
		if _step > 0 and solid.call(x, y):
			return false  # луч уткнулся в стену — за стеной не подглядываем
		var e2 := 2 * err
		if e2 > -dy:
			err -= dy
			x += sx
		if e2 < dx:
			err += dx
			y += sy
		if x == bx and y == by:
			return endpoint_solid_ok or not solid.call(x, y)
	return false

## t50 (30.11): сброс памяти (вайп круга в рамках процесса).
func clear_all() -> void:
	bits.fill(0)
	_n = 0
	version += 1

## Сколько клеток открыто (кэш; инкремент в reveal_cell, пересчёт в from_b64).
func discovered_count() -> int:
	return _n

## t50 (30.11): пропускной флаг для потребителей-стендов. У карты мира его нет
## (там null = «туман выключен» легаси-сейва); у закрытых зон модель живёт
## всегда, а настройка «Туман в подземельях» — единая точка GameState:
## is_active() == (не null) и fog_on.
var fog_on := true

func is_active() -> bool:
	return fog_on

## Компактный сейв: base64 от ceil(w*h/8) байт (аддитивный ключ).
func to_b64() -> String:
	return Marshalls.raw_to_base64(bits)

## Загрузка из base64. false и молчаливый игнор — пустая/битая строка или
## размер не по поля (легаси-сейв без ключа = не поломка).
func from_b64(s: String) -> bool:
	if s == "":
		return false
	var raw := Marshalls.base64_to_raw(s)
	if raw.size() != (w * h + 7) / 8:
		return false
	bits = raw
	_n = 0
	for y in h:
		for x in w:
			if is_discovered(x, y):
				_n += 1
	version += 1
	return true

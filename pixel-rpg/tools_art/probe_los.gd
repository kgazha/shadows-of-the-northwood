extends SceneTree
## t55 (30.11): юнит-проба канона line_of_sight (fog_of_war.gd). Поле —
## строка y=0, стена только в (2,1) (над серединой поля, вне коридора).
## Прогон: godot --headless -s res://tools_art/probe_los.gd  (exit 0 = 6/6).

const FOGW := preload("res://scripts/fog_of_war.gd")

func _init() -> void:
	var wall := {Vector2i(2, 1): 1, Vector2i(5, 0): 1}
	var sol := func(x: int, y: int) -> bool:
		return wall.has(Vector2i(x, y))
	var fails := 0
	# 1) открытый коридор (0,0)->(4,0): видно
	if not FOGW.line_of_sight(0, 0, 4, 0, sol):
		print("LOS FAIL 1: коридор без стен должен быть виден"); fails += 1
	# 2) стена посередине (0,0)->(6,0) через (5,0): не видно
	if FOGW.line_of_sight(0, 0, 6, 0, sol):
		print("LOS FAIL 2: за стеной видеть нельзя"); fails += 1
	# 3) стеновой эндпоинт (0,0)->(5,0): не видно
	if FOGW.line_of_sight(0, 0, 5, 0, sol):
		print("LOS FAIL 3: стеновой эндпоинт должен быть закрыт"); fails += 1
	# 4) своя клетка (0,0)->(0,0): видно (дедуп-кейс тика)
	if not FOGW.line_of_sight(0, 0, 0, 0, sol):
		print("LOS FAIL 4: своя клетка обязана быть видна"); fails += 1
	# 5) соседний пол (0,0)->(1,0): видно
	if not FOGW.line_of_sight(0, 0, 1, 0, sol):
		print("LOS FAIL 5: соседний пол должен быть виден"); fails += 1
	# 6) диагональ чистая (0,0)->(2,2): стена (2,1) вне трассы 45° => видно
	if not FOGW.line_of_sight(0, 0, 2, 2, sol):
		print("LOS FAIL 6: чистая диагональ должна быть видна"); fails += 1
	# 7) t57: стена-эндпоинт с endpoint_solid_ok=true (0,0)->(5,0) — видна
	if not FOGW.line_of_sight(0, 0, 5, 0, sol, true):
		print("LOS FAIL 7: стена под лучом обязана быть видна (полумрак)"); fails += 1
	# 8) t57: та же стена, но за ДРУГОЙ стеной (0,0)->(5,0) через... нет:
	#    (4,0)->(5,0) трасса чистая; берём (0,0)->(5,0) с доп. стеной (3,0)
	var wall2 := {Vector2i(2, 1): 1, Vector2i(5, 0): 1, Vector2i(3, 0): 1}
	var sol2 := func(x: int, y: int) -> bool:
		return wall2.has(Vector2i(x, y))
	if FOGW.line_of_sight(0, 0, 5, 0, sol2, true):
		print("LOS FAIL 8: стена за стеной видеться не обязана"); fails += 1
	print("PROBE_LOS %s" % ("OK 8/8" if fails == 0 else "FAIL %d" % fails))
	quit(0 if fails == 0 else 1)

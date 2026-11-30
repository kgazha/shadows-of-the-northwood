extends Node2D
## t55 F-D (30.11): мерка тика тумана В ПОКОЕ — цифры для отчёта (тикеты
## t55/F-D: было 0,377/0,456/0,923 мс на каждый кадр; стало ~0). Прогон:
## godot --headless res://tools_art/t55_tick_probe.tscn  (exit 0 всегда —
## это замер, не пин; печатает мс/тик покоя на пещере и ходе forest).

const Main := "res://scenes/main.tscn"
const DGF := preload("res://scripts/dungeon_fog.gd")

var world: Node2D

func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func _measure(tag: String, n: int) -> void:
	# прогрев + проверка, что грязь-флаг чист (первый тик после покоя — ноль)
	world._dungeon_fog_tick()
	var t0 := Time.get_ticks_usec()
	for i in n:
		world._dungeon_fog_tick()
	var dt := float(Time.get_ticks_usec() - t0) / float(n)
	print("T55TICK %s=%.4f ms/tick" % [tag, dt / 1000.0])

func _ready() -> void:
	GameState.class_id = "warrior"
	GameState.seen_intro = true
	GameState.seen_cave_intro = true
	await _frames(4)
	world = load(Main).instantiate()
	add_child(world)
	await _frames(8)
	world.enter_cave()
	await _frames(30)
	await _measure("cave_idle", 3000)
	world.exit_cave()
	for i in 60:
		await _frames(1)
		if String(world.active_area) == "village":
			break
	world.enter_mini("forest")
	await _frames(30)
	await _measure("mini_idle", 3000)
	print("T55TICK done")
	get_tree().quit(0)

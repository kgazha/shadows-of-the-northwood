# -*- coding: utf-8 -*-
"""Одноразовая правка зонда t51: убрать жёсткий preload тумана (в до-туманной
стадии 787890b файла нет — зонд обязан парситься и там) и починить печать
отладки, оставшуюся после удаления переменной p."""
import io
import os
import sys

P = os.path.join(os.path.dirname(os.path.abspath(__file__)), "probe_t51.gd")
src = io.open(P, encoding="utf-8").read()

old_const = 'const DGF := preload("res://scripts/dungeon_fog.gd")'
new_const = ('var DGF = null   # в до-туманной стадии (787890b) файла нет: зонд обязан '
             'парситься и там\nvar VIEW_R := 10\nconst KEY_CAVE := "cave"\n'
             'const KEY_ASHEN := "ashen"')
assert src.count(old_const) == 1, "якорь const не найден"
src = src.replace(old_const, new_const)

src = src.replace("DGF.KEY_CAVE", "KEY_CAVE").replace("DGF.KEY_ASHEN", "KEY_ASHEN")
src = src.replace("DGF.VIEW_R", "VIEW_R")

anchor = "\tGameState.run_seed = int(_env(\"T51SEED\", \"20261130\"))"
assert src.count(anchor) == 1, "якорь run_seed не найден"
init = ("\tif ResourceLoader.exists(\"res://scripts/dungeon_fog.gd\"):\n"
        "\t\tDGF = load(\"res://scripts/dungeon_fog.gd\")\n"
        "\t\tVIEW_R = int(DGF.VIEW_R)")
src = src.replace(anchor, init + anchor)

old_dbg = "key, str(c), str(z2.cur), p.x, p.y, str(zi.get(\"w\")), str(zi.get(\"h\")),"
new_dbg = ("key, str(c), str(z2.cur), world.player.global_position.x, "
           "world.player.global_position.y, str(zi.get(\"w\")), str(zi.get(\"h\")),")
assert src.count(old_dbg) == 1, "якорь отладочной печати не найден"
src = src.replace(old_dbg, new_dbg)

io.open(P, "w", encoding="utf-8", newline="\n").write(src)
print("правки применены; DGF осталось: %d" % src.count("DGF."))

# -*- coding: utf-8 -*-
"""Общий тихий слот — один драйвер по утверждённому порядку (30.11, t51/t55/t56).

Правило «тихое окно» здесь зашито механически: без 0 процессов Godot и с
загрузкой CPU ниже порога драйвер НЕ стартует (можно --force, но тогда числа
не считаются сертифицированными — ровно так потеряли прошлую батарею).

Порядок:
  1) probe --expect на текущем HEAD (ожидания t55: 0 прозрачных стен без LOS,
     0 невидимых якорей, тик тумана <= 0,10 мс);
  2) perf --expect на том же HEAD (в тихом окне!);
  3) probe на базе 787890b (знаменатель «против базы»);
  4) одна батарея-каноник node tools/qa/run_all.js.
HEAD сверяется до и после каждой стадии: если он уехал между стадиями, драйвер
останавливается — нельзя сертифицировать сборку, отличную от той, что меряла пены.

Употребление: python diag-t51/slot_run.py [--rev <sha>] [--base <sha>] [--force]
"""
import io
import json
import os
import subprocess
import sys

D = os.path.dirname(os.path.abspath(__file__))
PY = sys.executable


def sh(cmd):
    print("$ " + " ".join(cmd))
    return subprocess.run(cmd, cwd=os.path.join(D, ".."), text=True,
                          encoding="utf-8", errors="replace")


def godots():
    r = subprocess.run(["powershell", "-NoProfile", "-Command",
                        "@(Get-CimInstance Win32_Process | Where-Object "
                        "{ $_.Name -like 'Godot*' }).Count"],
                       capture_output=True, text=True, encoding="utf-8",
                       errors="replace")
    try:
        return int((r.stdout or "0").strip().splitlines()[-1])
    except (ValueError, IndexError):
        return -1


def cpu_load():
    r = subprocess.run(["powershell", "-NoProfile", "-Command",
                        "[math]::Round((Get-CimInstance Win32_Processor | "
                        "Measure-Object -Property LoadPercentage -Average).Average)"],
                       capture_output=True, text=True, encoding="utf-8",
                       errors="replace")
    try:
        return int((r.stdout or "0").strip().splitlines()[-1])
    except (ValueError, IndexError):
        return -1


def git(*a):
    r = subprocess.run(["git"] + list(a), cwd=os.path.join(D, ".."),
                       capture_output=True, text=True, encoding="utf-8",
                       errors="replace")
    return (r.stdout or "").strip()


def dirty():
    out = git("status", "--porcelain")
    return [l for l in out.splitlines() if l and not l.startswith("?? ")]


def main():
    args = sys.argv[1:]
    rev = args[args.index("--rev") + 1] if "--rev" in args else git("rev-parse", "--short", "HEAD")
    base = args[args.index("--base") + 1] if "--base" in args else "787890b"
    force = "--force" in args
    print("HEAD=%s база=%s" % (rev, base))
    g, c = godots(), cpu_load()
    print("тишина: процессов Godot = %s, загрузка CPU = %s %%" % (g, c))
    if not force and (g != 0 or c > 25):
        print("СТОП: тихое окно не подтверждено (нужно 0 Godot и CPU <= 25 %%). "
              "--force не отменяет, что числа будут несертифицированными.")
        return 2
    d = dirty()
    if d:
        print("СТОП: грязное дерево по отслеживаемым файлам (%d): %s" % (len(d), d[:4]))
        return 2
    log = io.open(os.path.join(D, "slot_%s.log" % rev), "w", encoding="utf-8")
    stages = [
        ("зоны t55 (ожидания)", [PY, os.path.join("diag-t51", "run_probe.py"),
                                 "--tag", "t55", "--rev", rev, "--steps", "60", "--expect"]),
        ("перф t55 (ожидания)", [PY, os.path.join("diag-t51", "run_probe.py"),
                                 "--tag", "perf_t55", "--rev", rev, "--zones", "cave",
                                 "--steps", "10", "--reuse", "--perf", "--expect"]),
        ("база «против»", [PY, os.path.join("diag-t51", "run_probe.py"),
                           "--tag", "base", "--rev", base, "--steps", "60", "--reuse"]),
        ("батарея-каноник", ["node", os.path.join("tools", "qa", "run_all.js")]),
    ]
    results = []
    for name, cmd in stages:
        head_now = git("rev-parse", "--short", "HEAD")
        print("\n=== %s ===" % name)
        log.write("\n=== %s (HEAD %s) ===\n" % (name, head_now))
        log.flush()
        out = log
        bat = None
        if name.startswith("батарея"):
            bat = io.open(os.path.join(D, "battery.log"), "w", encoding="utf-8")
            out = bat
        r = subprocess.run(cmd, cwd=os.path.join(D, ".."), stdout=out,
                           stderr=subprocess.STDOUT, text=True,
                           encoding="utf-8", errors="replace")
        if bat is not None:
            bat.close()
        head_after = git("rev-parse", "--short", "HEAD")
        results.append((name, r.returncode, head_now, head_after, head_now == head_after))
        print("   exit=%s HEAD до/после: %s/%s%s" % (r.returncode, head_now, head_after,
              "" if head_now == head_after else "  <== HEAD УЕХАЛ"))
        if head_now != head_after:
            print("СТОП: сборка сменилась посреди слота — пены сняты по другой сборке, "
                  "переснять заново.")
            break
    print("\n=== ИТОГ СЛОТА (вставить в diag-t51/VERDICT.md) ===")
    print("HEAD=%s база=%s тихо: Godot=%s CPU=%s%%" % (rev, base, g, c))
    for name, code, h0, h1, same in results:
        print("  %-22s exit=%s HEAD %s%s" % (name, code, h0, "" if same else " (уехал!)"))
    tail = os.path.join(D, "..", "diag-t51", "battery.log")
    print("  полный лог слота: diag-t51/slot_%s.log" % rev)
    if os.path.exists(tail):
        print("  батарея: diag-t51/battery.log")
    log.close()
    return 0 if all(c == 0 and s for _, c, _, _, s in results) else 1


if __name__ == "__main__":
    sys.exit(main())

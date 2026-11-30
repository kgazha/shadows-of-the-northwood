# -*- coding: utf-8 -*-
"""t53 (30.11) — сте́йджер и сборщик независимого симулятора маны (qa-gate).

Стейдж собирается из ЛЮБОГО коммита (git archive), поэтому «до» и «после» — это
два коммита, а не «дерево и HEAD»: правка t52 влита в 09:18 коммитом 90b4bef, и
кто попытается мерить «до» рабочим деревом или старым HEAD — тот измерит «после».

Запуск:
  python diag-t53/run_sim.py --tag do    --rev 90b4bef^     # до правки
  python diag-t53/run_sim.py --tag posle --rev HEAD         # после правки
"""
import json
import os
import shutil
import subprocess
import sys

D = os.path.dirname(os.path.abspath(__file__))
W = os.path.dirname(D)
GODOT = os.path.join(W, "tools", "godot", "Godot_v4.7.2-stable_win64_console.exe")
SIM = ("sim_mana.gd", "sim_mana.tscn")
OUT = os.path.join(D, "out")


def sh(cmd, timeout=1200):
    return subprocess.run(cmd, cwd=W, capture_output=True, text=True,
                          encoding="utf-8", errors="replace", timeout=timeout)


def fresh_dir(p):
    """Каталог заново. rmtree на Windows спотыкается о readonly-файлы из tar и о
    хвосты предыдущего запуска Godot, поэтому есть запасной путь с очисткой
    атрибута и exist_ok на финал."""
    if os.path.exists(p):
        def _clear(func, path, exc):
            try:
                os.chmod(path, 0o777)
                func(path)
            except OSError:
                pass
        shutil.rmtree(p, onerror=_clear)
    os.makedirs(p, exist_ok=True)


def build_stage(tag, rev):
    stage = os.path.join(D, "stage_%s" % tag)
    z = os.path.join(D, "%s.zip" % tag)
    if os.path.exists(z):
        os.remove(z)
    r = sh(["git", "archive", "--format=zip", "-o", z, rev, "--", "pixel-rpg"])
    if r.returncode != 0:
        print("FATAL git archive %s: %s" % (rev, (r.stderr or "")[:300]))
        return None
    un = os.path.join(D, "_un_%s" % tag)
    fresh_dir(un)
    r = sh(["tar", "-xf", z, "-C", un])
    if r.returncode != 0:
        print("FATAL tar: %s" % (r.stderr or "")[:300])
        return None
    fresh_dir(stage)
    shutil.copytree(os.path.join(un, "pixel-rpg"), stage, dirs_exist_ok=True)
    for f in SIM:
        shutil.copy2(os.path.join(D, f), os.path.join(stage, f))
    # контроль сборки: какой пул и какие константы регена легли в стейдж
    cd = open(os.path.join(stage, "scripts", "classes_data.gd"),
              encoding="utf-8", errors="replace").read()
    gs = open(os.path.join(stage, "scripts", "game_state.gd"),
              encoding="utf-8", errors="replace").read()
    probe = [ln.strip() for ln in cd.splitlines() if '"mana": ' in ln and "firebolt" not in ln][:1]
    probe += [ln.strip() for ln in gs.splitlines() if ln.startswith("const MANA_REGEN")][:3]
    print("стейдж %s (rev %s):" % (tag, rev))
    for p in probe:
        print("   %s" % p[:100])
    imp = os.path.join(D, "appdata_import")
    fresh_dir(imp)
    env = dict(os.environ, APPDATA=imp, LOCALAPPDATA=imp)
    for i in range(2):
        subprocess.run([GODOT, "--headless", "--path", stage, "--import"], cwd=stage,
                       env=env, capture_output=True, timeout=900)
    return stage


def run(tag, rev):
    stage = build_stage(tag, rev)
    if stage is None:
        return None
    app = os.path.join(D, "appdata_%s" % tag)
    fresh_dir(app)
    env = dict(os.environ, APPDATA=app, LOCALAPPDATA=app, PYTHONIOENCODING="utf-8")
    log = os.path.join(D, "sim_%s.log" % tag)
    with open(log, "w", encoding="utf-8") as fh:
        p = subprocess.run([GODOT, "--headless", "--path", stage, "--fixed-fps", "60",
                            "--quit-after", "3000", "res://sim_mana.tscn"],
                           cwd=stage, env=env, stdout=fh, stderr=subprocess.STDOUT,
                           encoding="utf-8", errors="replace", timeout=1500)
    txt = open(log, encoding="utf-8", errors="replace").read()
    line = None
    for ln in txt.splitlines():
        if ln.startswith("T53JSON "):
            line = ln[len("T53JSON "):]
    if line is None:
        print("нет T53JSON, exit=%s — ошибки и последние строки лога:" % p.returncode)
        errs = [ln for ln in txt.splitlines()
                if "Parse Error" in ln or "SCRIPT ERROR" in ln][:6]
        print("\n".join(errs if errs else txt.splitlines()[-12:]))
        return None
    data = json.loads(line)
    data["_rev"] = rev
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(OUT, "sim_%s.json" % tag), "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    print("готово tag=%s exit=%s" % (tag, p.returncode))
    return data


def brief(d):
    if d is None:
        return "нет данных"
    f60, f120 = d.get("fight_60", {}), d.get("fight_120", {})
    sk, po, dw, wa, le, cl = (d.get("skirmishes", {}), d.get("potion", {}),
                             d.get("deepwell", {}), d.get("warrior", {}),
                             d.get("legacy", {}), d.get("clock", {}))
    return ("пул %s | 60 с: %s выстрелов, засуха %s, мин. запас %s, конец %s | "
            "120 с: %s выстрелов, засуха %s, конец %s | стычки %s, после пауз %s | "
            "реген 20 с: бой +%s, тишина +%s | костёр %s (пул %s) | травки hp=%s мана=%s/%s | "
            "колодец %s->%s (ожидание %s) | воин без вещей %s/%s | легаси loaded=%s мана %s/%s | "
            "часы cd %s -> %s") % (
        f60.get("pool"), f60.get("shots"), f60.get("dry_t"), f60.get("min_before"),
        f60.get("end_mana"), f120.get("shots"), f120.get("dry_t"), f120.get("end_mana"),
        sk.get("shots"), sk.get("after_pause"), d.get("gain_combat_20"),
        d.get("gain_peace_20"), d.get("campfire"), d.get("campfire_pool"),
        po.get("hp"), po.get("mana"), po.get("pool"), dw.get("pool_no_affix"),
        dw.get("pool_with_affix"), dw.get("expected"), wa.get("max_mana"),
        wa.get("mana"), le.get("loaded"), le.get("mana"), le.get("max_mana"),
        cl.get("cd_after_cast"), cl.get("cd_after_120_frames"))


if __name__ == "__main__":
    a = sys.argv
    tag = a[a.index("--tag") + 1] if "--tag" in a else "run"
    rev = a[a.index("--rev") + 1] if "--rev" in a else "HEAD"
    print(brief(run(tag, rev)))

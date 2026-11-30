# -*- coding: utf-8 -*-
"""t51 (30.11) — сте́йджер независимого зонда тумана войны (qa-gate).

Стадии — КОММИТЫ (не рабочее дерево): «после» = HEAD с туманом, «база» =
787890b (последний срез ДО тумана t50) — нужно для пены 5 «OFF == прежнее
поведение»: одна и та же сигнатура состояния на двух стадиях.

Запуск:
  python diag-t51/run_probe.py --tag after --rev f336e1d
  python diag-t51/run_probe.py --tag base  --rev 787890b --perf-off
  python diag-t51/run_probe.py --tag after2 --rev f336e1d --reuse   # детерминизм
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys

D = os.path.dirname(os.path.abspath(__file__))
W = os.path.dirname(D)
GODOT = os.path.join(W, "tools", "godot", "Godot_v4.7.2-stable_win64_console.exe")
FILES = ["probe_t51.gd", "probe_t51.tscn"]
OUT = os.path.join(D, "out")


def sh(cmd, timeout=1800):
    return subprocess.run(cmd, cwd=W, capture_output=True, text=True,
                          encoding="utf-8", errors="replace", timeout=timeout)


def fresh_dir(p):
    if os.path.exists(p):
        def _clear(func, path, exc):
            try:
                os.chmod(path, 0o777)
                func(path)
            except OSError:
                pass
        shutil.rmtree(p, onerror=_clear)
    os.makedirs(p, exist_ok=True)


def parse_check(stage, env):
    """Проверка синтаксиса зонда ДО прогона: сцена с непарсящимся скриптом не
    вызывает quit() и вешает процесс на весь таймаут прогона. False — не парсится."""
    ok = True
    for f in FILES:
        if not f.endswith(".gd"):
            continue
        c = subprocess.run([GODOT, "--headless", "--path", stage, "--check-only",
                            "--script", "res://" + f], cwd=stage, env=env,
                           capture_output=True, text=True, encoding="utf-8",
                           errors="replace", timeout=300)
        txt = (c.stdout or "") + (c.stderr or "")
        # --check-only не поднимает автозагрузку (GameState) — Compile Error по
        # идентификатору ожидаем; важен именно PARSE (иначе сцена висит)
        if "Parse Error" in txt:
            ok = False
            print("ПАРС %s: %s" % (f, " | ".join(
                [ln for ln in txt.splitlines() if "Parse Error" in ln][:6])))
    return ok


def build_stage(tag, rev, reuse):
    stage = os.path.join(D, "stage_%s" % tag)
    if reuse and os.path.isdir(stage):
        for f in FILES:
            shutil.copy2(os.path.join(D, f), os.path.join(stage, f))
        if not parse_check(stage, dict(os.environ, APPDATA=os.path.join(D, "appdata_import"),
                                       LOCALAPPDATA=os.path.join(D, "appdata_import"))):
            return None
        print("стейдж %s переиспользован (rev %s)" % (tag, rev))
        return stage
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
    for f in FILES:
        shutil.copy2(os.path.join(D, f), os.path.join(stage, f))
    src = open(os.path.join(stage, "scripts", "world.gd"),
               encoding="utf-8", errors="replace").read()
    marks = [ln.strip()[:80] for ln in src.splitlines()
             if "_dg_opaque_mask" in ln or "const FOG_COLORS" in ln][:2]
    has_dg = os.path.exists(os.path.join(stage, "scripts", "dungeon_fog.gd"))
    print("стейдж %s (rev %s): dungeon_fog.gd=%s | %s" % (tag, rev, has_dg, " | ".join(marks)))
    imp = os.path.join(D, "appdata_import")
    fresh_dir(imp)
    env = dict(os.environ, APPDATA=imp, LOCALAPPDATA=imp)
    for i in range(2):
        subprocess.run([GODOT, "--headless", "--path", stage, "--import"], cwd=stage,
                       env=env, capture_output=True, timeout=1500)
    if not parse_check(stage, env):
        return None
    return stage


def run(tag, rev, reuse, steps, zones, perf, do_dump):
    stage = build_stage(tag, rev, reuse)
    if stage is None:
        return None
    os.makedirs(OUT, exist_ok=True)
    dump = os.path.join(OUT, "canon_%s.json" % tag) if do_dump else ""
    if do_dump and os.path.exists(dump):
        os.remove(dump)
    app = os.path.join(D, "appdata_%s" % tag)
    fresh_dir(app)
    env = dict(os.environ, APPDATA=app, LOCALAPPDATA=app, PYTHONIOENCODING="utf-8",
               T51STEPS=str(steps), T51ZONES=zones, T51OUT=dump)
    if perf:
        env["T51PERF"] = "1"
    if "--expect" in sys.argv:
        env["T51EXPECT"] = "1"
    log = os.path.join(D, "probe_%s.log" % tag)
    with open(log, "w", encoding="utf-8", errors="replace") as fh:
        p = subprocess.run([GODOT, "--headless", "--path", stage, "res://probe_t51.tscn"],
                           cwd=stage, env=env, stdout=fh, stderr=subprocess.STDOUT,
                           encoding="utf-8", errors="replace", timeout=420)
    txt = open(log, encoding="utf-8", errors="replace").read()
    line = None
    for ln in txt.splitlines():
        if ln.startswith("T51JSON "):
            line = ln[len("T51JSON "):]
    if line is None:
        print("нет T51JSON, exit=%s — ошибки/хвост лога:" % p.returncode)
        errs = [ln for ln in txt.splitlines()
                if "Parse Error" in ln or "SCRIPT ERROR" in ln][:10]
        print("\n".join(errs if errs else txt.splitlines()[-16:]))
        return None
    data = json.loads(line)
    data["_rev"] = rev
    data["_dump_sha"] = hashlib.sha256(open(dump, "rb").read()).hexdigest() \
        if (do_dump and os.path.exists(dump)) else "нет дампа"
    with open(os.path.join(OUT, "probe_%s.json" % tag), "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
    print("готово tag=%s exit=%s hard=%s soft=%s дамп %s"
          % (tag, p.returncode, len(data.get("hard", [])),
             len(data.get("soft", [])), (data["_dump_sha"] or "")[:16]))
    for h in data.get("hard", []):
        print("  БРАК: " + h)
    for s in data.get("soft", []):
        print("  примечание: " + s)
    for zl, m in (data.get("zones") or {}).items():
        if isinstance(m, dict) and "bot_cells" in m:
            print("  {zl:<13} бот {bc} (зачтено {br}, пропуск {bs}, инверсия {mb}) | "
                  "память {sa} (ожид. {ec}) | перебор {ov} недопис {un} стен_память {wm} | "
                  "полы_без_LOS {ht} углы {sc} стены {cw} (с_лучом {cwl}, без_луча {cwn}) | "
                  "якоря {an} сквозь_стену {atw} disk_nolos {dn} блип_без_LOS {bn} | "
                  "блипы {gb} poi_гейт={pg} poi_расх={pb} poi_до_LOS={pl} mm={mz} | "
                  "вуалей {vv}/{vs}".format(
                      zl=zl, bc=m.get("bot_cells"), br=m.get("bot_registered"),
                      bs=m.get("bot_skipped"), mb=m.get("map_bad"), sa=m.get("seen_after"),
                      ec=m.get("exp_cells"), ov=m.get("over"), un=m.get("under"),
                      wm=m.get("wall_marked"), ht=m.get("hard_through_wall"),
                      sc=m.get("soft_corner"), cw=m.get("clear_wall"),
                      cwl=m.get("clear_wall_los"), cwn=m.get("clear_wall_nolos"),
                      an=m.get("anchors"), atw=m.get("anchors_through_wall"),
                      dn=m.get("disk_nolos"), bn=m.get("anchors_blip_no_los"),
                      gb=m.get("gate_bad"), pg=m.get("poi_gate_exists"),
                      pb=m.get("poi_bad"), pl=m.get("poi_before_los"),
                      mz=m.get("mm_zone"),
                      vv=m.get("veils_visible"), vs=m.get("veils")))
    if data.get("perf"):
        for k, v in sorted(data["perf"].items()):
            print("  кадр %-26s %s"
                  % (k, ("%.3f мс" % v) if isinstance(v, (int, float)) else v))
    return data


if __name__ == "__main__":
    a = sys.argv
    tag = a[a.index("--tag") + 1] if "--tag" in a else "run"
    rev = a[a.index("--rev") + 1] if "--rev" in a else "HEAD"
    zones = a[a.index("--zones") + 1] if "--zones" in a else \
        "cave,ashen,mini_forest,mini_castle"
    steps = int(a[a.index("--steps") + 1]) if "--steps" in a else 90
    d = run(tag, rev, "--reuse" in a, steps, zones, "--perf" in a,
            "--nodump" not in a)
    print("реестр: diag-t51/out/probe_%s.json" % tag if d is not None else "нет данных")

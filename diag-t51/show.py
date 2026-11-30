# -*- coding: utf-8 -*-
"""t51 — сводка по сохранённым JSON зонда (без повтора прогонов): таблица зон,
сейв/легаси/OFF, сравнение сигнатур «до тумана» / «после», sha дампов."""
import io
import json
import os
import sys

D = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(D, "out")


def load(tag):
    p = os.path.join(OUT, "probe_%s.json" % tag)
    if not os.path.exists(p):
        return None
    return json.load(io.open(p, encoding="utf-8"))


def table(tag):
    d = load(tag)
    if d is None:
        print("нет %s" % tag)
        return
    print("== %s (rev %s, сид %s, туман-флаг %s, дамп %s)" % (
        tag, d.get("_rev"), d.get("run_seed"), d.get("fog_flag"),
        (d.get("_dump_sha") or "")[:16]))
    for zl, m in (d.get("zones") or {}).items():
        if not isinstance(m, dict) or "bot_cells" not in m:
            continue
        print("  %-13s бот %s/зачтено %s (пропуск %s, инверсия %s) | память %s/ожид %s "
              "| перебор %s недопис %s стен %s | полы-сквозь-стену %s углы %s стены %s "
              "| якоря %s (сквозь %s, disk_nolos %s, блип_без_LOS %s) | гейт %s mm=%s | вуали %s/%s"
              % (zl, m.get("bot_cells"), m.get("bot_registered"), m.get("bot_skipped"),
                 m.get("map_bad"), m.get("seen_after"), m.get("exp_cells"), m.get("over"),
                 m.get("under"), m.get("wall_marked"), m.get("hard_through_wall"),
                 m.get("soft_corner"), m.get("clear_wall"), m.get("anchors"),
                 m.get("anchors_through_wall"), m.get("disk_nolos"),
                 m.get("anchors_blip_no_los"), m.get("gate_bad"), m.get("mm_zone"),
                 m.get("veils_visible"), m.get("veils")))
    for k in ("save", "legacy", "off"):
        if k in (d.get("zones") or {}):
            print("  %-13s %s" % (k, json.dumps(d["zones"][k], ensure_ascii=False)))
    if d.get("perf"):
        for k, v in sorted(d["perf"].items()):
            print("  кадр %-22s %.3f мс" % (k, v))
    print("  БРАК (%d): %s" % (len(d.get("hard", [])), "; ".join(d.get("hard", [])) or "нет"))
    for s in d.get("soft", []):
        print("  примечание: " + s)
    return d


if __name__ == "__main__":
    tags = sys.argv[1:] or ["after", "after2", "base"]
    ds = {}
    for t in tags:
        ds[t] = table(t)
    if ds.get("after") and ds.get("after2"):
        a, b = ds["after"].get("_dump_sha"), ds["after2"].get("_dump_sha")
        print("\nДЕТЕРМИНИЗМ: %s vs %s => %s" % ((a or "")[:20], (b or "")[:20],
                                                 "СОВПАЛО" if a and a == b else "РАЗВЕШЛОСЬ"))
    if ds.get("after") and ds.get("base"):
        print("\nОФФ-СИГНАТУРА (OFF после тумана vs стадия до тумана):")
        print("  после OFF: %s" % json.dumps(ds["after"].get("sig", {}).get("off"),
                                             ensure_ascii=False))
        print("  до тумана: есть ли узлы вуали: %s" % json.dumps(
            {k: v for k, v in ds["base"].get("sig", {}).items()
             if k in ("cave", "ashen", "mini_forest", "mini_castle")}, ensure_ascii=False))

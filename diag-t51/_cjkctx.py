# -*- coding: utf-8 -*-
"""Контексты нарушений гигиены в моём исходящем тексте (для самоотчёта)."""
import glob
import io
import json
import os
import re

CJK = re.compile(u"[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]")
GLUE = re.compile(u"[а-яА-Я][A-Za-z]{2,}[а-яА-Я]|[A-Za-z]{2,}[а-яА-Я]{2,}")

for p in glob.glob(os.path.join(".agent-teams", "*", "inbox", "captain.jsonl")):
    for idx, line in enumerate(io.open(p, encoding="utf-8", errors="replace"), 1):
        line = line.strip()
        if not line:
            continue
        try:
            m = json.loads(line)
        except ValueError:
            continue
        if m.get("from") != "qa-gate":
            continue
        txt = m.get("content", "")
        if not isinstance(txt, str):
            continue
        for mo in list(CJK.finditer(txt)) + list(GLUE.finditer(txt)):
            a, b = max(0, mo.start() - 34), min(len(txt), mo.end() + 34)
            print("сообщение #%d (%s): …%s…" % (
                idx, str(m.get("at") or m.get("ts") or "")[:19],
                txt[a:b].replace("\n", " ")))
import os

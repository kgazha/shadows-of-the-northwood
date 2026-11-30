# -*- coding: utf-8 -*-
"""Контексты хитов по почте заданного автора (для разбора: новое / цитата / ложный)."""
import glob
import io
import json
import os
import re
import sys

CJK = re.compile(u"[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af]")
GLUE = re.compile(u"[а-яА-Я][A-Za-z]{2,}[а-яА-Я]|[A-Za-z]{2,}[а-яА-Я]{2,}")
me = sys.argv[1] if len(sys.argv) > 1 else "artist-cave"
for p in glob.glob(os.path.join(".agent-teams", "*", "inbox", "*.jsonl")):
    for idx, line in enumerate(io.open(p, encoding="utf-8", errors="replace"), 1):
        line = line.strip()
        if not line:
            continue
        try:
            m = json.loads(line)
        except ValueError:
            continue
        if m.get("from") != me:
            continue
        txt = m.get("content", "")
        if not isinstance(txt, str):
            continue
        for mo in list(CJK.finditer(txt)) + list(GLUE.finditer(txt)):
            a, b = max(0, mo.start() - 44), min(len(txt), mo.end() + 44)
            print("%s#%d: «%s» …%s…" % (os.path.basename(p), idx, mo.group(0),
                                        txt[a:b].replace("\n", " ")))

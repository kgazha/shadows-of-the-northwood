# -*- coding: utf-8 -*-
"""Что реально лежит в записи почты команды: имена полей и авторство."""
import io
import json
import os

P = os.path.join(".agent-teams", "тени-наполнение-1", "inbox", "artist-cave.jsonl")
lines = [l for l in io.open(P, encoding="utf-8")]
print("строк в artist-cave.jsonl:", len(lines))
for i in (66, 67, 68):
    if i - 1 >= len(lines):
        continue
    m = json.loads(lines[i - 1])
    print("--- запись #%d, ключи: %s" % (i, sorted(m.keys())))
    for k in sorted(m):
        if k == "content":
            continue
        print("    %s = %s" % (k, str(m[k])[:70]))
    print("    content: …%s…" % str(m.get("content", ""))[:90].replace("\n", " "))
print("\nкто пишет в этот ящик (полю from/source):")
seen = {}
for l in lines:
    try:
        m = json.loads(l)
    except ValueError:
        continue
    key = (str(m.get("from")), str(m.get("source")))
    seen[key] = seen.get(key, 0) + 1
for k, v in sorted(seen.items()):
    print("   from=%s source=%s : %d" % (k[0], k[1], v))

# -*- coding: utf-8 -*-
"""Двойной скан гигиены (30.11, по прецеденту капитана): (1) CJK/кана/хангыль
в любом тексте — ловит подмену русского слова иероглифом, чего склейка-регулярка
не видит; (2) строгая склейка скриптов внутри одного токена.
Скан файлов И исходящего текста (наши собственные сообщения в почте команды).
Употребление: python diag-t51/_cjkscan.py --from <имя> "diag-t51/*.md" … ;
без --from считается qa-gate. Кодировка вывода — PYTHONIOENCODING=utf-8."""
import glob
import io
import json
import os
import re
import sys

CJK = re.compile(u"[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uac00-\ud7af\U00020000-\U0002a6df]")
# Мостики через апостроф и дефис сюда НЕ добавляем, хотя «routing'нуты» так и
# уходит. Замер на живой почте команды: апостроф-мост даёт «Godot'ом»,
# «position'ов», «grep'ом», «claim'нута», «task'ом», «term'ов», «button'ом» —
# 12 легальных срабатываний против 1 стилистически уродливого; дефис-мост добавил бы
# «Godot-прогонов», «CJK-иероглиф», «base64-сейв». Шум съедает пользу, класс
# «латинский корень + русское окончание» считаем штатным жаргоном.
GLUE = re.compile(u"[а-яА-Я][A-Za-z]{2,}[а-яА-Я]|[A-Za-z]{2,}[а-яА-Я]{2,}")


_CACHE = {}


def who_changed(path):
    """Кто трогал файл последним (коммит), чтобы хит по глобу не приписывался
    автору скана на глазок. Молча: 'нет git' / 'не в git'."""
    if path in _CACHE:
        return _CACHE[path]
    out = "нет git"
    try:
        import subprocess
        r = subprocess.run(["git", "log", "-1", "--format=%h %ad %s", "--date=short",
                            "--", path], capture_output=True, text=True,
                           encoding="utf-8", errors="replace", timeout=20)
        s = (r.stdout or "").strip()
        out = "не в git" if not s else s[:60]
    except Exception:
        pass
    _CACHE[path] = out
    return out


def scan_text(txt, where, hits):
    for ln, s in enumerate(txt.splitlines(), 1):
        if CJK.search(s):
            hits.append("%s:%d CJK: %s" % (where, ln, CJK.findall(s)))
        elif GLUE.search(s):
            hits.append("%s:%d склейка: %s" % (where, ln, GLUE.findall(s)[:3]))


def main():
    args = sys.argv[1:]
    me = "qa-gate"
    if "--from" in args:
        k = args.index("--from")
        if k + 1 >= len(args):
            print("FATAL: у --from нет значения")
            return 2
        me = args[k + 1]
        args = args[:k] + args[k + 2:]
    stray = [a for a in args if a.startswith("--")]
    if stray:
        # раньше неизвестный флаг молча уходил в файловые глобы и скан молчал;
        # теперь — явная ошибка, чтобы «своё» всегда значило «своё»
        print("FATAL: неизвестный флаг %s (поддерживается только --from <имя>)" % stray[0])
        return 2
    print("автор (кого считаем своим): %s" % me)
    hits = []
    for pat in args:
        for p in glob.glob(pat):
            if os.path.isdir(p):
                continue
            try:
                txt = io.open(p, encoding="utf-8", errors="replace").read()
            except OSError as exc:
                hits.append("%s: не прочитан (%s)" % (p, exc))
                continue
            scan_text(txt, "%s [%s]" % (p, who_changed(p)), hits)
    # исходящий текст: только сообщения автора из почты команды (поле from)
    n = 0
    for p in glob.glob(os.path.join(".agent-teams", "*", "inbox", "*.jsonl")):
        for ln, line in enumerate(io.open(p, encoding="utf-8", errors="replace"), 1):
            line = line.strip()
            if not line:
                continue
            try:
                m = json.loads(line)
            except ValueError:
                continue
            if m.get("from") != me and m.get("source") != me:
                continue
            n += 1
            scan_text(unicode_str(m.get("content", "")),
                      "%s#%d(почта, автор %s)" % (p, ln, me), hits)
    print("проверено исходящих сообщений: %d; нарушений: %d" % (n, len(hits)))
    for h in hits[:200]:
        print("  " + h)
    if len(hits) > 200:
        print("  …ещё %d (полный список: убери лимит в print)" % (len(hits) - 200))
    return 1 if hits else 0


def unicode_str(v):
    return v if isinstance(v, str) else json.dumps(v, ensure_ascii=False)


if __name__ == "__main__":
    sys.exit(main())

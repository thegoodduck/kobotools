#!/usr/bin/env python3
"""Move each simple app's code from main.lua into app.lua, leaving a 3-line stub in main.lua.

KOReader reads every plugin's main.lua at each start, and every Claude App is a plugin: with ~690
apps that is ~5 MB of Lua parsed before the picked app can open. A stub registers the app and reads
app.lua only when the app is opened. Measured in the desktop harness: ~11 % faster start, Lua heap at
app open 18 -> 13 MB (more RAM left for Chromium on the Kobo).

Only main.lua files of the plain shape are converted (comments / local requires / plugin_dir, then
`_G.KT_APPS.<name> = function(on_close)` ... `end`, then the WidgetContainer return). Anything else is
left alone. Converted apps keep working the same way: the stub calls app.lua's function.

    tools/stubify-apps.py            list what would be converted
    tools/stubify-apps.py --write    convert (run again after adding apps; converted ones are skipped)
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPS = os.path.join(ROOT, "apps")


def analyse(path, name):
    lines = open(path, encoding="utf-8").read().split("\n")
    start = next((i for i, l in enumerate(lines)
                  if re.match(r'^_G\.KT_APPS\.%s = function\(on_close\)\s*$' % re.escape(name), l)), None)
    if start is None:
        return None, "no registry line"
    end = next((j for j in range(start + 1, len(lines)) if lines[j] == "end"), None)
    if end is None:
        return None, "no end"
    rest = [l for l in lines[end + 1:] if l.strip() and not l.strip().startswith("--")]
    allowed_after = (r'^local WidgetContainer = require\("ui/widget/container/widgetcontainer"\)$',
                     r'^return WidgetContainer:extend\{ name = "kt_%s", is_doc_only = false \}$' % re.escape(name))
    if not all(any(re.match(a, l) for a in allowed_after) for l in rest):
        return None, "other code after the app"
    for l in lines[:start]:
        s = l.strip()
        if not s or s.startswith("--") or l.startswith('_G.KT_APPS = rawget(_G, "KT_APPS") or {}'):
            continue
        if re.match(r'^local \w+ = require\("[\w/]+"\)$', l) or re.match(r'^local plugin_dir = ', l):
            continue
        return None, "other code before the app"
    return (lines, start, end), "ok"


def rewrite(path, name, res):
    lines, start, end = res
    app = lines[:end + 1]
    app[start] = "return function(on_close)"
    app = [l for l in app if not l.startswith('_G.KT_APPS = rawget(_G, "KT_APPS") or {}')]
    first = lines[0] if lines[0].startswith("--") else "-- kobotools app"
    stub = [first,
            "-- The app itself is in app.lua, read the first time it is opened, so KOReader doesn't parse",
            "-- every app at each start (see tools/stubify-apps.py).",
            'local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."',
            'if dir:sub(1, 1) ~= "/" then dir = require("libs/libkoreader-lfs").currentdir() .. "/" .. dir end',
            '_G.KT_APPS = rawget(_G, "KT_APPS") or {}',
            '_G.KT_APPS.%s = function(...) return dofile(dir .. "/app.lua")(...) end' % name,
            'return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_%s", is_doc_only = false }' % name,
            ""]
    d = os.path.dirname(path)
    with open(os.path.join(d, "app.lua"), "w", encoding="utf-8") as f:
        f.write("\n".join(app) + "\n")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(stub))


def main():
    write = "--write" in sys.argv
    todo, skipped = [], {}
    for d in sorted(os.listdir(APPS)):
        m = re.match(r'^kt_([a-z0-9]+)\.koplugin$', d)
        main_lua = os.path.join(APPS, d, "main.lua")
        if not m or not os.path.exists(main_lua) or os.path.exists(os.path.join(APPS, d, "app.lua")):
            continue
        res, why = analyse(main_lua, m.group(1))
        if res:
            todo.append((main_lua, m.group(1), res))
        else:
            skipped.setdefault(why, []).append(m.group(1))
    for main_lua, name, res in todo:
        if write:
            rewrite(main_lua, name, res)
    print("%s %d apps" % ("converted" if write else "would convert", len(todo)))
    for why, names in sorted(skipped.items()):
        print("  left as they are (%s): %d" % (why, len(names)))


if __name__ == "__main__":
    main()

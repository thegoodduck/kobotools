#!/usr/bin/env python3
"""Split apps that stubify-apps.py leaves alone because they have helper code above the app.

Same idea as tools/stubify-apps.py: KOReader parses every plugin's main.lua at each start, so a big
main.lua slows down opening *every* app. This moves the whole file to app.lua and leaves a stub that
reads it when the app is opened.

Only files whose top level (lines at column 0) is side-effect free are converted:
  comments, blank lines, `local x = <anything that doesn't touch KOReader, files or globals>`,
  `local function f(...)`, `function T.f(...)` / `function T:f(...)` for a local table T,
  `T.field = ...` for a local T, closing `end` / `}` lines, the one `_G.KT_APPS.<name> = function(on_close)`
  registration (or the shared-helper form `H.register("<name>", function(on_close) ... end)` when
  H.register only stores the function in _G.KT_APPS), and the standard `return WidgetContainer:extend{ name = "kt_<name>", is_doc_only = false }`.
Anything else at the top level (other globals, calls, if/for/do blocks, `local x = f()` other than
require) means the plugin does work when KOReader loads it, so it is left as it is.

    tools/stubify-deep.py            list what would be converted and why others are skipped
    tools/stubify-deep.py --write    convert
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPS = os.path.join(ROOT, "apps")

LITERAL = r'(\{.*|function\b.*|"[^"]*"|\'[^\']*\'|-?[\d.]+|true|false|nil|\[\[.*|[\w.]+ or \{\}|math\.\w+|string\.\w+|table\.\w+|os\.\w+|\w+(\.\w+)*)\s*(--.*)?$'


# calls that change something outside the file (KOReader, the device, other plugins) when they run
SIDE = re.compile(r'UIManager|os\.execute|io\.(open|popen|write)|os\.remove|os\.rename|_G\b|rawset|:show\(|scheduleIn|registerToMainMenu|Dispatcher|'
                  r'onDispatcher|logger\.|lfs\.mkdir|package\.|NetworkMgr|G_reader_settings|Device:|\bprint\(')


def analyse(text, name):
    lines = text.split("\n")
    reg = [i for i, l in enumerate(lines) if l.startswith("_G.KT_APPS.")]
    close = None  # line of the registration's closing "end)" (H.register form only)
    hreg = [i for i, l in enumerate(lines) if re.match(r'^\w+\.register\(', l)]
    if not reg and len(hreg) == 1:
        # shared-helper form: H.register("<name>", function(on_close) ... end), with H.register only
        # storing fn in _G.KT_APPS
        m = re.match(r'^(\w+)\.register\("%s", function\(on_close\)\s*$' % re.escape(name), lines[hreg[0]])
        if not m:
            return None, "registration is not the single plain one"
        h = m.group(1)
        body = re.search(r'\nfunction %s\.register\(name, fn\)\n((?:    .*\n)*?)end\n' % h, text)
        if not body or [x.strip() for x in body.group(1).strip().split("\n")] != \
                ['_G.KT_APPS = rawget(_G, "KT_APPS") or {}', '_G.KT_APPS[name] = fn']:
            return None, "register helper does more than store the app"
        ends = [j for j in range(hreg[0] + 1, len(lines)) if lines[j].rstrip() == "end)"]
        if not ends:
            return None, "registration not closed"
        reg, close = hreg, ends[0]
    elif len(reg) != 1 or not re.match(r'^_G\.KT_APPS\.%s = function\(on_close\)\s*$' % re.escape(name), lines[reg[0]]):
        return None, "registration is not the single plain one"
    locals_ = set()
    tail = None
    in_long = False
    block_end = -1
    for i, l in enumerate(lines):
        if i <= block_end:
            continue
        if in_long:
            if "]]" in l:
                in_long = False
            continue
        if not l or l[0] in " \t":
            continue
        s = l.rstrip()
        if s.startswith("--"):
            if s.startswith("--[[") and "]]" not in s:
                in_long = True
            continue
        if re.match(r'^(end|\}|\})[\s,);]*(--.*)?$', s) or re.match(r'^end\)?\s*(--.*)?$', s) or re.match(r'^[\]\)}]+[,;]?\s*$', s):
            continue
        if i == reg[0] or i == close or s == '_G.KT_APPS = rawget(_G, "KT_APPS") or {}':
            continue
        if s == 'return WidgetContainer:extend{ name = "kt_%s", is_doc_only = false }' % name or \
           s == 'return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_%s", is_doc_only = false }' % name:
            if tail is not None:
                return None, "two returns"
            tail = i
            continue
        # a top-level loop or do-block that only fills local tables: check every line in it
        if re.match(r'^(for |do\b|if )', s):
            j = i
            depth_end = None
            if re.search(r'\bend\s*(--.*)?$', s) and s.count(" do") + s.count("then") <= s.count("end"):
                depth_end = i
            else:
                for j in range(i + 1, len(lines)):
                    if lines[j].startswith("end"):
                        depth_end = j
                        break
            if depth_end is None:
                return None, "unclosed block: " + s[:60]
            body = lines[i:depth_end + 1]
            if any(SIDE.search(b) for b in body):
                return None, "load-time side effect in a block: " + s[:60]
            block_end = depth_end
            continue
        if "[[" in s and "]]" not in s.split("[[", 1)[1]:
            in_long = True
        m = re.match(r'^local function (\w+)\(', s)
        if m:
            locals_.add(m.group(1))
            continue
        m = re.match(r'^local ([\w, ]+?)\s*=\s*(.*)$', s)
        if m:
            if SIDE.search(s) and not re.match(r'^local \w+ = require\("[\w/._-]+"\)(\.\w+)*\s*(--.*)?$', s):
                return None, "load-time side effect: " + s[:60]
            locals_.update(n.strip() for n in m.group(1).split(","))
            continue
        m = re.match(r'^local (\w+)\s*(--.*)?$', s)
        if m:
            locals_.add(m.group(1))
            continue
        m = re.match(r'^function (\w+)[.:]\w+\(', s)
        if m and m.group(1) in locals_:
            continue
        m = re.match(r'^(\w+)(\.\w+|\[[^\]]+\])+\s*=\s*(.*)$', s)
        if m and m.group(1) in locals_:
            if SIDE.search(s):
                return None, "load-time side effect: " + s[:60]
            continue
        return None, "top-level statement: " + s[:60]
    if tail is None:
        return None, "no standard return"
    if tail < reg[0]:
        return None, "return before the app"
    if close is not None and close > tail:
        return None, "return before the app ends"
    return (lines, reg[0], tail, close), "ok"


def rewrite(path, name, res):
    lines, reg, tail, close = res
    app = list(lines)
    app[reg] = "local __kt_app = function(on_close)"
    if close is not None:
        app[close] = "end"
    app[tail] = "return __kt_app"
    first = lines[0] if lines[0].startswith("--") and "shared helper" not in lines[0] else '-- kobotools app "%s"' % name
    stub = [first,
            "-- The app itself is in app.lua, read the first time it is opened, so KOReader doesn't parse",
            "-- every app at each start (see tools/stubify-deep.py).",
            'local dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."',
            'if dir:sub(1, 1) ~= "/" then dir = require("libs/libkoreader-lfs").currentdir() .. "/" .. dir end',
            '_G.KT_APPS = rawget(_G, "KT_APPS") or {}',
            '_G.KT_APPS.%s = function(...) return dofile(dir .. "/app.lua")(...) end' % name,
            'return require("ui/widget/container/widgetcontainer"):extend{ name = "kt_%s", is_doc_only = false }' % name,
            ""]
    d = os.path.dirname(path)
    with open(os.path.join(d, "app.lua"), "w", encoding="utf-8") as f:
        f.write("\n".join(app).rstrip("\n") + "\n")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(stub))


def main():
    write = "--write" in sys.argv
    verbose = "-v" in sys.argv
    todo, skipped = [], {}
    saved = 0
    for d in sorted(os.listdir(APPS)):
        m = re.match(r'^kt_([a-z0-9]+)\.koplugin$', d)
        main_lua = os.path.join(APPS, d, "main.lua")
        if not m or not os.path.exists(main_lua) or os.path.exists(os.path.join(APPS, d, "app.lua")):
            continue
        text = open(main_lua, encoding="utf-8").read()
        res, why = analyse(text, m.group(1))
        if res:
            todo.append((main_lua, m.group(1), res))
            saved += len(text.encode("utf-8"))
        else:
            skipped.setdefault(why.split(":")[0], []).append((m.group(1), why))
    for main_lua, name, res in todo:
        if write:
            rewrite(main_lua, name, res)
    print("%s %d apps (%d KB less Lua parsed at each start)" % ("converted" if write else "would convert", len(todo), saved // 1024))
    if verbose:
        print("  " + " ".join(n for _, n, _ in todo))
    for why, items in sorted(skipped.items()):
        print("  left as they are (%s): %d" % (why, len(items)))
        if verbose:
            for n, w in items:
                print("     %s: %s" % (n, w))


if __name__ == "__main__":
    main()

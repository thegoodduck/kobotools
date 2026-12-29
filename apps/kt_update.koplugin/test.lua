-- Updates: the path rules decide which files the PC may write on the Kobo. Run: luajit apps/kt_update.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_update.koplugin/app.lua", { "safe", "installOrder", "SCRIPTS", "SCRIPT_SRC" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

-- allowed
for _, p in ipairs({ "plugins/kt_chess.koplugin/main.lua", "plugins/kt_chess.koplugin/app.lua",
    "plugins/kt_a1.koplugin/sub/dir/file-name_2.png", "plugins/kt_x.koplugin/a+b.txt", "kobotools/apps.txt",
    "kobotools/kt-launch.sh", "kobotools/claude-apps-kbmenu.sh", "chromium/chromium.sh" }) do
    check(E.safe(p), "allowed: " .. p)
end
-- refused: escapes, other plugins, odd characters, system places
for _, p in ipairs({ "plugins/kt_chess.koplugin/../../etc/passwd", "plugins/kt_chess.koplugin/..", "plugins/../x",
    "plugins/kt_chess.koplugin/a/../../b", "plugins/kt_chess.koplugin", "plugins/kt_chess.koplugin/",
    "plugins/coverbrowser.koplugin/main.lua", "plugins/KT_chess.koplugin/main.lua", "plugins/kt_ches s.koplugin/main.lua",
    "plugins/kt_.koplugin/main.lua", "plugins/kt_chess.koplugin/a b.lua", "plugins/kt_chess.koplugin/a\nb",
    "plugins/kt_chess.koplugin/a;rm -rf.lua", "plugins/kt_chess.koplugin/$(x).lua", "plugins/kt_chess.koplugin/a`b`",
    "/plugins/kt_chess.koplugin/main.lua", "./plugins/kt_chess.koplugin/main.lua", "x/plugins/kt_chess.koplugin/main.lua",
    "kobotools/apps.txt.bak", "kobotools/kt-home", "kobotools/../apps.txt", "chromium/other.sh", "settings.reader.lua",
    "", "plugins/kt_chess.koplugin/main.lua\0.sh", "plugins/kt_chess.koplugin/é.lua" }) do
    check(not E.safe(p), "refused: " .. p:gsub("\n", "\\n"):gsub("%z", "\\0"))
end
-- random junk: anything accepted must look like one of the allowed shapes
local seed = 12345
local function rnd(k) seed = (seed * 1103515245 + 12345) % 2147483648; return math.floor(seed / 65536) % k end
local alphabet = "abkt_.-/+ 0$;\\\n" .. "plugins/kt_" .. ".koplugin"
for _ = 1, 20000 do
    local t = {}
    for i = 1, 1 + rnd(40) do local c = 1 + rnd(#alphabet); t[i] = alphabet:sub(c, c) end
    local p = (rnd(2) == 0 and "plugins/kt_ab.koplugin/" or "") .. table.concat(t)
    if E.safe(p) then
        check(not p:find("..", 1, true) and not p:find("[%s$;\\]") and (p:match("^plugins/kt_[a-z0-9]+%.koplugin/.") or p == "kobotools/apps.txt" or E.SCRIPTS[p]),
            "junk accepted: " .. p:gsub("\n", "\\n"))
    end
end
-- every file the repo would publish passes, and every script has a source
local ok_files, count = true, 0
for line in io.popen("cd apps && find . -type f -path './kt_*.koplugin/*'"):lines() do
    local dev = "plugins/" .. line:sub(3)
    count = count + 1
    if not E.safe(dev) then ok_files = false; print("FAIL repo file refused: " .. dev) end
end
check(ok_files and count > 1000, "all " .. count .. " repo app files are allowed")
for dev in pairs(E.SCRIPTS) do
    local src = E.SCRIPT_SRC[dev]
    check(src and io.open(src) ~= nil, "script " .. dev .. " has a source file in the repo")
end
-- main.lua goes last, so a half-done update never starts an app with missing files
local list = { { dev = "plugins/kt_b.koplugin/main.lua" }, { dev = "plugins/kt_b.koplugin/app.lua" },
    { dev = "plugins/kt_a.koplugin/main.lua" }, { dev = "kobotools/apps.txt" }, { dev = "plugins/kt_a.koplugin/z.lua" } }
table.sort(list, E.installOrder)
local seen_main = false
for _, f in ipairs(list) do
    local m = f.dev:match("/main%.lua$") ~= nil
    if seen_main then check(m, "nothing after the first main.lua but main.lua: " .. f.dev) end
    seen_main = seen_main or m
end
check(list[#list].dev == "plugins/kt_b.koplugin/main.lua", "main.lua files sorted by path")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)

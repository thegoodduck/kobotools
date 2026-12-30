-- Shared test harness for the ktkit solitaire apps (used by their test.lua files).
-- It opens an app's app.lua under plain LuaJIT with a stand-in for ktkit: painting does nothing,
-- settings live in memory, K.game hands back the app's options so a test can tap the board,
-- press its buttons and read the state it saves.
--   local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
--   local A = H.open("yukon", { seed = 1, store = {} })
--   A.tap(x, y); A.press("Undo"); A.status; A.saved() (what the app keeps); A.bw, A.bh
local H = {}
local unpack = table.unpack or unpack

local function copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end
local function same(a, b)
    if a == b then return true end
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function plain(t, seen)
    seen = seen or {}
    if seen[t] then return nil end
    seen[t] = true
    local o = {}
    for k, v in pairs(t) do
        local tk, tv = type(k), type(v)
        if tk == "number" or tk == "string" then
            if tv == "table" then o[k] = plain(v, seen)
            elseif tv == "number" or tv == "string" or tv == "boolean" then o[k] = v end
        end
    end
    seen[t] = nil
    return o
end
H.copy, H.same, H.plain = copy, same, plain

local noop = function() end
-- settings: store[app .. "/" .. file] = { key = value }
local function settings(store, app, file)
    local key = app .. "/" .. (file or "settings.lua")
    store[key] = store[key] or {}
    local d = store[key]
    return {
        readSetting = function(_, k, default) local v = d[k] if v == nil then return default end return v end,
        saveSetting = function(_, k, v) d[k] = v end,
        delSetting = function(_, k) d[k] = nil end,
        flush = noop,
    }
end

function H.fakeK(store, A)
    local K = {}
    K.C = setmetatable({}, { __index = function() return 0 end })
    K.WHITE, K.BLACK, K.GRAY, K.DARK, K.LIGHT = 0, 0, 0, 0, 0
    K.SUITS = { "♠", "♥", "♦", "♣" }
    K.rgb = function() return 0 end
    K.suitColor = function() return 0 end
    K.copy, K.same, K.plain = copy, same, plain
    function K.seed(s) return 0 end -- the test seeds the RNG itself
    function K.shuffle(t) for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end return t end
    function K.settings(app, file) return settings(store, app, file) end
    function K.info(text) A.info = text end
    function K.viewer() end
    function K.confirm(text, ok_cb) A.confirmed = text; if ok_cb then ok_cb() end end
    function K.choose(title, options, cb) A.choices = options; if A.choose then cb(A.choose) end end
    function K.undo(live, max, set)
        local U, stack = {}, {}
        local function ids() local t = live(); local out = {} for i, v in ipairs(t) do out[i] = v end return out end
        function U.wrap(fn)
            return function(...)
                local before, who = copy(live()), ids()
                local r = { fn(...) }
                if not same(before, live()) then
                    stack[#stack + 1] = { snap = before, ids = who }
                    if #stack > (max or 300) then table.remove(stack, 1) end
                end
                return unpack(r)
            end
        end
        function U.pop()
            local e = table.remove(stack)
            if not e then return false end
            if set then set(copy(e.snap)); return true end
            local cur = live()
            for i, t in ipairs(cur) do if e.ids[i] ~= t then stack = {} return false end end
            for i, t in ipairs(cur) do
                for k in pairs(t) do t[k] = nil end
                for k, v in pairs(e.snap[i]) do t[k] = copy(v) end
            end
            return true
        end
        function U.reset() stack = {} end
        function U.count() return #stack end
        return U
    end
    function K.game(o)
        A.o = o
        local G = { bw = A.bw, bh = A.bh, buttons = {} }
        function G.set(t) A.status = t end
        for i, r in ipairs(o.rows or {}) do
            G.buttons[i] = {}
            for j, sp in ipairs(r) do
                G.buttons[i][j] = { width = 100, text = sp.text, setText = function(self, t) self.text = t; sp.text = t end }
            end
        end
        local persist
        if o.keep then
            local kst = K.settings(o.keep.app, "game.lua")
            persist = function()
                local t = o.keep.get() -- errors reach the test
                if t == false then return end
                if type(t) == "table" then kst:saveSetting("game", plain(t)) else kst:delSetting("game") end
            end
            local saved = kst:readSetting("game")
            if type(saved) == "table" then
                local ok, good = pcall(o.keep.set, saved)
                A.restoreError = not ok and good or nil
                if not ok or good == false then kst:delSetting("game") else G.resumed = true end
            end
        end
        function G.redraw() A.redraws = (A.redraws or 0) + 1 if persist then persist() end end
        function G.show() end
        function G.exit() end
        A.G = G
        return G
    end
    -- cards drawn by the last paint: A.drawn = { { x, y, w, h, rank, suit, faceup }, ... }
    function K.card(bb, x, y, w, h, r, s, up) A.drawn = A.drawn or {}; A.drawn[#A.drawn + 1] = { x, y, w, h, r, s, up } end
    -- drawing: every other K function does nothing
    return setmetatable(K, { __index = function() return noop end })
end

-- open apps/kt_<name>.koplugin/app.lua; opts.seed, opts.store (shared to reopen on the same data)
function H.open(name, opts)
    opts = opts or {}
    local A = { store = opts.store or {}, bw = opts.bw or 1012, bh = opts.bh or 1098, name = name }
    local K = H.fakeK(A.store, A)
    local prev = package.loaded["ktkit"]
    package.loaded["ktkit"] = K
    local oldsched = package.loaded["ui/uimanager"]
    A.timers = {}
    package.loaded["ui/uimanager"] = { scheduleIn = function(_, s, fn) A.timers[#A.timers + 1] = fn end,
        show = noop, close = noop, setDirty = noop, unschedule = noop }
    math.randomseed(opts.seed or 1)
    local fn = assert(loadfile("apps/kt_" .. name .. ".koplugin/app.lua"))
    A.closed = false
    fn()(function() A.closed = true end)
    package.loaded["ktkit"] = prev
    function A.tap(x, y) A.o.tap(x, y) end
    function A.paint() A.drawn = {}; A.o.paint({}, 0, 0, A.bw, A.bh); return A.drawn end
    function A.press(pat)
        for _, r in ipairs(A.o.rows or {}) do
            for _, sp in ipairs(r) do
                if sp.text:find(pat) then sp.callback(); return true end
            end
        end
        error("no button " .. pat)
    end
    function A.buttons()
        local t = {}
        for _, r in ipairs(A.o.rows or {}) do for _, sp in ipairs(r) do t[#t + 1] = sp end end
        return t
    end
    -- what the app keeps (ktkit keep, else its own "game" setting)
    function A.saved()
        local k = A.store[name .. "/game.lua"]
        if k then return k.game end
        return A.store[name .. "/settings.lua"].game
    end
    function A.setting(k) return A.store[name .. "/settings.lua"][k] end
    -- run the scheduled timers (the computer's turn in Spite)
    function A.runTimers(n)
        for _ = 1, n or 1000 do
            local f = table.remove(A.timers, 1)
            if not f then return end
            f()
        end
    end
    return A
end

-- checks
function H.checker()
    local T = { n = 0, bad = 0 }
    function T.check(ok, what)
        T.n = T.n + 1
        if not ok then T.bad = T.bad + 1; if T.bad <= 30 then print("FAIL " .. what) end end
        return ok
    end
    function T.done()
        print(T.n .. " checks, " .. T.bad .. " failed")
        os.exit(T.bad == 0 and 0 or 1)
    end
    return T
end

-- count cards: add a list of {r, s} cards, or a foundation that holds ranks lo..hi of suit s
function H.deck()
    local D = { n = 0, seen = {} }
    function D.add(c) D.n = D.n + 1; local k = c.s * 16 + c.r; D.seen[k] = (D.seen[k] or 0) + 1 end
    function D.list(t) for _, c in ipairs(t) do D.add(c) end end
    function D.run(s, lo, hi) for r = lo, hi do D.add({ r = r, s = s }) end end
    -- every card of `decks` full decks exactly once per deck
    function D.ok(decks)
        decks = decks or 1
        if D.n ~= 52 * decks then return false, "count " .. D.n end
        for s = 1, 4 do for r = 1, 13 do
            if D.seen[s * 16 + r] ~= decks then return false, ("card %d/%d seen %s times"):format(r, s, tostring(D.seen[s * 16 + r])) end
        end end
        return true
    end
    return D
end

-- random taps and button presses; check(A, what) runs after each one
function H.monkey(A, steps, check, opts)
    opts = opts or {}
    local skip = opts.skip or { "Rules", "Stats" }
    local btns = {}
    for _, b in ipairs(A.buttons()) do
        local ok = true
        for _, s in ipairs(skip) do if b.text:find(s) then ok = false end end
        if ok then btns[#btns + 1] = b end
    end
    for i = 1, steps do
        local what
        local p = math.random(100)
        if p <= (opts.press or 8) and #btns > 0 then
            local b = btns[math.random(#btns)]
            if not (b.text:find("New") and math.random(8) > 1) then
                what = "press " .. b.text; b.callback()
            end
        end
        if not what then
            local x, y = math.random(0, A.bw - 1), math.random(0, A.bh - 1)
            what = ("tap %d,%d"):format(x, y)
            A.tap(x, y)
        end
        if A.runTimers then A.runTimers() end
        if check(A, what, i) == false then return false end
    end
    return true
end
-- what moved between two states of a one-deck game. piles(state) -> { name = { cards } } (cards {r, s});
-- returns { { to = name, below = card or nil, first = card, n = count, from = name } } for every pile that
-- gained cards on top, or nil plus a reason when a card vanished or turned up twice.
-- key(card) names a card (default rank and suit; pass function(c) return c end to tell apart the
-- cards of a two-deck game by identity, when before and after share their card tables)
function H.moved(piles, before, after, key)
    key = key or function(c) return c.s * 16 + c.r end
    local loc = {}
    for name, p in pairs(piles(before)) do for i, c in ipairs(p) do loc[key(c)] = { name, i } end end
    local out = {}
    for name, p in pairs(piles(after)) do
        local first
        for i, c in ipairs(p) do
            local l = loc[key(c)]
            if not first and (not l or l[1] ~= name) then first = i end
        end
        if first then
            local l = loc[key(p[first])]
            out[#out + 1] = { to = name, below = p[first - 1], first = p[first], n = #p - first + 1, from = l and l[1] }
        end
    end
    return out
end
return H

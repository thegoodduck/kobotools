-- ktduel: shared engine for two-player turn games: vs computer (you first / computer first) or
-- two players passing the Kobo. Use lazily inside an app function: local D = require("ktduel").
--
-- D.run(g) with g = {
--   app, title, color, on_close, rules, names = {"Blue","Red"},
--   options = { {key=, label=, choices={...}, values={...}, default=i} },   -- variants (restart game)
--   new(opt) -> state (plain data, state.turn = 1 or 2),
--   moves(s) -> list of moves for s.turn,   play(s, m) -> NEW state (set .turn; same player = extra move),
--   over(s) -> nil | 0 (draw) | 1 | 2,      pass(s) -> state  (optional: no legal move = pass, else = loss),
--   eval(s) -> number, + good for player 1   (alpha-beta, and MCTS cut-off),
--   ai = "ab" | "mcts" | function(s, level, opt) -> move,   order(s, m) -> number (move ordering, optional),
--   rollout(s) -> winner (optional fast MCTS playout),   ai_time = {easy, medium, hard} seconds,
--   ai_depth = {..}, cpu_only = true (hidden-information games), single_mode = true (you are always player 1),
--   square = bool,
--   paint(bb, x, y, w, h, s, ui, ctx),   tap(s, ui, x, y, w, h, ctx) -> move | true (redraw) | nil,
--   hold(...) like tap, status(s, ctx) -> extra status text, result_text(s, r) -> text,
--   buttons = function(ctx) -> { {text=, callback=}, ... } (extra row, optional),
--   valid(S, opt, ctx) -> bool (optional: is a saved state usable? a damaged one starts a new game) }
-- ui is per-turn scratch ({ last = previous move }); ctx = { opt, level, mode, human(p), name(p),
--   commit(m), redraw(full), state(), info(text), thinking() }.
local D = {}

local function now() return os.clock() end

function D.grid(R, C, v)
    local b = {}
    for r = 1, R do b[r] = {} for c = 1, C do b[r][c] = v end end
    return b
end
function D.copy(b) -- copies a 2-D board (rows may be sparse)
    local n = {}
    for r, row in pairs(b) do local nr = {} for c, v in pairs(row) do nr[c] = v end n[r] = nr end
    return n
end
function D.copy1(t) local n = {} for k, v in pairs(t) do n[k] = v end return n end
-- shallow copy of the state table plus deep copies of the listed 2-D/1-D fields
function D.clone(s, deep2, deep1)
    local n = D.copy1(s)
    for _, k in ipairs(deep2 or {}) do n[k] = D.copy(s[k]) end
    for _, k in ipairs(deep1 or {}) do n[k] = D.copy1(s[k]) end
    return n
end
function D.other(p) return 3 - p end

local PASS = { pass = true }
local function K_shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end
D.shuffle = K_shuffle

-- wrappers handling "no legal move"
local function legal(g, s)
    local ms = g.moves(s)
    if #ms == 0 and g.pass then return { PASS } end
    return ms
end
local function play(g, s, m)
    if m == PASS or (type(m) == "table" and m.pass and g.pass) then return g.pass(s) end
    return g.play(s, m)
end
-- result: nil while playing; no moves and no pass rule = the player to move loses
local function result(g, s, ms)
    local r = g.over(s)
    if r then return r end
    ms = ms or g.moves(s)
    if #ms == 0 and not g.pass then return 3 - s.turn end
    return nil
end

-- ------------------------------------------------------------------ alpha-beta
function D.alphabeta(g, s, o)
    local deadline = now() + (o.time or 1)
    local maxd = o.depth or 30
    local WIN = 1e6
    local aborted, nodes, limit = false, 0, false
    local function search(st, d, a, b, ply)
        nodes = nodes + 1
        if limit and nodes % 128 == 0 and now() > deadline then aborted = true return 0 end
        local ms = g.moves(st)
        local r = result(g, st, ms)
        if r then
            if r == 0 then return 0 end
            return r == st.turn and (WIN - ply) or -(WIN - ply)
        end
        if d <= 0 then return (st.turn == 1 and 1 or -1) * g.eval(st) end
        if #ms == 0 then ms = { PASS } end
        if g.order and #ms > 1 then
            local sc = {}
            for i = 1, #ms do sc[ms[i]] = g.order(st, ms[i]) end
            table.sort(ms, function(x, y) return sc[x] > sc[y] end)
        end
        local best = -math.huge
        for i = 1, #ms do
            local c = play(g, st, ms[i])
            local v
            if c.turn == st.turn then v = search(c, d - 1, a, b, ply + 1)
            else v = -search(c, d - 1, -b, -a, ply + 1) end
            if aborted then return 0 end
            if v > best then best = v end
            if v > a then a = v end
            if a >= b then break end
        end
        return best
    end
    local root = legal(g, s)
    if #root == 1 then return root[1] end
    local scores = {}
    for i = 1, #root do scores[root[i]] = g.order and g.order(s, root[i]) or 0 end
    local bestm = root[math.random(#root)]
    for d = 1, maxd do
        table.sort(root, function(x, y) return scores[x] > scores[y] end)
        limit = d > 1
        local cur, a = {}, -math.huge
        for i = 1, #root do
            local c = play(g, s, root[i])
            local v
            -- full window for every root move so all scores are exact enough to rank (noise needs it)
            if c.turn == s.turn then v = search(c, d - 1, -math.huge, math.huge, 1)
            else v = -search(c, d - 1, -math.huge, -(a - (o.noise or 0) * 2), 1) end
            if aborted then break end
            cur[root[i]] = v
            if v > a then a = v end
        end
        if aborted then break end
        for m, v in pairs(cur) do scores[m] = v end
        local bv = -math.huge
        for i = 1, #root do
            local v = scores[root[i]] + (o.noise and math.random() * o.noise or 0)
            if v > bv then bv, bestm = v, root[i] end
        end
        if a > WIN / 2 or a < -WIN / 2 or now() > deadline then break end
    end
    return bestm
end

-- ------------------------------------------------------------------ MCTS (UCT)
local function randomPlayout(g, s, cap)
    for _ = 1, cap do
        local ms = g.moves(s)
        local r = result(g, s, ms)
        if r then return r end
        if #ms == 0 then s = g.pass(s) else s = g.play(s, ms[math.random(#ms)]) end
    end
    if g.eval then
        local e = g.eval(s)
        return e > 0 and 1 or (e < 0 and 2 or 0)
    end
    return 0
end
function D.mcts(g, s, o)
    local deadline = now() + (o.time or 1)
    local cap = o.cap or 300
    local root = { s = s, n = 0, w = 0 }
    local iters, maxit = 0, o.iters or math.huge
    local C = o.c or 1.0
    local rootms = legal(g, s)
    if #rootms == 1 then return rootms[1] end
    while iters < maxit and (iters < 30 or now() < deadline) do
        iters = iters + 1
        local node, path = root, { root }
        local winner
        while true do
            if node.res == nil then
                node.ms = node.ms or g.moves(node.s)
                node.res = result(g, node.s, node.ms) or false
                if not node.res then
                    if #node.ms == 0 then node.ms = { PASS } end
                    K_shuffle(node.ms)
                    node.kids = {}
                end
            end
            if node.res then winner = node.res break end
            if #node.kids < #node.ms then
                local m = node.ms[#node.kids + 1]
                local c = { s = play(g, node.s, m), n = 0, w = 0, m = m, p = node.s.turn }
                node.kids[#node.kids + 1] = c
                path[#path + 1] = c
                node = c
                break
            end
            local best, bv = nil, -math.huge
            local ln = math.log(node.n)
            for _, k in ipairs(node.kids) do
                local v = k.w / k.n + C * math.sqrt(ln / k.n)
                if v > bv then bv, best = v, k end
            end
            node = best
            path[#path + 1] = node
        end
        if not winner then
            if node.res == nil then
                node.ms = g.moves(node.s)
                node.res = result(g, node.s, node.ms) or false
                if not node.res then
                    if #node.ms == 0 then node.ms = { PASS } end
                    K_shuffle(node.ms)
                    node.kids = {}
                end
            end
            if node.res then winner = node.res
            elseif g.rollout then winner = g.rollout(node.s)
            else winner = randomPlayout(g, node.s, cap) end
        end
        for _, nd in ipairs(path) do
            nd.n = nd.n + 1
            if winner == 0 then nd.w = nd.w + 0.5 elseif winner == nd.p then nd.w = nd.w + 1 end
        end
    end
    local best, bn = nil, -1
    for _, k in ipairs(root.kids or {}) do
        if k.n > bn then bn, best = k.n, k end
    end
    return best and best.m or rootms[math.random(#rootms)]
end

-- ------------------------------------------------------------------ drawing helpers
-- a playing stone: filled disc with a dark outline (readable in B/W too)
function D.stone(K, bb, cx, cy, r, color, ring)
    K.circle(bb, cx, cy, r, K.BLACK)
    K.circle(bb, cx, cy, r - math.max(2, math.floor(r / 10)), color)
    if ring then K.circle(bb, cx, cy, math.floor(r * 0.45), ring, math.max(2, math.floor(r / 8))) end
end
-- highlight ring for a selectable / target square
function D.mark(K, bb, cx, cy, r, color) K.circle(bb, cx, cy, r, color or K.C.green, math.max(3, math.floor(r / 5))) end
function D.dot(K, bb, cx, cy, r, color) K.circle(bb, cx, cy, r, color or K.C.green) end

-- ------------------------------------------------------------------ the app
function D.run(g)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings(g.app)
    local names = g.names or { "Blue", "Red" }
    local levels = g.levels or { "Easy", "Medium", "Hard" }
    -- a damaged settings file must not stop the app opening: out-of-range values fall back to the defaults
    local function okInt(v, a, b) return type(v) == "number" and v == math.floor(v) and v >= a and v <= b end
    local mode = st:readSetting("mode", 1) -- 1 you first, 2 cpu first, 3 two players
    if not okInt(mode, 1, 3) then mode = 1 end
    if g.cpu_only then mode = math.min(mode, 2) end
    if g.single_mode then mode = 1 end -- card games: you are always player 1
    local level = st:readSetting("level", 2)
    if not okInt(level, 1, #levels) then level = math.min(2, #levels) end
    local opt = {}
    for _, o in ipairs(g.options or {}) do
        local v = st:readSetting("opt_" .. o.key)
        local ok = false
        for _, x in ipairs(o.values) do if x == v then ok = true end end
        opt[o.key] = ok and v or o.values[o.default or 1]
    end
    local S, hist, ui, res, thinking, note, G, counted
    local ctx = { opt = opt, K = K, D = D }
    local function human(p) return mode == 3 or (mode == 1 and p == 1) or (mode == 2 and p == 2) end
    local function name(p)
        if mode == 3 then return names[p] end
        return human(p) and ("You (" .. names[p] .. ")") or ("Computer (" .. names[p] .. ")")
    end
    ctx.human, ctx.name = human, name
    ctx.level = function() return level end
    ctx.mode = function() return mode end
    ctx.state = function() return S end
    ctx.thinking = function() return thinking end
    local function scoreKey() return mode == 3 and "score_2p" or "score_cpu" end
    -- the score as { wins 1, wins 2, draws }: unreadable counts read as 0, readable ones are kept
    local function score()
        local v = st:readSetting(scoreKey())
        local t, f = type(v) == "table" and v or {}, { 0, 0, 0 }
        for i = 1, 3 do if type(t[i]) == "number" and t[i] >= 0 and t[i] < 1e9 then f[i] = math.floor(t[i]) end end
        return f
    end

    local function save()
        -- a finished game isn't kept (resume skips it anyway, and the launcher would offer to "Continue" it)
        if res then st:delSetting("game") else st:saveSetting("game", { S = S, mode = mode, v = g.version or 1 }) end
        st:flush()
    end
    local function statusText()
        if res then
            local t = g.result_text and g.result_text(S, res, ctx)
            if not t then
                if res == 0 then t = "Draw!"
                elseif mode == 3 then t = names[res] .. " wins! ★"
                elseif human(res) then t = "You win! ★"
                else t = "The computer wins." end
            end
            local sc = score()
            if mode == 3 then
                return string.format("%s  ·  %s %d – %d %s", t, names[1], sc[1], sc[2], names[2])
            end
            return string.format("%s  ·  You %d – %d CPU", t, sc[1], sc[2])
        end
        if thinking then return "Thinking…" end
        local t = (mode == 3 and names[S.turn] or (human(S.turn) and "Your move" or "Computer")) .. " to play"
        if mode ~= 3 and human(S.turn) then t = "Your move (" .. names[S.turn] .. ")" end
        if mode == 3 then t = names[S.turn] .. " to move" end
        local extra = g.status and g.status(S, ctx)
        if extra and extra ~= "" then t = t .. " · " .. extra end
        if note then t = note .. " · " .. t end
        return t
    end
    local function redraw(full) G.set(statusText()); G.redraw(full) end
    ctx.redraw = redraw
    ctx.info = function(t) K.info(t, 3) end

    local step
    local function finish(r)
        res = r
        if not counted then
            counted = true
            local sc = score()
            if r == 0 then sc[3] = sc[3] + 1
            elseif mode == 3 then sc[r] = sc[r] + 1
            elseif human(r) then sc[1] = sc[1] + 1 else sc[2] = sc[2] + 1 end
            st:saveSetting(scoreKey(), sc)
        end
        save()
        redraw(true)
    end
    local function commit(m)
        hist[#hist + 1] = S
        S = play(g, S, m)
        ui = { last = m }
        note = nil
        step()
    end
    ctx.commit = commit
    local function aiMove()
        local o = { time = (g.ai_time or { 0.3, 1.2, 3 })[level], depth = (g.ai_depth or { 2, 30, 30 })[level],
            noise = level == 1 and (g.noise or 40) or nil, cap = g.cap,
            iters = level == 1 and (g.easy_iters or 150) or nil }
        local m
        if type(g.ai) == "function" then m = g.ai(S, level, opt, ctx)
        elseif g.ai == "mcts" then m = D.mcts(g, S, o)
        else m = D.alphabeta(g, S, o) end
        return m
    end
    step = function()
        for _ = 1, 3 do
            local ms = g.moves(S)
            local r = result(g, S, ms)
            if r then return finish(r) end
            if #ms > 0 then break end
            note = names[S.turn] .. " can't move: passes"
            S = g.pass(S)
        end
        save()
        if not human(S.turn) then
            thinking = true
            redraw()
            UIManager:scheduleIn(0.35, function()
                local ok, m = pcall(aiMove)
                thinking = false
                if not ok then
                    require("logger").err("ktduel ai:", m)
                    K.info("AI error: " .. tostring(m), 4)
                    local ms = legal(g, S)
                    m = ms[math.random(#ms)]
                end
                if m and G then commit(m) end
            end)
        else
            redraw()
        end
    end

    local function newGame()
        S = g.new(opt, ctx)
        S.turn = S.turn or 1
        hist, ui, res, thinking, note, counted = {}, {}, nil, false, nil, false
        step()
        G.redraw(true)
    end
    local function undo()
        if thinking or #hist == 0 then return end
        repeat
            S = table.remove(hist)
        until #hist == 0 or human(S.turn)
        if not human(S.turn) then -- only the computer's opening move left: replay it
            res, counted, ui = nil, false, {}
            return step()
        end
        res, counted, ui, note = nil, false, {}, nil
        save(); redraw(true)
    end

    local function setup()
        local items, acts = {}, {}
        local function add(t, f) items[#items + 1] = t; acts[#acts + 1] = f end
        local modes = { "You vs computer · you start", "You vs computer · computer starts", "Two players (pass the Kobo)" }
        for i = 1, (g.single_mode and 0 or g.cpu_only and 2 or 3) do
            add((i == mode and "● " or "○ ") .. modes[i], function()
                mode = i; st:saveSetting("mode", i); newGame()
            end)
        end
        for i, l in ipairs(levels) do
            add((i == level and "● " or "○ ") .. "Computer strength: " .. l, function()
                level = i; st:saveSetting("level", i); st:flush(); redraw()
            end)
        end
        for _, o in ipairs(g.options or {}) do
            for i, ch in ipairs(o.choices) do
                add((opt[o.key] == o.values[i] and "● " or "○ ") .. o.label .. ": " .. ch, function()
                    opt[o.key] = o.values[i]; st:saveSetting("opt_" .. o.key, o.values[i]); newGame()
                end)
            end
        end
        add("Reset the score", function() st:saveSetting(scoreKey(), { 0, 0, 0 }); st:flush(); redraw() end)
        K.choose(g.title .. " — setup", items, function(i) acts[i]() end)
    end

    local rows = { {
        { text = "New game", callback = function() if not thinking then newGame() end end },
        { text = "Undo", callback = undo },
        { text = "Setup…", callback = function() if not thinking then setup() end end },
        { text = "Rules", callback = function()
            local sc = score()
            K.viewer(g.title, g.rules .. string.format("\n\nScore %s: %d – %d (draws %d).",
                mode == 3 and "(two players)" or "(you – computer)", sc[1], sc[2], sc[3]))
        end },
    } }
    if g.buttons then rows[2] = g.buttons(ctx) end
    local function boardTap(fn)
        return function(x, y)
            if res or thinking or not human(S.turn) then return end
            local r = fn(S, ui, x, y, G.bw, G.bh, ctx)
            if type(r) == "table" then commit(r) elseif r then redraw() end
        end
    end
    G = K.game{ title = g.title, color = g.color or K.C.red, square = g.square ~= false, on_close = g.on_close,
        on_exit = function() G = nil end,
        paint = function(bb, x, y, w, h) g.paint(bb, x, y, w, h, S, ui, ctx) end,
        tap = boardTap(g.tap), hold = g.hold and boardTap(g.hold), rows = rows, status_px = 32 }
    ctx.G = G
    -- resume a saved game, if it is usable: a damaged one (a bad file, or one from another version of the
    -- app) is dropped for a new game. g.valid(S, opt, ctx) -> bool, when the game gives it, checks the state;
    -- either way the kit tries the state once (turn, moves, result, status, eval and a paint off screen).
    local function usable(s)
        if type(s) ~= "table" or (s.turn ~= 1 and s.turn ~= 2) then return false end
        S, hist, ui = s, {}, {} -- as when resumed (ctx.state() gives it)
        local ok, why = pcall(function()
            if g.valid and not g.valid(s, opt, ctx) then error("rejected by the game's check") end
            local ms = g.moves(s)
            if type(ms) ~= "table" then error("moves() gave no list") end
            result(g, s, ms)
            if g.status then g.status(s, ctx) end
            if g.eval and #ms > 0 then g.eval(s) end
            local Blitbuffer = require("ffi/blitbuffer")
            local bb = Blitbuffer.new(G.bw, G.bh, Blitbuffer.TYPE_BBRGB32)
            local okp, e = pcall(g.paint, bb, 0, 0, G.bw, G.bh, s, ui, ctx)
            pcall(function() bb:free() end)
            if not okp then error(e, 0) end
        end)
        if not ok then require("logger").warn("ktduel: saved game dropped:", why) end
        return ok
    end
    local sv = st:readSetting("game")
    if type(sv) == "table" and type(sv.S) == "table" and sv.v == (g.version or 1) and sv.mode == mode and not sv.res
        and usable(sv.S) then
        S = sv.S
        hist, ui, res, thinking, counted = {}, {}, nil, false, false
        G.show()
        step()
    else
        S = g.new(opt, ctx); S.turn = S.turn or 1
        hist, ui, res, thinking, counted = {}, {}, nil, false, false
        G.show()
        step()
    end
end

return D

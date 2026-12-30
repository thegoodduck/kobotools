-- Ninuki-renju: five in a row on a Go board, or capture five pairs (the Japanese ancestor of Pente)
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    local COL = { K.BLACK, K.WHITE }
    local function geom(w, h, N)
        local cs = math.floor(math.min(w, h - 70) / N)
        return cs, math.floor((w - cs * (N - 1)) / 2), 70 + math.floor((h - 70 - cs * (N - 1)) / 2)
    end
    -- a damaged saved file must not stop the app from opening: ktduel resumes whatever it reads, so a bad
    -- saved game is dropped here for a new one, bad settings go back to defaults, the score keeps its readable counts
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okGrid(b, R, C, okv)
        if type(b) ~= "table" then return false end
        for r = 1, R do
            if type(b[r]) ~= "table" then return false end
            for c = 1, C do if not okv(b[r][c]) then return false end end
        end
        return true
    end
    local function fixSave(app, okGame)
        local st, bad = K.settings(app), false
        local function chk(k, ok) local v = st:readSetting(k) if v ~= nil and not ok(v) then st:delSetting(k); bad = true end end
        chk("mode", function(v) return okn(v, 1, 3) end)
        chk("level", function(v) return okn(v, 1, 3) end)
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local t = type(v) == "table" and v or {}
                local f = { 0, 0, 0 }
                for i = 1, 3 do if okn(t[i], 0, 1e9) then f[i] = t[i] end end
                if type(v) ~= "table" or f[1] ~= v[1] or f[2] ~= v[2] or f[3] ~= v[3] then st:saveSetting(k, f); bad = true end
            end
        end
        chk("game", function(v) if type(v) ~= "table" or type(v.S) ~= "table" then return false end local ok, r = pcall(okGame, v.S) return ok and r end)
        if bad then st:flush() end
    end
    fixSave("ninuki", function(s)
        local N = s.n
        local function cell(v) return v == nil or v == 1 or v == 2 end
        local function pt(p) return type(p) == "table" and okn(p[1], 1, N) and okn(p[2], 1, N) end
        if not (N == 13 or N == 15 or N == 19) or not okGrid(s.b, N, N, cell) or not okn(s.turn, 1, 2) then return false end
        if not okn(s.placed, 0, N * N) or type(s.caps) ~= "table" or not okn(s.caps[1], 0, 1e3) or not okn(s.caps[2], 0, 1e3) then return false end
        if not okn(s.goal, 1, 1e6) or (s.last ~= nil and not pt(s.last)) then return false end
        if s.taken ~= nil then
            if type(s.taken) ~= "table" then return false end
            for _, t in ipairs(s.taken) do if not pt(t) then return false end end
        end
        return true
    end)
    D.run{
        app = "ninuki", title = "Ninuki", color = K.rgb(0x6A, 0x4A, 0x2A), on_close = on_close,
        names = { "Black", "White" },
        ai = function(s, level) return R.ai(s, level) end,
        options = {
            { key = "n", label = "Board", choices = { "13×13", "15×15", "19×19 (classic)" }, values = { 13, 15, 19 }, default = 2 },
            { key = "goal", label = "Captures to win", choices = { "5 pairs (classic)", "7 pairs", "Off: only five in a row" }, values = { 5, 7, 999 }, default = 1 },
        },
        rules = "Black and White take turns placing a stone on an empty point. Black starts: the first stone goes on the centre point.\n\nYou win by getting FIVE (or more) stones in a row, across, down or diagonally, or by capturing five pairs.\n\nCapturing: when exactly two of your opponent's stones sit in a line between your stone and the point you play (● ○ ○ ●), the two are taken off the board. Three in a row can't be taken, and placing your own stone into a flanked gap is safe. Red crosses show where stones were just taken.\n\nThe captures make it sharper than plain five-in-a-row: a long line can be broken by taking a pair out of it. Setup… changes the board size and how many captures win.",
        new = function(opt) local s = R.new(opt.n) s.goal = opt.goal return s end,
        -- Black's first stone goes on the centre point, for a human as for the computer
        moves = function(s)
            if s.placed == 0 then local m = math.ceil(s.n / 2) return { { m, m } } end
            return R.moves(s)
        end,
        play = R.play, over = R.over,
        status = function(s)
            if s.goal > 100 then return nil end
            return string.format("pairs ● %d  ○ %d of %d", s.caps[1], s.caps[2], s.goal)
        end,
        result_text = function(s, r)
            if r == 0 then return "The board is full: a draw" end
            local how = s.caps[r] >= s.goal and ("captures " .. s.caps[r] .. " pairs") or "makes five in a row"
            return (r == 1 and "Black " or "White ") .. how
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local N = s.n
            local cs, ox, oy = geom(w, h, N)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + (r - 1) * cs end
            K.fill(bb, x, y, w, h, K.C.wood)
            -- captured pairs, as stones along the top
            if s.goal < 100 then
                K.drawTextL(bb, "Black took", 22, x + 20, y + 4, K.BLACK)
                K.drawTextL(bb, "White took", 22, x + w - 130, y + 4, K.BLACK)
                for p = 1, 2 do
                    local bx = p == 1 and x + 20 or x + w - 20
                    for i = 1, s.caps[p] do
                        local cx = p == 1 and (bx + 14 + (i - 1) * 38) or (bx - 14 - (i - 1) * 38)
                        -- black's captures are white stones and the other way round
                        D.stone(K, bb, cx, y + 48, 14, COL[3 - p])
                    end
                end
            end
            for i = 1, N do
                local a, b = P(i, 1) local c2 = P(i, N) K.line(bb, a, b, c2, b, 2, K.BLACK)
                a, b = P(1, i) local _, d2 = P(N, i) K.line(bb, a, b, a, d2, 2, K.BLACK)
            end
            local m = math.ceil(N / 2)
            for _, q in ipairs({ { m, m }, { 4, 4 }, { 4, N - 3 }, { N - 3, 4 }, { N - 3, N - 3 } }) do local a, b = P(q[1], q[2]) K.circle(bb, a, b, 5, K.BLACK) end
            -- where stones were just taken
            for _, t in ipairs(s.taken or {}) do
                local a, b = P(t[1], t[2])
                local k = math.floor(cs * 0.22)
                K.line(bb, a - k, b - k, a + k, b + k, 3, K.C.red)
                K.line(bb, a - k, b + k, a + k, b - k, 3, K.C.red)
            end
            for r = 1, N do for c = 1, N do
                local p = s.b[r][c]
                if p then
                    local a, b = P(r, c)
                    D.stone(K, bb, a, b, cs * 0.46, COL[p])
                    if s.last and s.last[1] == r and s.last[2] == c then K.circle(bb, a, b, cs * 0.14, K.C.red) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h, ctx)
            local cs, ox, oy = geom(w, h, s.n)
            local c = math.floor((tx - ox) / cs + 0.5) + 1
            local r = math.floor((ty - oy) / cs + 0.5) + 1
            if r >= 1 and r <= s.n and c >= 1 and c <= s.n and not s.b[r][c] then
                local m = math.ceil(s.n / 2)
                if s.placed == 0 and (r ~= m or c ~= m) then
                    if ctx and ctx.info then ctx.info("Black's first stone goes on the centre point") end
                    return nil
                end
                return { r, c }
            end
        end,
    }
end

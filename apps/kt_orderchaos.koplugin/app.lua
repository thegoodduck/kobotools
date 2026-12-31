-- Order & Chaos: one player wants five in a row, the other wants to stop it. Both of you may play X or O.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 6
    local WIN = {}
    for r = 1, N do for c = 1, N do
        for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }) do
            local er, ec = r + 4 * d[1], c + 4 * d[2]
            if er >= 1 and er <= N and ec >= 1 and ec <= N then
                local w = {}
                for k = 0, 4 do w[#w + 1] = { r + k * d[1], c + k * d[2] } end
                WIN[#WIN + 1] = w
            end
        end
    end end
    local sym = 1 -- the symbol the human places next (1 = X, 2 = O)
    local function moves(s)
        local out = {}
        for r = 1, N do for c = 1, N do if not s.b[r][c] then out[#out + 1] = { r, c, 1 }; out[#out + 1] = { r, c, 2 } end end end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        b[m[1]][m[2]] = m[3]
        return { b = b, turn = 3 - s.turn, filled = s.filled + 1, last = { m[1], m[2] } }
    end
    local function line(s)
        for _, w in ipairs(WIN) do
            local v = s.b[w[1][1]][w[1][2]]
            if v then
                local ok = true
                for k = 2, 5 do if s.b[w[k][1]][w[k][2]] ~= v then ok = false break end end
                if ok then return w end
            end
        end
    end
    local function over(s)
        if line(s) then return 1 end
        if s.filled >= N * N then return 2 end
    end
    local VAL = { 1, 4, 16, 80, 0 }
    local function eval(s)
        local e = 0
        for _, w in ipairs(WIN) do
            local x, o = 0, 0
            for k = 1, 5 do local v = s.b[w[k][1]][w[k][2]] if v == 1 then x = x + 1 elseif v == 2 then o = o + 1 end end
            if o == 0 and x > 0 then e = e + VAL[x] elseif x == 0 and o > 0 then e = e + VAL[o] elseif x == 0 and o == 0 then e = e + 0.3 end
        end
        return e - s.filled * 1.5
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
    fixSave("orderchaos", function(s)
        local function cell(v) return v == nil or v == 1 or v == 2 end
        if not okGrid(s.b, N, N, cell) or not okn(s.turn, 1, 2) or not okn(s.filled, 0, N * N) then return false end
        local l = s.last
        return l == nil or (type(l) == "table" and okn(l[1], 1, N) and okn(l[2], 1, N))
    end)
    D.run{
        app = "orderchaos", title = "Order & Chaos", color = K.C.purple, on_close = on_close,
        names = { "Order", "Chaos" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 30,
        rules = "Order (moves first) wins by making FIVE identical symbols in a row — five X's or five O's, across, down or diagonally. Chaos wins if the 6×6 board fills up without that.\n\nThe catch: on every turn BOTH players may place either an X or an O. Chaos blocks a line by putting the 'wrong' symbol in it; Order builds two symbols at once so Chaos can't stop both.\n\nChoose the symbol with the button below the board, then tap an empty square.",
        new = function() return { b = D.grid(N, N, nil), turn = 1, filled = 0 } end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return "placing " .. (sym == 1 and "X" or "O") end,
        result_text = function(s, r, ctx)
            local who = ctx.mode() == 3 and (r == 1 and "Order" or "Chaos") or (ctx.human(r) and "You" or "The computer")
            if r == 1 then return who .. (who == "You" and " made five in a row! ★" or " made five in a row") end
            return who .. (who == "You" and " kept the chaos — board full! ★" or " kept the chaos: board full")
        end,
        buttons = function(ctx)

            return { { text = "Placing: X", callback = function()
                sym = 3 - sym
                K.setBtn(ctx.G.buttons[2][1], "Placing: " .. (sym == 1 and "X" or "O"))
                ctx.redraw()
            end } }
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local gr = K.grid(w, h, N, N)
            local cs = gr.cell
            local win = line(s)
            local wset = {}
            for _, q in ipairs(win or {}) do wset[q[1] * 16 + q[2]] = true end
            for r = 1, N do for c = 1, N do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                K.fill(bb, ax, ay, cs, cs, wset[r * 16 + c] and K.C.lyellow or K.WHITE)
                K.border(bb, ax, ay, cs, cs, 3, K.C.purple)
                local v = s.b[r][c]
                if v == 1 then
                    K.line(bb, ax + cs * 0.22, ay + cs * 0.22, ax + cs * 0.78, ay + cs * 0.78, 9, K.C.blue)
                    K.line(bb, ax + cs * 0.78, ay + cs * 0.22, ax + cs * 0.22, ay + cs * 0.78, 9, K.C.blue)
                elseif v == 2 then
                    K.circle(bb, ax + cs / 2, ay + cs / 2, cs * 0.3, K.C.red, 9)
                end
                if s.last and s.last[1] == r and s.last[2] == c then K.border(bb, ax + 5, ay + 5, cs - 10, cs - 10, 4, K.C.orange) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local r, c = K.grid(w, h, N, N).hit(tx, ty)
            if r and not s.b[r][c] then return { r, c, sym } end
        end,
    }
end

-- Toguz Korgool: the Kazakh mancala with nine holes a side, 162 stones, and the tuzdik
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if not ms then ms = R.moves(s); cache[s] = ms end
        return ms
    end
    -- hole i's box on screen: player 1 along the bottom (1 → 9), player 2 along the top (18 ← 10)
    local function geom(w, h)
        local hw = math.floor((w - 40) / 9)
        local hh = math.min(math.floor(hw * 1.9), math.floor((h - 300) / 2))
        local top = math.floor((h - (2 * hh + 260)) / 2)
        return hw, hh, top
    end
    local function holeRect(i, w, h)
        local hw, hh, top = geom(w, h)
        local col = i <= 9 and i or (19 - i)
        local y = i <= 9 and (top + hh + 260) or top
        return 20 + (col - 1) * hw, y, hw - 8, hh
    end
    local COL = { K.rgb(0x2A, 0x5A, 0x8A), K.rgb(0x9A, 0x3A, 0x2A) }
    local function okState(s)
        local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
        if type(s) ~= "table" or type(s.h) ~= "table" or type(s.k) ~= "table" or type(s.tuz) ~= "table" then return false end
        if (s.turn ~= 1 and s.turn ~= 2) or type(s.ply) ~= "number" or (s.last ~= nil and not okn(s.last, 1, 18)) then return false end
        if s.res ~= nil and (type(s.res) ~= "table" or (s.res.took ~= nil and type(s.res.took) ~= "number")) then return false end
        local total = 0
        for i = 1, 18 do if not okn(s.h[i], 0, 162) then return false end total = total + s.h[i] end
        for p = 1, 2 do
            if not okn(s.k[p], 0, 162) then return false end
            total = total + s.k[p]
            if s.tuz[p] ~= nil and not okn(s.tuz[p], 1, 18) then return false end
        end
        return total == 162 -- every stone is somewhere
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("toguz")
        for _, k in ipairs{ "mode", "level" } do local v = st:readSetting(k) if v ~= nil and v ~= 1 and v ~= 2 and v ~= 3 then st:delSetting(k) end end
        for _, k in ipairs{ "score_cpu", "score_2p" } do
            local sc = st:readSetting(k)
            if sc ~= nil then
                if type(sc) ~= "table" then sc = {} end
                for i = 1, 3 do if type(sc[i]) ~= "number" or sc[i] < 0 then sc[i] = 0 end end
                st:saveSetting(k, sc)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(okState, type(sv) == "table" and sv.S)
            if not (ok and good) then st:delSetting("game") end
        end
        pcall(st.flush, st)
    end
    D.run{
        app = "toguz", title = "Toguz Korgool", color = K.rgb(0x7A, 0x5A, 0x2A), on_close = on_close,
        names = { "South", "North" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 30,
        rules = "Toguz Korgool (“nine balls”) is the national board game of Kazakhstan and Kyrgyzstan. Each player has nine holes with nine stones in each (162 in all) and a store.\\n\\nOn your turn take all the stones from one of your holes and sow them one by one into the following holes, anticlockwise (your row left to right, then the other row right to left, and round). The first stone goes back into the hole you took them from, unless there was only one stone: then it goes into the next hole.\\n\\nIf your last stone lands in an opponent's hole and makes the number there EVEN, you take all the stones in it into your store.\\n\\nTuzdik: if your last stone makes an opponent's hole exactly 3, you take those three and the hole becomes your tuzdik for the rest of the game: every stone that falls into it later goes to your store. Each player gets one tuzdik at most; it can't be the opponent's 9th hole, nor the same hole number as the opponent's tuzdik.\\n\\nThe first to get more than 81 stones wins. If a player can't move, the other keeps the stones on their side and the bigger store wins; 81–81 is a draw.\\n\\nTap one of your holes to sow it.",
        new = function() return R.new() end,
        moves = moves, play = R.play, over = R.over, eval = R.eval,
        order = function(s, m) return s.h[m[1]] end,
        status = function(s)
            local t = ""
            if s.res and s.res.took then t = " · took " .. s.res.took
            elseif s.res and s.res.tuz then t = " · a tuzdik!" end
            return string.format("Stores: South %d · North %d%s", s.k[1], s.k[2], t)
        end,
        result_text = function(s, r, ctx)
            local k = R.final(s)
            local who = r == 0 and "Draw" or (ctx.mode() == 3 and (r == 1 and "South wins" or "North wins") or (ctx.human(r) and "You win! ★" or "The computer wins"))
            return string.format("%s · %d – %d", who, k[1], k[2])
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            K.fill(bb, x, y, w, h, K.rgb(0xC8, 0xA0, 0x68))
            local hw, hh, top = geom(w, h)
            -- the stores in the middle band
            local sy = y + top + hh + 30
            for p = 1, 2 do
                local by = p == 2 and sy or sy + 104
                K.rbox(bb, x + 20, by, w - 40, 92, K.rgb(0xE8, 0xD4, 0xA8), K.BLACK, 3, 40)
                K.drawTextL(bb, (p == 1 and "South" or "North") .. "'s store", 24, x + 50, by + 30, COL[p], true)
                K.drawText(bb, tostring(s.k[p]), 44, x + w - 240, by + 10, 200, 72, COL[p], true)
                local frac = math.min(1, s.k[p] / 82)
                K.rbox(bb, x + 300, by + 38, math.floor((w - 600) * frac) + 4, 16, COL[p], false, 0, 8)
                K.rbox(bb, x + 300, by + 38, w - 600, 16, false, K.GRAY, 1, 8)
            end
            local can = {}
            for _, m in ipairs(moves(s)) do can[m[1]] = true end
            for i = 1, 18 do
                local hx, hy, ww, hh2 = holeRect(i, w, h)
                hx, hy = x + hx, y + hy
                local o = R.owner(i)
                local tz = (s.tuz[1] == i and 1) or (s.tuz[2] == i and 2)
                if tz then
                    K.rbox(bb, hx, hy, ww, hh2, K.rgb(0x40, 0x30, 0x20), COL[tz], 5, 30)
                    K.drawText(bb, "✕", math.floor(ww * 0.5), hx, hy, ww, hh2 - 40, COL[tz], true)
                    K.drawText(bb, "tuzdik", 18, hx, hy + hh2 - 50, ww, 30, K.WHITE)
                else
                    K.rbox(bb, hx, hy, ww, hh2, K.rgb(0x8A, 0x60, 0x30), K.BLACK, 2, 30)
                    K.rbox(bb, hx + 6, hy + 6, ww - 12, hh2 - 12, K.rgb(0x6A, 0x44, 0x20), false, 0, 26)
                    local n = s.h[i]
                    -- up to 18 little stones, then just the number
                    local sr = math.max(6, math.floor(ww / 12))
                    local rows = math.max(1, math.floor((hh2 - 76) / (2 * sr + 4)))
                    local shown = math.min(n, rows * 3)
                    for k = 1, shown do
                        local cx = hx + math.floor(ww / 2) + (((k - 1) % 3) - 1) * (2 * sr + 4)
                        local cy = hy + hh2 - 24 - math.floor((k - 1) / 3) * (2 * sr + 4)
                        K.circle(bb, cx, cy, sr, K.rgb(0xF0, 0xEC, 0xE0))
                    end
                    K.drawText(bb, tostring(n), 36, hx, hy + 8, ww, 50, K.WHITE, true)
                end
                if s.last == i then K.rbox(bb, hx - 4, hy - 4, ww + 8, hh2 + 8, false, K.C.purple, 5, 32) end
                if can[i] and o == s.turn and ctx and ctx.human(s.turn) and not R.over(s) then K.rbox(bb, hx + 2, hy + 2, ww - 4, hh2 - 4, false, K.C.lgreen, 3, 28) end
                -- hole numbers, each from its owner's left
                local num = (i - 1) % 9 + 1
                K.drawText(bb, tostring(num), 18, hx, o == 1 and (hy + hh2 + 2) or (hy - 26), ww, 24, K.DARK)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            for i = 1, 18 do
                local hx, hy, ww, hh2 = holeRect(i, w, h)
                if tx >= hx and tx < hx + ww + 8 and ty >= hy and ty < hy + hh2 then
                    if R.owner(i) ~= s.turn then return end
                    for _, m in ipairs(moves(s)) do if m[1] == i then return m end end
                    return
                end
            end
        end,
    }
end

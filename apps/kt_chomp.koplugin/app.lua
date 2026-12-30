-- Chomp: take turns biting a chocolate bar — each bite takes everything below and to the right. Whoever eats the poisoned square loses.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local memo = {}
    local function key(len) return table.concat(len, ",") end
    local function bite(len, r, c)
        local n = {}
        for i, v in ipairs(len) do n[i] = (i >= r and v >= c) and (c - 1) or v end
        return n
    end
    local function rawMoves(len)
        local out = {}
        for r = 1, #len do for c = 1, len[r] do if not (r == 1 and c == 1) then out[#out + 1] = { r, c } end end end
        return out
    end
    -- true if the player to move wins (taking the poison is never chosen)
    local function wins(len)
        local k = key(len)
        local v = memo[k]
        if v ~= nil then return v end
        v = false
        for _, m in ipairs(rawMoves(len)) do
            if not wins(bite(len, m[1], m[2])) then v = true break end
        end
        memo[k] = v
        return v
    end
    local function moves(s) return rawMoves(s.len) end
    local function play(s, m) return { len = bite(s.len, m[1], m[2]), turn = 3 - s.turn, last = m, R = s.R, C = s.C } end
    local function ai(s, level)
        local ms = rawMoves(s.len)
        local good = {}
        for _, m in ipairs(ms) do if not wins(bite(s.len, m[1], m[2])) then good[#good + 1] = m end end
        local p = ({ 0.35, 0.8, 1 })[level]
        if #good > 0 and math.random() < p then return good[math.random(#good)] end
        -- otherwise take a small bite from the far corner to keep the game going
        local small = {}
        for _, m in ipairs(ms) do
            local eaten = 0
            for i = m[1], #s.len do eaten = eaten + math.max(0, s.len[i] - m[2] + 1) end
            if eaten <= 2 then small[#small + 1] = m end
        end
        if level == 1 then return ms[math.random(#ms)] end
        return (#small > 0 and small or ms)[math.random(#small > 0 and #small or #ms)]
    end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local SIZES = { [4] = 6, [5] = 7, [6] = 8, [7] = 10 }
    local function okState(s)
        if not okn(s.turn, 1, 2) or SIZES[s.R] ~= s.C or type(s.len) ~= "table" or #s.len ~= s.R then return false end
        for r = 1, s.R do
            if not okn(s.len[r], r == 1 and 1 or 0, r == 1 and s.C or s.len[r - 1]) then return false end
        end
        return s.last == nil or (type(s.last) == "table" and okn(s.last[1], 1, s.R) and okn(s.last[2], 1, s.C))
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("chomp")
        local dirty = false
        for _, k in ipairs({ "mode", "level" }) do
            local v = st:readSetting(k)
            if v ~= nil and not okn(v, 1, 3) then st:delSetting(k); dirty = true end
        end
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local f = type(v) == "table" and v or {}
                for i = 1, 3 do if type(f[i]) ~= "number" then f[i] = 0; dirty = true end end
                if f ~= v then dirty = true end
                st:saveSetting(k, f)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(function() return type(sv) == "table" and type(sv.S) == "table" and okState(sv.S) end)
            if not ok or not good then st:delSetting("game"); dirty = true end
        end
        if dirty then st:flush() end
    end
    D.run{
        app = "chomp", title = "Chomp", color = K.C.brown, on_close = on_close,
        names = { "Blue", "Red" }, ai = ai,
        options = { { key = "size", label = "Bar", choices = { "4×6", "5×7", "6×8", "7×10" }, values = { 46, 57, 68, 710 }, default = 2 } },
        rules = "A chocolate bar with a poisoned square in the top-left corner. Take turns choosing any remaining square: you eat it together with every square below it and to its right (the whole rectangle down-right of it).\n\nWhoever is left with only the poisoned square has to eat it — and loses.\n\nMathematicians have proved that the first player can always win… but nobody knows the winning move for big bars in general. The computer on Hard has worked it out for these sizes.\n\nTap a square to bite.",
        new = function(opt)
            local R, C = math.floor(opt.size / (opt.size >= 100 and 100 or 10)), opt.size % (opt.size >= 100 and 100 or 10)
            local len = {}
            for r = 1, R do len[r] = C end
            return { len = len, turn = 1, R = R, C = C }
        end,
        moves = moves, play = play, over = function() return nil end,
        status = function(s) local n = 0 for _, v in ipairs(s.len) do n = n + v end return (n - 1) .. " squares left" end,
        result_text = function(s, r, ctx)
            if ctx.mode() == 3 then return ({ "Blue", "Red" })[3 - r] .. " eats the poison — " .. ({ "Blue", "Red" })[r] .. " wins! ★" end
            return ctx.human(r) and "The computer eats the poison — you win! ★" or "You have to eat the poison. The computer wins."
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local gr = K.grid(w, h, s.R, s.C)
            local cs = gr.cell
            for r = 1, s.R do for c = 1, s.C do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                if c <= s.len[r] then
                    local poison = r == 1 and c == 1
                    K.rrect(bb, ax + 3, ay + 3, cs - 6, cs - 6, poison and K.C.green or K.C.brown, math.floor(cs * 0.12))
                    K.border(bb, ax + cs * 0.18, ay + cs * 0.18, cs * 0.64, cs * 0.64, 3, poison and K.C.lgreen or K.C.wood, math.floor(cs * 0.08))
                    if poison then K.drawText(bb, "☠", math.floor(cs * 0.55), ax, ay, cs, cs, K.WHITE, true) end
                else
                    K.fill(bb, ax + cs * 0.45, ay + cs * 0.45, cs * 0.1, cs * 0.1, K.LIGHT)
                end
                local m = ui.last
                if m and not m.pass and m[1] == r and m[2] == c then K.drawText(bb, "✕", math.floor(cs * 0.5), ax, ay, cs, cs, K.C.red, true) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local r, c = K.grid(w, h, s.R, s.C).hit(tx, ty)
            if r and c <= s.len[r] and not (r == 1 and c == 1) then return { r, c } end
        end,
    }
end

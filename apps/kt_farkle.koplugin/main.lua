-- Farkle: Push-your-luck dice game against the computer, first to 5000
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.farkle = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("farkle")
    local wins = st:readSetting("wins", { 0, 0 })
    local GOAL = 5000
    local dice, keep, held, turn, banked, scores, msg, G
    local function scoreOf(vals)
        local c = { 0, 0, 0, 0, 0, 0 }
        for _, v in ipairs(vals) do c[v] = c[v] + 1 end
        local n = #vals
        if n == 6 then
            local straight, pairs = true, 0
            for i = 1, 6 do if c[i] ~= 1 then straight = false end if c[i] == 2 then pairs = pairs + 1 end end
            if straight then return 1500 end
            if pairs == 3 then return 1500 end
        end
        local pts = 0
        for f = 1, 6 do
            if c[f] >= 3 then
                local base = f == 1 and 1000 or f * 100
                pts = pts + base * (c[f] == 3 and 1 or (c[f] == 4 and 2 or (c[f] == 5 and 4 or 8)))
                c[f] = 0
            end
        end
        pts = pts + c[1] * 100 + c[5] * 50
        c[1], c[5] = 0, 0
        for f = 1, 6 do if c[f] > 0 then return nil end end
        return pts
    end
    local function bestKeep(vals)
        -- greedy: scoring subset with max points (search all subsets)
        local best, bestmask = 0, 0
        for mask = 1, 2 ^ #vals - 1 do
            local sub = {}
            for i = 1, #vals do if math.floor(mask / 2 ^ (i - 1)) % 2 == 1 then sub[#sub + 1] = vals[i] end end
            local s = scoreOf(sub)
            if s and s > best then best, bestmask = s, mask end
        end
        return best, bestmask
    end
    local function newTurn(p)
        turn, banked, held = p, 0, {}
        dice, keep = {}, {}
    end
    local function rollFree()
        local n = 0
        for i = 1, 6 do if not held[i] then dice[i] = math.random(6); n = n + 1 end end
        keep = {}
        local free = {} for i = 1, 6 do if not held[i] then free[#free + 1] = dice[i] end end
        return bestKeep(free) > 0
    end
    local function status()
        G.set(string.format("You %d   CPU %d   %s   turn: %d", scores[1], scores[2], turn == 1 and "▶ You" or "▶ CPU", banked))
    end
    local cpuPlay
    local function endTurn(farkled)
        if not farkled then scores[turn] = scores[turn] + banked end
        if scores[turn] >= GOAL then
            wins[turn] = wins[turn] + 1; st:saveSetting("wins", wins); st:flush()
            msg = turn == 1 and "You win! 🎉" or "CPU wins."
            K.info(msg .. string.format("\n\nWins: you %d, CPU %d", wins[1], wins[2]))
            scores = { 0, 0 }
        end
        newTurn(3 - turn)
        if turn == 2 then require("ui/uimanager"):scheduleIn(1, function() cpuPlay() end) end
    end
    cpuPlay = function()
        -- CPU: roll, keep best, continue while turn < 350 or dice left >= 3
        local steps = 0
        while true do
            steps = steps + 1
            if not rollFree() then msg = "CPU farkled!"; status(); G.redraw(); endTurn(true); return end
            local free, idx = {}, {}
            for i = 1, 6 do if not held[i] then free[#free + 1] = dice[i]; idx[#idx + 1] = i end end
            local pts, mask = bestKeep(free)
            for k = 1, #idx do if math.floor(mask / 2 ^ (k - 1)) % 2 == 1 then held[idx[k]] = true end end
            banked = banked + pts
            local left = 0 for i = 1, 6 do if not held[i] then left = left + 1 end end
            if left == 0 then held = {} left = 6 end
            if banked >= 350 and (left <= 2 or banked >= 600) or scores[2] + banked >= GOAL or steps > 8 then break end
        end
        msg = "CPU banks " .. banked
        status(); G.redraw()
        endTurn(false)
        status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local ds = math.floor(w / 7)
        for i = 1, 6 do
            local v = dice[i]
            local dx = x + math.floor((i - 1) % 3 * w / 3 + (w / 3 - ds) / 2)
            local dy = y + 40 + math.floor((i - 1) / 3) * (ds + 60)
            local fillc = held[i] and K.GRAY_E or (keep[i] and K.C.lyellow or K.WHITE)
            K.rbox(bb, dx, dy, ds, ds, fillc, keep[i] and K.C.orange or K.BLACK, keep[i] and 6 or 3, 20)
            if v then
                local pips = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
                for _, p in ipairs(pips[v]) do
                    local px = dx + math.floor(ds * (0.25 + ((p - 1) % 3) * 0.25))
                    local py = dy + math.floor(ds * (0.25 + math.floor((p - 1) / 3) * 0.25))
                    K.circle(bb, px, py, math.floor(ds / 11), (v == 1 or v == 5) and K.C.red or K.BLACK)
                end
            end
            if held[i] then K.drawText(bb, "kept", 22, dx, dy + ds, ds, 34, K.DARK) end
        end
        if msg then K.drawText(bb, msg, 36, x, y + h - 220, w, 60, K.C.blue, true) end
        K.drawText(bb, "1 = 100, 5 = 50, three of a kind = face×100 (1s: 1000)", 24, x, y + h - 140, w, 40, K.DARK)
        K.drawText(bb, "Straight / three pairs = 1500.  Goal " .. GOAL, 24, x, y + h - 100, w, 40, K.DARK)
    end
    local function tap(tx, ty)
        if turn ~= 1 or not dice[1] then return end
        local ds = math.floor(G.bw / 7)
        local col = math.floor(tx / (G.bw / 3))
        local row = math.floor((ty - 40) / (ds + 60))
        local i = row * 3 + col + 1
        if row < 0 or row > 1 or held[i] or not dice[i] then return end
        keep[i] = not keep[i] or nil
        local sel = {} for k = 1, 6 do if keep[k] then sel[#sel + 1] = dice[k] end end
        local s = scoreOf(sel)
        msg = #sel == 0 and "" or (s and ("Selection worth " .. s) or "Selection doesn't score")
        G.redraw()
    end
    local function commit()
        local sel = {} for k = 1, 6 do if keep[k] then sel[#sel + 1] = dice[k] end end
        local s = scoreOf(sel)
        if #sel == 0 or not s then return nil end
        for k = 1, 6 do if keep[k] then held[k] = true end end
        keep = {}
        banked = banked + s
        local all = true for k = 1, 6 do if not held[k] then all = false end end
        if all then held = {} end
        return s
    end
    scores = { 0, 0 }
    newTurn(1)
    G = K.game{ title = "Farkle", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lgreen, callback = function()
            if turn ~= 1 then return end
            if dice[1] then
                if not commit() then msg = "Select scoring dice first"; G.redraw(); return end
            end
            if rollFree() then msg = "Tap scoring dice to keep them" else msg = "Farkle! You lose " .. banked; status(); G.redraw(); endTurn(true) end
            status(); G.redraw() end },
          { text = "Bank", callback = function()
            if turn ~= 1 or not dice[1] then return end
            local sel = false for k = 1, 6 do if keep[k] then sel = true end end
            if sel and not commit() then msg = "Selection doesn't score"; G.redraw(); return end
            if banked == 0 then msg = "Nothing to bank yet"; G.redraw(); return end
            msg = "You bank " .. banked
            endTurn(false); status(); G.redraw() end },
          { text = "New game", callback = function() scores = { 0, 0 }; newTurn(1); msg = "Roll to start"; status(); G.redraw(true) end } } } }
    msg = "Roll to start"
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_farkle", is_doc_only = false }

-- Farkle: Push-your-luck dice game against the computer, first to 5000
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.farkle = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("farkle")
    local wins = st:readSetting("wins", { 0, 0 })
    local GOAL = 5000
    local dice, keep, held, turn, banked, scores, msg, G
    local closed, cpu_busy = false, false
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
        -- scoring subset with the most points (all subsets; at most 63)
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
    local function freeCount() local n = 0 for i = 1, 6 do if not held[i] then n = n + 1 end end return n end
    local function rollFree()
        for i = 1, 6 do if not held[i] then dice[i] = math.random(6) end end
        keep = {}
        local free = {} for i = 1, 6 do if not held[i] then free[#free + 1] = dice[i] end end
        return bestKeep(free) > 0
    end
    local function selection()
        local sel = {} for k = 1, 6 do if keep[k] then sel[#sel + 1] = dice[k] end end
        return sel, scoreOf(sel)
    end
    local function status()
        G.set(turn == 1 and "Your turn" or "Computer's turn")
    end
    local cpuStep
    local function endTurn(farkled)
        if not farkled then scores[turn] = scores[turn] + banked end
        if scores[turn] >= GOAL then
            wins[turn] = wins[turn] + 1; st:saveSetting("wins", wins); st:flush()
            local m = turn == 1 and "You win!" or "The computer wins."
            K.info(m .. string.format("\n\n%d to %d\n\nGames won: you %d, computer %d",
                scores[turn], scores[3 - turn], wins[1], wins[2]))
            msg = m .. "  Roll to play again."
            scores = { 0, 0 }
            newTurn(1)
            return
        end
        newTurn(3 - turn)
        if turn == 2 then
            cpu_busy = true
            UIManager:scheduleIn(1.5, function() cpuStep("roll") end)
        end
    end
    -- The computer plays one visible step at a time (roll ... keep ... roll ... bank), 1.5 s apart.
    cpuStep = function(phase)
        if closed or turn ~= 2 then cpu_busy = false return end
        local nxt, delay
        if phase == "roll" then
            if rollFree() then
                local free, idx = {}, {}
                for i = 1, 6 do if not held[i] then free[#free + 1] = dice[i]; idx[#idx + 1] = i end end
                local pts, mask = bestKeep(free)
                for k = 1, #idx do if math.floor(mask / 2 ^ (k - 1)) % 2 == 1 then keep[idx[k]] = true end end
                msg = "Computer keeps " .. pts
                nxt = "keep"
            else
                msg = banked > 0 and ("Computer farkles and loses " .. banked .. "!") or "Computer farkles!"
                nxt = "farkle"
            end
        elseif phase == "keep" then
            local _, s = selection()
            for k = 1, 6 do if keep[k] then held[k] = true end end
            keep = {}
            banked = banked + (s or 0)
            local left = freeCount()
            if left == 0 then held = {} left = 6 end
            -- bank at 350+ with 1-2 dice left or 600+ any time, or when it wins; push harder when far behind
            local need = scores[1] - scores[2] > 1500 and 800 or 600
            if scores[2] + banked >= GOAL or (banked >= 350 and left <= 2) or banked >= need then
                msg = "Computer banks " .. banked
                nxt = "bank"
            else
                msg = left == 6 and "Hot dice! Computer rolls all six again" or ("Computer rolls " .. left .. " dice")
                nxt = "roll"
            end
        elseif phase == "bank" or phase == "farkle" then
            endTurn(phase == "farkle")
            if turn == 1 then cpu_busy = false; if not msg or msg:find("^Computer") then msg = (msg and msg .. "  ·  " or "") .. "Your turn: Roll" end end
            status(); G.redraw()
            return
        end
        status(); G.redraw()
        UIManager:scheduleIn(delay or 1.5, function() cpuStep(nxt) end)
    end

    -- geometry, shared by paint and tap
    local function geom(w, h)
        local g = {}
        g.panel_h = 170
        g.ds = math.min(math.floor(w / 4.2), math.floor((h - g.panel_h - 420) / 2.6))
        g.gapx = math.floor((w - 3 * g.ds) / 4)
        g.dy0 = g.panel_h + 40
        g.rowh = g.ds + 50
        g.msg_y = g.dy0 + 2 * g.rowh + 10
        g.guide_y = g.msg_y + 80
        return g
    end
    local function diceRect(g, i)
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        return g.gapx + col * (g.ds + g.gapx), g.dy0 + row * g.rowh
    end
    local PIPS = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
    local function paint(bb, x, y, w, h)
        local g = geom(w, h)
        -- score race: banked score (solid) + this turn's points (light) towards the goal
        local names, cols, lcols = { "You", "Computer" }, { K.C.blue, K.C.red }, { K.C.lblue, K.C.lred }
        local lw, nw = 190, 130
        local bx, bw2 = x + lw, w - lw - nw - 10
        for p = 1, 2 do
            local ry = y + 20 + (p - 1) * 70
            local active = turn == p
            K.drawText(bb, (active and "▶ " or "") .. names[p], 30, x, ry, lw, 50, active and cols[p] or K.DARK, active)
            K.rbox(bb, bx, ry + 8, bw2, 34, K.GRAY_E, false, nil, 17)
            local sw = math.floor(bw2 * math.min(scores[p], GOAL) / GOAL)
            local tw = active and math.floor(bw2 * math.min(scores[p] + banked, GOAL) / GOAL) - sw or 0
            if sw + tw > 0 then K.rbox(bb, bx, ry + 8, math.max(sw + tw, 34), 34, lcols[p], false, nil, 17) end
            if sw > 0 then K.rbox(bb, bx, ry + 8, math.max(sw, 34), 34, cols[p], false, nil, 17) end
            K.drawText(bb, tostring(scores[p]), 30, bx + bw2 + 10, ry, nw, 50, K.BLACK, true)
        end
        K.drawText(bb, "first to " .. GOAL .. "   ·   this turn: " .. banked, 24, x, y + 150, w, 30, K.DARK)
        -- dice
        for i = 1, 6 do
            local v = dice[i]
            local dx, dy = diceRect(g, i)
            dx, dy = x + dx, y + dy
            local ds = g.ds
            local fillc = held[i] and K.GRAY_E or (keep[i] and K.C.lyellow or K.WHITE)
            if v and not held[i] and not keep[i] then K.rbox(bb, dx + 6, dy + 6, ds, ds, K.GRAY, false, nil, 22) end
            K.rbox(bb, dx, dy, ds, ds, fillc, keep[i] and K.C.orange or (held[i] and K.GRAY or K.BLACK), keep[i] and 7 or 3, 22)
            if v then
                for _, p in ipairs(PIPS[v]) do
                    local px = dx + math.floor(ds * (0.25 + ((p - 1) % 3) * 0.25))
                    local py = dy + math.floor(ds * (0.25 + math.floor((p - 1) / 3) * 0.25))
                    local pc = held[i] and K.GRAY or ((v == 1 or v == 5) and K.C.red or K.BLACK)
                    K.circle(bb, px, py, math.floor(ds / 10), pc)
                end
            else
                K.drawText(bb, "?", 50, dx, dy, ds, ds, K.GRAY_E, true)
            end
            local label = held[i] and "set aside" or (keep[i] and "keep" or nil)
            if label then K.drawText(bb, label, 24, dx, dy + ds + 4, ds, 36, keep[i] and K.C.orange or K.GRAY, keep[i]) end
        end
        if msg and msg ~= "" then K.drawText(bb, msg, 32, x, y + g.msg_y, w, 60, turn == 2 and K.C.red or K.C.blue, true) end
        -- scoring guide
        local gy = y + g.guide_y
        local gh = h - g.guide_y - 10
        if gh > 120 then
            K.rbox(bb, x + 20, gy, w - 40, gh, K.rgb(0xF4, 0xF4, 0xF4), false, nil, 20)
            local rows = { { "single 1", "100" }, { "single 5", "50" }, { "three 1s", "1000" }, { "three of 2-6", "face × 100" },
                { "four / five / six of a kind", "× 2 / × 4 / × 8" }, { "1-2-3-4-5-6", "1500" }, { "three pairs", "1500" } }
            local rh = math.min(44, math.floor((gh - 30) / #rows))
            local ty = gy + math.floor((gh - rh * #rows) / 2)
            for k, r in ipairs(rows) do
                K.drawText(bb, r[1], 24, x + 30, ty + (k - 1) * rh, math.floor((w - 60) * 0.6), rh, K.DARK)
                K.drawText(bb, r[2], 24, x + 30 + math.floor((w - 60) * 0.6), ty + (k - 1) * rh, math.floor((w - 60) * 0.4), rh, K.BLACK, true)
            end
        end
    end
    local function tap(tx, ty)
        if turn ~= 1 or not dice[1] then return end
        local g = geom(G.bw, G.bh)
        for i = 1, 6 do
            local dx, dy = diceRect(g, i)
            if tx >= dx - 15 and tx < dx + g.ds + 15 and ty >= dy - 15 and ty < dy + g.ds + 40 then
                if held[i] or not dice[i] then return end
                keep[i] = not keep[i] or nil
                local sel, s = selection()
                msg = #sel == 0 and "Tap scoring dice to keep them"
                    or (s and ("Keeping " .. s .. "  ·  turn " .. (banked + s)) or "That selection doesn't score")
                G.redraw()
                return
            end
        end
    end
    local function commit()
        local sel, s = selection()
        if #sel == 0 or not s then return nil end
        for k = 1, 6 do if keep[k] then held[k] = true end end
        keep = {}
        banked = banked + s
        if freeCount() == 0 then held = {} end
        return s
    end
    scores = { 0, 0 }
    newTurn(1)
    G = K.game{ title = "Farkle", color = K.C.green, paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end,
        keep = { app = "farkle",
            get = function()
                if turn ~= 1 or cpu_busy then return false end
                if scores[1] == 0 and scores[2] == 0 and banked == 0 then return nil end
                return { scores = scores, dice = dice, keep = keep, held = held, banked = banked, msg = msg }
            end,
            set = function(t)
                if type(t.scores) ~= "table" then return false end
                scores = { tonumber(t.scores[1]) or 0, tonumber(t.scores[2]) or 0 }
                newTurn(1)
                for i = 1, 6 do
                    dice[i] = tonumber((t.dice or {})[i]); keep[i] = (t.keep or {})[i] and true or nil
                    held[i] = (t.held or {})[i] and true or nil
                end
                banked = tonumber(t.banked) or 0
                msg = type(t.msg) == "string" and t.msg or nil
            end },
        rows = {
        { { text = "Roll", bg = K.C.lgreen, callback = function()
            if turn ~= 1 or cpu_busy then return end
            if dice[1] then
                if not commit() then msg = "Keep at least one scoring die first"; G.redraw(); return end
            end
            local n = freeCount()
            if rollFree() then
                msg = n == 6 and banked > 0 and "Hot dice!  Tap scoring dice to keep them" or "Tap scoring dice to keep them"
                status(); G.redraw()
            else
                msg = banked > 0 and ("Farkle! You lose " .. banked) or "Farkle!"
                G.redraw()
                UIManager:scheduleIn(1.5, function()
                    if closed or turn ~= 1 then return end
                    endTurn(true); msg = "Computer's turn"; status(); G.redraw()
                end)
                cpu_busy = true
            end end },
          { text = "Bank", callback = function()
            if turn ~= 1 or not dice[1] or cpu_busy then return end
            local sel = selection()
            if #sel > 0 and not commit() then msg = "That selection doesn't score"; G.redraw(); return end
            if banked == 0 then msg = "Nothing to bank yet"; G.redraw(); return end
            local b = banked
            endTurn(false)
            if turn == 2 then msg = "You bank " .. b .. "  ·  computer's turn" end
            status(); G.redraw() end },
          { text = "New game", callback = function()
            if cpu_busy then return end
            scores = { 0, 0 }; newTurn(1); msg = "Roll to start"; status(); G.redraw(true) end } } } }
    if not G.resumed then msg = "Roll to start" end
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_farkle", is_doc_only = false }

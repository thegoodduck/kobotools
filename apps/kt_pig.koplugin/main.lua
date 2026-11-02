-- Pig Dice: Roll as long as you dare — a 1 loses your turn total. First to 100 vs CPU
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pig = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("pig")
    local wins = st:readSetting("wins", { 0, 0 })
    local scores, turnTotal, turn, last, msg, G
    local function reset() scores, turnTotal, turn, last, msg = { 0, 0 }, 0, 1, nil, "Roll or hold" end
    local function status() G.set(string.format("You %d   CPU %d   This turn %d   %s", scores[1], scores[2], turnTotal, turn == 1 and "▶ You" or "▶ CPU")) end
    local function win(p)
        wins[p] = wins[p] + 1; st:saveSetting("wins", wins); st:flush()
        K.info((p == 1 and "You win!" or "CPU wins.") .. string.format("\nWins: you %d, CPU %d", wins[1], wins[2]))
        reset()
    end
    local cpuTurn
    local function endTurn()
        turnTotal = 0
        turn = 3 - turn
        if turn == 2 then require("ui/uimanager"):scheduleIn(1, cpuTurn) end
    end
    cpuTurn = function()
        while true do
            last = math.random(6)
            if last == 1 then msg = "CPU rolled a 1!"; break end
            turnTotal = turnTotal + last
            if scores[2] + turnTotal >= 100 or turnTotal >= (scores[1] > 70 and 25 or 20) then
                scores[2] = scores[2] + turnTotal; msg = "CPU holds with " .. turnTotal
                if scores[2] >= 100 then status(); G.redraw(); win(2); status(); G.redraw(); return end
                break
            end
        end
        endTurn(); status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local ds = math.floor(w * 0.4)
        local dx, dy = x + math.floor((w - ds) / 2), y + 40
        K.rbox(bb, dx, dy, ds, ds, last == 1 and K.C.lred or K.WHITE, K.BLACK, 5, 40)
        if last then
            local pips = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
            for _, p in ipairs(pips[last]) do
                K.circle(bb, dx + math.floor(ds * (0.25 + ((p - 1) % 3) * 0.25)), dy + math.floor(ds * (0.25 + math.floor((p - 1) / 3) * 0.25)), math.floor(ds / 11), last == 1 and K.C.red or K.BLACK)
            end
        end
        K.drawText(bb, msg or "", 40, x, dy + ds + 30, w, 60, K.C.blue, true)
        local bw = w - 80
        for i, c in ipairs({ K.C.green, K.C.red }) do
            local by = dy + ds + 130 + (i - 1) * 110
            K.box(bb, x + 40, by, bw, 70, K.GRAY_E, K.BLACK, 2)
            K.fill(bb, x + 42, by + 2, math.floor((bw - 4) * math.min(100, scores[i]) / 100), 66, c)
            K.drawText(bb, (i == 1 and "You " or "CPU ") .. scores[i], 34, x + 40, by, bw, 70, K.BLACK, true)
        end
    end
    reset()
    G = K.game{ title = "Pig Dice", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lpink, callback = function()
            if turn ~= 1 then return end
            last = math.random(6)
            if last == 1 then msg = "You rolled a 1 — turn lost!"; endTurn()
            else turnTotal = turnTotal + last; msg = "Rolled " .. last
                if scores[1] + turnTotal >= 100 then scores[1] = scores[1] + turnTotal; status(); G.redraw(); win(1) end end
            status(); G.redraw() end },
          { text = "Hold", callback = function()
            if turn ~= 1 or turnTotal == 0 then return end
            scores[1] = scores[1] + turnTotal; msg = "You bank " .. turnTotal
            endTurn(); status(); G.redraw() end },
          { text = "New", callback = function() reset(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pig", is_doc_only = false }

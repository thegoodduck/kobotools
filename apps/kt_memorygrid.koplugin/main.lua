-- Memory Grid: Memorise the lit squares before they vanish, then tap them all. More squares every level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.memorygrid = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("memorygrid")
    local best = st:readSetting("best", 1)
    local level, lives, N, lit, hit, phase, G, col
    local function newRound()
        N = math.min(7, 3 + math.floor((level - 1) / 3))
        local k = math.min(N * N - 2, 2 + level)
        lit, hit = {}, {}
        local cells = {}
        for i = 1, N * N do cells[i] = i end
        K.shuffle(cells)
        for i = 1, k do lit[cells[i]] = true end
        col = K.SEQ[(level - 1) % #K.SEQ + 1]
        phase = "show"
        G.set("Level " .. level .. " · memorise " .. k .. " squares… · lives " .. string.rep("♥", lives)); G.redraw(true)
        UIManager:scheduleIn(math.max(1.5, 1 + k * 0.25), function() if phase == "show" then phase = "play"; G.set("Level " .. level .. " · tap the " .. k .. " squares"); G.redraw() end end)
    end
    local function paint(bb, x, y, w, h)
        if not N then return end
        local gr = K.grid(w, h, N, N)
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local bg = K.rgb(0xE6, 0xE8, 0xF0)
            if phase == "show" and lit[i] then bg = col
            elseif hit[i] == "ok" then bg = col
            elseif hit[i] == "bad" then bg = K.C.red
            elseif phase == "over" and lit[i] then bg = K.C.lgreen end
            K.rrect(bb, ax + 6, ay + 6, gr.cell - 12, gr.cell - 12, bg, 16)
            if hit[i] == "bad" then K.drawText(bb, "✕", math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, K.WHITE, true) end
        end
    end
    local function tap(tx, ty)
        if phase ~= "play" then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local i = (r - 1) * N + c
        if hit[i] then return end
        if lit[i] then
            hit[i] = "ok"
            local left = 0
            for k in pairs(lit) do if not hit[k] then left = left + 1 end end
            if left == 0 then
                level = level + 1
                if level > best then best = level; st:saveSetting("best", best); st:flush() end
                phase = "wait"; G.set("Perfect! ★"); G.redraw()
                UIManager:scheduleIn(1.2, newRound)
                return
            end
        else
            hit[i] = "bad"; lives = lives - 1
            if lives <= 0 then phase = "over"; G.set("Game over at level " .. level .. " · best " .. best .. " · tap New game"); G.redraw(true) return end
            G.set("Oops! lives " .. string.rep("♥", lives))
        end
        G.redraw()
    end
    G = K.game{ title = "Memory Grid", color = K.C.blue, paint = paint, tap = tap, square = true, on_close = on_close, rows = {
        { { text = "New game", callback = function() level, lives = 1, 3; newRound() end },
          { text = "Rules", callback = function() K.viewer("Memory Grid", "Some squares light up for a moment. Remember them! When they go dark, tap every one that was lit.\n\nEach level lights one more square, and the grid grows every three levels. A wrong tap costs a life (♥); you have three.\n\nBest level reached: " .. best) end } } } }
    level, lives = 1, 3
    G.show()
    newRound()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_memorygrid", is_doc_only = false }

-- Cross Stitch: Design cross-stitch patterns with thread colours, symbols and a stitch count
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.crossstitch = function(on_close)
    local K = require("ktkit")
    local st = K.settings("crossstitch")
    local N = 24
    local THREADS = { { "Red 321", K.C.red, "●" }, { "Orange 740", K.C.orange, "▲" }, { "Yellow 444", K.C.yellow, "■" }, { "Green 702", K.C.green, "◆" },
        { "Blue 797", K.C.blue, "★" }, { "Purple 552", K.C.purple, "✚" }, { "Pink 603", K.C.pink, "♥" }, { "Brown 433", K.C.brown, "◐" }, { "Black 310", K.BLACK, "✕" } }
    local grid = st:readSetting("grid") or {}
    local cur, showSym = 1, false
    local L = K.layout(2)
    local S = math.min(L.bw, L.avail - 90)
    local cs = math.floor(S / N)
    local G, pad
    local function drawCell(r, c)
        local v = grid[(r - 1) * N + c]
        local x, y = (c - 1) * cs, (r - 1) * cs
        K.fill(pad.canvas, x, y, cs, cs, K.WHITE)
        K.border(pad.canvas, x, y, cs, cs, 1, (r % 10 == 0 or c % 10 == 0) and K.GRAY or K.LIGHT)
        if v then
            if showSym then K.drawText(pad.canvas, THREADS[v][3], math.floor(cs * 0.7), x, y, cs, cs, K.BLACK, true)
            else K.line(pad.canvas, x + 4, y + 4, x + cs - 4, y + cs - 4, 4, THREADS[v][2]); K.line(pad.canvas, x + cs - 4, y + 4, x + 4, y + cs - 4, 4, THREADS[v][2]) end
        end
    end
    local function all()
        pad:clear(K.WHITE)
        for r = 1, N do for c = 1, N do drawCell(r, c) end end
        local tw = math.floor(S / #THREADS)
        for i, t in ipairs(THREADS) do
            K.fill(pad.canvas, (i - 1) * tw + 3, S + 15, tw - 6, 60, t[2])
            K.drawText(pad.canvas, t[3], 30, (i - 1) * tw, S + 15, tw, 60, K.WHITE, true)
            K.border(pad.canvas, (i - 1) * tw + 3, S + 15, tw - 6, 60, i == cur and 6 or 2, i == cur and K.BLACK or K.GRAY)
        end
    end
    local erase = false
    local function at(x, y)
        if y > S + 10 then local i = math.floor(x / math.floor(S / #THREADS)) + 1; if THREADS[i] then cur = i; erase = false; all(); return { 0, S, S, 90 } end return end
        local r, c = math.floor(y / cs) + 1, math.floor(x / cs) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        grid[(r - 1) * N + c] = (not erase) and cur or nil
        drawCell(r, c)
        return { (c - 1) * cs, (r - 1) * cs, cs, cs }
    end
    pad = K.drawpad(S, S + 90, K.WHITE, { start = at, move = function(_, _, x, y) return at(x, y) end, finish = function() st:saveSetting("grid", grid); st:flush() end })
    G = K.game{ title = "Cross Stitch", color = K.C.red, board_widget = pad, on_close = on_close, rows = {
        { { text = "Eraser", callback = function() erase = not erase; G.set(erase and "Eraser on" or "Stitching") end },
          { text = "Symbols", callback = function() showSym = not showSym; all(); G.redraw() end },
          { text = "Threads list", callback = function()
            local cnt = {} for _, v in pairs(grid) do cnt[v] = (cnt[v] or 0) + 1 end
            local t = {} for i, th in ipairs(THREADS) do if cnt[i] then t[#t + 1] = string.format("%s  %s  %d stitches", th[3], th[1], cnt[i]) end end
            K.viewer("Materials", (#t > 0 and table.concat(t, "\n") or "No stitches yet") .. "\n\nGrid " .. N .. "×" .. N .. " — on 14-count Aida ≈ " .. string.format("%.1f cm", N / 14 * 2.54), { font_size = 28 }) end } },
        { { text = "Clear", callback = function() K.confirm("Clear the pattern?", function() grid = {}; st:saveSetting("grid", grid); st:flush(); all(); G.redraw(true) end) end },
          { text = "Save PNG", callback = function() pad:save("crossstitch") end } } } }
    all(); G.set("Stitch with your finger; tap a thread colour below"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_crossstitch", is_doc_only = false }

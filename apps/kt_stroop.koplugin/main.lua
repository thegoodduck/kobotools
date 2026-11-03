-- Stroop Test: Colour words printed in the wrong ink: tap the INK colour, not the word. Fast, fun, harder each level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.stroop = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("stroop")
    local best = st:readSetting("best", 0)
    local NAMES = { "RED", "BLUE", "GREEN", "YELLOW", "PURPLE", "ORANGE" }
    local COLS = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.purple, K.C.orange }
    local word, ink, score, n, t0, G, done, level
    local ROUND = 20
    local function nextQ()
        local k = math.min(#COLS, 3 + math.floor(level / 2))
        word = math.random(k)
        repeat ink = math.random(k) until ink ~= word or math.random() < 0.15
    end
    local function start() level = st:readSetting("level", 1); score, n, done = 0, 0, false; t0 = os.time(); nextQ() end
    local function paint(bb, x, y, w, h)
        local k = math.min(#COLS, 3 + math.floor(level / 2))
        if done then
            K.drawText(bb, score .. " / " .. ROUND, 90, x, y + 120, w, 120, K.C.navy, true)
            K.drawText(bb, "in " .. done .. " seconds", 36, x, y + 250, w, 50, K.DARK, true)
            return
        end
        K.drawText(bb, NAMES[word], 120, x, y + 60, w, 200, COLS[ink], true)
        K.drawText(bb, "Tap the colour of the INK", 26, x, y + 270, w, 40, K.GRAY)
        local cols = k <= 4 and 2 or 3
        local bw = math.floor((w - 40) / cols)
        for i = 1, k do
            local bx, by = x + 20 + ((i - 1) % cols) * bw, y + 340 + math.floor((i - 1) / cols) * 150
            K.rrect(bb, bx + 8, by, bw - 16, 130, COLS[i], 24)
        end
    end
    local function tap(tx, ty)
        if done then return end
        local k = math.min(#COLS, 3 + math.floor(level / 2))
        local cols = k <= 4 and 2 or 3
        local bw = math.floor((G.bw - 40) / cols)
        if ty < 340 then return end
        local i = math.floor((ty - 340) / 150) * cols + math.floor((tx - 20) / bw) + 1
        if i < 1 or i > k then return end
        n = n + 1
        if i == ink then score = score + 1 end
        if n >= ROUND then
            done = math.max(1, os.time() - t0)
            local pts = math.floor(score * 100 / done * 10) / 10
            if score >= ROUND - 2 then level = level + 1; st:saveSetting("level", level) end
            if score * 1000 - done > best then best = score * 1000 - done; st:saveSetting("best", best) end
            st:flush()
            G.set(string.format("Done! %d right · %s answers/min%s", score, K.fmt(n * 60 / done, 0), score >= ROUND - 2 and " · level up!" or ""))
            G.redraw(true) return
        end
        nextQ()
        G.set(string.format("Level %d · %d/%d · %d right", level, n, ROUND, score))
        G.redraw()
    end
    start()
    G = K.game{ title = "Stroop Test", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Start again", callback = function() start(); G.set("Level " .. level .. " · go!"); G.redraw(true) end },
          { text = "About", callback = function() K.viewer("Stroop Test", "Your brain reads words automatically, so naming the ink colour of a clashing word ('RED' printed in blue) takes extra effort — the Stroop effect, described in 1935.\n\nTap the button matching the INK colour. 20 words per round; score 18+ to unlock more colours.") end } } } }
    G.set("Level " .. level .. " · go!"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_stroop", is_doc_only = false }

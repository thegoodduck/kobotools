-- N-Back: Working-memory training: does this square match the one N steps back? Levels 1-back to 5-back
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nback = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("nback")
    local n = st:readSetting("n", 2)
    local best = st:readSetting("best") or {}
    local seq, step, score, misses, answered, G
    local LEN = 20
    local function setup()
        seq = {}
        for i = 1, LEN + n do
            if i > n and math.random() < 0.3 then seq[i] = seq[i - n] else seq[i] = math.random(9) end
        end
        step, score, misses, answered = 1, 0, 0, false
    end
    local function match() return step > n and seq[step] == seq[step - n] end
    local function status()
        if step > #seq then G.set(string.format("%d-back done: %d correct, %d wrong. Best %d", n, score, misses, best[n] or 0))
        else G.set(string.format("%d-back   step %d/%d   ✓ %d  ✕ %d", n, step, #seq, score, misses)) end
    end
    local function answer(said)
        if step > #seq then return end
        if step > n then
            if said == match() then score = score + 1 else misses = misses + 1 end
        end
        step = step + 1
        if step > #seq then
            if score > (best[n] or 0) then best[n] = score; st:saveSetting("best", best); st:flush() end
        end
        status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local S = math.min(w, h - 80)
        local cs = math.floor(S / 3)
        local ox = x + math.floor((w - cs * 3) / 2)
        for i = 1, 9 do
            local cx, cy = ox + ((i - 1) % 3) * cs, y + math.floor((i - 1) / 3) * cs
            local on = step <= #seq and seq[step] == i
            K.rbox(bb, cx + 8, cy + 8, cs - 16, cs - 16, on and K.SEQ[(step % 6) + 1] or K.GRAY_E, K.GRAY, 2, 20)
        end
        if step > #seq then K.drawText(bb, "Finished!", 60, x, y, w, S, K.C.navy, true) end
        K.drawText(bb, step <= n and ("Memorise the first " .. n .. " — tap No") or ("Same position as " .. n .. " step" .. (n > 1 and "s" or "") .. " ago?"), 28, x, y + S + 10, w, 50, K.DARK)
    end
    setup()
    G = K.game{ title = "N-Back", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "MATCH", bg = K.C.lgreen, callback = function() answer(true) end }, { text = "No match", bg = K.C.lred, callback = function() answer(false) end } },
        { { text = "N −", callback = function() n = math.max(1, n - 1); st:saveSetting("n", n); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "N +", callback = function() n = math.min(5, n + 1); st:saveSetting("n", n); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "Restart", callback = function() setup(); status(); G.redraw(true) end },
          { text = "How to", callback = function() K.viewer("N-Back", "A square lights up at each step. Press MATCH if it is in the same position as the square N steps earlier, otherwise No match. Start with 2-back; when you score well, go up a level. It trains working memory — no timer, take your time.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nback", is_doc_only = false }

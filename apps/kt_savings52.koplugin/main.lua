-- 52-Week Savings: The 52-week money challenge: tap each week as you save; colour grid, totals and progress
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.savings52 = function(on_close)
    local K = require("ktkit")
    local st = K.settings("savings52")
    local s = st:readSetting("s") or { base = 1, mode = 1, done = {} }
    local MODES = { "Increasing (week N saves N×)", "Decreasing (week N saves (53−N)×)", "Same every week" }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function amt(n) if s.mode == 1 then return n * s.base elseif s.mode == 2 then return (53 - n) * s.base end return s.base * 26.5 end
    local function totals() local saved, goal = 0, 0 for n = 1, 52 do goal = goal + amt(n); if s.done[n] then saved = saved + amt(n) end end return saved, goal end
    local function paint(bb, x, y, w, h)
        local saved, goal = totals()
        K.drawText(bb, string.format("Saved %s of %s", K.fmt(saved, 2), K.fmt(goal, 2)), 36, x, y + 4, w, 48, K.C.green, true)
        K.rrect(bb, x + 30, y + 60, w - 60, 26, K.LIGHT, 13)
        K.rrect(bb, x + 30, y + 60, math.max(26, math.floor((w - 60) * saved / goal)), 26, K.C.green, 13)
        local cols, rows = 4, 13
        local cw, ch = math.floor((w - 40) / cols), math.floor((h - 120) / rows)
        for n = 1, 52 do
            local c, r = (n - 1) % cols, math.floor((n - 1) / cols)
            local cx, cy = x + 20 + c * cw, y + 100 + r * ch
            local d = s.done[n]
            local col = d and K.SEQ[(r % #K.SEQ) + 1] or K.WHITE
            K.rbox(bb, cx + 4, cy + 3, cw - 8, ch - 6, col, d and col or K.LIGHT, 2, 10)
            K.drawTextL(bb, "Wk " .. n, 20, cx + 14, cy + ch / 2 - 14, d and K.WHITE or K.DARK, true)
            local a = K.fmt(amt(n), 2)
            K.drawTextL(bb, (d and "✓ " or "") .. a, 24, cx + cw - 18 - K.textWidth((d and "✓ " or "") .. a, 24, true), cy + ch / 2 - 16, d and K.WHITE or K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        local cols, rows = 4, 13
        local cw, ch = math.floor((G.bw - 40) / cols), math.floor((G.bh - 120) / rows)
        local c, r = math.floor((tx - 20) / cw), math.floor((ty - 100) / ch)
        if c < 0 or c >= cols or r < 0 or r >= rows then return end
        local n = r * cols + c + 1
        s.done[n] = not s.done[n] or nil
        save(); G.redraw()
    end
    G = K.game{ title = "52-Week Savings", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Amount…", callback = function() K.input("Base amount", "1 = save 1, 2, 3… each week", function(t) local v = tonumber(t); if v and v > 0 then s.base = v; save(); G.redraw() end end, tostring(s.base), true) end },
          { text = "Style…", callback = function() K.choose("Challenge style", MODES, function(i) s.mode = i; save(); G.redraw(true) end) end },
          { text = "Reset", callback = function() K.confirm("Clear all 52 weeks?", function() s.done = {}; save(); G.redraw(true) end, "Clear") end } } } }
    G.set(MODES[s.mode] .. " · tap a week when you've saved it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_savings52", is_doc_only = false }

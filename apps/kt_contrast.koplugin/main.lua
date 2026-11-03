-- Contrast Checker: WCAG contrast ratio between text and background colours, with a live colour preview
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.contrast = function(on_close)
    local K = require("ktkit")
    local st = K.settings("contrast")
    local fg = st:readSetting("fg") or { 32, 32, 32 }
    local bg = st:readSetting("bg") or { 255, 220, 120 }
    local G
    local function lum(c)
        local function ch(v) v = v / 255; return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
        return 0.2126 * ch(c[1]) + 0.7152 * ch(c[2]) + 0.0722 * ch(c[3])
    end
    local function ratio() local a, b = lum(fg) + 0.05, lum(bg) + 0.05; return math.max(a, b) / math.min(a, b) end
    local function hex(c) return string.format("#%02X%02X%02X", c[1], c[2], c[3]) end
    local function paint(bb, x, y, w, h)
        K.rbox(bb, x, y, w, math.floor(h * 0.45), K.rgb(bg[1], bg[2], bg[3]), K.BLACK, 3, 24)
        K.drawText(bb, "The quick brown fox", 60, x, y + 20, w, 100, K.rgb(fg[1], fg[2], fg[3]), true)
        K.drawText(bb, "Normal body text for reading on screen", 30, x, y + 130, w, 60, K.rgb(fg[1], fg[2], fg[3]))
        K.drawText(bb, "small print 18px", 18, x, y + 200, w, 40, K.rgb(fg[1], fg[2], fg[3]))
        local r = ratio()
        local yy = y + math.floor(h * 0.45) + 30
        K.drawText(bb, string.format("%.2f : 1", r), 80, x, yy, w, 110, K.BLACK, true)
        local checks = { { "AA normal text (4.5)", r >= 4.5 }, { "AA large text (3.0)", r >= 3 }, { "AAA normal text (7.0)", r >= 7 }, { "AAA large text (4.5)", r >= 4.5 } }
        for i, c in ipairs(checks) do
            local cy = yy + 120 + (i - 1) * 56
            K.rbox(bb, x + 60, cy, w - 120, 48, c[2] and K.C.lgreen or K.C.lred, false, 0, 12)
            K.drawText(bb, (c[2] and "✓ PASS  " or "✕ FAIL  ") .. c[1], 28, x + 60, cy, w - 120, 48, K.BLACK, true)
        end
        K.drawText(bb, "Text " .. hex(fg) .. "   Background " .. hex(bg), 24, x, y + h - 40, w, 36, K.DARK)
    end
    local function set(which)
        K.input((which == "fg" and "Text" or "Background") .. " colour (#RRGGBB)", "", function(t)
            local r, g, b = t:match("#?(%x%x)(%x%x)(%x%x)")
            if r then local c = { tonumber(r, 16), tonumber(g, 16), tonumber(b, 16) }; if which == "fg" then fg = c else bg = c end st:saveSetting("fg", fg); st:saveSetting("bg", bg); st:flush(); G.redraw(true) end
        end, hex(which == "fg" and fg or bg))
    end
    G = K.game{ title = "Contrast Checker", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Text colour", callback = function() set("fg") end }, { text = "Background", callback = function() set("bg") end },
          { text = "Swap", callback = function() fg, bg = bg, fg; G.redraw(true) end },
          { text = "Random", callback = function() fg = { math.random(0, 255), math.random(0, 255), math.random(0, 255) }; bg = { math.random(0, 255), math.random(0, 255), math.random(0, 255) }; G.redraw(true) end } } } }
    G.set("WCAG 2 contrast ratio"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_contrast", is_doc_only = false }

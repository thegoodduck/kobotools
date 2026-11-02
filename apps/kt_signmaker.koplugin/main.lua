-- Sign Maker: Huge colourful text signs and banners for the screen
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.signmaker = function(on_close)
    local K = require("ktkit")
    local st = K.settings("signmaker")
    local text = st:readSetting("text", "HELLO!")
    local theme = st:readSetting("theme", 1)
    local THEMES = { { K.C.red, K.WHITE }, { K.C.yellow, K.BLACK }, { K.C.navy, K.C.yellow }, { K.C.green, K.WHITE }, { K.WHITE, K.C.purple }, { K.BLACK, K.C.orange }, { K.C.pink, K.WHITE } }
    local G
    local function paint(bb, x, y, w, h)
        local th = THEMES[theme]
        K.fill(bb, x, y, w, h, th[1])
        K.border(bb, x + 20, y + 20, w - 40, h - 40, 10, th[2])
        local words = {} for wd in text:gmatch("%S+") do words[#words + 1] = wd end
        -- find the largest font where wrapped lines fit
        local size = 400
        local lines
        while size > 30 do
            lines = {}
            local line = ""
            for _, wd in ipairs(words) do
                local try = line == "" and wd or (line .. " " .. wd)
                if K.textWidth(try, size, true) > w - 100 and line ~= "" then lines[#lines + 1] = line; line = wd else line = try end
            end
            lines[#lines + 1] = line
            local fits = #lines * size * 1.25 < h - 100
            for _, l in ipairs(lines) do if K.textWidth(l, size, true) > w - 100 then fits = false end end
            if fits then break end
            size = math.floor(size * 0.88)
        end
        local lh = math.floor(size * 1.25)
        local top = y + math.floor((h - lh * #lines) / 2)
        for i, l in ipairs(lines) do K.drawText(bb, l, size, x, top + (i - 1) * lh, w, lh, th[2], true) end
    end
    G = K.game{ title = "Sign Maker", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Edit text", callback = function() K.input("Sign text", "", function(t) text = t ~= "" and t or text; st:saveSetting("text", text); st:flush(); G.redraw(true) end, text) end },
          { text = "Colours", callback = function() theme = theme % #THEMES + 1; st:saveSetting("theme", theme); st:flush(); G.redraw(true) end },
          { text = "Presets", callback = function() K.choose("Preset", { "DO NOT DISTURB", "BACK IN 5 MIN", "WELCOME", "HAPPY BIRTHDAY!", "QUIET PLEASE", "OPEN", "CLOSED" }, function(_, t) text = t; st:saveSetting("text", text); st:flush(); G.redraw(true) end) end } } } }
    G.set("Big sign — e-ink keeps it shown with no power"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_signmaker", is_doc_only = false }

-- Font Gallery: Preview every font on the device with your own sample text
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fontshow = function(on_close)
    local K = require("ktkit")
    local Font = require("ui/font")
    local ok, FontList = pcall(require, "fontlist")
    local fonts = {}
    if ok and FontList and FontList.getFontList then
        for _, f in ipairs(FontList:getFontList()) do if f:lower():find("%.[ot]tf$") then fonts[#fonts + 1] = f end end
    end
    table.sort(fonts, function(a, b) return a:match("[^/]+$"):lower() < b:match("[^/]+$"):lower() end)
    local st = K.settings("fontshow")
    local sample = st:readSetting("sample", "The quick brown fox jumps over the lazy dog 0123456789")
    local page = 0
    local G
    local PER = 6
    local function paint(bb, x, y, w, h)
        if #fonts == 0 then K.drawText(bb, "No fonts found", 40, x, y, w, h, K.GRAY) return end
        local rh = math.floor(h / PER)
        for i = 1, PER do
            local f = fonts[page * PER + i]
            if not f then break end
            local yy = y + (i - 1) * rh
            K.fill(bb, x, yy + rh - 4, w, 2, K.LIGHT)
            K.drawTextL(bb, f:match("[^/]+$"), 22, x + 8, yy + 6, K.SEQ[(i - 1) % #K.SEQ + 1], true)
            local okf, face = pcall(function() return Font:getFace(f, K.fs(40)) end)
            if okf and face then
                local tw = K.ColorText:new{ text = sample, face = face, max_width = w - 16, fgcolor = K.BLACK }
                tw:paintTo(bb, x + 8, yy + 44)
                tw:free()
            end
        end
    end
    local pages = math.max(1, math.ceil(#fonts / PER))
    G = K.game{ title = "Font Gallery", color = K.C.navy, paint = paint, on_close = on_close,
        on_swipe = function(d) if d == "west" then page = (page + 1) % pages elseif d == "east" then page = (page - 1) % pages end G.set("Page " .. (page + 1) .. " / " .. pages .. "  ·  " .. #fonts .. " fonts"); G.redraw(true) end,
        rows = { { { text = "◀", callback = function() page = (page - 1) % pages; G.set("Page " .. (page + 1) .. " / " .. pages); G.redraw(true) end },
            { text = "Sample text", callback = function() K.input("Sample text", "", function(t) sample = t; st:saveSetting("sample", t); st:flush(); G.redraw(true) end, sample) end },
            { text = "▶", callback = function() page = (page + 1) % pages; G.set("Page " .. (page + 1) .. " / " .. pages); G.redraw(true) end } } } }
    G.set("Page 1 / " .. pages .. "  ·  " .. #fonts .. " fonts"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fontshow", is_doc_only = false }

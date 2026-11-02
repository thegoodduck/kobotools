-- Text Art: Turn words into big block-letter banners and boxed text you can read off the screen
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.textart = function(on_close)
    local K = require("ktkit")
    local FONT = {
        A = { " ### ", "#   #", "#####", "#   #", "#   #" }, B = { "#### ", "#   #", "#### ", "#   #", "#### " }, C = { " ####", "#    ", "#    ", "#    ", " ####" },
        D = { "#### ", "#   #", "#   #", "#   #", "#### " }, E = { "#####", "#    ", "#### ", "#    ", "#####" }, F = { "#####", "#    ", "#### ", "#    ", "#    " },
        G = { " ####", "#    ", "#  ##", "#   #", " ####" }, H = { "#   #", "#   #", "#####", "#   #", "#   #" }, I = { "#####", "  #  ", "  #  ", "  #  ", "#####" },
        J = { "#####", "   # ", "   # ", "#  # ", " ##  " }, K = { "#   #", "#  # ", "###  ", "#  # ", "#   #" }, L = { "#    ", "#    ", "#    ", "#    ", "#####" },
        M = { "#   #", "## ##", "# # #", "#   #", "#   #" }, N = { "#   #", "##  #", "# # #", "#  ##", "#   #" }, O = { " ### ", "#   #", "#   #", "#   #", " ### " },
        P = { "#### ", "#   #", "#### ", "#    ", "#    " }, Q = { " ### ", "#   #", "# # #", "#  # ", " ## #" }, R = { "#### ", "#   #", "#### ", "#  # ", "#   #" },
        S = { " ####", "#    ", " ### ", "    #", "#### " }, T = { "#####", "  #  ", "  #  ", "  #  ", "  #  " }, U = { "#   #", "#   #", "#   #", "#   #", " ### " },
        V = { "#   #", "#   #", "#   #", " # # ", "  #  " }, W = { "#   #", "#   #", "# # #", "## ##", "#   #" }, X = { "#   #", " # # ", "  #  ", " # # ", "#   #" },
        Y = { "#   #", " # # ", "  #  ", "  #  ", "  #  " }, Z = { "#####", "   # ", "  #  ", " #   ", "#####" }, [" "] = { "  ", "  ", "  ", "  ", "  " },
        ["!"] = { "#", "#", "#", " ", "#" }, ["?"] = { "### ", "   #", " ## ", "    ", " #  " }, ["0"] = { " ### ", "#  ##", "# # #", "##  #", " ### " }, ["1"] = { " # ", "## ", " # ", " # ", "###" },
        ["2"] = { "### ", "   #", " ## ", "#   ", "####" }, ["3"] = { "### ", "   #", " ## ", "   #", "### " }, ["4"] = { "#  #", "#  #", "####", "   #", "   #" }, ["5"] = { "####", "#   ", "### ", "   #", "### " },
        ["6"] = { " ## ", "#   ", "### ", "#  #", " ## " }, ["7"] = { "####", "   #", "  # ", " #  ", " #  " }, ["8"] = { " ## ", "#  #", " ## ", "#  #", " ## " }, ["9"] = { " ## ", "#  #", " ###", "   #", " ## " },
    }
    local st = K.settings("textart")
    local text = st:readSetting("text", "HELLO")
    local style = 1
    local G
    local function paint(bb, x, y, w, h)
        local t = text:upper():sub(1, 12)
        local cols = 0
        for ch in t:gmatch(".") do local g = FONT[ch] or FONT["?"]; cols = cols + #g[1] + 1 end
        local words = {}
        local px = math.floor(math.min((w - 20) / math.max(1, cols), 70))
        local rows_needed = 5
        if px < 16 then px = 16 end
        local cx = x + math.floor((w - cols * px) / 2)
        local cy = y + math.floor((h - rows_needed * px) / 2)
        local k = 0
        for ch in t:gmatch(".") do
            k = k + 1
            local g = FONT[ch] or FONT["?"]
            local col = style == 1 and K.SEQ[(k - 1) % #K.SEQ + 1] or (style == 2 and K.BLACK or K.C.blue)
            for r = 1, 5 do for c = 1, #g[r] do
                if g[r]:sub(c, c) == "#" then
                    if style == 3 then K.circle(bb, cx + (c - 1) * px + px / 2, cy + (r - 1) * px + px / 2, px * 0.45, col)
                    else K.fill(bb, cx + (c - 1) * px + 1, cy + (r - 1) * px + 1, px - 2, px - 2, col) end
                end
            end end
            cx = cx + (#g[1] + 1) * px
        end
    end
    local function asText()
        local t = text:upper():sub(1, 12)
        local out = {}
        for r = 1, 5 do local line = "" for ch in t:gmatch(".") do line = line .. (FONT[ch] or FONT["?"])[r] .. " " end out[r] = line end
        return table.concat(out, "\n")
    end
    G = K.game{ title = "Text Art", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Edit text", callback = function() K.input("Text (up to 12 letters)", "", function(t) text = t; st:saveSetting("text", t); st:flush(); G.redraw(true) end, text) end },
          { text = "Style", callback = function() style = style % 3 + 1; G.redraw(true) end },
          { text = "As ASCII", callback = function() K.viewer("ASCII banner", asText(), { mono = true, font_size = 16 }) end } } } }
    G.set("Block-letter banner"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_textart", is_doc_only = false }

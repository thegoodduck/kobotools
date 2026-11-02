-- Braille: Translate text to Grade-1 Braille, drawn as big dots
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.braille = function(on_close)
    local K = require("ktkit")
    local map = { a = "1", b = "12", c = "14", d = "145", e = "15", f = "124", g = "1245", h = "125", i = "24", j = "245", k = "13", l = "123", m = "134",
        n = "1345", o = "135", p = "1234", q = "12345", r = "1235", s = "234", t = "2345", u = "136", v = "1236", w = "2456", x = "1346", y = "13456", z = "1356",
        ["."] = "256", [","] = "2", ["?"] = "236", ["!"] = "235", ["'"] = "3", ["-"] = "36" }
    local num = { ["1"] = "a", ["2"] = "b", ["3"] = "c", ["4"] = "d", ["5"] = "e", ["6"] = "f", ["7"] = "g", ["8"] = "h", ["9"] = "i", ["0"] = "j" }
    local st = K.settings("braille")
    local text = st:readSetting("text", "hello kobo")
    local G
    local function cells()
        local out = {}
        local innum = false
        for c in text:lower():gmatch(".") do
            if num[c] then
                if not innum then out[#out + 1] = { "3456", "#" }; innum = true end
                out[#out + 1] = { map[num[c]], c }
            else
                innum = false
                if c == " " then out[#out + 1] = { "", " " } elseif map[c] then out[#out + 1] = { map[c], c } end
            end
        end
        return out
    end
    local function paint(bb, x, y, w, h)
        local cs = cells()
        local cw = math.floor(w / 8)
        local ch = math.floor(cw * 1.5)
        local r = math.floor(cw / 7)
        for i, cell in ipairs(cs) do
            local col, row = (i - 1) % 8, math.floor((i - 1) / 8)
            local cx, cy = x + col * cw, y + row * (ch + 40)
            if cy + ch + 40 > y + h then break end
            K.drawText(bb, cell[2], 26, cx, cy + ch, cw, 36, K.C.blue, true)
            for d = 1, 6 do
                local dx = (d <= 3) and 0 or 1
                local dy = (d - 1) % 3
                local px, py = cx + math.floor(cw * (0.33 + dx * 0.34)), cy + math.floor(ch * (0.2 + dy * 0.3))
                if cell[1]:find(tostring(d)) then K.circle(bb, px, py, r, K.BLACK) else K.circle(bb, px, py, r, K.LIGHT, 2) end
            end
        end
    end
    G = K.game{ title = "Braille", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Type text…", callback = function() K.input("Text", "", function(t) text = t; st:saveSetting("text", t); st:flush(); G.set(text); G.redraw() end, text) end },
          { text = "Alphabet", callback = function() text = "abcdefghijklmnopqrstuvwxyz"; G.set(text); G.redraw() end } } } }
    G.set(text); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_braille", is_doc_only = false }

-- Acrostic Poems: Write an acrostic poem: each line starts with a letter of your word, shown in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.acrostic = function(on_close)
    local K = require("ktkit")
    local st = K.settings("acrostic")
    local word = st:readSetting("word", "KOBO")
    local lines = st:readSetting("lines") or {}
    local G
    local function save() st:saveSetting("word", word); st:saveSetting("lines", lines); st:flush() end
    local function paint(bb, x, y, w, h)
        local n = #word
        local lh = math.min(150, math.floor(h / math.max(1, n)))
        for i = 1, n do
            local yy = y + (i - 1) * lh
            local ch = word:sub(i, i):upper()
            K.rbox(bb, x, yy + 6, lh - 12, lh - 12, K.SEQ[(i - 1) % #K.SEQ + 1], false, 0, 14)
            K.drawText(bb, ch, math.floor(lh * 0.55), x, yy + 6, lh - 12, lh - 12, K.WHITE, true)
            local text = lines[i] or "(tap to write)"
            K.drawWrapped(bb, text, 34, x + lh + 10, yy + math.floor(lh / 2) - 22, w - lh - 20, lines[i] and K.BLACK or K.GRAY, false, 1.2)
        end
    end
    local function tap(tx, ty)
        local n = #word
        local lh = math.min(150, math.floor(G.bh / math.max(1, n)))
        local i = math.floor(ty / lh) + 1
        if i > n then return end
        local ch = word:sub(i, i):upper()
        K.input("Line starting with " .. ch, "", function(t)
            if t ~= "" and t:sub(1, 1):upper() ~= ch then t = ch .. t end
            lines[i] = t ~= "" and t or nil; save(); G.redraw()
        end, lines[i] or ch)
    end
    G = K.game{ title = "Acrostic Poems", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New word", callback = function() K.input("Acrostic word", "e.g. AUTUMN", function(t) t = t:gsub("[^%a]", ""); if t ~= "" then word = t:sub(1, 10); lines = {}; save(); G.redraw(true) end end, word) end },
          { text = "Read", callback = function() local t = {} for i = 1, #word do t[i] = lines[i] or "" end K.viewer(word:upper(), table.concat(t, "\n"), { font_size = 34 }) end },
          { text = "Clear", callback = function() lines = {}; save(); G.redraw(true) end } } } }
    G.set("Tap a line to write it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_acrostic", is_doc_only = false }

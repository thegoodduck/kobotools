-- Adding Machine: Calculator with a paper tape: running totals you can review, edit and save
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.addingmachine = function(on_close)
    local K = require("ktkit")
    local st = K.settings("addingmachine")
    local tape = st:readSetting("tape") or {}
    local entry = ""
    local G
    local function total() local s = 0 for _, t in ipairs(tape) do s = s + t end return s end
    local function save() st:saveSetting("tape", tape); st:flush() end
    local function push(sign)
        local v = tonumber(entry)
        if v then tape[#tape + 1] = sign * v; entry = ""; save() end
        G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local tw = math.floor(w * 0.5)
        K.fill(bb, x + w - tw, y, tw, h, K.C.lyellow)
        local rows = math.floor((h - 120) / 40)
        local start = math.max(1, #tape - rows + 1)
        for i = start, #tape do
            local v = tape[i]
            local s = K.fmt(math.abs(v), 2) .. (v < 0 and " −" or " +")
            K.drawTextL(bb, s, 28, x + w - 20 - K.textWidth(s, 28), y + 10 + (i - start) * 40, v < 0 and K.C.red or K.BLACK)
        end
        K.fill(bb, x + w - tw, y + h - 100, tw, 3, K.BLACK)
        local ts = K.fmt(total(), 2) .. " ="
        K.drawTextL(bb, ts, 40, x + w - 20 - K.textWidth(ts, 40, true), y + h - 85, K.C.navy, true)
        K.rbox(bb, x, y, w - tw - 20, 120, K.WHITE, K.C.blue, 3, 14)
        K.drawText(bb, entry == "" and "0" or entry, 60, x, y, w - tw - 20, 120, K.BLACK, true)
        K.drawWrapped(bb, string.format("%d entries\naverage %s", #tape, #tape > 0 and K.fmt(total() / #tape, 2) or "—"), 26, x + 10, y + 150, w - tw - 40, K.DARK)
    end
    local function key(k) return { text = k, callback = function() entry = entry .. k; G.redraw() end } end
    G = K.game{ title = "Adding Machine", color = K.C.blue, paint = paint, on_close = on_close, btn_px = 36, rows = {
        { key("7"), key("8"), key("9"), { text = "+", bg = K.C.lgreen, callback = function() push(1) end } },
        { key("4"), key("5"), key("6"), { text = "−", bg = K.C.lred, callback = function() push(-1) end } },
        { key("1"), key("2"), key("3"), { text = "⌫", callback = function() entry = entry:sub(1, -2); G.redraw() end } },
        { key("0"), key("."), { text = "Undo", callback = function() table.remove(tape); save(); G.redraw() end }, { text = "New tape", callback = function() K.confirm("Clear the tape?", function() tape = {}; save(); G.redraw(true) end) end } } } }
    G.set("Type an amount, then + or −"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_addingmachine", is_doc_only = false }

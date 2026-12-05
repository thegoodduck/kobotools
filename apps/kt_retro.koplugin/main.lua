-- Retro Board: Team or personal retrospective: start, stop and continue notes on a colourful three-column board
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.retro = function(on_close)
    local K = require("ktkit")
    local st = K.settings("retro")
    local cols = st:readSetting("cols") or { {}, {}, {} }
    local NAMES = { "Start", "Stop", "Continue" }
    local CC = { K.C.green, K.C.red, K.C.blue }
    local LC = { K.C.lgreen, K.C.lred, K.C.lblue }
    local G
    local function save() st:saveSetting("cols", cols); st:flush() end
    local boxes
    local function paint(bb, x, y, w, h)
        boxes = {}
        local cw = math.floor((w - 40) / 3)
        for c = 1, 3 do
            local cx = x + 10 + (c - 1) * (cw + 10)
            K.rrect(bb, cx, y + 6, cw, 60, CC[c], 14)
            K.drawText(bb, NAMES[c] .. " (" .. #cols[c] .. ")", 26, cx, y + 6, cw, 60, K.WHITE, true)
            local yy = y + 76
            for i, note in ipairs(cols[c]) do
                local nh = 120
                if yy + nh > y + h then K.drawText(bb, "…", 30, cx, yy, cw, 40, K.DARK) break end
                K.rbox(bb, cx + 4, yy, cw - 8, nh - 8, LC[c], CC[c], 2, 10)
                K.drawWrapped(bb, note.t, 20, cx + 14, yy + 10, cw - 28, K.BLACK)
                if (note.v or 0) > 0 then K.drawTextL(bb, string.rep("●", math.min(6, note.v)), 16, cx + 14, yy + nh - 34, CC[c]) end
                boxes[#boxes + 1] = { cx - x, yy - y, cw, nh, c, i } -- board-relative, like taps
                yy = yy + nh
            end
        end
    end
    local function tap(tx, ty)
        for _, b in ipairs(boxes or {}) do
            if tx >= b[1] and tx < b[1] + b[3] and ty >= b[2] and ty < b[2] + b[4] then
                local note = cols[b[5]][b[6]]
                K.choose(note.t:sub(1, 50), { "Vote +1", "Edit", "Delete" }, function(j)
                    if j == 1 then note.v = (note.v or 0) + 1; table.sort(cols[b[5]], function(p, q) return (p.v or 0) > (q.v or 0) end)
                    elseif j == 2 then K.input("Edit note", "", function(t) if t ~= "" then note.t = t; save(); G.redraw() end end, note.t) return
                    else table.remove(cols[b[5]], b[6]) end
                    save(); G.redraw()
                end)
                return
            end
        end
    end
    local function add(c) K.input("Add to " .. NAMES[c], "", function(t) if t ~= "" then table.insert(cols[c], { t = t, v = 0 }); save(); G.redraw() end end) end
    G = K.game{ title = "Retro Board", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "+ Start", callback = function() add(1) end }, { text = "+ Stop", callback = function() add(2) end }, { text = "+ Continue", callback = function() add(3) end },
          { text = "New retro", callback = function() K.confirm("Clear the board for a new retro?", function() cols = { {}, {}, {} }; save(); G.redraw(true) end, "Clear") end } } } }
    G.set("Tap a note to vote, edit or delete"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_retro", is_doc_only = false }

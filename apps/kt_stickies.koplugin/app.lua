-- Sticky Notes: A colourful board of sticky notes: add, recolour, reorder
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("stickies")
    local notes = st:readSetting("notes") or { { t = "Welcome! Tap a note to edit it.", c = 1 }, { t = "Tap ＋ New to add another; ◀ ▶ turn pages.", c = 2 } }
    local COLS = { K.C.lyellow, K.C.lpink, K.C.lblue, K.C.lgreen, K.C.lorange, K.C.lpurple }
    local page = 0
    local PER = 6
    local G
    local function save() st:saveSetting("notes", notes); st:flush() end
    local function paint(bb, x, y, w, h)
        -- deleting the last note of the last page must not leave an empty page behind
        local last = math.max(0, math.ceil(#notes / PER) - 1)
        if page > last then page = last end
        local nw, nh = math.floor(w / 2), math.floor(h / 3)
        for k = 1, PER do
            local i = page * PER + k
            local n = notes[i]
            if not n then break end
            local nx, ny = x + ((k - 1) % 2) * nw, y + math.floor((k - 1) / 2) * nh
            K.fill(bb, nx + 18, ny + 18, nw - 24, nh - 24, K.LIGHT)
            K.fill(bb, nx + 10, ny + 10, nw - 24, nh - 24, COLS[n.c] or COLS[1])
            K.fill(bb, nx + 10, ny + 10, nw - 24, 22, K.SEQ[n.c] or K.C.yellow)
            K.drawWrapped(bb, n.t, 30, nx + 26, ny + 46, nw - 56, K.BLACK, false, 1.25)
        end
        if #notes == 0 then K.empty(bb, x, y, w, h, "✎", "No notes", "Tap ＋ New to stick a note here.") end
    end
    local function tap(tx, ty)
        local nw, nh = math.floor(G.bw / 2), math.floor(G.bh / 3)
        local k = math.floor(ty / nh) * 2 + math.floor(tx / nw) + 1
        local i = page * PER + k
        local n = notes[i]
        if not n then return end
        K.choose("Note", { "Edit text", "Change colour", "Move to front", "Delete" }, function(a)
            if a == 1 then K.input("Note", "", function(t) n.t = t; save(); G.redraw() end, n.t, false, true)
            elseif a == 2 then n.c = n.c % #COLS + 1
            elseif a == 3 then table.remove(notes, i); table.insert(notes, 1, n)
            else table.remove(notes, i) end
            page = math.min(page, math.max(0, math.ceil(#notes / PER) - 1))
            save(); G.redraw()
            G.set(#notes .. " notes · page " .. (page + 1) .. " / " .. math.max(1, math.ceil(#notes / PER)))
        end)
    end
    local function pages() return math.max(1, math.ceil(#notes / PER)) end
    G = K.game{ title = "Sticky Notes", color = K.C.yellow, paint = paint, tap = tap, on_close = on_close,
        on_swipe = function(d) if d == "west" then page = (page + 1) % pages() elseif d == "east" then page = (page - 1) % pages() end G.set("Page " .. (page + 1) .. " / " .. pages()); G.redraw(true) end,
        rows = { { { text = "＋ New", bg = K.C.lyellow, callback = function() K.input("New note", "", function(t) if t ~= "" then table.insert(notes, 1, { t = t, c = math.random(#COLS) }); page = 0; save(); G.redraw() end end, "", false, true) end },
            { text = "◀", callback = function() page = (page - 1) % pages(); G.set("Page " .. (page + 1) .. " / " .. pages()); G.redraw(true) end },
            { text = "▶", callback = function() page = (page + 1) % pages(); G.set("Page " .. (page + 1) .. " / " .. pages()); G.redraw(true) end } } } }
    G.set(#notes .. " notes · tap one to edit"); G.show()
end

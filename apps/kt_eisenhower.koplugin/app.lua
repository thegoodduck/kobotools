-- Priority Matrix: Eisenhower matrix: sort tasks into urgent/important colour quadrants

-- ENGINE START
-- first n characters of a UTF-8 string, with … when cut. Tasks were cut at 26 bytes, which split
-- accented letters (é, ü, Cyrillic) in half and drew a broken glyph, and gave no sign of the cut.
local function clip(s, n)
    s = tostring(s or "")
    local out, count = {}, 0
    for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        count = count + 1
        if count > n then return table.concat(out) .. "…" end
        out[#out + 1] = ch
    end
    return s
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local st = K.settings("eisenhower")
    local tasks = st:readSetting("tasks") or {}
    local Q = { { "Do now", "urgent + important", K.C.lred, K.C.red }, { "Schedule", "important, not urgent", K.C.lblue, K.C.blue },
        { "Delegate", "urgent, not important", K.C.lyellow, K.C.orange }, { "Drop", "neither", K.GRAY_E, K.DARK } }
    local G
    local function save() st:saveSetting("tasks", tasks); st:flush() end
    local function inQ(q) local t = {} for i, x in ipairs(tasks) do if x.q == q then t[#t + 1] = i end end return t end
    local function paint(bb, x, y, w, h)
        local qw, qh = math.floor(w / 2), math.floor(h / 2)
        for q = 1, 4 do
            local qx, qy = x + ((q - 1) % 2) * qw, y + math.floor((q - 1) / 2) * qh
            K.rbox(bb, qx + 4, qy + 4, qw - 8, qh - 8, Q[q][3], Q[q][4], 4, 16)
            K.drawText(bb, Q[q][1], 34, qx, qy + 8, qw, 44, Q[q][4], true)
            K.drawText(bb, Q[q][2], 20, qx, qy + 48, qw, 28, K.DARK)
            local list = inQ(q)
            for k, i in ipairs(list) do
                local ty = qy + 80 + (k - 1) * 46
                if ty + 46 > qy + qh - 8 then K.drawTextL(bb, "+" .. (#list - k + 1) .. " more", 22, qx + 20, ty, K.DARK) break end
                K.drawTextL(bb, (tasks[i].done and "☑ " or "☐ ") .. clip(tasks[i].t, 25), 26, qx + 20, ty, K.BLACK)
            end
        end
    end
    local function tap(tx, ty)
        local qw, qh = math.floor(G.bw / 2), math.floor(G.bh / 2)
        local q = math.floor(ty / qh) * 2 + math.floor(tx / qw) + 1
        local list = inQ(q)
        local names = { "＋ Add task here" }
        for _, i in ipairs(list) do names[#names + 1] = (tasks[i].done and "☑ " or "☐ ") .. tasks[i].t end
        K.choose(Q[q][1], names, function(k)
            if k == 1 then K.input("New task (" .. Q[q][1] .. ")", "", function(t) if t ~= "" then tasks[#tasks + 1] = { t = t, q = q }; save(); G.redraw() end end)
            else
                local i = list[k - 1]
                K.choose(tasks[i].t, { "Toggle done", "Move to Do now", "Move to Schedule", "Move to Delegate", "Move to Drop", "Delete" }, function(a)
                    if a == 1 then tasks[i].done = not tasks[i].done elseif a <= 5 then tasks[i].q = a - 1 else table.remove(tasks, i) end
                    save(); G.redraw()
                end)
            end
        end)
    end
    G = K.game{ title = "Priority Matrix", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Clear done", callback = function() local k = {} for _, t in ipairs(tasks) do if not t.done then k[#k + 1] = t end end tasks = k; save(); G.redraw(true) end } } } }
    G.set("Tap a quadrant to add or manage tasks"); G.show()
end

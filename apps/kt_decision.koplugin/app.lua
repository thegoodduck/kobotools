-- Decision Matrix: Score options against weighted criteria to choose objectively
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local st = K.settings("decision")
    local d = st:readSetting("d") or { options = { "Option A", "Option B" }, criteria = { { name = "Cost", w = 3 }, { name = "Quality", w = 2 } }, scores = {} }
    local m
    local function save() st:saveSetting("d", d); st:flush() end
    local build
    local function total(o)
        local s, mx = 0, 0
        for c, cr in ipairs(d.criteria) do s = s + (d.scores[o .. "_" .. c] or 0) * cr.w; mx = mx + 10 * cr.w end
        return s, mx
    end
    build = function()
        local items = {}
        local ranking = {}
        for o = 1, #d.options do ranking[#ranking + 1] = o end
        table.sort(ranking, function(a, b) return total(a) > total(b) end)
        for rank, o in ipairs(ranking) do
            local s, mx = total(o)
            items[#items + 1] = { text = (rank == 1 and "★ " or "   ") .. d.options[o], mandatory = string.format("%d / %d  (%d%%)", s, mx, mx > 0 and s / mx * 100 or 0), callback = function()
                local names = {}
                for c, cr in ipairs(d.criteria) do names[c] = cr.name .. " (w" .. cr.w .. "): " .. (d.scores[o .. "_" .. c] or 0) .. "/10" end
                names[#names + 1] = "Rename option"; names[#names + 1] = "Delete option"
                K.choose("Score " .. d.options[o], names, function(c)
                    if c <= #d.criteria then
                        K.input(d.criteria[c].name .. " score 0–10", "", function(t) local n, bad = typed(t, "Score 0–10"); if bad then return end d.scores[o .. "_" .. c] = K.clamp(n or 0, 0, 10); save(); build() end, tostring(d.scores[o .. "_" .. c] or 0), true)
                    elseif c == #d.criteria + 1 then K.input("Option name", "", function(t) d.options[o] = t; save(); build() end, d.options[o])
                    else table.remove(d.options, o); d.scores = {}; save(); build() end
                end)
            end }
        end
        items[#items + 1] = { text = "＋ Add option", callback = function() K.input("Option", "", function(t) if t ~= "" then d.options[#d.options + 1] = t; save(); build() end end) end }
        items[#items + 1] = { text = "Criteria: " .. (function() local t = {} for _, c in ipairs(d.criteria) do t[#t + 1] = c.name .. "×" .. c.w end return table.concat(t, ", ") end)(), callback = function()
            local names = {} for i, c in ipairs(d.criteria) do names[i] = c.name .. " (weight " .. c.w .. ")" end
            names[#names + 1] = "＋ Add criterion"
            K.choose("Criteria", names, function(i)
                local c = d.criteria[i]
                K.form(c and "Edit criterion" or "New criterion", { { "Name (empty = delete)", c and c.name or "" }, { "Weight 1–5", c and c.w or 3, num = true } }, function(v)
                    local w, bad = typed(v[2], "Weight 1–5", true); if bad then return end
                    if v[1] == "" then if c then table.remove(d.criteria, i); d.scores = {} end
                    elseif c then c.name = v[1]; c.w = K.clamp(w or 3, 1, 5)
                    else d.criteria[#d.criteria + 1] = { name = v[1], w = K.clamp(w or 3, 1, 5) } end
                    save(); build()
                end)
            end) end }
        items[#items + 1] = { text = "Start a new decision", callback = function() K.confirm("Clear all options and scores?", function() d = { options = {}, criteria = { { name = "Importance", w = 3 } }, scores = {} }; save(); build() end) end }
        if m then K.refill(m, "Decision Matrix", items) else m = K.menu{ title = "Decision Matrix", items = items, on_close = on_close } end
    end
    build()
end

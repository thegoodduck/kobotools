-- Decision Matrix: Score options against weighted criteria to choose objectively
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.decision = function(on_close)
    local K = require("ktkit")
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
                        K.input(d.criteria[c].name .. " score 0–10", "", function(t) d.scores[o .. "_" .. c] = K.clamp(tonumber(t) or 0, 0, 10); save(); build() end, tostring(d.scores[o .. "_" .. c] or 0), true)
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
                    if v[1] == "" then if c then table.remove(d.criteria, i); d.scores = {} end
                    elseif c then c.name = v[1]; c.w = K.clamp(tonumber(v[2]) or 3, 1, 5)
                    else d.criteria[#d.criteria + 1] = { name = v[1], w = K.clamp(tonumber(v[2]) or 3, 1, 5) } end
                    save(); build()
                end)
            end) end }
        items[#items + 1] = { text = "Start a new decision", callback = function() K.confirm("Clear all options and scores?", function() d = { options = {}, criteria = { { name = "Importance", w = 3 } }, scores = {} }; save(); build() end) end }
        if m then K.refill(m, "Decision Matrix", items) else m = K.menu{ title = "Decision Matrix", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_decision", is_doc_only = false }

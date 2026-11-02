-- Row Counter: Knitting and crochet row/stitch counters with pattern repeats
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rowcounter = function(on_close)
    local K = require("ktkit")
    local st = K.settings("rowcounter")
    local projects = st:readSetting("projects") or { { name = "Scarf", rows = 0, repeat_ = 8, stitches = 0, target = 120 } }
    local cur = st:readSetting("cur", 1)
    if not projects[cur] then cur = 1 end
    local G
    local function save() st:saveSetting("projects", projects); st:saveSetting("cur", cur); st:flush() end
    local function P() return projects[cur] end
    local function paint(bb, x, y, w, h)
        local p = P()
        K.drawText(bb, p.name, 44, x, y, w, 70, K.C.pink, true)
        K.rbox(bb, x + 40, y + 90, w - 80, math.floor(h * 0.42), K.C.lpink, K.C.pink, 5, 40)
        K.drawText(bb, tostring(p.rows), 220, x + 40, y + 90, w - 80, math.floor(h * 0.42) - 60, K.BLACK, true)
        K.drawText(bb, "rows", 36, x + 40, y + 90 + math.floor(h * 0.42) - 80, w - 80, 60, K.DARK)
        local ry = y + 120 + math.floor(h * 0.42)
        if (p.repeat_ or 0) > 0 then
            local inRep = p.rows % p.repeat_
            K.drawText(bb, string.format("Pattern row %d of %d  ·  repeat #%d", inRep + 1, p.repeat_, math.floor(p.rows / p.repeat_) + 1), 32, x, ry, w, 50, K.C.purple, true)
            local bw = math.floor((w - 80) / p.repeat_)
            for i = 0, p.repeat_ - 1 do K.box(bb, x + 40 + i * bw, ry + 60, bw - 6, 40, i <= inRep and K.C.purple or K.GRAY_E, K.BLACK, 1) end
        end
        if (p.target or 0) > 0 then
            K.drawText(bb, string.format("Goal %d rows · %d%%", p.target, math.floor(p.rows / p.target * 100)), 30, x, ry + 120, w, 50, K.C.green, true)
            K.fill(bb, x + 40, ry + 175, w - 80, 24, K.GRAY_E)
            K.fill(bb, x + 40, ry + 175, math.floor((w - 80) * math.min(1, p.rows / p.target)), 24, K.C.green)
        end
        K.drawText(bb, "Stitch counter: " .. (p.stitches or 0), 34, x, ry + 220, w, 50, K.BLACK, true)
    end
    G = K.game{ title = "Row Counter", color = K.C.pink, paint = paint, on_close = on_close,
        tap = function() local p = P(); p.rows = p.rows + 1; save(); G.redraw() end,
        rows = {
            { { text = "Row −", callback = function() local p = P(); p.rows = math.max(0, p.rows - 1); save(); G.redraw() end },
              { text = "Row +", bg = K.C.lpink, callback = function() local p = P(); p.rows = p.rows + 1; save(); G.redraw() end },
              { text = "St −", callback = function() local p = P(); p.stitches = math.max(0, (p.stitches or 0) - 1); save(); G.redraw() end },
              { text = "St +", callback = function() local p = P(); p.stitches = (p.stitches or 0) + 1; save(); G.redraw() end } },
            { { text = "Projects", callback = function()
                local n = {} for i, p in ipairs(projects) do n[i] = p.name .. " (" .. p.rows .. " rows)" end
                n[#n + 1] = "＋ New project"
                K.choose("Project", n, function(i)
                    if i > #projects then K.form("New project", { { "Name", "" }, { "Pattern repeat (rows, 0 = none)", 0, num = true }, { "Goal rows (0 = none)", 0, num = true } }, function(v)
                        projects[#projects + 1] = { name = v[1] ~= "" and v[1] or "Project", rows = 0, stitches = 0, repeat_ = tonumber(v[2]) or 0, target = tonumber(v[3]) or 0 }
                        cur = #projects; save(); G.redraw(true) end)
                    else cur = i; save(); G.redraw(true) end
                end) end },
              { text = "Settings", callback = function() local p = P(); K.form(p.name, { { "Name", p.name }, { "Pattern repeat", p.repeat_ or 0, num = true }, { "Goal rows", p.target or 0, num = true } }, function(v)
                p.name, p.repeat_, p.target = v[1], tonumber(v[2]) or 0, tonumber(v[3]) or 0; save(); G.redraw(true) end) end },
              { text = "Reset", callback = function() K.confirm("Reset counters for " .. P().name .. "?", function() P().rows = 0; P().stitches = 0; save(); G.redraw(true) end) end } } } }
    G.set("Tap anywhere on the counter to add a row"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rowcounter", is_doc_only = false }

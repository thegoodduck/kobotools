-- Timetable: School/class timetable: 5 days x 8 periods with colour subjects
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.timetable = function(on_close)
    local K = require("ktkit")
    local st = K.settings("timetable")
    local tt = st:readSetting("tt") or {}
    local subjects = st:readSetting("subjects") or {}
    local DAYS = { "Mon", "Tue", "Wed", "Thu", "Fri" }
    local P = 8
    local G
    local function colorFor(name)
        if not subjects[name] then local n = 0 for _ in pairs(subjects) do n = n + 1 end subjects[name] = n % #K.LSEQ + 1 end
        return K.LSEQ[subjects[name]]
    end
    local function paint(bb, x, y, w, h)
        local lw = 70
        local cw = math.floor((w - lw) / 5)
        local rh = math.floor((h - 50) / P)
        local today = tonumber(os.date("%w"))
        for d = 1, 5 do
            K.fill(bb, x + lw + (d - 1) * cw + 2, y, cw - 4, 46, d == today and K.C.red or K.C.navy)
            K.drawText(bb, DAYS[d], 28, x + lw + (d - 1) * cw, y, cw, 46, K.WHITE, true)
        end
        for p = 1, P do
            local yy = y + 50 + (p - 1) * rh
            K.drawText(bb, tostring(p), 30, x, yy, lw, rh, K.DARK, true)
            for d = 1, 5 do
                local e = tt[d .. "_" .. p]
                local cx = x + lw + (d - 1) * cw
                K.rbox(bb, cx + 3, yy + 3, cw - 6, rh - 6, e and colorFor(e.s) or K.WHITE, K.GRAY, 2, 8)
                if e then
                    K.drawText(bb, e.s, 26, cx, yy + 4, cw, math.floor(rh * 0.55), K.BLACK, true)
                    if e.room and e.room ~= "" then K.drawText(bb, e.room, 20, cx, yy + math.floor(rh * 0.5), cw, math.floor(rh * 0.45), K.DARK) end
                end
            end
        end
    end
    local function tap(tx, ty)
        local lw = 70
        local cw = math.floor((G.bw - lw) / 5)
        local rh = math.floor((G.bh - 50) / P)
        local d, p = math.floor((tx - lw) / cw) + 1, math.floor((ty - 50) / rh) + 1
        if d < 1 or d > 5 or p < 1 or p > P then return end
        local e = tt[d .. "_" .. p] or {}
        K.form(DAYS[d] .. " period " .. p, { { "Subject (empty = free)", e.s or "" }, { "Room / teacher", e.room or "" } }, function(v)
            if v[1] == "" then tt[d .. "_" .. p] = nil else tt[d .. "_" .. p] = { s = v[1], room = v[2] }; colorFor(v[1]) end
            st:saveSetting("tt", tt); st:saveSetting("subjects", subjects); st:flush(); G.redraw()
        end)
    end
    G = K.game{ title = "Timetable", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {} }
    G.set("Tap a period to set subject and room"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_timetable", is_doc_only = false }

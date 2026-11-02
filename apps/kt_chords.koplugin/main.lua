-- Guitar Chords: Guitar chord diagrams for major, minor and 7th chords in every common key
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chords = function(on_close)
    local K = require("ktkit")
    local CH = {
        C = "x32010", D = "xx0232", E = "022100", F = "133211", G = "320003", A = "x02220", B = "x24442",
        Cm = "x35543", Dm = "xx0231", Em = "022000", Fm = "133111", Gm = "355333", Am = "x02210", Bm = "x24432",
        C7 = "x32310", D7 = "xx0212", E7 = "020100", F7 = "131211", G7 = "320001", A7 = "x02020", B7 = "x21202",
        Cmaj7 = "x32000", Dmaj7 = "xx0222", Emaj7 = "021100", Fmaj7 = "xx3210", Gmaj7 = "320002", Amaj7 = "x02120", Bmaj7 = "x24342",
        Am7 = "x02010", Dm7 = "xx0211", Em7 = "020000", Dsus4 = "xx0233", Asus4 = "x02230", Asus2 = "x02200", Dsus2 = "xx0230", Cadd9 = "x32030",
    }
    local order = { "C", "D", "E", "F", "G", "A", "B", "Cm", "Dm", "Em", "Fm", "Gm", "Am", "Bm", "C7", "D7", "E7", "F7", "G7", "A7", "B7",
        "Cmaj7", "Dmaj7", "Emaj7", "Fmaj7", "Gmaj7", "Amaj7", "Bmaj7", "Am7", "Dm7", "Em7", "Dsus2", "Dsus4", "Asus2", "Asus4", "Cadd9" }
    local page = 0
    local G
    local function diagram(bb, x, y, w, h, name)
        local frets = CH[name]
        local nums = {} for ch in frets:gmatch(".") do nums[#nums + 1] = ch end
        local maxf = 0 for _, n in ipairs(nums) do if tonumber(n) then maxf = math.max(maxf, tonumber(n)) end end
        local base = maxf > 4 and (math.huge) or 1
        if maxf > 4 then for _, n in ipairs(nums) do local v = tonumber(n); if v and v > 0 then base = math.min(base, v) end end end
        K.drawText(bb, name, 40, x, y, w, 50, K.C.navy, true)
        local gx, gy = x + math.floor(w * 0.15), y + 90
        local gw, gh = math.floor(w * 0.7), h - 130
        local sx, sy = gw / 5, gh / 4
        for s = 0, 5 do K.fill(bb, gx + math.floor(s * sx), gy, 3, gh, K.BLACK) end
        for f = 0, 4 do K.fill(bb, gx, gy + math.floor(f * sy), gw + 3, f == 0 and base == 1 and 8 or 2, K.BLACK) end
        if base > 1 then K.drawTextL(bb, base .. "fr", 22, x + 2, gy + 6, K.DARK) end
        for s = 1, 6 do
            local v = nums[s]
            local cx = gx + math.floor((s - 1) * sx)
            if v == "x" then K.drawText(bb, "✕", 24, cx - 15, gy - 40, 30, 34, K.C.red, true)
            elseif v == "0" then K.ring(bb, cx + 1, gy - 22, 11, K.BLACK, 3)
            else
                local f = tonumber(v) - base + 1
                K.circle(bb, cx + 1, gy + math.floor((f - 0.5) * sy), math.floor(math.min(sx, sy) * 0.3), K.SEQ[(f - 1) % 4 + 1])
            end
        end
    end
    local function paint(bb, x, y, w, h)
        local cw, chh = math.floor(w / 3), math.floor(h / 2)
        for i = 1, 6 do
            local name = order[page * 6 + i]
            if name then diagram(bb, x + ((i - 1) % 3) * cw, y + math.floor((i - 1) / 3) * chh, cw, chh - 10, name) end
        end
    end
    local pages = math.ceil(#order / 6)
    G = K.game{ title = "Guitar Chords", color = K.C.brown, paint = paint, on_close = on_close,
        on_swipe = function(d) if d == "west" then page = (page + 1) % pages elseif d == "east" then page = (page - 1) % pages end G.set("Page " .. (page + 1) .. "/" .. pages); G.redraw(true) end,
        rows = { { { text = "◀", callback = function() page = (page - 1) % pages; G.set("Page " .. (page + 1) .. "/" .. pages); G.redraw(true) end },
            { text = "Major", callback = function() page = 0; G.redraw(true) end }, { text = "Minor", callback = function() page = 1; G.redraw(true) end },
            { text = "7th", callback = function() page = 2; G.redraw(true) end }, { text = "▶", callback = function() page = (page + 1) % pages; G.set("Page " .. (page + 1) .. "/" .. pages); G.redraw(true) end } } } }
    G.set("Standard tuning E A D G B E · ✕ = don't play · ○ = open"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chords", is_doc_only = false }

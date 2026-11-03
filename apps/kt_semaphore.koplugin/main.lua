-- Flag Semaphore: See any word spelled in flag semaphore: drawn signaller with red and yellow flags for each letter
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.semaphore = function(on_close)
    local K = require("ktkit")
    local st = K.settings("semaphore")
    local word = st:readSetting("word", "HELLO")
    -- arm positions as clock directions in 45° steps (0 = down, 1 = down-left … going clockwise as seen by the viewer)
    local POS = {
        A = { 0, 1 }, B = { 0, 2 }, C = { 0, 3 }, D = { 0, 4 }, E = { 5, 0 }, F = { 6, 0 }, G = { 7, 0 },
        H = { 1, 2 }, I = { 1, 3 }, J = { 4, 6 }, K = { 4, 1 }, L = { 5, 1 }, M = { 6, 1 }, N = { 7, 1 },
        O = { 2, 3 }, P = { 2, 4 }, Q = { 2, 5 }, R = { 2, 6 }, S = { 2, 7 }, T = { 3, 4 }, U = { 3, 5 },
        V = { 4, 7 }, W = { 5, 6 }, X = { 5, 7 }, Y = { 3, 6 }, Z = { 7, 6 },
    }
    local page = 1
    local G
    local function figure(bb, cx, cy, s, letter)
        local p = POS[letter]
        K.circle(bb, cx, cy - s * 0.55, s * 0.14, K.rgb(0xF0, 0xC8, 0xA0))
        K.rrect(bb, cx - s * 0.13, cy - s * 0.4, s * 0.26, s * 0.55, K.C.navy, 8)
        K.line(bb, cx - s * 0.06, cy + s * 0.15, cx - s * 0.12, cy + s * 0.6, 8, K.DARK)
        K.line(bb, cx + s * 0.06, cy + s * 0.15, cx + s * 0.12, cy + s * 0.6, 8, K.DARK)
        if not p then K.drawText(bb, letter, math.floor(s * 0.3), cx - s / 2, cy - s, s, s * 0.3, K.GRAY) return end
        local sx, sy = cx, cy - s * 0.32
        for k = 1, 2 do
            local a = math.rad(-90 - p[k] * 45)  -- 0 = straight down, rotating towards the viewer's left
            local ex, ey = sx + math.cos(a) * s * 0.55 * -1, sy - math.sin(a) * s * 0.55
            ex = sx + math.sin(math.rad(p[k] * 45)) * -s * 0.55
            ey = sy + math.cos(math.rad(p[k] * 45)) * s * 0.55
            K.line(bb, sx, sy, ex, ey, 8, K.rgb(0xF0, 0xC8, 0xA0))
            local fx, fy = sx + (ex - sx) * 1.35, sy + (ey - sy) * 1.35
            local q = s * 0.16
            K.poly(bb, { ex, ey, fx, fy, fx + (fy - ey) * 0.0 + q, fy, ex + q, ey }, K.C.red)
            K.poly(bb, { ex, ey, fx, fy, ex + q, ey }, K.C.yellow)
        end
        K.drawText(bb, letter, math.floor(s * 0.3), cx - s / 2, cy + s * 0.62, s, s * 0.3, K.C.navy, true)
    end
    local function paint(bb, x, y, w, h)
        local letters = {}
        for ch in word:upper():gmatch("%a") do letters[#letters + 1] = ch end
        local per = 6
        local pages = math.max(1, math.ceil(#letters / per))
        page = math.min(page, pages)
        local cw, ch = w / 3, (h - 60) / 2
        for k = 1, per do
            local l = letters[(page - 1) * per + k]
            if not l then break end
            local cx, cy = x + ((k - 1) % 3 + 0.5) * cw, y + (math.floor((k - 1) / 3) + 0.55) * ch
            figure(bb, cx, cy, math.min(cw, ch) * 0.75, l)
        end
        K.drawText(bb, word:upper() .. (pages > 1 and ("  (" .. page .. "/" .. pages .. ")") or ""), 28, x, y + h - 50, w, 40, K.DARK, true)
    end
    G = K.game{ title = "Flag Semaphore", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Word…", callback = function() K.input("Word or phrase to signal", "", function(t) if t ~= "" then word = t; page = 1; st:saveSetting("word", t); st:flush(); G.redraw(true) end end, word) end },
          { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end },
          { text = "Alphabet", callback = function() word = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"; page = 1; G.redraw(true) end } } } }
    G.set("Shown as you would see the signaller facing you"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_semaphore", is_doc_only = false }

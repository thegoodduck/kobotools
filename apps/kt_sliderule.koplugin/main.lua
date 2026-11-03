-- Slide Rule: A working slide rule with C, D, CI, A, B and K scales: multiply, divide, squares and cubes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sliderule = function(on_close)
    local K = require("ktkit")
    local st = K.settings("sliderule")
    local off = st:readSetting("off", 0.301)
    local cur = st:readSetting("cur", 0.5)
    local G
    local SC = {
        { "A", 2, false, "x²" }, { "B", 2, true, "x²" }, { "CI", -1, true, "1/x" }, { "C", 1, true, "x" }, { "D", 1, false, "x" }, { "K", 3, false, "x³" },
    }
    local function geom(w, h)
        local L = w - 140
        return L, 100, math.floor((h - 160) / #SC)
    end
    local function save() st:saveSetting("off", off); st:saveSetting("cur", cur); st:flush() end
    -- draw a log scale of `decades` decades into length L, shifted by `shift` (fraction of L)
    local function drawScale(bb, x0, y0, L, sh, decades, shift, inverse, col)
        for dec = -1, decades do
            for _, v in ipairs({ 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5, 6, 7, 8, 9, 1.1, 1.2, 1.3, 1.4, 1.6, 1.7, 1.8, 1.9 }) do
                local pos = (dec + math.log10(v)) / decades
                if inverse then pos = 1 - pos end
                pos = pos + shift
                if pos >= -0.001 and pos <= 1.001 then
                    local px = x0 + pos * L
                    local major = v == 1 or v == math.floor(v)
                    local half = v == 1.5 or v == 2.5 or v == 3.5 or v == 4.5
                    local th = major and sh * 0.5 or (half and sh * 0.32 or sh * 0.2)
                    K.fill(bb, px - (major and 1 or 0), y0, major and 3 or 1, th, col)
                    if major and (decades == 1 or v == 1 or v <= 5 and decades == 2) then
                        local lbl = (v == 1) and (dec >= decades and "10" or (dec <= -1 and "1" or (dec == 0 and "1" or "1"))) or tostring(math.floor(v))
                        if v == 1 and dec == 1 and decades > 1 then lbl = "10" end
                        if v == 1 and dec == 2 and decades > 2 then lbl = "100" end
                        if v == 1 and dec >= decades then lbl = decades == 1 and "10" or (decades == 2 and "100" or "1000") end
                        K.drawText(bb, lbl, decades == 3 and 16 or 20, px - 24, y0 + th, 48, 24, col, v == 1)
                    end
                end
            end
        end
    end
    local function readAt(pos, decades, inverse, shift)
        local p = pos - shift
        if inverse then p = 1 - p end
        return 10 ^ (p * decades)
    end
    local function paint(bb, x, y, w, h)
        local L, x0, sh = geom(w, h)
        x0 = x + x0
        K.fill(bb, x, y, w, h, K.rgb(0xEE, 0xEE, 0xE4))
        local slideTop, slideBot
        for i, s in ipairs(SC) do
            local sy = y + 20 + (i - 1) * sh
            local body = s[3] and K.rgb(0xFF, 0xF6, 0xD8) or K.rgb(0xFF, 0xFF, 0xFF)
            K.fill(bb, x + 10, sy, w - 20, sh - 4, body)
            if s[3] then slideTop = slideTop or sy; slideBot = sy + sh - 4 end
            local col = s[1] == "CI" and K.C.red or (s[3] and K.C.navy or K.BLACK)
            K.drawTextL(bb, s[1], 28, x + 20, sy + sh / 2 - 18, col, true)
            K.drawTextL(bb, s[4], 20, x + w - 70, sy + sh / 2 - 14, K.DARK)
            local dec = math.abs(s[2])
            drawScale(bb, x0, sy + 4, L, sh - 12, dec, s[3] and off or 0, s[2] < 0, col)
        end
        if slideTop then K.border(bb, x + 10, slideTop - 2, w - 20, slideBot - slideTop + 4, 3, K.C.navy) end
        -- cursor
        local cx = x0 + cur * L
        K.fill(bb, cx - 40, y + 10, 80, #SC * sh + 20, K.rgb(0xD8, 0xEC, 0xFF))
        K.fill(bb, cx - 1, y + 10, 3, #SC * sh + 20, K.C.red)
        for i, s in ipairs(SC) do
            local sy = y + 20 + (i - 1) * sh
            local v = readAt(cur, math.abs(s[2]), s[2] < 0, s[3] and off or 0)
            while v >= 10 ^ math.abs(s[2]) - 1e-9 do v = v / 10 ^ math.abs(s[2]) end
            while v < 1 - 1e-9 do v = v * 10 ^ math.abs(s[2]) end
            K.drawTextL(bb, K.fmt(v, v < 10 and 3 or (v < 100 and 2 or 1)), 20, cx + 10, sy + sh - 30, K.C.red, true)
        end
        -- reading summary
        local d = readAt(cur, 1, false, 0)
        local c = readAt(cur, 1, false, off)
        while c < 1 do c = c * 10 end
        while c >= 10 do c = c / 10 end
        local c1 = 10 ^ off
        K.drawWrapped(bb, string.format("Cursor: D = %s, C = %s. The slide's C1 is over D = %s, so D ÷ C = %s and C × %s = D.", K.fmt(d, 3), K.fmt(c, 3), K.fmt(c1, 3), K.fmt(c1 <= 10 and c1 or c1 / 10, 3), K.fmt(c1, 3)), 22, x + 20, y + h - 120, w - 40, K.DARK)
    end
    local function move(d) off = off + d; if off > 1 then off = off - 1 elseif off < -1 then off = off + 1 end save(); G.redraw() end
    local function moveCur(d) cur = K.clamp(cur + d, 0, 1); save(); G.redraw() end
    G = K.game{ title = "Slide Rule", color = K.C.navy, paint = paint, on_close = on_close,
        tap = function(tx) local L, x0 = geom(G.bw, G.bh); cur = K.clamp((tx - x0) / L, 0, 1); save(); G.redraw() end, rows = {
        { { text = "Slide ◀◀", callback = function() move(-0.05) end }, { text = "◀", callback = function() move(-0.005) end }, { text = "▶", callback = function() move(0.005) end }, { text = "Slide ▶▶", callback = function() move(0.05) end } },
        { { text = "Multiply…", callback = function()
              K.form("Multiply a × b", { { "a (1–10)", "2", num = true }, { "b (1–10)", "3", num = true } }, function(v)
                  local a, b = tonumber(v[1]), tonumber(v[2])
                  if not a or not b or a <= 0 or b <= 0 then return end
                  local la, lb = math.log10(a) % 1, math.log10(b) % 1
                  off = la; if la + lb > 1 then off = la - 1 end
                  cur = K.clamp(off + lb, 0, 1)
                  save(); G.set(string.format("Slide C1 over D=%s, cursor on C=%s: read D under the cursor ≈ %s", K.fmt(a, 3), K.fmt(b, 3), K.fmt(a * b, 4))); G.redraw(true)
              end)
          end },
          { text = "Reset", callback = function() off, cur = 0, 0.5; save(); G.redraw(true) end },
          { text = "How to", callback = function() K.viewer("Slide Rule", "Tap anywhere to move the red cursor.\n\nMultiply 2 × 3: move the slide so C's 1 sits over 2 on D, put the cursor on 3 on C, and read 6 on D. (Multiply… does the setup for you.)\n\nDivide 6 ÷ 3: put 3 on C over 6 on D; read the answer on D under C's 1.\n\nSquares: D → A. Cubes: D → K. Reciprocals: C → CI.\n\nA slide rule only gives digits: you work out where the decimal point goes yourself.") end } } } }
    G.set("Tap to move the cursor; move the slide with the buttons"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sliderule", is_doc_only = false }

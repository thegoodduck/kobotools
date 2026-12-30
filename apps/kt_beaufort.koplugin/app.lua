-- Beaufort Scale: Wind force 0–12 explained: speeds in km/h, mph and knots, sea state and land signs, in colour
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
    local B = {
        { 0, "Calm", 0, 1, "Smoke rises vertically.", "Sea like a mirror." }, { 1, "Light air", 1, 5, "Smoke drifts; vanes still.", "Ripples without crests." },
        { 2, "Light breeze", 6, 11, "Wind felt on face; leaves rustle.", "Small wavelets." }, { 3, "Gentle breeze", 12, 19, "Leaves and twigs in motion; flags extend.", "Large wavelets, scattered whitecaps." },
        { 4, "Moderate breeze", 20, 28, "Dust and paper raised; small branches move.", "Small waves, frequent whitecaps." }, { 5, "Fresh breeze", 29, 38, "Small trees sway.", "Moderate waves, many whitecaps." },
        { 6, "Strong breeze", 39, 49, "Large branches move; umbrellas hard to use.", "Large waves, spray." }, { 7, "Near gale", 50, 61, "Whole trees move; walking is difficult.", "Sea heaps up, foam streaks." },
        { 8, "Gale", 62, 74, "Twigs break off trees.", "Moderately high waves, spindrift." }, { 9, "Strong gale", 75, 88, "Slight structural damage; roof tiles lift.", "High waves, dense foam." },
        { 10, "Storm", 89, 102, "Trees uprooted; considerable damage.", "Very high waves, sea white." }, { 11, "Violent storm", 103, 117, "Widespread damage.", "Exceptionally high waves." },
        { 12, "Hurricane force", 118, 999, "Devastation.", "Air filled with foam and spray." },
    }
    local sel = 5
    local G
    local function colOf(i) local t = i / 12; return K.rgb(math.floor(40 + 215 * t), math.floor(180 - 150 * t * t), math.floor(230 - 200 * t)) end
    local function paint(bb, x, y, w, h)
        local rh = math.floor((h - 300) / 13)
        for i, b in ipairs(B) do
            local ry = y + (i - 1) * rh
            local c = colOf(b[1])
            K.rrect(bb, x + 20, ry + 3, 80, rh - 6, c, 10)
            K.drawText(bb, tostring(b[1]), math.floor(rh * 0.55), x + 20, ry + 3, 80, rh - 6, K.WHITE, true)
            K.drawTextL(bb, b[2], 24, x + 116, ry + rh / 2 - 16, i == sel and c or K.BLACK, true)
            local sp = b[4] >= 999 and (b[3] .. "+ km/h") or (b[3] .. "–" .. b[4] .. " km/h")
            K.drawTextL(bb, sp, 22, x + w - 30 - K.textWidth(sp, 22), ry + rh / 2 - 14, K.DARK)
            if i == sel then K.border(bb, x + 14, ry, w - 28, rh, 4, c, 12) end
        end
        local b = B[sel]
        local ty = y + 13 * rh + 16
        local kmh = b[4] >= 999 and b[3] or (b[3] + b[4]) / 2
        K.drawText(bb, string.format("Force %d — %s", b[1], b[2]), 34, x, ty, w, 44, colOf(b[1]), true)
        K.drawText(bb, string.format("%s mph · %s knots · %s m/s", b[4] >= 999 and ("≥ " .. K.fmt(b[3] / 1.609, 0)) or (K.fmt(b[3] / 1.609, 0) .. "–" .. K.fmt(b[4] / 1.609, 0)), b[4] >= 999 and ("≥ " .. K.fmt(b[3] / 1.852, 0)) or (K.fmt(b[3] / 1.852, 0) .. "–" .. K.fmt(b[4] / 1.852, 0)), K.fmt(kmh / 3.6, 1)), 24, x, ty + 48, w, 32, K.DARK)
        K.drawWrapped(bb, "On land: " .. b[5], 24, x + 30, ty + 92, w - 60, K.BLACK)
        K.drawWrapped(bb, "At sea: " .. b[6], 24, x + 30, ty + 160, w - 60, K.C.blue)
    end
    G = K.game{ title = "Beaufort Scale", color = K.C.cyan, paint = paint, on_close = on_close, tap = function(tx, ty) local rh = math.floor((G.bh - 300) / 13); local i = math.floor(ty / rh) + 1; if B[i] then sel = i; G.redraw() end end, rows = {
        { { text = "Calmer", callback = function() sel = math.max(1, sel - 1); G.redraw() end }, { text = "Windier", callback = function() sel = math.min(13, sel + 1); G.redraw() end },
          { text = "From speed…", callback = function() K.input("Wind speed in km/h", "", function(t) local v = typed(t, "Wind speed in km/h"); if v then for i, b in ipairs(B) do if v >= b[3] and v <= b[4] + 0.99 then sel = i end end G.redraw() end end, "", true) end } } } }
    G.set("Tap a force for details"); G.show()
end

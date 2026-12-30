-- Type Scale: Preview a modular typographic scale (major third, golden ratio…) with real sizes in pt and px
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
    local st = K.settings("typescale")
    local s = st:readSetting("s") or { base = 16, ratio = 4 }
    local RATIOS = { { "Minor second", 1.067 }, { "Major second", 1.125 }, { "Minor third", 1.2 }, { "Major third", 1.25 }, { "Perfect fourth", 1.333 }, { "Augmented fourth", 1.414 }, { "Perfect fifth", 1.5 }, { "Golden ratio", 1.618 } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local r = RATIOS[s.ratio][2]
        local yy = y + 10
        local names = { "Display", "H1", "H2", "H3", "H4", "Body", "Small", "Tiny" }
        for i = 1, 8 do
            local step = 6 - i
            local px = s.base * r ^ step
            local scr = math.floor(px * 1.6)
            local col = K.SEQ[i]
            if yy + scr + 20 > y + h then break end
            K.drawTextL(bb, string.format("%s  %spx", names[i], K.fmt(px, 1)), 18, x + 20, yy, col, true)
            K.drawTextL(bb, "The quick brown fox", math.min(140, scr), x + 200, yy - 4, K.BLACK, i <= 3)
            yy = yy + math.max(40, math.min(150, scr) + 18)
        end
    end
    G = K.game{ title = "Type Scale", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "Ratio…", callback = function() local o = {} for i, v in ipairs(RATIOS) do o[i] = v[1] .. " (" .. v[2] .. ")" end K.choose("Scale ratio", o, function(i) s.ratio = i; save(); G.set(RATIOS[i][1]); G.redraw(true) end) end },
          { text = "Base size…", callback = function() K.input("Base (body) size in px", "", function(t) local v = typed(t, "Base (body) size in px"); if v and v >= 8 and v <= 40 then s.base = v; save(); G.redraw(true) end end, tostring(s.base), true) end },
          { text = "CSS", callback = function() local r = RATIOS[s.ratio][2] local t = {} for i = 5, -2, -1 do t[#t + 1] = string.format("step %+d: %.3frem  (%spx)", i, r ^ i * s.base / 16, K.fmt(s.base * r ^ i, 1)) end K.viewer("Scale values", table.concat(t, "\n"), { mono = true }) end } } } }
    G.set(RATIOS[s.ratio][1] .. " · each size is the one below × " .. RATIOS[s.ratio][2]); G.show()
end

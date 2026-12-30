-- Ball Sort: Sort coloured balls into tubes, 30 levels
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
    local seed = K.seed()
    local st = K.settings("ballsort")
    local level = st:readSetting("level", 1)
    local CAP = 4
    local tubes, sel, moves, hist, G
    local function setup()
        local nc = math.min(3 + math.floor((level - 1) / 3), 10)
        local balls = {}
        for c = 1, nc do for _ = 1, CAP do balls[#balls + 1] = c end end
        repeat
            K.shuffle(balls)
            tubes = {}
            for t = 1, nc do tubes[t] = {} for k = 1, CAP do tubes[t][k] = balls[(t - 1) * CAP + k] end end
            local solvedTube = false
            for t = 1, nc do local s = true for k = 2, CAP do if tubes[t][k] ~= tubes[t][1] then s = false end end if s then solvedTube = true end end
        until not solvedTube
        tubes[nc + 1], tubes[nc + 2] = {}, {}
        sel, moves, hist = nil, 0, {}
    end
    local function won()
        for _, t in ipairs(tubes) do
            if #t ~= 0 and #t ~= CAP then return false end
            for k = 2, #t do if t[k] ~= t[1] then return false end end
        end
        return true
    end
    local function status()
        if won() then G.set("Level " .. level .. " solved in " .. moves .. " moves! → Next") else G.set("Level " .. level .. "   Moves " .. moves) end
    end
    local function layout(w, h)
        local n = #tubes
        local perRow = n <= 7 and n or math.ceil(n / 2)
        local rows = math.ceil(n / perRow)
        local tw = math.floor(w / perRow)
        local th = math.floor(h / rows)
        return perRow, tw, th
    end
    local function paint(bb, x, y, w, h)
        local perRow, tw, th = layout(w, h)
        for i, t in ipairs(tubes) do
            local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
            local bw = math.min(math.floor(tw * 0.7), math.floor((th - 40) / CAP))
            local tx = x + col * tw + math.floor((tw - bw) / 2)
            local ty = y + row * th + 20
            local hgt = bw * CAP + 16
            K.rbox(bb, tx - 6, ty + (sel == i and 0 or 20), bw + 12, hgt, sel == i and K.C.lyellow or K.WHITE, sel == i and K.C.orange or K.BLACK, sel == i and 6 or 3, math.floor(bw / 3))
            for k, c in ipairs(t) do
                local cy = ty + (sel == i and 0 or 20) + hgt - 8 - k * bw + math.floor(bw / 2)
                K.circle(bb, tx + math.floor(bw / 2), cy, math.floor(bw / 2) - 3, K.BLACK)
                K.circle(bb, tx + math.floor(bw / 2), cy, math.floor(bw / 2) - 6, K.SEQ[c])
            end
        end
    end
    local function tap(tx, ty)
        if won() then return end
        local perRow, tw, th = layout(G.bw, G.bh)
        local i = math.floor(ty / th) * perRow + math.floor(tx / tw) + 1
        if not tubes[i] then return end
        if not sel then
            if #tubes[i] > 0 then sel = i end
        elseif sel == i then sel = nil
        else
            local a, b = tubes[sel], tubes[i]
            if #b < CAP and (#b == 0 or b[#b] == a[#a]) then
                local c = a[#a]
                local n = 0
                while #a > 0 and a[#a] == c and #b < CAP do b[#b + 1] = table.remove(a); n = n + 1 end
                hist[#hist + 1] = { sel, i, n }
                moves = moves + 1
                sel = nil
                if won() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
            else sel = #b > 0 and i or nil end
        end
        status(); G.redraw(won())
    end
    seed = K.seed(); setup()
    G = K.game{ keep = { app = "ballsort",
        get = function() if won() then return nil end return { t = tubes, m = moves, lv = level } end,
        set = function(t) if t.lv ~= level or type(t.t) ~= "table" or #t.t ~= #tubes then return false end for _, tb in ipairs(t.t) do if type(tb) ~= "table" then return false end end tubes, moves, sel, hist = t.t, tonumber(t.m) or 0, nil, {} end },
        title = "Ball Sort", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local hst = table.remove(hist)
            if hst then for _ = 1, hst[3] do tubes[hst[1]][#tubes[hst[1]] + 1] = table.remove(tubes[hst[2]]) end moves = moves + 1 end
            sel = nil; status(); G.redraw() end },
          { text = "Restart", callback = function() K.seed(seed); setup(); status(); G.redraw(true) end },
          { text = "Next ▶", callback = function() if won() then level = level + 1 end seed = K.seed(); setup(); status(); G.redraw(true) end },
          { text = "Level…", callback = function() K.input("Level (1–99)", "", function(t) level = K.clamp(typed(t, "Level", true) or level, 1, 99); st:saveSetting("level", level); st:flush(); seed = K.seed(); setup(); status(); G.redraw(true) end, tostring(level), true) end } } } }
    status(); G.show()
end

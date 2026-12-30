-- Baby Log: Track feeds, sleeps and nappies with times and daily totals
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("babylog")
    local log = st:readSetting("log") or {}
    local G
    local KINDS = { { "Feed", K.C.orange }, { "Sleep", K.C.blue }, { "Wet", K.C.cyan }, { "Dirty", K.C.brown } }
    -- repair a damaged log, keeping every entry that is still readable
    if type(log) ~= "table" then log = {} end
    for i = #log, 1, -1 do
        local e = log[i]
        if type(e) ~= "table" or type(e.t) ~= "number" or not KINDS[e.k] then table.remove(log, i) end
    end
    local function add(kind) table.insert(log, 1, { t = os.time(), k = kind }); while #log > 400 do table.remove(log) end st:saveSetting("log", log); st:flush(); G.redraw() end
    local function ago(t) local s = os.time() - t; if s < 3600 then return math.floor(s / 60) .. " min ago" end return string.format("%d h %02d min ago", math.floor(s / 3600), math.floor(s / 60) % 60) end
    local function paint(bb, x, y, w, h)
        local tw = math.floor(w / 4)
        local today = os.date("%Y-%m-%d")
        for i, kd in ipairs(KINDS) do
            local n, last = 0, nil
            for _, e in ipairs(log) do if e.k == i then if os.date("%Y-%m-%d", e.t) == today then n = n + 1 end last = last or e.t end end
            local tx = x + (i - 1) * tw
            K.rbox(bb, tx + 6, y, tw - 12, 200, kd[2], false, 0, 20)
            K.drawText(bb, kd[1], 30, tx + 6, y + 10, tw - 12, 44, K.WHITE, true)
            K.drawText(bb, tostring(n), 70, tx + 6, y + 54, tw - 12, 90, K.WHITE, true)
            K.drawText(bb, last and ago(last) or "—", 20, tx + 6, y + 150, tw - 12, 36, K.WHITE)
        end
        K.drawTextL(bb, "Recent", 28, x, y + 230, K.BLACK, true)
        for i = 1, math.min(#log, math.floor((h - 290) / 42)) do
            local e = log[i]
            K.circle(bb, x + 16, y + 290 + (i - 1) * 42, 10, KINDS[e.k][2])
            K.drawTextL(bb, os.date("%a %H:%M", e.t) .. "  " .. KINDS[e.k][1], 26, x + 40, y + 274 + (i - 1) * 42, K.BLACK)
        end
    end
    local row = {}
    for i, kd in ipairs(KINDS) do row[i] = { text = "+ " .. kd[1], callback = function() add(i) end } end
    G = K.game{ title = "Baby Log", color = K.C.pink, paint = paint, on_close = on_close, rows = { row,
        { { text = "Undo last", callback = function() table.remove(log, 1); st:saveSetting("log", log); st:flush(); G.redraw() end },
          { text = "Last 24 h", callback = function()
            local t = {} for _, e in ipairs(log) do if os.time() - e.t < 86400 then t[#t + 1] = os.date("%H:%M", e.t) .. "  " .. KINDS[e.k][1] end end
            K.viewer("Last 24 hours", #t > 0 and table.concat(t, "\n") or "Nothing logged", { mono = true }) end } } } }
    G.set("Tap + to log, times are recorded automatically"); G.show()
end

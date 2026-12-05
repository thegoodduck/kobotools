-- Mahjong Solitaire: Match free pairs of colour tiles to clear the stacked layout
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mahjong = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("mahjong")
    local wins = st:readSetting("wins", 0)
    local tiles, sel, hist, G
    -- layout positions on a half-tile grid: {col, row, layer}
    local LAYOUT = {}
    for r = 0, 6 do for c = 0, 10 do if not ((r == 0 or r == 6) and (c < 2 or c > 8)) then LAYOUT[#LAYOUT + 1] = { c * 2, r * 2, 0 } end end end
    for r = 1, 5 do for c = 2, 8 do LAYOUT[#LAYOUT + 1] = { c * 2, r * 2, 1 } end end
    for r = 2, 4 do for c = 4, 6 do LAYOUT[#LAYOUT + 1] = { c * 2, r * 2, 2 } end end
    LAYOUT[#LAYOUT + 1] = { 10, 6, 3 }
    if #LAYOUT % 2 == 1 then table.remove(LAYOUT, 1) end
    local SYMS = { "♠", "♥", "♦", "♣", "★", "●", "▲", "■", "◆", "✿", "☀", "☾", "♪", "✚", "⬟", "❖", "♞", "✈" }
    local function blocked(i)
        local t = tiles[i]
        for j, u in ipairs(tiles) do
            if j ~= i and u.alive and u.z == t.z + 1 and math.abs(u.x - t.x) < 2 and math.abs(u.y - t.y) < 2 then return true end
        end
        local left, right = false, false
        for j, u in ipairs(tiles) do
            if j ~= i and u.alive and u.z == t.z and math.abs(u.y - t.y) < 2 then
                if u.x == t.x - 2 then left = true end
                if u.x == t.x + 2 then right = true end
            end
        end
        return left and right
    end
    local function setup()
        -- build solvable deal: remove pairs of free positions from a full layout, assign symbols in that order
        for _ = 1, 50 do
            tiles = {}
            for i, p in ipairs(LAYOUT) do tiles[i] = { x = p[1], y = p[2], z = p[3], alive = true } end
            local order = {}
            local ok = true
            while true do
                local free = {}
                for i, t in ipairs(tiles) do if t.alive and not blocked(i) then free[#free + 1] = i end end
                local alive = 0 for _, t in ipairs(tiles) do if t.alive then alive = alive + 1 end end
                if alive == 0 then break end
                if #free < 2 then ok = false break end
                K.shuffle(free)
                tiles[free[1]].alive = false; tiles[free[2]].alive = false
                order[#order + 1] = { free[1], free[2] }
            end
            if ok then
                for k, pr in ipairs(order) do
                    local s = (k - 1) % #SYMS + 1
                    tiles[pr[1]].s = s; tiles[pr[2]].s = s
                end
                for _, t in ipairs(tiles) do t.alive = true end
                break
            end
        end
        sel, hist = nil, {}
    end
    local function remaining() local n = 0 for _, t in ipairs(tiles) do if t.alive then n = n + 1 end end return n end
    local function movesLeft()
        local cnt = {}
        for i, t in ipairs(tiles) do if t.alive and not blocked(i) then cnt[t.s] = (cnt[t.s] or 0) + 1 end end
        local n = 0 for _, c in pairs(cnt) do n = n + math.floor(c / 2) end
        return n
    end
    local function status()
        if remaining() == 0 then G.set("Cleared! Wins: " .. wins) else G.set(remaining() .. " tiles   " .. movesLeft() .. " moves available") end
    end
    local function geo(w, h)
        local tw = math.floor(w / 11.6)
        local th = math.floor(tw * 1.45)
        return tw, th, math.floor((w - 11 * tw) / 2), math.floor((h - 7 * th) / 2)
    end
    local function paint(bb, x, y, w, h)
        local tw, th, ox, oy = geo(w, h)
        local order = {}
        for i, t in ipairs(tiles) do if t.alive then order[#order + 1] = i end end
        table.sort(order, function(a, b) local A, B = tiles[a], tiles[b]; if A.z ~= B.z then return A.z < B.z end; if A.y ~= B.y then return A.y < B.y end; return A.x < B.x end)
        for _, i in ipairs(order) do
            local t = tiles[i]
            local tx, ty = x + ox + math.floor(t.x / 2 * tw) - t.z * 8, y + oy + math.floor(t.y / 2 * th) - t.z * 8
            local free = not blocked(i)
            K.fill(bb, tx + 6, ty + 6, tw, th, K.GRAY)
            K.rbox(bb, tx, ty, tw, th, sel == i and K.C.lyellow or (free and K.WHITE or K.GRAY_E), sel == i and K.C.orange or K.BLACK, sel == i and 5 or 2, 8)
            K.drawText(bb, SYMS[t.s], math.floor(tw * 0.62), tx, ty, tw, th, K.SEQ[(t.s - 1) % #K.SEQ + 1], true)
        end
    end
    local function tap(px, py)
        local tw, th, ox, oy = geo(G.bw, G.bh)
        local hit
        for i, t in ipairs(tiles) do
            if t.alive then
                local tx, ty = ox + math.floor(t.x / 2 * tw) - t.z * 8, oy + math.floor(t.y / 2 * th) - t.z * 8
                if px >= tx and px < tx + tw and py >= ty and py < ty + th then
                    if not hit or tiles[hit].z < t.z then hit = i end
                end
            end
        end
        if not hit or blocked(hit) then return end
        if sel and sel ~= hit and tiles[sel].s == tiles[hit].s then
            tiles[sel].alive = false; tiles[hit].alive = false
            hist[#hist + 1] = { sel, hit }
            sel = nil
            if remaining() == 0 then wins = wins + 1; st:saveSetting("wins", wins); st:flush() end
        else sel = (sel == hit) and nil or hit end
        status(); G.redraw(remaining() == 0)
    end
    setup()
    G = K.game{ title = "Mahjong Solitaire", color = K.C.teal, paint = paint, tap = tap, on_close = on_close,
        keep = { app = "mahjong",
            get = function()
                if remaining() == 0 then return nil end
                local s, a = {}, {}
                for i, t in ipairs(tiles) do s[i] = t.s; a[i] = t.alive and 1 or 0 end
                return { s = s, a = a, h = hist }
            end,
            set = function(t)
                if type(t.s) ~= "table" or type(t.a) ~= "table" or #t.s ~= #LAYOUT or #t.a ~= #LAYOUT then return false end
                local nt = {}
                for i, p in ipairs(LAYOUT) do
                    local s = tonumber(t.s[i])
                    if not s or not SYMS[s] then return false end
                    nt[i] = { x = p[1], y = p[2], z = p[3], s = s, alive = t.a[i] == 1 }
                end
                tiles, sel, hist = nt, nil, type(t.h) == "table" and t.h or {}
            end },
        rows = {
        { { text = "New", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Undo", callback = function() local hh = table.remove(hist); if hh then tiles[hh[1]].alive = true; tiles[hh[2]].alive = true end sel = nil; status(); G.redraw() end },
          { text = "Hint", callback = function()
            local free = {}
            for i, t in ipairs(tiles) do if t.alive and not blocked(i) then free[t.s] = free[t.s] or {}; table.insert(free[t.s], i) end end
            for _, l in pairs(free) do if #l >= 2 then sel = l[1]; G.set("Hint: match the highlighted tile"); G.redraw(); return end end
            G.set("No moves left — Undo, Shuffle or New"); G.redraw() end },
          { text = "Shuffle", callback = function()
            local syms = {} for _, t in ipairs(tiles) do if t.alive then syms[#syms + 1] = t.s end end
            K.shuffle(syms)
            local k = 0 for _, t in ipairs(tiles) do if t.alive then k = k + 1; t.s = syms[k] end end
            sel = nil; status(); G.redraw() end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mahjong", is_doc_only = false }

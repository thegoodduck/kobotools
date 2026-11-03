-- Tower Defence: Turn-based tower defence: place towers beside the path, start a wave and see who gets through. 10 waves
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.towers = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("towers")
    local best = st:readSetting("best", 0)
    local C, R = 9, 11
    local PATH = { { 1, 2 }, { 2, 2 }, { 3, 2 }, { 4, 2 }, { 5, 2 }, { 6, 2 }, { 7, 2 }, { 7, 3 }, { 7, 4 }, { 7, 5 }, { 6, 5 }, { 5, 5 }, { 4, 5 }, { 3, 5 }, { 2, 5 }, { 2, 6 }, { 2, 7 }, { 2, 8 }, { 3, 8 }, { 4, 8 }, { 5, 8 }, { 6, 8 }, { 7, 8 }, { 8, 8 }, { 8, 9 }, { 8, 10 }, { 8, 11 } }
    local onPath = {}
    for i, p in ipairs(PATH) do onPath[p[1] * 100 + p[2]] = i end
    local TYPES = { { "Arrow", 20, 2.2, 3, K.C.green }, { "Cannon", 45, 1.6, 8, K.C.red }, { "Frost", 35, 1.8, 1, K.C.cyan } }
    local towers, gold, lives, wave, kind, msg, G, over, lastEnemies
    local function newGame() towers, gold, lives, wave, kind, over, lastEnemies = {}, 80, 10, 0, 1, false, nil; msg = "Place towers next to the path, then Start wave." end
    local function runWave()
        wave = wave + 1
        local n = 5 + wave * 2
        local hp = 10 + wave * 8
        local enemies = {}
        for i = 1, n do enemies[i] = { pos = -i * 1.5, hp = hp, slow = 0 } end
        local kills, leaks = 0, 0
        for _ = 1, 400 do
            local alive = 0
            for _, e in ipairs(enemies) do
                if e.hp > 0 and e.pos < #PATH + 1 then
                    e.pos = e.pos + (e.slow > 0 and 0.5 or 1)
                    if e.slow > 0 then e.slow = e.slow - 1 end
                    if e.pos >= #PATH + 1 then leaks = leaks + 1 else alive = alive + 1 end
                end
            end
            for _, t in ipairs(towers) do
                local ty = TYPES[t.k]
                t.cool = (t.cool or 0) - 1
                if t.cool <= 0 then
                    for _, e in ipairs(enemies) do
                        if e.hp > 0 and e.pos >= 1 and e.pos < #PATH + 1 then
                            local p = PATH[math.floor(e.pos)]
                            if math.sqrt((p[1] - t.c) ^ 2 + (p[2] - t.r) ^ 2) <= ty[3] then
                                e.hp = e.hp - ty[4] * (1 + (t.lvl - 1) * 0.6)
                                if t.k == 3 then e.slow = 3 end
                                if e.hp <= 0 then kills = kills + 1; gold = gold + 3 end
                                t.cool = t.k == 2 and 2 or 1
                                break
                            end
                        end
                    end
                end
            end
            if alive == 0 and enemies[n].pos > 0 then break end
        end
        lives = lives - leaks
        gold = gold + 15 + wave * 2
        lastEnemies = enemies
        if lives <= 0 then over = true; msg = "The base fell on wave " .. wave .. "."; if wave - 1 > best then best = wave - 1; st:saveSetting("best", best); st:flush() end
        elseif wave >= 10 then over = true; msg = "All 10 waves held! ★ " .. lives .. " lives left."; best = 10; st:saveSetting("best", 10); st:flush()
        else msg = string.format("Wave %d: %d defeated, %d got through. +%d gold.", wave, kills, leaks, 15 + wave * 2) end
    end
    local function status() G.set(string.format("Wave %d/10 · ♥ %d · gold %d · placing %s (%d) · best %d", wave, lives, gold, TYPES[kind][1], TYPES[kind][2], best)) end
    local function geom(w, h) local cell = math.floor(math.min(w / C, (h - 90) / R)); return cell, math.floor((w - cell * C) / 2), 0 end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        ox, oy = x + ox, y + oy
        for r = 1, R do for c = 1, C do
            local px, py = ox + (c - 1) * cell, oy + (r - 1) * cell
            K.fill(bb, px, py, cell, cell, onPath[c * 100 + r] and K.rgb(0xD8, 0xC0, 0x90) or K.rgb(0x88, 0xC0, 0x70))
            K.border(bb, px, py, cell, cell, 1, K.rgb(0x70, 0xA0, 0x60))
        end end
        local s, e = PATH[1], PATH[#PATH]
        K.drawText(bb, "IN", 20, ox + (s[1] - 1) * cell, oy + (s[2] - 1) * cell, cell, cell, K.DARK, true)
        K.rrect(bb, ox + (e[1] - 1) * cell + 6, oy + (e[2] - 1) * cell + 6, cell - 12, cell - 12, K.C.navy, 8)
        K.drawText(bb, "♥", 30, ox + (e[1] - 1) * cell, oy + (e[2] - 1) * cell, cell, cell, K.WHITE, true)
        for _, t in ipairs(towers) do
            local ty = TYPES[t.k]
            local cx, cy = ox + (t.c - 0.5) * cell, oy + (t.r - 0.5) * cell
            local rr = cell * ty[3]; if cy - rr >= y and cy + rr <= y + h and cx - rr >= x and cx + rr <= x + w then K.circle(bb, cx, cy, rr, K.rgb(0x9C, 0xD0, 0x84), 1) end
            K.rrect(bb, cx - cell * 0.35, cy - cell * 0.35, cell * 0.7, cell * 0.7, ty[5], 8)
            K.drawText(bb, tostring(t.lvl), math.floor(cell * 0.4), cx - cell / 2, cy - cell / 2, cell, cell, K.WHITE, true)
        end
        if lastEnemies then
            for _, en in ipairs(lastEnemies) do
                if en.hp > 0 and en.pos >= 1 and en.pos < #PATH + 1 then local p = PATH[math.floor(en.pos)]; K.circle(bb, ox + (p[1] - 0.5) * cell, oy + (p[2] - 0.5) * cell, cell * 0.2, K.C.purple) end
            end
        end
        K.drawWrapped(bb, msg, 22, x + 20, y + h - 80, w - 40, K.BLACK)
    end
    local function tap(tx, ty)
        if over then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if c < 1 or c > C or r < 1 or r > R or onPath[c * 100 + r] then return end
        for _, t in ipairs(towers) do
            if t.c == c and t.r == r then
                local cost = TYPES[t.k][2] * t.lvl
                if t.lvl < 3 and gold >= cost then gold = gold - cost; t.lvl = t.lvl + 1; msg = "Upgraded " .. TYPES[t.k][1] .. " to level " .. t.lvl .. "." else msg = t.lvl >= 3 and "Already max level." or ("Upgrade costs " .. cost .. ".") end
                status(); G.redraw() return
            end
        end
        if gold < TYPES[kind][2] then msg = "Not enough gold." status(); G.redraw() return end
        gold = gold - TYPES[kind][2]
        towers[#towers + 1] = { c = c, r = r, k = kind, lvl = 1 }
        msg = TYPES[kind][1] .. " tower built. Tap a tower to upgrade it."
        status(); G.redraw()
    end
    newGame()
    G = K.game{ title = "Tower Defence", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Tower ▶", callback = function() kind = kind % #TYPES + 1; status() end },
          { text = "Start wave", callback = function() if not over then runWave(); status(); G.redraw(over) end end },
          { text = "New game", callback = function() newGame(); status(); G.redraw(true) end },
          { text = "Help", callback = function() K.viewer("Tower Defence", "Enemies walk the sand path from IN to your base (♥). Build towers on the grass beside it; each fires at enemies in range (the faint circle).\n\n• Arrow (20): fast, light damage\n• Cannon (45): slow, heavy damage\n• Frost (35): little damage but slows enemies\n\nTap a tower to upgrade it (up to level 3). Press Start wave to play the whole wave at once and read the result. Survive 10 waves; every leak costs a life.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_towers", is_doc_only = false }

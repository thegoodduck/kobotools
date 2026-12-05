-- Dungeon Crawl: Turn-based roguelike: explore 10 colour dungeon levels, fight, loot
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dungeon = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("dungeon")
    local best = st:readSetting("best", 0)
    local W, H = 13, 15
    local map, seen, mons, items, p, depth, log, G
    local function cellAt(x, y) return map[y] and map[y][x] end
    local function gen()
        map, seen, mons, items = {}, {}, {}, {}
        for y = 1, H do map[y] = {} seen[y] = {} for x = 1, W do map[y][x] = "#" end end
        local rooms = {}
        for _ = 1, 30 do
            local rw, rh = math.random(3, 5), math.random(3, 5)
            local rx, ry = math.random(2, W - rw), math.random(2, H - rh)
            local ok = true
            for _, r in ipairs(rooms) do if rx <= r.x + r.w and rx + rw >= r.x and ry <= r.y + r.h and ry + rh >= r.y then ok = false end end
            if ok then
                rooms[#rooms + 1] = { x = rx, y = ry, w = rw, h = rh }
                for y = ry, ry + rh - 1 do for x = rx, rx + rw - 1 do map[y][x] = "." end end
            end
            if #rooms >= 6 then break end
        end
        for i = 2, #rooms do
            local a, b = rooms[i - 1], rooms[i]
            local x1, y1 = a.x + math.floor(a.w / 2), a.y + math.floor(a.h / 2)
            local x2, y2 = b.x + math.floor(b.w / 2), b.y + math.floor(b.h / 2)
            for x = math.min(x1, x2), math.max(x1, x2) do map[y1][x] = "." end
            for y = math.min(y1, y2), math.max(y1, y2) do map[y][x2] = "." end
        end
        local function freeSpot()
            for _ = 1, 500 do local r = rooms[math.random(#rooms)]; local x, y = r.x + math.random(0, r.w - 1), r.y + math.random(0, r.h - 1)
                if map[y][x] == "." and not (p and p.x == x and p.y == y) then local occ = false for _, m in ipairs(mons) do if m.x == x and m.y == y then occ = true end end if not occ then return x, y end end end
            return rooms[1].x, rooms[1].y
        end
        local r1 = rooms[1]
        p.x, p.y = r1.x, r1.y
        local sx, sy = freeSpot(); map[sy][sx] = ">"
        local kinds = { { "rat", 3, 1, K.C.brown }, { "goblin", 6, 2, K.C.green }, { "orc", 10, 3, K.C.lime }, { "troll", 16, 4, K.C.teal }, { "dragon", 30, 6, K.C.red } }
        for _ = 1, 3 + depth do
            local k = kinds[math.min(#kinds, math.random(1, math.ceil(depth / 2) + 1))]
            local x, y = freeSpot()
            mons[#mons + 1] = { x = x, y = y, name = k[1], hp = k[2] + depth, atk = k[3] + math.floor(depth / 3), col = k[4] }
        end
        for _ = 1, 2 + math.random(0, 2) do
            local x, y = freeSpot()
            local t = math.random(10)
            items[#items + 1] = { x = x, y = y, kind = t <= 4 and "potion" or (t <= 7 and "gold" or (t <= 9 and "sword" or "armour")) }
        end
    end
    local function reveal()
        for y = p.y - 3, p.y + 3 do for x = p.x - 3, p.x + 3 do if seen[y] and x >= 1 and x <= W then seen[y][x] = true end end end
    end
    local function say(t) table.insert(log, 1, t); while #log > 4 do table.remove(log) end end
    local function newGame()
        p = { hp = 20, max = 20, atk = 3, def = 0, gold = 0, x = 1, y = 1 }
        depth, log = 1, {}
        gen(); reveal(); say("You enter the dungeon. Find the stairs ▼")
    end
    local function status() G.set(string.format("Depth %d  HP %d/%d  Atk %d  Def %d  Gold %d", depth, p.hp, p.max, p.atk, p.def, p.gold)) end
    local function monsterTurn()
        for _, m in ipairs(mons) do
            local dx, dy = p.x - m.x, p.y - m.y
            if math.abs(dx) + math.abs(dy) == 1 then
                local dmg = math.max(0, m.atk + math.random(-1, 1) - p.def)
                p.hp = p.hp - dmg
                say("The " .. m.name .. " hits you for " .. dmg)
            elseif math.abs(dx) + math.abs(dy) <= 6 then
                local sx = dx ~= 0 and (dx > 0 and 1 or -1) or 0
                local sy = dy ~= 0 and (dy > 0 and 1 or -1) or 0
                local nx, ny = m.x, m.y
                if math.abs(dx) >= math.abs(dy) then nx = m.x + sx else ny = m.y + sy end
                local occ = false for _, o in ipairs(mons) do if o.x == nx and o.y == ny then occ = true end end
                if cellAt(nx, ny) ~= "#" and not occ and not (nx == p.x and ny == p.y) then m.x, m.y = nx, ny end
            end
        end
        if p.hp <= 0 then
            local score = p.gold + depth * 100
            if score > best then best = score; st:saveSetting("best", best); st:flush() end
            K.info(string.format("You died on depth %d.\nScore %d (best %d)", depth, score, best), 8)
            newGame()
        end
    end
    local function step(dx, dy)
        local nx, ny = p.x + dx, p.y + dy
        if cellAt(nx, ny) == "#" or not cellAt(nx, ny) then return end
        for i, m in ipairs(mons) do
            if m.x == nx and m.y == ny then
                local dmg = p.atk + math.random(0, 2)
                m.hp = m.hp - dmg
                if m.hp <= 0 then table.remove(mons, i); say("You slay the " .. m.name .. "!"); p.gold = p.gold + math.random(1, 5) * depth
                else say("You hit the " .. m.name .. " (" .. dmg .. ")") end
                monsterTurn(); status(); G.redraw(); return
            end
        end
        p.x, p.y = nx, ny
        for i, it in ipairs(items) do
            if it.x == nx and it.y == ny then
                table.remove(items, i)
                if it.kind == "potion" then p.hp = math.min(p.max, p.hp + 10); say("A healing potion! +10 HP")
                elseif it.kind == "gold" then local g = math.random(5, 20) * depth; p.gold = p.gold + g; say("You find " .. g .. " gold")
                elseif it.kind == "sword" then p.atk = p.atk + 1; say("A sharper sword! Atk +1")
                else p.def = p.def + 1; say("Sturdy armour! Def +1") end
                break
            end
        end
        if map[ny][nx] == ">" then
            depth = depth + 1
            if depth > 10 then
                local score = p.gold + 2000
                if score > best then best = score; st:saveSetting("best", best); st:flush() end
                K.info("You escaped the deepest dungeon! Victory!\nScore " .. score, 10); newGame()
            else p.max = p.max + 3; p.hp = math.min(p.max, p.hp + 5); gen(); say("You descend to depth " .. depth) end
        end
        reveal(); monsterTurn(); status(); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local logh = 170
        local gr = K.grid(w, h - logh, H, W)
        for yy = 1, H do for xx = 1, W do
            local cx, cy = gr.xy(yy, xx)
            cx, cy = x + cx, y + cy
            if seen[yy][xx] then
                local c = map[yy][xx]
                if c == "#" then K.fill(bb, cx, cy, gr.cell, gr.cell, K.rgb(0x60, 0x50, 0x48))
                else K.fill(bb, cx, cy, gr.cell, gr.cell, K.C.lbrown); K.border(bb, cx, cy, gr.cell, gr.cell, 1, K.C.wood) end
                if c == ">" then K.drawText(bb, "▼", math.floor(gr.cell * 0.7), cx, cy, gr.cell, gr.cell, K.C.purple, true) end
            else K.fill(bb, cx, cy, gr.cell, gr.cell, K.BLACK) end
        end end
        for _, it in ipairs(items) do
            if seen[it.y][it.x] then
                local cx, cy = gr.xy(it.y, it.x)
                local sym = ({ potion = "♥", gold = "$", sword = "†", armour = "◆" })[it.kind]
                local col = ({ potion = K.C.pink, gold = K.C.orange, sword = K.C.blue, armour = K.C.teal })[it.kind]
                K.drawText(bb, sym, math.floor(gr.cell * 0.7), x + cx, y + cy, gr.cell, gr.cell, col, true)
            end
        end
        for _, m in ipairs(mons) do
            if seen[m.y][m.x] and math.abs(m.x - p.x) <= 3 and math.abs(m.y - p.y) <= 3 then
                local cx, cy = gr.xy(m.y, m.x)
                K.disc(bb, x + cx + math.floor(gr.cell / 2), y + cy + math.floor(gr.cell / 2), math.floor(gr.cell * 0.42), m.col, K.BLACK, 2)
                K.drawText(bb, m.name:sub(1, 1):upper(), math.floor(gr.cell * 0.5), x + cx, y + cy, gr.cell, gr.cell, K.WHITE, true)
            end
        end
        local cx, cy = gr.xy(p.y, p.x)
        K.disc(bb, x + cx + math.floor(gr.cell / 2), y + cy + math.floor(gr.cell / 2), math.floor(gr.cell * 0.44), K.C.yellow, K.BLACK, 3)
        K.drawText(bb, "@", math.floor(gr.cell * 0.6), x + cx, y + cy, gr.cell, gr.cell, K.BLACK, true)
        for i, l in ipairs(log) do K.drawTextL(bb, l, 26, x + 10, y + h - logh + 10 + (i - 1) * 38, i == 1 and K.BLACK or K.DARK, i == 1) end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh - 170, H, W)
        local px, py = gr.xy(p.y, p.x)
        px, py = px + gr.cell / 2, py + gr.cell / 2
        local dx, dy = tx - px, ty - py
        if math.abs(dx) < gr.cell / 2 and math.abs(dy) < gr.cell / 2 then say("You rest."); monsterTurn(); status(); G.redraw(); return end
        if math.abs(dx) > math.abs(dy) then step(dx > 0 and 1 or -1, 0) else step(0, dy > 0 and 1 or -1) end
    end
    newGame()
    G = K.game{ keep = { app = "dungeon",
        get = function() return { map = map, seen = seen, mons = mons, items = items, p = p, depth = depth, log = log } end,
        set = function(t) if type(t.map) ~= "table" or #t.map ~= H or type(t.seen) ~= "table" or type(t.p) ~= "table" or type(t.p.hp) ~= "number" or t.p.hp <= 0 or type(t.mons) ~= "table" or type(t.items) ~= "table" then return false end for y = 1, H do if type(t.map[y]) ~= "table" then return false end t.seen[y] = t.seen[y] or {} end local MC = { rat = K.C.brown, goblin = K.C.green, orc = K.C.lime, troll = K.C.teal, dragon = K.C.red } for _, m in ipairs(t.mons) do m.col = MC[m.name] or K.C.red end map, seen, mons, items, p, depth, log = t.map, t.seen, t.mons, t.items, t.p, tonumber(t.depth) or 1, type(t.log) == "table" and t.log or {} end },
        title = "Dungeon Crawl", color = K.rgb(0x60, 0x50, 0x48), paint = paint, tap = tap, on_close = on_close,
        on_swipe = function(d) if d == "north" then step(0, -1) elseif d == "south" then step(0, 1) elseif d == "west" then step(-1, 0) elseif d == "east" then step(1, 0) end end,
        rows = { { { text = "◀", callback = function() step(-1, 0) end }, { text = "▲", callback = function() step(0, -1) end },
            { text = "▼", callback = function() step(0, 1) end }, { text = "▶", callback = function() step(1, 0) end },
            { text = "New", callback = function() K.confirm("Start a new adventure?", function() newGame(); status(); G.redraw(true) end) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_dungeon", is_doc_only = false }

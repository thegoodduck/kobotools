-- Bastion: turn-based tower defense. Rules in ktbastion.lua; this file draws it and handles taps.
return function(on_close)
    local K = require("ktkit")
    local B = require("ktbastion")
    local st = K.settings("bastion")
    local best = st:readSetting("best", 0)
    local s, G, sel -- game state, game frame, selected tile {c, r}
    local C = K.C
    local TCOL = { archer = C.green, frost = C.cyan, cannon = C.brown, storm = C.purple }
    local ECOL = { grunt = C.red, runner = C.orange, brute = K.rgb(0x80, 0x10, 0x10), boss = K.BLACK }

    local function newGame() s = B.new(os.time() % 2147483647); sel = nil end
    newGame()

    local function geo(w, h)
        local cs = math.floor(math.min((w - 300) / B.COLS, h / B.ROWS))
        return cs, 0, math.floor((h - cs * B.ROWS) / 2)
    end

    local function status()
        if B.lost(s) then G.set(string.format("Fallen at wave %d · best %d · New game to try again", s.wave, best))
        elseif B.won(s) and s.wave == B.WIN_WAVE then G.set("Victory! 20 waves held. Keep going for a record")
        elseif s.log ~= "" then G.set(s.log)
        else G.set("Tap grass to build, a tower to upgrade or sell") end
    end

    local function buttons()
        if not G then return end
        local b = G.buttons[1]
        K.setBtn(b[1], B.lost(s) and "—" or (s.running and "Step" or ("▶ Wave " .. (s.wave + 1))), not s.running and not B.lost(s))
        K.setBtn(b[2], s.running and "Finish wave" or "Finish wave")
    end

    local function record()
        if s.wave > best and not s.running then best = s.wave; st:saveSetting("best", best); st:flush() end
    end

    local function paint(bb, x, y, w, h)
        local cs, ox, oy = geo(w, h)
        local bx, by = x + ox, y + oy
        -- tiles
        for r = 1, B.ROWS do
            for c = 1, B.COLS do
                local tx, ty = bx + (c - 1) * cs, by + (r - 1) * cs
                local road = s.onpath[B.key(c, r)]
                K.fill(bb, tx, ty, cs, cs, road and C.lbrown or C.lgreen)
                if not road and (c + r) % 2 == 0 then K.fill(bb, tx, ty, cs, cs, K.rgb(0xB0, 0xE4, 0xB0)) end
            end
        end
        -- road edges, gate and keep
        local first, last = s.path[1], s.path[#s.path]
        K.drawText(bb, "▼", math.floor(cs * 0.5), bx + (first.c - 1) * cs, by + (first.r - 1) * cs, cs, cs, C.brown, true)
        K.rbox(bb, bx + (last.c - 1) * cs + 6, by + (last.r - 1) * cs + 6, cs - 12, cs - 12, C.navy, K.BLACK, 3, 8)
        K.drawText(bb, "♥", math.floor(cs * 0.45), bx + (last.c - 1) * cs, by + (last.r - 1) * cs, cs, cs, K.WHITE, true)
        -- selected tower's range
        local selT = sel and B.towerAt(s, sel.c, sel.r)
        if selT then
            local stt = B.stats(selT)
            for r = 1, B.ROWS do for c = 1, B.COLS do
                local d = math.sqrt((c - selT.c) ^ 2 + (r - selT.r) ^ 2)
                if d <= stt.range + 0.01 then K.border(bb, bx + (c - 1) * cs + 3, by + (r - 1) * cs + 3, cs - 6, cs - 6, 3, C.yellow) end
            end end
        elseif sel then
            K.border(bb, bx + (sel.c - 1) * cs + 2, by + (sel.r - 1) * cs + 2, cs - 4, cs - 4, 5, C.orange)
        end
        -- towers
        for _, t in ipairs(s.towers) do
            local cx, cy = bx + (t.c - 0.5) * cs, by + (t.r - 0.5) * cs
            K.disc(bb, cx, cy, cs * 0.42, TCOL[t.id], K.BLACK, 3)
            K.drawText(bb, B.BY_ID[t.id].letter, math.floor(cs * 0.42), cx - cs / 2, cy - cs / 2 - 4, cs, cs, K.WHITE, true)
            for k = 1, t.level do K.circle(bb, cx - cs * 0.24 + (k - 1) * cs * 0.24, cy + cs * 0.28, math.max(3, cs * 0.06), C.yellow) end
            if t.shot == s.turn and s.running then K.ring(bb, cx, cy, cs * 0.47, C.yellow, 3) end
        end
        -- enemies (several on one tile are fanned out)
        local per = {}
        for _, e in ipairs(s.enemies) do
            local p = s.path[math.max(1, math.min(#s.path, math.floor(e.pos)))]
            local k = B.key(p.c, p.r)
            per[k] = (per[k] or 0) + 1
            local n = per[k] - 1
            local rad = e.kind == "boss" and cs * 0.34 or e.kind == "brute" and cs * 0.26 or cs * 0.19
            local cx = bx + (p.c - 0.5) * cs + ((n % 3) - 1) * cs * 0.22
            local cy = by + (p.r - 0.5) * cs + (math.floor(n / 3) % 2) * cs * 0.18 - cs * 0.06
            K.disc(bb, cx, cy, rad, ECOL[e.kind], K.BLACK, 2)
            if e.slow > 0 then K.ring(bb, cx, cy, rad + 3, C.cyan, 3) end
            local hw = math.floor(rad * 2)
            K.fill(bb, cx - hw / 2, cy - rad - 9, hw, 6, K.DARK)
            K.fill(bb, cx - hw / 2, cy - rad - 9, math.floor(hw * math.max(0, e.hp) / e.max), 6, C.lime)
        end
        -- side panel
        local px, pw = bx + B.COLS * cs + 20, x + w - (bx + B.COLS * cs + 20)
        local py = y + 10
        local function line(label, value, col)
            K.drawTextL(bb, label, 22, px, py, K.DARK)
            K.drawTextL(bb, value, 40, px, py + 26, col or K.BLACK, true)
            py = py + 86
        end
        line("Wave", s.wave .. " / " .. B.WIN_WAVE, C.navy)
        line("Lives", tostring(s.lives), s.lives > 5 and C.green or C.red)
        line("Gold", tostring(s.gold), C.orange)
        line("Best", tostring(best))
        py = py + 6
        K.drawTextL(bb, s.running and "Coming:" or "Next wave:", 22, px, py, K.DARK, true)
        py = py + 30
        local counts = {}
        if s.running then for _, e in ipairs(s.queue) do counts[e.kind] = (counts[e.kind] or 0) + 1 end
        else for _, k in ipairs((B.waveList(s.wave + 1))) do counts[k] = (counts[k] or 0) + 1 end end
        for _, k in ipairs({ "grunt", "runner", "brute", "boss" }) do
            if counts[k] then
                K.disc(bb, px + 14, py + 16, k == "boss" and 13 or 10, ECOL[k], K.BLACK, 2)
                K.drawTextL(bb, counts[k] .. " " .. B.ENEMIES[k].name, 22, px + 34, py + 2, K.BLACK)
                py = py + 34
            end
        end
        py = py + 16
        K.drawTextL(bb, "Towers", 22, px, py, K.DARK, true)
        py = py + 30
        for _, d in ipairs(B.TOWERS) do
            K.disc(bb, px + 16, py + 16, 14, TCOL[d.id], K.BLACK, 2)
            K.drawText(bb, d.letter, 18, px + 2, py + 2, 28, 28, K.WHITE, true)
            K.drawTextL(bb, d.name .. " " .. d.cost, 22, px + 38, py + 2, s.gold >= d.cost and K.BLACK or K.GRAY)
            py = py + 36
        end
        if pw < 100 then return end
    end

    local function afterMove()
        record()
        status(); buttons()
        G.redraw(not s.running)
    end

    local function tap(tx, ty)
        local cs, ox, oy = geo(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cs) + 1, math.floor((ty - oy) / cs) + 1
        if c < 1 or c > B.COLS or r < 1 or r > B.ROWS then sel = nil; G.redraw() return end
        local t = B.towerAt(s, c, r)
        sel = { c = c, r = r }
        if t then
            local d = B.BY_ID[t.id]
            local up = B.upgradeCost(t)
            local opts = { (up and ("Upgrade to level " .. (t.level + 1) .. " — " .. up .. " gold") or "Top level reached"), "Sell for " .. B.sellValue(t) .. " gold", "Keep" }
            G.redraw()
            K.choose(d.name .. " (level " .. t.level .. "): " .. d.desc, opts, function(i)
                if i == 1 and up then
                    local ok, why = B.upgrade(s, t)
                    s.log = ok and (d.name .. " upgraded") or why
                elseif i == 2 then B.sell(s, t); s.log = d.name .. " sold"; sel = nil end
                afterMove()
            end)
        elseif B.canBuild(s, c, r) then
            G.redraw()
            local opts = {}
            for i, d in ipairs(B.TOWERS) do opts[i] = d.name .. " — " .. d.cost .. " gold" .. (s.gold < d.cost and " (need more)" or "") .. ": " .. d.desc end
            K.choose("Build a tower (you have " .. s.gold .. " gold)", opts, function(i)
                local ok, why = B.build(s, B.TOWERS[i].id, c, r)
                s.log = ok and (B.TOWERS[i].name .. " built") or why
                afterMove()
            end)
        else
            sel = nil
            G.redraw()
        end
    end

    G = K.game{ keep = { app = "bastion",
        get = function() if B.lost(s) then return nil end return s end,
        set = function(t)
            if type(t.path) ~= "table" or #t.path < B.ROWS or type(t.towers) ~= "table" then return false end
            s = t
            s.onpath = {}
            for i, p in ipairs(s.path) do s.onpath[B.key(p.c, p.r)] = i end
            s.enemies, s.queue = s.enemies or {}, s.queue or {}
        end },
        title = "Bastion", color = C.brown, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "▶ Wave 1", callback = function()
              if B.lost(s) then return end
              if not s.running then B.startWave(s); sel = nil end
              B.step(s)
              afterMove() end },
          { text = "Finish wave", callback = function()
              if B.lost(s) then return end
              if not s.running then B.startWave(s); sel = nil end
              local wave = s.wave
              B.finishWave(s)
              if not B.lost(s) then s.log = "Wave " .. wave .. " held · " .. s.log end
              afterMove() end },
          { text = "New game", callback = function()
              K.confirm("Start a new game? This one ends.", function() newGame(); s.log = ""; afterMove() end, "New game") end },
          { text = "Rules", callback = function() K.viewer("Bastion", table.concat({
              "Enemies walk down the road from the gate (▼) to your keep (♥). Each one that gets through costs a life (the Warlord costs 5). Lose all 20 lives and the bastion falls.",
              "Tap a grass tile to build a tower, tap a tower to upgrade it (up to level 3) or sell it for 60% of what you spent.",
              "Archer (10): steady single shots. Frost (15): weak, but halves an enemy's speed for 2 turns. Cannon (25): a heavy shell every 2nd turn that also hurts everything next to its target. Storm (40): lightning every 2nd turn that jumps to 3 enemies, long range.",
              "Towers shoot the enemy furthest along the road. Brutes and Warlords have armour: every hit does 1–2 less (at least 1).",
              "▶ Wave starts the next wave and plays one turn; Step plays one more. Finish wave plays the rest at once. Each cleared wave pays a bonus plus 5% interest on your gold (up to 10).",
              "Hold 20 waves to win, then keep going for a record. Your game is saved when you leave.",
            }, "\n\n")) end } } } }
    status(); buttons()
    G.show()
end

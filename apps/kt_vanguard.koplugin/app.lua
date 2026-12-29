-- Vanguard: turn-based tactics campaign. Rules in ktvanguard.lua; this file draws the field and handles taps.
return function(on_close)
    local K = require("ktkit")
    local V = require("ktvanguard")
    local st = K.settings("vanguard")
    local rec = st:readSetting("record") or { best = 0, wins = 0, runs = 0 }
    local s, G
    local sel, undo -- selected hero id; { id, x, y } to take back a move
    local hits = {}
    local C = K.C
    local LETTER = { knight = "K", archer = "A", mage = "M", cleric = "C", goblin = "G", wolf = "W", slinger = "S",
                     brute = "B", shaman = "H", warlord = "L" }
    local TERC = { ["."] = K.WHITE, F = K.lighten(C.green, 0.6), W = K.lighten(C.blue, 0.55), R = K.GRAY }

    local function newRun() s = V.new(os.time() % 2147483647); sel, undo = nil, nil end
    local function dayNumber() local n = 0 for c in K.today():gmatch("%d") do n = n * 10 + tonumber(c) end return n end
    local function dailyRun() s = V.new((dayNumber() * 7919 + 202) % 2147483647); s.daily = K.today(); sel, undo = nil, nil end
    newRun()

    local function finished()
        if s.counted then return end
        s.counted = true
        rec.runs = rec.runs + 1
        local reached = s.state == "victory" and V.BATTLES or s.battle - 1
        if reached > rec.best then rec.best = reached end
        if s.state == "victory" then rec.wins = rec.wins + 1 end
        if s.daily then
            rec.daily = type(rec.daily) == "table" and rec.daily or {}
            rec.daily[s.daily] = math.max(rec.daily[s.daily] or 0, reached)
        end
        st:saveSetting("record", rec); st:flush()
    end

    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end
    local function name(u) return V.KINDS[u.kind].name end
    local function info(u)
        return string.format("%s%s: %d/%d HP, attack %d, defence %d, moves %d, range %d–%d", name(u),
            u.side == "p" and (" (level " .. u.lvl .. ")") or "", u.hp, u.maxhp, u.atk, u.def, V.KINDS[u.kind].mv,
            V.KINDS[u.kind].rmin, V.KINDS[u.kind].rmax)
    end
    local function selected() local u = sel and V.unit(s, sel) if u and u.hp > 0 and not u.acted then return u end end

    local function nextHero(after)
        local list, start = {}, 1
        for _, u in ipairs(s.units) do if u.side == "p" and u.hp > 0 and not u.acted then list[#list + 1] = u end end
        if #list == 0 then sel = nil return nil end
        for i, u in ipairs(list) do if u.id == after then start = i % #list + 1 end end
        sel = list[start].id
        return list[start]
    end

    local function afterAction(u)
        undo = nil
        if s.state ~= "battle" then
            sel = nil
            if s.state ~= "won" then finished() end
            return
        end
        nextHero(u and u.id)
    end

    local function tapCell(cx, cy)
        if s.state ~= "battle" then return end
        local o = V.unitAt(s, cx, cy)
        local u = selected()
        if u and o and o ~= u then
            local foes, allies = V.targets(s, u, u.x, u.y)
            for _, f in ipairs(foes) do if f == o then
                local before = o.hp
                V.act(s, u, o)
                G.set(string.format("%s hit %s for %d%s", name(u), name(o), before - o.hp, o.hp == 0 and " — defeated!" or ""))
                afterAction(u); G.redraw(s.state ~= "battle") return
            end end
            for _, a in ipairs(allies) do if a == o then
                local before = o.hp
                V.act(s, u, o)
                G.set(name(u) .. " healed " .. name(o) .. " for " .. (o.hp - before))
                afterAction(u); G.redraw(false) return
            end end
        end
        if o and o.side == "p" then
            if o.acted then G.set(name(o) .. " is done this turn. " .. info(o)) else sel = o.id; G.set(info(o)) end
            G.redraw(false) return
        end
        if o then G.set(info(o)) G.redraw(false) return end
        if u and not u.moved then
            local ox, oy = u.x, u.y
            if V.move(s, u, cx, cy) then
                undo = { id = u.id, x = ox, y = oy }
                local foes, allies = V.targets(s, u, u.x, u.y)
                if #foes == 0 and #allies == 0 then
                    G.set(name(u) .. " moved. Nobody in reach: tap Wait, or Undo move.")
                else
                    G.set(name(u) .. " moved. Tap a red-marked foe" .. (#allies > 0 and " or a green-marked ally" or "") .. ".")
                end
                G.redraw(false) return
            end
        end
        local t = V.TER[V.terrain(s, cx, cy)]
        G.set(t.name .. (t.def > 0 and " (+1 defence, slow to cross)" or t.cost > 9 and " (can't be crossed)" or ""))
        G.redraw(false)
    end

    local function paintField(bb, x0, y0, x, y, w, h)
        local cs = math.floor(math.min(w / V.W, h / V.H))
        local ox = x + math.floor((w - cs * V.W) / 2)
        local u = selected()
        local reach = (u and not u.moved) and V.reach(s, u) or {}
        local foes, allies = {}, {}
        if u then
            local f, a = V.targets(s, u, u.x, u.y)
            for _, b in ipairs(f) do foes[b] = true end
            for _, b in ipairs(a) do allies[b] = true end
        end
        for cy = 1, V.H do for cx = 1, V.W do
            local px, py = ox + (cx - 1) * cs, y + (cy - 1) * cs
            local t = V.terrain(s, cx, cy)
            K.fill(bb, px, py, cs, cs, TERC[t])
            if t == "F" then
                K.disc(bb, px + cs * 0.35, py + cs * 0.4, cs * 0.16, K.lighten(C.green, 0.3))
                K.disc(bb, px + cs * 0.65, py + cs * 0.55, cs * 0.18, K.lighten(C.green, 0.25))
            elseif t == "R" then
                K.disc(bb, px + cs / 2, py + cs / 2, cs * 0.3, K.DARK)
            end
            if reach[V.idx(cx, cy)] and not V.unitAt(s, cx, cy) then
                K.fill(bb, px + 6, py + 6, cs - 12, cs - 12, K.lighten(C.blue, 0.8))
            end
            K.border(bb, px, py, cs, cs, 1, K.LIGHT)
            hit(x0, y0, px, py, cs, cs, function() tapCell(cx, cy) end)
        end end
        for _, v in ipairs(s.units) do
            if v.hp > 0 then
                local px, py = ox + (v.x - 1) * cs, y + (v.y - 1) * cs
                local hero = v.side == "p"
                local col = hero and (v.acted and K.lighten(C.blue, 0.55) or C.blue) or (v.kind == "warlord" and K.BLACK or C.red)
                if u == v then K.rbox(bb, px + 2, py + 2, cs - 4, cs - 4, nil, C.orange, 6, 10) end
                if foes[v] then K.rbox(bb, px + 2, py + 2, cs - 4, cs - 4, nil, C.red, 6, 10) end
                if allies[v] then K.rbox(bb, px + 2, py + 2, cs - 4, cs - 4, nil, C.green, 6, 10) end
                K.disc(bb, px + cs / 2, py + cs * 0.44, cs * 0.3, col, K.BLACK, 2)
                K.drawText(bb, LETTER[v.kind] or "?", math.floor(cs * 0.34), px, py + cs * 0.14, cs, cs * 0.6, K.WHITE, true)
                -- hp bar
                local bw = cs - 20
                K.fill(bb, px + 10, py + cs - 18, bw, 10, K.GRAY_E)
                K.fill(bb, px + 10, py + cs - 18, math.floor(bw * v.hp / v.maxhp), 10, v.hp > v.maxhp / 3 and C.green or C.red)
                K.border(bb, px + 10, py + cs - 18, bw, 10, 1, K.DARK)
                if foes[v] then -- predicted damage
                    local d = V.damage(s, u, v)
                    K.rbox(bb, px + cs - 52, py + 4, 48, 30, C.red, C.red, 1, 8)
                    K.drawText(bb, d >= v.hp and "KO" or ("−" .. d), 18, px + cs - 52, py + 4, 48, 30, K.WHITE, true)
                end
            end
        end
    end

    local function bigButton(bb, x0, y0, x, y, w, h, title, sub, col, fn)
        K.rbox(bb, x, y, w, h, K.lighten(col, 0.8), col, 5, 22)
        K.drawText(bb, title, 40, x, y + 18, w, 56, col, true)
        K.drawText(bb, sub, 24, x, y + 80, w, 40, K.DARK)
        hit(x0, y0, x, y, w, h, fn)
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        K.fill(bb, x, y, w, 64, K.lighten(C.navy, 0.85))
        K.drawTextL(bb, "Battle " .. math.min(s.battle, V.BATTLES) .. " / " .. V.BATTLES, 28, x + 16, y + 16, C.navy, true)
        K.drawTextL(bb, "Turn " .. s.turn, 26, x + 250, y + 18, K.BLACK, true)
        K.drawTextL(bb, string.format("Heroes %d · Foes %d", V.alive(s, "p"), V.alive(s, "e")), 26, x + 430, y + 18, K.BLACK, true)
        paintField(bb, x, y, x, y + 76, w, h - 76)
        if s.state ~= "battle" then
            local pw, ph = w - 160, 420
            local px, py = x + 80, y + math.floor((h - ph) / 2)
            K.rbox(bb, px, py, pw, ph, K.WHITE, K.BLACK, 4, 26)
            if s.state == "won" then
                K.drawText(bb, "Battle " .. s.battle .. " won!", 52, px, py + 30, pw, 70, C.green, true)
                local lv = {}
                for _, p in ipairs(s.party) do lv[#lv + 1] = V.KINDS[p.kind].name .. " " .. p.lvl end
                K.drawText(bb, "Levels: " .. table.concat(lv, " · "), 24, px, py + 110, pw, 40, K.DARK)
                K.drawText(bb, "Everyone is back on their feet for the next fight.", 22, px, py + 150, pw, 36, K.DARK)
                bigButton(bb, x, y, px + 60, py + 220, pw - 120, 150, "Next battle", "Battle " .. (s.battle + 1) .. " of " .. V.BATTLES, C.navy,
                    function() V.nextBattle(s); nextHero(); G.set("Battle " .. s.battle .. ". Tap a hero, then a blue square."); G.redraw(true) end)
            else
                local won = s.state == "victory"
                K.drawText(bb, won and "Victory!" or "Defeated", 60, px, py + 26, pw, 80, won and C.green or C.red, true)
                K.drawText(bb, won and "The Warlord is beaten." or ("Your party fell in battle " .. s.battle .. "."), 28, px, py + 110, pw, 44, K.BLACK, true)
                K.drawText(bb, string.format("Best: %d battles · campaigns won %d of %d", rec.best, rec.wins, rec.runs), 22, px, py + 160, pw, 36, K.DARK)
                if s.daily and type(rec.daily) == "table" and rec.daily[s.daily] then
                    K.drawText(bb, "Today's daily campaign, best: " .. rec.daily[s.daily] .. " battles won", 20, px, py + 192, pw, 30, C.orange, true)
                end
                bigButton(bb, x, y, px + 60, py + 220, pw - 120, 150, "New campaign", "Start again at battle 1.", C.navy,
                    function() newRun(); nextHero(); G.set("A new campaign."); G.redraw(true) end)
            end
        end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    local rules = table.concat({
        "Lead four heroes through " .. V.BATTLES .. " battles. Win a battle by defeating every foe; lose the campaign if all four fall.",
        "Your turn: tap a hero (orange frame), then a light blue square to move, then a foe with a red frame to attack (the badge shows the damage, KO = defeated). Each hero moves once and acts once. Wait ends a hero's turn; Undo move takes back a move before acting. End turn lets the foes move.",
        "Knight: tough, hits adjacent foes. Archer: shoots 2 to 3 squares away, not next to her. Mage: hits 1 to 2 away, and foes next to the target take half. Cleric: heals an ally 1 to 2 away for 7, or hits adjacent foes.",
        "Damage is attack minus defence, at least 1. Forest gives +1 defence but costs 2 moves; water and rock can't be crossed. No dice: what the badge shows is what happens.",
        "Every 2 defeated foes (then 4, 6...) a hero levels up: +3 HP and +1 attack. Fallen heroes come back for the next battle. Foes get tougher as the campaign goes on (+1 HP each battle, +1 attack every second battle).",
        "Foe letters: G goblin, W wolf (fast), S slinger (ranged), B brute (tough), H shaman (heals), L the Warlord.",
        "Your campaign is saved when you leave.",
    }, "\n\n")

    G = K.game{ keep = { app = "vanguard",
        get = function() if s.state == "victory" or s.state == "lost" then return nil end return s end,
        set = function(t)
            if type(t.units) ~= "table" or type(t.map) ~= "string" or #t.map ~= V.W * V.H or type(t.party) ~= "table" then return false end
            t.log = type(t.log) == "table" and t.log or {}
            s = t
        end },
        title = "Vanguard", color = C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "End turn", callback = function()
              if s.state ~= "battle" then return end
              local ev = V.endTurn(s)
              undo = nil
              if s.state == "lost" then finished() end
              nextHero()
              G.set(s.state == "lost" and "Your party has fallen." or ("Turn " .. s.turn .. ": your move." .. (#ev > 0 and (" " .. ev[#ev]) or "")))
              G.redraw(s.state ~= "battle")
              if #ev > 1 then K.info(table.concat(ev, "\n"), 5) end
          end },
          { text = "Wait", callback = function()
              local u = selected()
              if not u then G.set("Tap a hero first.") return end
              V.wait(s, u); afterAction(u); G.set(name(u) .. " waits."); G.redraw(false)
          end },
          { text = "Undo move", callback = function()
              local u = undo and V.unit(s, undo.id)
              if not u or u.acted then G.set("Nothing to undo.") return end
              u.x, u.y, u.moved = undo.x, undo.y, false
              sel, undo = u.id, nil
              G.set(name(u) .. " is back."); G.redraw(false)
          end },
          { text = "Next hero", callback = function() local u = nextHero(sel); G.set(u and info(u) or "Everyone has acted: End turn."); G.redraw(false) end } },
        { { text = "Log", callback = function() K.viewer("Battle log", #s.log > 0 and table.concat(s.log, "\n") or "Nothing yet.") end },
          { text = "New", callback = function() K.confirm("Abandon this campaign and start again?", function() newRun(); nextHero(); G.set("A new campaign."); G.redraw(true) end, "New campaign") end },
          { text = "Daily", callback = function() K.confirm("Start today's daily campaign? Everyone gets the same maps and foes on the same date.", function() dailyRun(); nextHero(); G.set("Today's daily campaign: " .. s.daily); G.redraw(true) end, "Daily campaign") end },
          { text = "Rules", callback = function() K.viewer("Vanguard", rules) end } } } }
    nextHero()
    G.set(G.resumed and "Welcome back." or "Tap a hero, then a blue square to move. Red frames: foes in reach.")
    G.show()
end

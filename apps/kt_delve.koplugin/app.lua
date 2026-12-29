-- Delve: card-battle dungeon run. Rules in ktdelve.lua; this file draws the screens and handles taps.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktdelve")
    local st = K.settings("delve")
    local rec = st:readSetting("record") or { best = 0, wins = 0, runs = 0 }
    local s, G
    local hits = {}
    local C = K.C
    local KIND = { attack = C.red, skill = C.blue, power = C.purple }
    local ROOMC = { fight = C.red, elite = C.purple, camp = C.green, shrine = C.orange, boss = K.BLACK }
    local ROOMTXT = {
        fight = "A fight. Win to choose a new card.", elite = "A tough foe, more gold.",
        camp = "Rest to heal 30%, or train for +6 max HP.", shrine = "Remove a card, buy one, or take gold.",
        boss = "The Ash Hydra waits. Win the run.",
    }

    local function newRun() s = D.new(os.time() % 2147483647) end
    local function dayNumber() local n = 0 for c in K.today():gmatch("%d") do n = n * 10 + tonumber(c) end return n end
    local function dailyRun() s = D.new((dayNumber() * 7919 + 101) % 2147483647); s.daily = K.today() end
    newRun()

    local function saveRecord()
        st:saveSetting("record", rec); st:flush()
    end
    local function finished()
        if s.counted then return end
        s.counted = true
        rec.runs = rec.runs + 1
        if s.floor > rec.best then rec.best = s.floor end
        if s.state == "victory" then rec.wins = rec.wins + 1 end
        if s.daily then
            rec.daily = type(rec.daily) == "table" and rec.daily or {}
            rec.daily[s.daily] = math.max(rec.daily[s.daily] or 0, s.state == "victory" and 13 or s.floor)
        end
        saveRecord()
    end

    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end

    local function cardTile(bb, x, y, w, h, id, dim, x0, y0, fn)
        local c = D.CARDS[id]
        local col = KIND[c.kind] or K.DARK
        K.rbox(bb, x, y, w, h, dim and K.GRAY_E or K.WHITE, dim and K.GRAY or col, 4, 16)
        K.fill(bb, x + 4, y + 4, w - 8, 44, dim and K.LIGHT or K.lighten(col, 0.6))
        K.disc(bb, x + 30, y + 30, 22, dim and K.GRAY or col, K.BLACK, 2)
        K.drawText(bb, tostring(c.cost), 26, x + 8, y + 8, 44, 44, K.WHITE, true)
        K.drawText(bb, c.name, c.name:len() > 10 and 22 or 26, x + 50, y + 4, w - 56, 44, K.BLACK, true)
        K.drawWrapped(bb, c.text, 21, x + 12, y + 60, w - 24, dim and K.GRAY or K.DARK, false, 1.15)
        K.drawText(bb, c.kind:upper(), 16, x, y + h - 30, w, 24, dim and K.GRAY or col, true)
        if fn then hit(x0, y0, x, y, w, h, fn) end
    end

    local function bar(bb, x, y, w, h, frac, col)
        K.fill(bb, x, y, w, h, K.GRAY_E)
        K.fill(bb, x, y, math.floor(w * K.clamp(frac, 0, 1)), h, col)
        K.border(bb, x, y, w, h, 2, K.DARK)
    end

    local function topStrip(bb, x, y, w)
        K.fill(bb, x, y, w, 70, K.lighten(C.navy, 0.85))
        K.drawTextL(bb, "Floor " .. s.floor .. "/" .. D.FLOORS, 28, x + 16, y + 18, C.navy, true)
        K.drawTextL(bb, "HP", 24, x + 230, y + 20, K.DARK, true)
        bar(bb, x + 275, y + 22, 260, 28, s.hp / s.maxhp, s.hp > s.maxhp * 0.3 and C.green or C.red)
        K.drawText(bb, s.hp .. " / " .. s.maxhp, 22, x + 275, y + 22, 260, 28, K.BLACK, true)
        K.drawTextL(bb, "Gold " .. s.gold, 26, x + 565, y + 19, C.orange, true)
        K.drawTextL(bb, "Deck " .. #s.deck, 26, x + 740, y + 19, K.DARK, true)
    end

    local function bigChoice(bb, x0, y0, x, y, w, h, title, sub, col, fn)
        K.rbox(bb, x, y, w, h, K.lighten(col, 0.8), col, 5, 22)
        K.drawText(bb, title, 40, x, y + 20, w, 60, col, true)
        K.drawWrapped(bb, sub, 24, x + 24, y + 96, w - 48, K.DARK, false, 1.2)
        hit(x0, y0, x, y, w, h, fn)
    end

    local function paintMap(bb, x, y, w, h)
        -- path of floors
        local py = y + 100
        local step = (w - 80) / (D.FLOORS - 1)
        K.fill(bb, x + 40, py + 18, w - 80, 4, K.GRAY)
        for f = 1, D.FLOORS do
            local cx = x + 40 + (f - 1) * step
            local done = f <= s.floor
            K.disc(bb, cx, py + 20, f == D.FLOORS and 22 or 16, done and C.navy or K.WHITE, K.BLACK, 3)
            if f == s.floor + 1 then K.ring(bb, cx, py + 20, 28, C.orange, 4) end
        end
        K.drawText(bb, s.floor == 0 and "Choose your first room" or ("Floor " .. (s.floor + 1) .. ": choose a room"), 34, x, py + 60, w, 50, K.BLACK, true)
        local n = #s.choices
        local gw = math.floor((w - 60 - 30 * (n - 1)) / n)
        for i, room in ipairs(s.choices) do
            local bx = x + 30 + (i - 1) * (gw + 30)
            bigChoice(bb, x, y, bx, py + 140, gw, 300, D.ROOM[room], ROOMTXT[room], ROOMC[room], function()
                D.enter(s, i); s.log = ""; G.redraw(true)
            end)
        end
        K.drawWrapped(bb, string.format("Record: deepest floor %d · %d win%s in %d run%s", rec.best, rec.wins, rec.wins == 1 and "" or "s", rec.runs, rec.runs == 1 and "" or "s"), 24, x + 30, py + 480, w - 60, K.DARK, false)
        if s.log ~= "" then K.drawWrapped(bb, s.log, 26, x + 30, py + 530, w - 60, C.navy, true) end
    end

    local function paintFight(bb, x, y, w, h)
        local alive = D.alive(s)
        if not s.enemies[s.target] or s.enemies[s.target].hp <= 0 then s.target = alive[1] or 1 end
        -- enemies
        local ey = y + 84
        local n = #s.enemies
        local ew = math.floor((w - 20 * (n + 1)) / n)
        for i, e in ipairs(s.enemies) do
            local ex = x + 20 + (i - 1) * (ew + 20)
            local def = D.ENEMIES[e.kind]
            local dead = e.hp <= 0
            local sel = i == s.target and not dead
            K.rbox(bb, ex, ey, ew, 300, dead and K.GRAY_E or K.WHITE, sel and C.orange or K.DARK, sel and 6 or 2, 18)
            K.drawText(bb, def.name .. (def.boss and "  (boss)" or def.elite and "  (elite)" or ""), 30, ex, ey + 10, ew, 44, dead and K.GRAY or K.BLACK, true)
            if dead then
                K.drawText(bb, "defeated", 28, ex, ey + 120, ew, 50, K.GRAY, true)
            else
                bar(bb, ex + 20, ey + 64, ew - 40, 32, e.hp / e.max, C.red)
                K.drawText(bb, e.hp .. " / " .. e.max, 22, ex + 20, ey + 64, ew - 40, 32, K.BLACK, true)
                local tags = {}
                if e.block > 0 then tags[#tags + 1] = "Block " .. e.block end
                if e.poison > 0 then tags[#tags + 1] = "Poison " .. e.poison end
                if e.weak > 0 then tags[#tags + 1] = "Hexed " .. e.weak end
                if e.str > 0 then tags[#tags + 1] = "Strength +" .. e.str end
                K.drawText(bb, table.concat(tags, " · "), 20, ex, ey + 104, ew, 30, K.DARK)
                local txt, m = D.intent(e)
                local ic = m.a and C.red or m.b and C.blue or C.purple
                K.rbox(bb, ex + 20, ey + 146, ew - 40, 100, K.lighten(ic, 0.82), ic, 3, 14)
                K.drawText(bb, "Next:", 20, ex + 20, ey + 150, ew - 40, 28, K.DARK, true)
                K.drawText(bb, txt, ew > 400 and 30 or 24, ex + 24, ey + 180, ew - 48, 56, ic, true)
                if sel and #alive > 1 then K.drawText(bb, "target", 20, ex, ey + 262, ew, 30, C.orange, true) end
                hit(x, y, ex, ey, ew, 300, function() s.target = i; G.redraw() end)
            end
        end
        -- player
        local py = ey + 320
        K.fill(bb, x + 20, py, w - 40, 2, K.GRAY)
        K.drawTextL(bb, "Energy", 22, x + 24, py + 16, K.DARK, true)
        for k = 1, math.max(3, s.energy) do K.disc(bb, x + 140 + (k - 1) * 44, py + 30, 17, k <= s.energy and C.yellow or K.WHITE, K.BLACK, 3) end
        local tags = {}
        if s.block > 0 then tags[#tags + 1] = "Block " .. s.block end
        if s.str > 0 then tags[#tags + 1] = "Strength +" .. s.str end
        if s.poison > 0 then tags[#tags + 1] = "Poisoned " .. s.poison end
        if s.weakP > 0 then tags[#tags + 1] = "Weakened " .. s.weakP end
        K.drawTextL(bb, #tags > 0 and table.concat(tags, " · ") or "Turn " .. s.turn, 24, x + 330, py + 16, s.block > 0 and C.blue or K.DARK, true)
        K.drawTextL(bb, "Draw " .. #s.draw .. " · Discard " .. #s.discard, 20, x + w - 280, py + 18, K.DARK)
        -- hand: up to 5 per row
        local hy = py + 64
        local per = 5
        local cw = math.floor((w - 40 - 12 * (per - 1)) / per)
        local rows = math.max(1, math.ceil(#s.hand / per))
        local chh = math.min(250, math.floor((y + h - hy - 50 - 12 * (rows - 1)) / rows))
        for i, id in ipairs(s.hand) do
            local r, c = math.floor((i - 1) / per), (i - 1) % per
            local cx, cy = x + 20 + c * (cw + 12), hy + r * (chh + 12)
            cardTile(bb, cx, cy, cw, chh, id, not D.canPlay(s, i), x, y, function()
                if not D.canPlay(s, i) then G.set("Not enough energy for " .. D.CARDS[id].name) return end
                D.play(s, i, s.target)
                if s.state ~= "fight" and s.state ~= "reward" then finished() end
                G.set(s.log); G.redraw(s.state ~= "fight")
            end)
        end
        if #s.hand == 0 then K.drawText(bb, "No cards left: End turn", 30, x, hy, w, 100, K.GRAY, true) end
        if s.log ~= "" then K.drawTextL(bb, s.log, 22, x + 24, y + h - 40, C.navy, true) end
    end

    local function paintReward(bb, x, y, w, h)
        K.drawText(bb, s.log, 30, x, y + 90, w, 50, C.navy, true)
        local cw, chh = math.floor((w - 100) / 3), 300
        for i, id in ipairs(s.offer) do
            cardTile(bb, x + 25 + (i - 1) * (cw + 25), y + 170, cw, chh, id, false, x, y, function()
                D.takeReward(s, i); s.log = D.CARDS[id].name .. " added to your deck"; G.redraw(true)
            end)
        end
        bigChoice(bb, x, y, x + 25, y + 500, w - 50, 150, "Skip", "Keep the deck lean: fewer weak cards means drawing your best ones more often.", K.DARK, function()
            D.takeReward(s, nil); s.log = "Skipped the card"; G.redraw(true)
        end)
    end

    local function paintCamp(bb, x, y, w, h)
        K.drawText(bb, "A quiet camp", 36, x, y + 90, w, 60, C.green, true)
        local gw = math.floor((w - 90) / 2)
        bigChoice(bb, x, y, x + 30, y + 180, gw, 320, "Rest", "Heal " .. math.floor(s.maxhp * 0.3) .. " HP.", C.green, function() D.camp(s, "rest"); G.redraw(true) end)
        bigChoice(bb, x, y, x + 60 + gw, y + 180, gw, 320, "Train", "+6 max HP (and heal 6).", C.teal, function() D.camp(s, "train"); G.redraw(true) end)
    end

    local function paintShrine(bb, x, y, w, h)
        K.drawText(bb, "An old shrine", 36, x, y + 90, w, 60, C.orange, true)
        local gw = math.floor((w - 120) / 3)
        bigChoice(bb, x, y, x + 30, y + 180, gw, 340, "Remove", "Give up one card of your choice.", C.purple, function()
            local names = {}
            for i, id in ipairs(s.deck) do names[i] = D.CARDS[id].name .. " (" .. D.CARDS[id].cost .. "): " .. D.CARDS[id].text end
            K.choose("Remove which card?", names, function(i) D.shrine(s, i); G.redraw(true) end)
        end)
        local can = s.gold >= D.CARD_PRICE
        bigChoice(bb, x, y, x + 60 + gw, y + 180, gw, 340, "Buy", can and ("Pick one of 3 cards for " .. D.CARD_PRICE .. " gold.") or ("Needs " .. D.CARD_PRICE .. " gold."), can and C.blue or K.GRAY, function()
            if D.shrineShop(s) then G.redraw(true) else G.set("Not enough gold") end
        end)
        bigChoice(bb, x, y, x + 90 + 2 * gw, y + 180, gw, 340, "Gold", "Take 25 gold.", C.orange, function() D.shrine(s, nil); G.redraw(true) end)
    end

    local function paintEnd(bb, x, y, w, h)
        local won = s.state == "victory"
        K.drawText(bb, won and "Victory!" or "Fallen", 80, x, y + 140, w, 120, won and C.green or C.red, true)
        K.drawText(bb, won and "The Ash Hydra is slain." or ("You fell on floor " .. s.floor .. "."), 34, x, y + 280, w, 60, K.BLACK, true)
        K.drawText(bb, string.format("Deck of %d cards · %d gold", #s.deck, s.gold), 28, x, y + 340, w, 50, K.DARK)
        K.drawText(bb, string.format("Record: deepest floor %d · %d win%s in %d runs", rec.best, rec.wins, rec.wins == 1 and "" or "s", rec.runs), 26, x, y + 400, w, 50, K.DARK)
        if s.daily and type(rec.daily) == "table" and rec.daily[s.daily] then
            K.drawText(bb, "Today's daily run, best: " .. (rec.daily[s.daily] > D.FLOORS and "won" or ("floor " .. rec.daily[s.daily])), 24, x, y + 446, w, 44, C.orange, true)
        end
        bigChoice(bb, x, y, x + 200, y + 500, w - 400, 160, "New run", "Start again from floor 1.", C.navy, function() newRun(); G.redraw(true) end)
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        topStrip(bb, x, y, w)
        if s.state == "map" then paintMap(bb, x, y, w, h)
        elseif s.state == "fight" then paintFight(bb, x, y, w, h)
        elseif s.state == "reward" then paintReward(bb, x, y, w, h)
        elseif s.state == "camp" then paintCamp(bb, x, y, w, h)
        elseif s.state == "shrine" then paintShrine(bb, x, y, w, h)
        else paintEnd(bb, x, y, w, h) end
        if G and G.buttons then K.setBtn(G.buttons[1][1], s.state == "fight" and "End turn" or "—", s.state == "fight") end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    local function showDeck()
        local counts, order = {}, {}
        for _, id in ipairs(s.deck) do
            if not counts[id] then order[#order + 1] = id end
            counts[id] = (counts[id] or 0) + 1
        end
        table.sort(order, function(a, b) return D.CARDS[a].name < D.CARDS[b].name end)
        local lines = {}
        for _, id in ipairs(order) do
            local c = D.CARDS[id]
            lines[#lines + 1] = string.format("%d× %s (%d energy, %s): %s", counts[id], c.name, c.cost, c.kind, c.text)
        end
        K.viewer("Your deck: " .. #s.deck .. " cards", table.concat(lines, "\n"))
    end

    G = K.game{ keep = { app = "delve",
        get = function() if s.state == "dead" or s.state == "victory" then return nil end return s end,
        set = function(t)
            if type(t.deck) ~= "table" or #t.deck == 0 or type(t.state) ~= "string" then return false end
            s = t
        end },
        title = "Delve", color = C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "End turn", callback = function()
              if s.state ~= "fight" then return end
              D.endTurn(s)
              if s.state == "dead" then finished() end
              G.set(s.state == "dead" and s.log or "Your turn"); G.redraw(s.state ~= "fight") end },
          { text = "Deck", callback = showDeck },
          { text = "New run", callback = function() K.confirm("Abandon this run and start again?", function() newRun(); G.redraw(true) end, "New run") end },
          { text = "Daily", callback = function() K.confirm("Start today's daily run? Everyone gets the same dungeon on the same date.", function() dailyRun(); G.set("Today's daily run: " .. s.daily); G.redraw(true) end, "Daily run") end },
          { text = "Rules", callback = function() K.viewer("Delve", table.concat({
              "Fight your way down 12 floors to the Ash Hydra. After each floor you choose one of two rooms: a Fight, an Elite (harder, more gold), a Camp (heal or grow tougher) or a Shrine (remove a card, buy one, or take gold).",
              "In a fight you have 3 energy each turn and draw 5 cards. Tap a card to play it on the target (tap an enemy to target it). The number in the circle is its energy cost. End turn when you are done: unplayed cards go to the discard pile.",
              "Every enemy shows what it will do next turn. Block absorbs damage until your next turn. Poison deals its amount at the start of each turn, then drops by 1. Hexed enemies take 50% more damage. Weakened, you deal 25% less.",
              "After a fight you may add one of three cards, or skip to keep your deck lean. Cards that 'burn up' can be played once per fight.",
              "Your run is saved when you leave.",
            }, "\n\n")) end } } } }
    G.set("Tap a room to begin"); G.show()
end

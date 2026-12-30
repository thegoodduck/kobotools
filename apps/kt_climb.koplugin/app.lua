-- Dice Climb: roll four dice, pair them up and climb the columns; stop in time or lose the turn's progress
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("climb")
    local LEVELS = { "Easy", "Medium", "Hard" }
    local BOLD = { 24, 36, 55 }
    local level = st:readSetting("level") or 2
    local nOpp = st:readSetting("opponents") or 1
    local tally = st:readSetting("tally") or { w = 0, l = 0 }
    local G, dice, opts, phase, busy, msg, winner
    local GB
    local INK = K.rgb(0x18, 0x18, 0x20)
    local PCOL = { K.C.red, K.C.blue, K.C.green, K.C.orange }
    local PLIGHT = { K.C.lred, K.C.lblue, K.C.lgreen, K.C.lorange }
    local PSYM = { "●", "▲", "■", "◆" }
    local function pname(p) return p == 1 and "You" or ((nOpp == 1) and "Computer" or ("Computer " .. (p - 1))) end

    local function status(m)
        if m then return GB.set(m) end
        if not G then return end
        local t = {}
        for p = 1, G.n do t[#t + 1] = PSYM[p] .. " " .. pname(p) .. " " .. G.wins[p] end
        GB.set(table.concat(t, " · ") .. "  (3 columns win)")
    end
    local function save()
        if not G or busy or winner or G.turn ~= 1 then return end
        st:saveSetting("game", { g = G, nOpp = nOpp, level = level }); st:flush()
    end
    local function finish(p)
        winner = p
        if p == 1 then tally.w = tally.w + 1 else tally.l = tally.l + 1 end
        st:saveSetting("tally", tally); st:saveSetting("game", nil); st:flush()
        msg = (p == 1) and string.format("You claimed three columns: you win! ★ (won %d · lost %d)", tally.w, tally.l)
            or string.format("%s claimed three columns and wins (won %d · lost %d)", pname(p), tally.w, tally.l)
        phase = "over"
        status(); GB.redraw(true)
    end
    local cpuStep
    local function nextTurn()
        E.nextPlayer(G)
        dice, opts = nil, nil
        if G.turn == 1 then
            phase = "roll"
            msg = "Your turn: tap Roll"
            save()
            status(); GB.redraw()
        else
            phase = "cpu"
            busy = true
            status(); GB.redraw()
            UIManager:scheduleIn(1.2, cpuStep)
        end
    end
    function cpuStep()
        if not busy or not G or G.turn == 1 then return end
        dice = E.roll()
        opts = E.options(G, dice)
        local who = pname(G.turn)
        if #opts == 0 then
            msg = who .. " rolls and busts: no column fits"
            GB.redraw()
            busy = false
            UIManager:scheduleIn(2.0, function() busy = false; nextTurn() end)
            busy = true
            return
        end
        local mv = E.chooseMove(G, opts)
        E.apply(G, mv)
        msg = who .. " climbs " .. table.concat(mv, " and ")
        if E.shouldStop(G, BOLD[level]) then
            GB.redraw()
            UIManager:scheduleIn(1.6, function()
                if not G then return end
                local p = G.turn
                if E.stop(G) then busy = false; return finish(p) end
                msg = who .. " stops and keeps the climb"
                busy = false
                status(); GB.redraw()
                UIManager:scheduleIn(1.4, function() nextTurn() end)
                busy = true
            end)
            return
        end
        GB.redraw()
        UIManager:scheduleIn(1.6, cpuStep)
    end
    local function newGame()
        G = E.new(nOpp + 1)
        dice, opts, phase, busy, winner = nil, nil, "roll", false, nil
        msg = "Your turn: tap Roll"
        st:saveSetting("level", level); st:saveSetting("opponents", nOpp); st:flush()
        save()
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = {}
        L.colW = math.floor((w - 20) / 11)
        L.top = 10
        L.base = 700
        L.cellH = math.floor((L.base - L.top - 10) / 13)
        L.labY = L.base + 6
        L.diceY = L.labY + 64
        L.die = 84
        L.optY = L.diceY + L.die + 16
        L.optH = math.floor((h - L.optY - 6) / 3)
        return L
    end
    local function colX(L, s) return 10 + (s - 2) * L.colW end
    local function drawDie(bb, x, y, sz, v)
        K.rbox(bb, x, y, sz, sz, K.WHITE, INK, 3, 12)
        local P = { [1] = { { 2, 2 } }, [2] = { { 1, 1 }, { 3, 3 } }, [3] = { { 1, 1 }, { 2, 2 }, { 3, 3 } },
            [4] = { { 1, 1 }, { 1, 3 }, { 3, 1 }, { 3, 3 } }, [5] = { { 1, 1 }, { 1, 3 }, { 2, 2 }, { 3, 1 }, { 3, 3 } },
            [6] = { { 1, 1 }, { 1, 2 }, { 1, 3 }, { 3, 1 }, { 3, 2 }, { 3, 3 } } }
        for _, p in ipairs(P[v]) do K.circle(bb, x + p[1] * sz / 4, y + p[2] * sz / 4, sz * 0.09, INK) end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xEC, 0xE6, 0xD8))
        if not G then return end
        local L = geo(w, h)
        for s = 2, 12 do
            local cx = x + colX(L, s)
            local H = E.H[s]
            local owner = G.claimed[s]
            for k = 1, H do
                local cy = y + L.base - k * L.cellH
                local fillc = owner and PLIGHT[owner] or K.WHITE
                K.rbox(bb, cx + 6, cy + 3, L.colW - 12, L.cellH - 6, fillc, K.rgb(0x90, 0x90, 0x90), 2, 8)
            end
            -- players' markers: one quarter of the square each
            for p = 1, G.n do
                local k = G.pos[p][s]
                if k > 0 and not owner then
                    local cy = y + L.base - k * L.cellH
                    local qx = cx + 10 + ((p - 1) % 2) * math.floor((L.colW - 20) / 2)
                    local qy = cy + 4 + math.floor((p - 1) / 2) * math.floor((L.cellH - 8) / 2)
                    local qw = math.floor((L.colW - 20) / 2)
                    local qh = (G.n > 2) and math.floor((L.cellH - 8) / 2) or (L.cellH - 8)
                    K.drawText(bb, PSYM[p], math.min(qh, qw) - 2, qx, qy, qw, qh, PCOL[p], true)
                end
            end
            -- this turn's runners
            local r = G.run[s]
            if r and r > 0 then
                local cy = y + L.base - r * L.cellH
                K.circle(bb, cx + L.colW / 2, cy + L.cellH / 2, math.min(L.colW, L.cellH) * 0.36, INK)
                K.circle(bb, cx + L.colW / 2, cy + L.cellH / 2, math.min(L.colW, L.cellH) * 0.36, K.C.yellow, 4)
            end
            K.circle(bb, cx + L.colW / 2, y + L.labY + 26, 26, owner and PCOL[owner] or K.rgb(0x50, 0x48, 0x40))
            K.drawText(bb, tostring(s), 28, cx, y + L.labY, L.colW, 52, K.WHITE, true)
        end
        -- dice and choices
        if dice then
            for i, v in ipairs(dice) do drawDie(bb, x + 20 + (i - 1) * (L.die + 14), y + L.diceY, L.die, v) end
        end
        local mx = x + 20 + 4 * (L.die + 14) + 10
        if msg then K.drawWrapped(bb, msg, 26, mx, y + L.diceY, w - (mx - x) - 16, INK, true) end
        if phase == "choose" and opts then
            local bw = math.floor((w - 50) / 2)
            for i, mv in ipairs(opts) do
                local bx = x + 20 + ((i - 1) % 2) * (bw + 10)
                local by = y + L.optY + math.floor((i - 1) / 2) * L.optH
                K.rbox(bb, bx, by, bw, L.optH - 8, K.C.lyellow, INK, 3, 14)
                K.drawText(bb, "Climb " .. table.concat(mv, " and "), 32, bx, by, bw, L.optH - 8, INK, true)
            end
        end
    end
    local function tap(tx, ty)
        if not G or busy then return end
        if phase == "over" then newGame(); status(); return GB.redraw(true) end
        if phase ~= "choose" or not opts then return end
        local L = geo(GB.bw, GB.bh)
        local bw = math.floor((GB.bw - 50) / 2)
        for i, mv in ipairs(opts) do
            local bx = 20 + ((i - 1) % 2) * (bw + 10)
            local by = L.optY + math.floor((i - 1) / 2) * L.optH
            if tx >= bx and tx < bx + bw and ty >= by and ty < by + L.optH - 8 then
                E.apply(G, mv)
                opts, phase = nil, "roll"
                msg = "Climbed " .. table.concat(mv, " and ") .. ". Roll again, or Stop to keep it"
                for s, hh in pairs(G.run) do if hh >= E.H[s] then msg = "Column " .. s .. " reached the top: Stop to claim it!" end end
                return GB.redraw()
            end
        end
    end
    local function roll()
        if not G or busy or G.turn ~= 1 or phase ~= "roll" then return end
        dice = E.roll()
        opts = E.options(G, dice)
        if #opts == 0 then
            msg = "Bust! No pair of dice fits a column you can climb. This turn's climb is lost"
            phase = "bust"
            busy = true
            GB.redraw()
            UIManager:scheduleIn(2.5, function() busy = false; nextTurn() end)
            return
        end
        phase = "choose"
        msg = "Choose how to pair the dice"
        GB.redraw()
    end
    local function stop()
        if not G or busy or G.turn ~= 1 or phase ~= "roll" then return end
        if G.runners == 0 then msg = "Roll at least once before you stop"; return GB.redraw() end
        if E.stop(G) then return finish(1) end
        msg = "Climb kept"
        status()
        nextTurn()
    end

    GB = K.game{ title = "Dice Climb", color = K.rgb(0x8A, 0x3A, 0x10), paint = paint, tap = tap, on_close = on_close,
        rows = { {
            { text = "Roll", callback = roll },
            { text = "Stop", callback = stop },
            { text = "New…", callback = function()
                K.choose("Opponents", { "1 computer", "2 computers", "3 computers" }, function(n)
                    K.choose("Computer play", { "Easy (careful)", "Medium", "Hard (bold)" }, function(l)
                        nOpp, level = n, l
                        busy = false
                        newGame(); status(); GB.redraw(true)
                    end)
                end)
            end },
        } } }
    local saved = st:readSetting("game")
    if type(saved) == "table" and type(saved.g) == "table" and type(saved.g.pos) == "table" and saved.g.turn == 1 then
        G, nOpp, level = saved.g, saved.nOpp or nOpp, saved.level or level
        G.run = G.run or {}
        G.runners = G.runners or 0
        dice, opts, phase, busy, winner = nil, nil, "roll", false, nil
        msg = "Your turn: tap Roll"
        -- a damaged saved game (missing fields, wrong types) is dropped for a new one instead of crashing
        if type(nOpp) ~= "number" or nOpp % 1 ~= 0 or nOpp < 1 or nOpp > 3 then nOpp = 1 end
        if not LEVELS[level] then level = 2 end
        if not pcall(status) then newGame() end
    else
        newGame()
    end
    status()
    GB.show()
end

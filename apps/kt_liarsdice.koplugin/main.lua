-- Liar's Dice: Bluff and bid on hidden dice against two computer players
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.liarsdice = function(on_close)
    local K = require("ktkit")
    K.seed()
    local NAMES = { "You", "Ana", "Bo" }
    local dice, counts, bid, turn, msg, revealed, G
    local function rollAll() dice = {} for p = 1, 3 do dice[p] = {} for k = 1, counts[p] do dice[p][k] = math.random(6) end end end
    local function newGame() counts = { 5, 5, 5 }; turn = 1; bid = nil; revealed = false; rollAll(); msg = "Your bid first" end
    local function alive(p) return counts[p] > 0 end
    local function nextP(p) repeat p = p % 3 + 1 until alive(p) return p end
    local function total() return counts[1] + counts[2] + counts[3] end
    local function countFace(f) local n = 0 for p = 1, 3 do for _, v in ipairs(dice[p]) do if v == f or v == 1 then n = n + 1 end end end return n end -- ones wild
    local function validBid(q, f) if not bid then return q >= 1 end return q > bid.q or (q == bid.q and f > bid.f) end
    local cpuAct
    local function challenge(by)
        local actual = countFace(bid.f)
        local loser = actual >= bid.q and by or bid.p
        revealed = true
        msg = string.format("%s calls LIAR! There are %d × %d (ones wild). %s loses a die.", NAMES[by], actual, bid.f, NAMES[loser])
        counts[loser] = counts[loser] - 1
        G.redraw(true)
        local left = 0 for p = 1, 3 do if alive(p) then left = left + 1 end end
        require("ui/uimanager"):scheduleIn(4, function()
            if not alive(1) then K.info("You're out of dice — game over."); newGame()
            elseif left == 1 then K.info("You win! Everyone else is out of dice."); newGame()
            else revealed = false; bid = nil; rollAll(); turn = alive(loser) and loser or nextP(loser); msg = NAMES[turn] .. " starts the new round" end
            G.redraw(true)
            if turn ~= 1 then require("ui/uimanager"):scheduleIn(1.5, cpuAct) end
        end)
    end
    cpuAct = function()
        if turn == 1 or revealed then return end
        local p = turn
        local mine = {}
        for _, v in ipairs(dice[p]) do mine[v] = (mine[v] or 0) + 1 end
        local unknown = total() - counts[p]
        local function expect(f) return (mine[f] or 0) + (f ~= 1 and (mine[1] or 0) or 0) + unknown / 3 end
        if bid and bid.q > expect(bid.f) + 0.8 then challenge(p) return end
        local best, bq, bf
        for f = 2, 6 do
            local q = math.floor(expect(f))
            if bid then
                if q > bid.q or (q == bid.q and f > bid.f) then if not best or expect(f) - q > best then best, bq, bf = expect(f) - q, q, f end end
            else if not best or q > bq then best, bq, bf = 0, q, f end end
        end
        if not bq then
            if bid and math.random() < 0.6 then challenge(p) return end
            bq, bf = (bid and bid.q or 0) + 1, bid and bid.f or 6
        end
        bid = { q = math.max(1, bq), f = bf, p = p }
        msg = NAMES[p] .. " bids " .. bid.q .. " × " .. bid.f
        turn = nextP(p)
        G.redraw()
        if turn ~= 1 then require("ui/uimanager"):scheduleIn(1.5, cpuAct) end
    end
    local function pipDie(bb, x, y, s, v, col)
        K.rbox(bb, x, y, s, s, col, K.BLACK, 3, math.floor(s / 6))
        local P = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
        for _, p in ipairs(P[v]) do K.circle(bb, x + s * (0.25 + ((p - 1) % 3) * 0.25), y + s * (0.25 + math.floor((p - 1) / 3) * 0.25), s / 11, K.BLACK) end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        for p = 2, 3 do
            local yy = y + 20 + (p - 2) * 170
            K.drawTextL(bb, NAMES[p] .. (turn == p and " ◀" or "") .. "  (" .. counts[p] .. " dice)", 30, x + 20, yy, K.WHITE, true)
            for k = 1, counts[p] do
                if revealed then pipDie(bb, x + 20 + (k - 1) * 110, yy + 44, 96, dice[p][k], K.WHITE)
                else K.rbox(bb, x + 20 + (k - 1) * 110, yy + 44, 96, 96, K.C.red, K.BLACK, 3, 16); K.drawText(bb, "?", 50, x + 20 + (k - 1) * 110, yy + 44, 96, 96, K.WHITE, true) end
            end
        end
        local by = y + 380
        K.rbox(bb, x + 20, by, w - 40, 130, K.C.lyellow, K.C.orange, 4, 20)
        K.drawText(bb, bid and ("Current bid: " .. bid.q .. " × " .. bid.f .. "  (" .. NAMES[bid.p] .. ")") or "No bid yet", 40, x + 20, by, w - 40, 80, K.BLACK, true)
        K.drawText(bb, total() .. " dice in play · ones are wild", 26, x + 20, by + 80, w - 40, 40, K.DARK)
        K.drawWrapped(bb, msg or "", 28, x + 20, by + 160, w - 40, K.WHITE, false, 1.2)
        local my = y + h - 160
        K.drawTextL(bb, "Your dice" .. (turn == 1 and "  — your turn" or ""), 30, x + 20, my - 46, K.C.lyellow, true)
        for k = 1, counts[1] do pipDie(bb, x + 20 + (k - 1) * 150, my, 130, dice[1][k], K.WHITE) end
    end
    newGame()
    G = K.game{ title = "Liar's Dice", color = K.C.felt, paint = paint, on_close = on_close, rows = {
        { { text = "Bid…", bg = K.C.lyellow, callback = function()
            if turn ~= 1 or revealed then return end
            local qs = {} for q = (bid and bid.q or 1), math.min(total(), (bid and bid.q or 1) + 5) do qs[#qs + 1] = tostring(q) end
            K.choose("How many dice?", qs, function(_, qt)
                local q = tonumber(qt)
                local fs = {} for f = 2, 6 do if validBid(q, f) then fs[#fs + 1] = tostring(f) end end
                if #fs == 0 then K.info("That bid isn't higher — raise the quantity") return end
                K.choose(q .. " × which face?", fs, function(_, ft)
                    bid = { q = q, f = tonumber(ft), p = 1 }
                    msg = "You bid " .. q .. " × " .. ft
                    turn = nextP(1); G.redraw()
                    require("ui/uimanager"):scheduleIn(1.5, cpuAct)
                end)
            end) end },
          { text = "LIAR!", bg = K.C.lred, callback = function() if turn == 1 and bid and not revealed then challenge(1) end end },
          { text = "New game", callback = function() newGame(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Liar's Dice", "Everyone has hidden dice. Take turns bidding how many dice of a face are on the whole table (yours plus everyone else's); ones are wild and count as any face. Each bid must raise the quantity, or keep it and raise the face. Instead of bidding you can call LIAR: all dice are shown — if the bid was too high the bidder loses a die, otherwise the caller does. Last player with dice wins.") end } } } }
    G.set("Bluff your way to victory"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_liarsdice", is_doc_only = false }

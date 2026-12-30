-- Backgammon: Backgammon against the computer: hitting, bar entry and bearing off

-- ENGINE START
-- P = { pts = 24 points (> 0 white, the player; < 0 red, the computer), bar = { white, red }, off = { white, red } }
-- side s = 1 (white, moves 24 -> 1) or -1 (red, moves 1 -> 24). Own index 1..24 counts from the side's home; 25 = bar.
local function newBoard()
    local pts = {}
    for i = 1, 24 do pts[i] = 0 end
    pts[24], pts[13], pts[8], pts[6] = 2, 5, 3, 5
    pts[1], pts[12], pts[17], pts[19] = -2, -5, -3, -5
    return { pts = pts, bar = { 0, 0 }, off = { 0, 0 } } -- [1] white, [2] red
end
local function sideIdx(s) return s == 1 and 1 or 2 end
local function own(s, i) return s == 1 and i or 25 - i end -- side's own index -> board index
local function cnt(P, s, b) local v = P.pts[b] * s; return v > 0 and v or 0 end
local function oppCnt(P, s, b) local v = -P.pts[b] * s; return v > 0 and v or 0 end
local function allHome(P, s)
    if P.bar[sideIdx(s)] > 0 then return false end
    for i = 7, 24 do if cnt(P, s, own(s, i)) > 0 then return false end end
    return true
end
-- where one checker from own index `from` (25 = bar) goes with die d: own index, 0 = borne off, nil = can't
local function dest(P, s, from, d)
    local bar = P.bar
    if bar[sideIdx(s)] > 0 and from ~= 25 then return nil end
    if from == 25 then if bar[sideIdx(s)] == 0 then return nil end else if cnt(P, s, own(s, from)) == 0 then return nil end end
    local to = from - d
    if to >= 1 then
        if oppCnt(P, s, own(s, to)) >= 2 then return nil end
        return to
    end
    if not allHome(P, s) then return nil end
    if to == 0 then return 0 end
    for i = from + 1, 6 do if cnt(P, s, own(s, i)) > 0 then return nil end end
    return 0
end
-- move a checker; returns true if it hit a lone opposing checker (for unapply)
local function apply(P, s, from, to)
    local pts, bar, off = P.pts, P.bar, P.off
    if from == 25 then bar[sideIdx(s)] = bar[sideIdx(s)] - 1 else pts[own(s, from)] = pts[own(s, from)] - s end
    if to == 0 then off[sideIdx(s)] = off[sideIdx(s)] + 1 return false end
    local b = own(s, to)
    local hit = false
    if oppCnt(P, s, b) == 1 then pts[b] = 0; bar[sideIdx(-s)] = bar[sideIdx(-s)] + 1; hit = true end
    pts[b] = pts[b] + s
    return hit
end
local function unapply(P, s, from, to, hit)
    local pts, bar, off = P.pts, P.bar, P.off
    if to == 0 then off[sideIdx(s)] = off[sideIdx(s)] - 1
    else
        local b = own(s, to)
        pts[b] = pts[b] - s
        if hit then pts[b] = -s; bar[sideIdx(-s)] = bar[sideIdx(-s)] - 1 end
    end
    if from == 25 then bar[sideIdx(s)] = bar[sideIdx(s)] + 1 else pts[own(s, from)] = pts[own(s, from)] + s end
end
local function without(dice, k)
    local r = {}
    for i, x in ipairs(dice) do if i ~= k then r[#r + 1] = x end end
    return r
end
-- the most dice that can be played from here, in any order
local function maxUse(P, s, dice)
    if #dice == 0 then return 0 end
    local best, tried = 0, {}
    for k, d in ipairs(dice) do
        if not tried[d] then
            tried[d] = true
            local rest = without(dice, k)
            for from = 25, 1, -1 do
                local to = dest(P, s, from, d)
                if to then
                    local hit = apply(P, s, from, to)
                    local m = 1 + maxUse(P, s, rest)
                    unapply(P, s, from, to, hit)
                    if m > best then best = m end
                    if best == #dice then return best end
                end
            end
        end
    end
    return best
end
-- legal single-checker moves { from, to, d } under the full rules: play as many dice as possible,
-- and if only one of two different dice can be played, play the larger one when it can be
local function legalMoves(P, s, dice)
    local need = maxUse(P, s, dice)
    local moves = {}
    if need == 0 then return moves end
    local tried = {}
    for k, d in ipairs(dice) do
        if not tried[d] then
            tried[d] = true
            local rest = without(dice, k)
            for from = 25, 1, -1 do
                local to = dest(P, s, from, d)
                if to then
                    local hit = apply(P, s, from, to)
                    local ok = 1 + maxUse(P, s, rest) == need
                    unapply(P, s, from, to, hit)
                    if ok then moves[#moves + 1] = { from, to, d } end
                end
            end
        end
    end
    if need == 1 and #dice == 2 and dice[1] ~= dice[2] then
        local hi = math.max(dice[1], dice[2])
        local big = {}
        for _, m in ipairs(moves) do if m[3] == hi then big[#big + 1] = m end end
        if #big > 0 then moves = big end
    end
    return moves
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("backgammon")
    local stats = st:readSetting("stats", { w = 0, l = 0 })
    local P, pts, bar, off, dice, turn, sel, msg, G
    -- pts[i] > 0: white (you) checkers, < 0: red (computer). White moves 24 -> 1, red 1 -> 24.
    local function setup()
        P = newBoard()
        pts, bar, off = P.pts, P.bar, P.off
        dice, turn, sel, msg = {}, 1, nil, "Roll to start"
        st:delSetting("game"); st:flush()
    end
    -- the game in progress is saved after every move, so closing the app loses nothing
    local function save() st:saveSetting("game", { pts = pts, bar = bar, off = off, dice = dice, turn = turn }); st:flush() end
    local function restore()
        local g = st:readSetting("game")
        if type(g) ~= "table" or type(g.pts) ~= "table" or #g.pts ~= 24 then return false end
        pts, bar, off, dice, turn = g.pts, g.bar or { 0, 0 }, g.off or { 0, 0 }, g.dice or {}, g.turn == -1 and -1 or 1
        P = { pts = pts, bar = bar, off = off }
        sel, msg = nil, #dice > 0 and "Game resumed — your move" or "Game resumed — roll"
        return true
    end
    -- the legal moves for the dice left, worked out once per position
    local legalCache, legalSide
    local function legal(s)
        if not legalCache or legalSide ~= s then legalCache, legalSide = legalMoves(P, s, dice), s end
        return legalCache
    end
    local function anyMove(s) return #legal(s) > 0 end
    local function cnt(s, b) local v = pts[b] * s; return v > 0 and v or 0 end
    local function oppCnt(s, b) local v = -pts[b] * s; return v > 0 and v or 0 end
    local function useDie(d) legalCache = nil for i, x in ipairs(dice) do if x == d then table.remove(dice, i) return end end end
    local function roll() legalCache = nil local a, b = math.random(6), math.random(6); dice = a == b and { a, a, a, a } or { a, b } end
    local function checkWin()
        if off[1] == 15 then stats.w = stats.w + 1; st:saveSetting("stats", stats); st:flush(); K.info("You win! (" .. stats.w .. "–" .. stats.l .. ")"); setup(); return true end
        if off[2] == 15 then stats.l = stats.l + 1; st:saveSetting("stats", stats); st:flush(); K.info("Computer wins. (" .. stats.w .. "–" .. stats.l .. ")"); setup(); return true end
    end
    local function cpuTurn()
        roll()
        local s = -1
        local log = {}
        while #dice > 0 and anyMove(s) do
            local best, bs
            for _, m in ipairs(legal(s)) do
                local from, to, d = m[1], m[2], m[3]
                do
                    local sc = math.random() * 0.5
                    if to == 0 then sc = sc + 8 else
                        local b = own(s, to)
                        if oppCnt(s, b) == 1 then sc = sc + 10 end
                        if cnt(s, b) == 1 then sc = sc + 6 end -- make a point
                        if cnt(s, b) == 0 then sc = sc - 3 end -- leaves a blot
                        sc = sc + (from - to) * 0.1
                    end
                    if from ~= 25 and cnt(s, own(s, from)) == 2 then sc = sc - 2 end
                    if from == 25 then sc = sc + 20 end
                    if not bs or sc > bs then best, bs = { from, to, d }, sc end
                end
            end
            apply(P, s, best[1], best[2]); useDie(best[3])
            log[#log + 1] = best[3]
        end
        dice = {}; legalCache = nil
        msg = "Computer moved (" .. table.concat(log, ", ") .. ") — your roll"
        if not checkWin() then turn = 1; save() end
        G.redraw()
    end
    local function endTurnIfDone()
        if #dice == 0 or not anyMove(1) then
            if #dice > 0 then msg = "No legal moves left" end
            dice = {}; legalCache = nil
            if checkWin() then G.redraw(true) return end
            turn = -1; save()
            G.redraw()
            require("ui/uimanager"):scheduleIn(1.2, cpuTurn)
        end
    end
    -- geometry: board index -> column & half
    local function pointPos(b, w, h)
        local pw = math.floor((w - 60) / 13)
        local col, top
        if b <= 12 then col, top = 12 - b, false else col, top = b - 13, true end
        return col * pw + (col >= 6 and pw or 0), top, pw
    end
    local function paint(bb, x, y, w, h)
        local bh = h - 120
        K.fill(bb, x, y, w, bh, K.C.felt)
        local pw = math.floor((w - 60) / 13)
        K.fill(bb, x + 6 * pw, y, pw, bh, K.C.brown)
        local targets = {}
        if sel and turn == 1 then for _, m in ipairs(legal(1)) do if m[1] == sel then targets[m[2]] = true end end end
        for b = 1, 24 do
            local px, top = pointPos(b, w, h)
            local tip = math.floor(bh * 0.42)
            local col = (b % 2 == 0) and K.C.lbrown or K.C.red
            if top then K.poly(bb, { x + px, y, x + px + pw, y, x + px + pw / 2, y + tip }, col)
            else K.poly(bb, { x + px, y + bh, x + px + pw, y + bh, x + px + pw / 2, y + bh - tip }, col) end
            if targets[own(1, b)] then K.ring(bb, x + px + pw / 2, top and (y + tip + 30) or (y + bh - tip - 30), 18, K.C.yellow, 6) end
            local n = math.abs(pts[b])
            local r = math.floor(pw * 0.45)
            for k = 1, math.min(n, 5) do
                local cy = top and (y + r + (k - 1) * 2 * r) or (y + bh - r - (k - 1) * 2 * r)
                K.disc(bb, x + px + pw / 2, cy, r, pts[b] > 0 and K.WHITE or K.C.red, (sel == b and pts[b] > 0) and K.C.yellow or K.BLACK, (sel == b and pts[b] > 0) and 6 or 3)
                if k == 5 and n > 5 then K.drawText(bb, n, math.floor(r), x + px, cy - r, pw, 2 * r, pts[b] > 0 and K.BLACK or K.WHITE, true) end
            end
            K.drawText(bb, b, 18, x + px, top and (y + bh / 2 - 40) or (y + bh / 2 + 10), pw, 26, K.WHITE)
        end
        if bar[1] > 0 then K.disc(bb, x + 6.5 * pw, y + bh / 2 + 60, pw * 0.45, K.WHITE, sel == 25 and K.C.yellow or K.BLACK, 4); K.drawText(bb, bar[1], 26, x + 6 * pw, y + bh / 2 + 40, pw, 40, K.BLACK, true) end
        if bar[2] > 0 then K.disc(bb, x + 6.5 * pw, y + bh / 2 - 60, pw * 0.45, K.C.red, K.BLACK, 3); K.drawText(bb, bar[2], 26, x + 6 * pw, y + bh / 2 - 80, pw, 40, K.WHITE, true) end
        -- bear-off tray
        K.fill(bb, x + 13 * pw, y, w - 13 * pw, bh, targets[0] and K.C.lyellow or K.C.lbrown)
        K.drawText(bb, "OFF", 20, x + 13 * pw, y + bh / 2 - 20, w - 13 * pw, 40, K.BLACK, true)
        K.drawText(bb, off[1], 30, x + 13 * pw, y + bh - 60, w - 13 * pw, 50, K.BLACK, true)
        K.drawText(bb, off[2], 30, x + 13 * pw, y + 10, w - 13 * pw, 50, K.C.red, true)
        local dx = x + 20
        for _, d in ipairs(dice) do K.rbox(bb, dx, y + bh + 20, 80, 80, K.WHITE, K.BLACK, 3, 12); K.drawText(bb, d, 48, dx, y + bh + 20, 80, 80, K.BLACK, true); dx = dx + 96 end
        K.drawTextL(bb, msg or "", 26, x + 420, y + bh + 45, K.BLACK)
    end
    local function tap(tx, ty)
        if turn ~= 1 or #dice == 0 then return end
        local w, h = G.bw, G.bh
        local bh = h - 120
        local pw = math.floor((w - 60) / 13)
        if ty > bh then return end
        local hit
        if tx >= 13 * pw then hit = 0
        elseif tx >= 6 * pw and tx < 7 * pw then hit = 25
        else
            for b = 1, 24 do local px, top = pointPos(b, w, h); if tx >= px and tx < px + pw and ((top and ty < bh / 2) or (not top and ty >= bh / 2)) then hit = b end end
        end
        if not hit then return end
        if sel then
            local target = hit == 0 and 0 or (hit == 25 and nil or own(1, hit))
            for _, m in ipairs(legal(1)) do
                if target and m[1] == sel and m[2] == target then
                    apply(P, 1, sel, target); useDie(m[3]); sel = nil; msg = nil
                    save(); G.redraw(); endTurnIfDone(); return
                end
            end
        end
        if hit == 25 and bar[1] > 0 then sel = 25 elseif hit >= 1 and hit <= 24 and pts[hit] > 0 then sel = hit else sel = nil end
        G.redraw()
    end
    if not restore() then setup() end
    legalCache = nil
    G = K.game{ title = "Backgammon", color = K.C.brown, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lbrown, callback = function()
            if turn ~= 1 or #dice > 0 then return end
            roll(); msg = "Tap a white checker, then a highlighted point"; save()
            if not anyMove(1) then msg = "Rolled " .. table.concat(dice, ", ") .. " — no moves"; G.redraw(); dice = {}; legalCache = nil; turn = -1; save(); require("ui/uimanager"):scheduleIn(1.5, cpuTurn); return end
            G.redraw() end },
          { text = "New game", callback = function() setup(); legalCache = nil; G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Backgammon", "You are white, moving from point 24 down to 1 and bearing off from your home (1–6). Roll, then move one checker per die (doubles give four moves). You must play both dice if you can; if only one can be played, it must be the larger one when possible. You can't land on a point holding two or more red checkers; landing on a single red checker hits it to the bar. Checkers on the bar must re-enter first. Once all 15 are home, bear them off with exact (or higher, from the back) rolls. First to bear off all wins.") end } } } }
    G.set(string.format("Wins %d – losses %d", stats.w, stats.l)); G.show()
    if turn == -1 then require("ui/uimanager"):scheduleIn(1.2, cpuTurn) end
end

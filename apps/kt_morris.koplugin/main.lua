-- Nine Men's Morris: Mills strategy board game vs computer or a friend
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.morris = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("morris")
    local vsCpu = st:readSetting("cpu", true)
    local PTS = { { 1, 1 }, { 4, 1 }, { 7, 1 }, { 2, 2 }, { 4, 2 }, { 6, 2 }, { 3, 3 }, { 4, 3 }, { 5, 3 }, { 1, 4 }, { 2, 4 }, { 3, 4 },
        { 5, 4 }, { 6, 4 }, { 7, 4 }, { 3, 5 }, { 4, 5 }, { 5, 5 }, { 2, 6 }, { 4, 6 }, { 6, 6 }, { 1, 7 }, { 4, 7 }, { 7, 7 } }
    local MILLS = { { 1, 2, 3 }, { 4, 5, 6 }, { 7, 8, 9 }, { 10, 11, 12 }, { 13, 14, 15 }, { 16, 17, 18 }, { 19, 20, 21 }, { 22, 23, 24 },
        { 1, 10, 22 }, { 4, 11, 19 }, { 7, 12, 16 }, { 2, 5, 8 }, { 17, 20, 23 }, { 9, 13, 18 }, { 6, 14, 21 }, { 3, 15, 24 } }
    local ADJ = {}
    for _, m in ipairs(MILLS) do
        for k = 1, 2 do
            local a, b = m[k], m[k + 1]
            ADJ[a] = ADJ[a] or {}; ADJ[b] = ADJ[b] or {}
            ADJ[a][#ADJ[a] + 1] = b; ADJ[b][#ADJ[b] + 1] = a
        end
    end
    local b, toPlace, onBoard, turn, phase, sel, G
    local function setup()
        b = {} for i = 1, 24 do b[i] = 0 end
        toPlace, onBoard, turn, phase, sel = { 9, 9 }, { 0, 0 }, 1, "move", nil
    end
    local function inMill(i)
        local c = b[i]
        if c == 0 then return false end
        for _, m in ipairs(MILLS) do if (m[1] == i or m[2] == i or m[3] == i) and b[m[1]] == c and b[m[2]] == c and b[m[3]] == c then return true end end
        return false
    end
    local function canRemove(i)
        if b[i] ~= 3 - turn then return false end
        if not inMill(i) then return true end
        for j = 1, 24 do if b[j] == 3 - turn and not inMill(j) then return false end end
        return true
    end
    local function canMove(from, to)
        if b[to] ~= 0 then return false end
        if onBoard[turn] == 3 and toPlace[turn] == 0 then return true end
        for _, a in ipairs(ADJ[from]) do if a == to then return true end end
        return false
    end
    local function hasMoves(p)
        if toPlace[p] > 0 then return true end
        for i = 1, 24 do if b[i] == p then
            if onBoard[p] == 3 then return true end
            for _, a in ipairs(ADJ[i]) do if b[a] == 0 then return true end end
        end end
        return false
    end
    local function afterPlace(i)
        if inMill(i) then phase = "remove" return end
        turn = 3 - turn
    end
    local function checkEnd()
        local o = 3 - turn
        if toPlace[o] == 0 and (onBoard[o] < 3 or not hasMoves(o)) then
            K.info((turn == 1 and "White" or "Black") .. " wins!")
            return true
        end
    end
    local function doRemove(i)
        b[i] = 0; onBoard[3 - turn] = onBoard[3 - turn] - 1
        phase = "move"
        local over = checkEnd()
        turn = 3 - turn
        return over
    end
    local function cpu()
        if turn ~= 2 then return end
        local function score(i) -- placing/moving to i
            local s = math.random()
            b[i] = 2; if inMill(i) then s = s + 10 end; b[i] = 0
            b[i] = 1; if inMill(i) then s = s + 6 end; b[i] = 0
            return s
        end
        if toPlace[2] > 0 then
            local best, bs
            for i = 1, 24 do if b[i] == 0 then local s = score(i); if not bs or s > bs then best, bs = i, s end end end
            b[best] = 2; toPlace[2] = toPlace[2] - 1; onBoard[2] = onBoard[2] + 1
            afterPlace(best)
        else
            local best, bs
            for f = 1, 24 do if b[f] == 2 then
                for t = 1, 24 do if canMove(f, t) then
                    b[f] = 0; local s = score(t); b[f] = 2
                    if not bs or s > bs then best, bs = { f, t }, s end
                end end
            end end
            if not best then K.info("Computer is blocked — you win!"); return end
            b[best[1]] = 0; b[best[2]] = 2
            afterPlace(best[2])
        end
        if phase == "remove" then
            local pick
            for i = 1, 24 do if canRemove(i) then if not pick or math.random() < 0.3 then pick = i end end end
            if pick then doRemove(pick) else phase = "move"; turn = 1 end
        end
    end
    local function status()
        local who = turn == 1 and "White" or "Black"
        local s
        if phase == "remove" then s = who .. ": remove an opponent piece"
        elseif toPlace[turn] > 0 then s = who .. ": place a piece (" .. toPlace[turn] .. " left)"
        else s = who .. (sel and ": tap destination" or ": tap a piece to move") end
        G.set(s .. string.format("   ⚪%d ⚫%d", onBoard[1] + toPlace[1], onBoard[2] + toPlace[2]))
    end
    local function geo(w, h)
        local S = math.min(w, h)
        local u = math.floor(S / 8)
        return u, math.floor((w - S) / 2), math.floor((h - S) / 2)
    end
    local function paint(bb, x, y, w, h)
        local u, ox, oy = geo(w, h)
        local function P(i) return x + ox + PTS[i][1] * u, y + oy + PTS[i][2] * u end
        K.fill(bb, x + ox + u / 2, y + oy + u / 2, 7 * u, 7 * u, K.C.wood)
        for _, m in ipairs(MILLS) do local x1, y1 = P(m[1]); local x2, y2 = P(m[3]); K.line(bb, x1, y1, x2, y2, 6, K.C.brown) end
        for i = 1, 24 do
            local px, py = P(i)
            if b[i] == 0 then K.circle(bb, px, py, 12, K.C.brown)
            else
                K.disc(bb, px, py, math.floor(u * 0.38), b[i] == 1 and K.WHITE or K.BLACK, sel == i and K.C.red or K.BLACK, sel == i and 8 or 3)
                if phase == "remove" and canRemove(i) then K.ring(bb, px, py, math.floor(u * 0.45), K.C.red, 5) end
            end
        end
    end
    local function tap(tx, ty)
        if vsCpu and turn == 2 then return end
        local u, ox, oy = geo(G.bw, G.bh)
        local hit
        for i = 1, 24 do
            local px, py = ox + PTS[i][1] * u, oy + PTS[i][2] * u
            if math.abs(tx - px) < u * 0.45 and math.abs(ty - py) < u * 0.45 then hit = i end
        end
        if not hit then return end
        if phase == "remove" then
            if canRemove(hit) then doRemove(hit) else return end
        elseif toPlace[turn] > 0 then
            if b[hit] ~= 0 then return end
            b[hit] = turn; toPlace[turn] = toPlace[turn] - 1; onBoard[turn] = onBoard[turn] + 1
            afterPlace(hit)
        else
            if b[hit] == turn then sel = hit
            elseif sel and canMove(sel, hit) then b[sel] = 0; b[hit] = turn; sel = nil; afterPlace(hit); if phase ~= "remove" and checkEnd() then end
            else return end
        end
        status(); G.redraw()
        if vsCpu and turn == 2 and phase ~= "remove" then require("ui/uimanager"):scheduleIn(0.8, function() cpu(); status(); G.redraw() end) end
    end
    setup()
    -- take back: restores the position before your last move (and the computer's answer to it)
    local U = K.undo(function() return { b = b, toPlace = toPlace, onBoard = onBoard, turn = turn, phase = phase } end, 300, function(t) b, toPlace, onBoard, turn, phase, sel = t.b, t.toPlace, t.onBoard, t.turn, t.phase, nil end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup)
    G = K.game{ keep = { app = "morris",
        get = function() if vsCpu and turn == 2 then return false end return { vsCpu = vsCpu, b = b, toPlace = toPlace, onBoard = onBoard, turn = turn, phase = phase } end,
        set = function(t) if t.vsCpu ~= vsCpu or type(t.b) ~= "table" or type(t.toPlace) ~= "table" then return false end b, toPlace, onBoard, turn, phase, sel = t.b, t.toPlace, t.onBoard, t.turn, t.phase, nil end },
        title = "Nine Men's Morris", color = K.C.brown, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if vsCpu and turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New", callback = function() setup(); status(); G.redraw(true) end },
          { text = vsCpu and "vs CPU" or "2 players", callback = function() vsCpu = not vsCpu; st:saveSetting("cpu", vsCpu); st:flush(); G.buttons[1][2]:setText(vsCpu and "vs CPU" or "2 players", G.buttons[1][2].width); setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Nine Men's Morris", "Each player has 9 pieces. First place them one at a time, then move them along the lines to an adjacent empty point. Three in a row along a line is a mill: remove one of the opponent's pieces (not from a mill, unless all are in mills). With only 3 pieces left you may jump anywhere. A player with 2 pieces or no moves loses.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_morris", is_doc_only = false }

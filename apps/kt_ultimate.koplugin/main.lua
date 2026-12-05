-- Ultimate Tic-Tac-Toe: Nine boards in one: your move picks the opponent's board. vs CPU or 2 players
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ultimate = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("ultimate")
    local vsCpu = st:readSetting("cpu", true)
    local cells, small, nextB, turn, winner, G
    local LINES = { { 1, 2, 3 }, { 4, 5, 6 }, { 7, 8, 9 }, { 1, 4, 7 }, { 2, 5, 8 }, { 3, 6, 9 }, { 1, 5, 9 }, { 3, 5, 7 } }
    local function lineWin(t)
        for _, l in ipairs(LINES) do if t[l[1]] > 0 and t[l[1]] < 3 and t[l[1]] == t[l[2]] and t[l[2]] == t[l[3]] then return t[l[1]] end end
        for i = 1, 9 do if t[i] == 0 then return 0 end end
        return 3 -- draw
    end
    local function setup()
        cells, small = {}, {}
        for b = 1, 9 do cells[b] = {} for i = 1, 9 do cells[b][i] = 0 end small[b] = 0 end
        nextB, turn, winner = nil, 1, 0
    end
    local function legal(b, i) return winner == 0 and small[b] == 0 and cells[b][i] == 0 and (not nextB or nextB == b) end
    local function move(b, i)
        cells[b][i] = turn
        small[b] = lineWin(cells[b])
        winner = lineWin(small)
        nextB = small[i] == 0 and i or nil
        turn = 3 - turn
    end
    local function cpu()
        local moves = {}
        for b = 1, 9 do for i = 1, 9 do if legal(b, i) then moves[#moves + 1] = { b, i } end end end
        if #moves == 0 then return end
        local best, bs = moves[1], -1e9
        for _, m in ipairs(moves) do
            local b, i = m[1], m[2]
            local sc = math.random()
            cells[b][i] = turn
            if lineWin(cells[b]) == turn then sc = sc + 10
                local save = small[b]; small[b] = turn; if lineWin(small) == turn then sc = sc + 100 end; small[b] = save end
            cells[b][i] = 3 - turn
            if lineWin(cells[b]) == 3 - turn then sc = sc + 6 end
            cells[b][i] = 0
            if small[i] ~= 0 then sc = sc - 4 end -- gives free choice
            if i == 5 then sc = sc + 1 end
            if sc > bs then best, bs = m, sc end
        end
        move(best[1], best[2])
    end
    local function status()
        if winner == 1 then G.set("✕ wins the game!") elseif winner == 2 then G.set("◯ wins the game!") elseif winner == 3 then G.set("Draw!")
        else G.set((turn == 1 and "✕" or "◯") .. " to move" .. (nextB and (" — in board " .. nextB) or " — any board")) end
    end
    local function paint(bb, x, y, w, h)
        local S = math.min(w, h)
        local ox, oy = x + math.floor((w - S) / 2), y + math.floor((h - S) / 2)
        local bs = math.floor(S / 3)
        local cs = math.floor((bs - 24) / 3)
        for b = 1, 9 do
            local bx, by = ox + ((b - 1) % 3) * bs, oy + math.floor((b - 1) / 3) * bs
            local active = winner == 0 and small[b] == 0 and (not nextB or nextB == b)
            K.fill(bb, bx + 6, by + 6, bs - 12, bs - 12, small[b] == 1 and K.C.lred or (small[b] == 2 and K.C.lblue or (active and K.C.lyellow or K.WHITE)))
            for i = 1, 9 do
                local cx, cy = bx + 12 + ((i - 1) % 3) * cs, by + 12 + math.floor((i - 1) / 3) * cs
                K.border(bb, cx, cy, cs, cs, 2, K.GRAY)
                local v = cells[b][i]
                if v == 1 then K.drawText(bb, "✕", math.floor(cs * 0.7), cx, cy, cs, cs, K.C.red, true)
                elseif v == 2 then K.ring(bb, cx + math.floor(cs / 2), cy + math.floor(cs / 2), math.floor(cs * 0.3), K.C.blue, 6) end
            end
            if small[b] == 1 then K.drawText(bb, "✕", math.floor(bs * 0.8), bx, by, bs, bs, K.C.red, true)
            elseif small[b] == 2 then K.ring(bb, bx + math.floor(bs / 2), by + math.floor(bs / 2), math.floor(bs * 0.32), K.C.blue, 14) end
            K.border(bb, bx + 3, by + 3, bs - 6, bs - 6, 5, K.BLACK)
        end
    end
    local function tap(tx, ty)
        if vsCpu and turn == 2 then return end
        local S = math.min(G.bw, G.bh)
        local ox, oy = math.floor((G.bw - S) / 2), math.floor((G.bh - S) / 2)
        local bs = math.floor(S / 3)
        local cs = math.floor((bs - 24) / 3)
        local bc, br = math.floor((tx - ox) / bs), math.floor((ty - oy) / bs)
        if bc < 0 or bc > 2 or br < 0 or br > 2 then return end
        local b = br * 3 + bc + 1
        local ic = math.floor((tx - ox - bc * bs - 12) / cs)
        local ir = math.floor((ty - oy - br * bs - 12) / cs)
        if ic < 0 or ic > 2 or ir < 0 or ir > 2 then return end
        local i = ir * 3 + ic + 1
        if not legal(b, i) then return end
        move(b, i)
        status(); G.redraw()
        if vsCpu and winner == 0 then require("ui/uimanager"):scheduleIn(0.8, function() cpu(); status(); G.redraw() end) end
    end
    setup()
    -- take back: restores the position before your last move (and the computer's answer to it)
    local U = K.undo(function() return { cells = cells, small = small, nextB = nextB, turn = turn, winner = winner } end, 300, function(t) cells, small, nextB, turn, winner = t.cells, t.small, t.nextB, t.turn, t.winner end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup)
    G = K.game{ keep = { app = "ultimate",
        get = function() if winner ~= 0 then return nil end if vsCpu and turn == 2 then return false end return { vsCpu = vsCpu, cells = cells, small = small, nextB = nextB, turn = turn } end,
        set = function(t) if t.vsCpu ~= vsCpu or type(t.cells) ~= "table" or type(t.small) ~= "table" then return false end cells, small, nextB, turn, winner = t.cells, t.small, t.nextB, t.turn or 1, 0 end },
        title = "Ultimate Tic-Tac-Toe", color = K.C.red, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if vsCpu and turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New", callback = function() setup(); status(); G.redraw(true) end },
          { text = vsCpu and "vs CPU" or "2 players", callback = function() vsCpu = not vsCpu; st:saveSetting("cpu", vsCpu); st:flush(); G.buttons[1][2]:setText(vsCpu and "vs CPU" or "2 players", G.buttons[1][2].width); setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Ultimate Tic-Tac-Toe", "Win three small boards in a row. The cell you play in decides which small board your opponent must play in next (highlighted yellow). If that board is already won or full, they may play anywhere.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ultimate", is_doc_only = false }

-- Qubic: 3-D tic-tac-toe on a 4x4x4 cube: four in a line through any layer or diagonal. vs CPU
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.qubic = function(on_close)
    local K = require("ktkit")
    K.seed()
    local b, turn, winner, last, G
    local LINES = {}
    local function id(l, r, c) return l * 16 + r * 4 + c + 1 end
    do
        local dirs = {}
        for dl = -1, 1 do for dr = -1, 1 do for dc = -1, 1 do if dl ~= 0 or dr ~= 0 or dc ~= 0 then dirs[#dirs + 1] = { dl, dr, dc } end end end end
        local seen = {}
        for l = 0, 3 do for r = 0, 3 do for c = 0, 3 do for _, d in ipairs(dirs) do
            local el, er, ec = l + 3 * d[1], r + 3 * d[2], c + 3 * d[3]
            if el >= 0 and el <= 3 and er >= 0 and er <= 3 and ec >= 0 and ec <= 3 then
                local line = {}
                for k = 0, 3 do line[#line + 1] = id(l + k * d[1], r + k * d[2], c + k * d[3]) end
                local key = math.min(line[1], line[4]) .. "-" .. math.max(line[1], line[4])
                if not seen[key] then seen[key] = true; LINES[#LINES + 1] = line end
            end
        end end end end
    end
    local function setup() b = {} for i = 1, 64 do b[i] = 0 end turn, winner, last = 1, nil, nil end
    local function check()
        for _, l in ipairs(LINES) do local v = b[l[1]]; if v > 0 and b[l[2]] == v and b[l[3]] == v and b[l[4]] == v then return v, l end end
        for i = 1, 64 do if b[i] == 0 then return nil end end
        return 3
    end
    local winline
    local function cpu()
        local best, bs
        for i = 1, 64 do if b[i] == 0 then
            local sc = math.random()
            for _, l in ipairs(LINES) do
                local has = false
                for _, k in ipairs(l) do if k == i then has = true end end
                if has then
                    local mine, theirs = 0, 0
                    for _, k in ipairs(l) do if b[k] == 2 then mine = mine + 1 elseif b[k] == 1 then theirs = theirs + 1 end end
                    if theirs == 0 then sc = sc + ({ 1, 4, 30, 1000 })[mine + 1] end
                    if mine == 0 then sc = sc + ({ 1, 3, 25, 500 })[theirs + 1] end
                end
            end
            if not bs or sc > bs then best, bs = i, sc end
        end end
        if best then b[best] = 2; last = best end
        winner, winline = check()
        turn = 1
    end
    local function status()
        if winner then G.set(winner == 1 and "You win! Four in a row." or (winner == 2 and "Computer wins." or "Draw!")) else G.set(turn == 1 and "Your move (X)" or "Computer thinking…") end
    end
    local function geo(w, h) local bs = math.floor(math.min(w / 2, h / 2)) - 10; return bs, math.floor(bs / 4) end
    local function paint(bb, x, y, w, h)
        local bs, cs = geo(w, h)
        local onLine = {}
        if winline then for _, k in ipairs(winline) do onLine[k] = true end end
        for l = 0, 3 do
            local ox, oy = x + (l % 2) * (bs + 20), y + math.floor(l / 2) * (bs + 20)
            K.drawTextL(bb, "Layer " .. (l + 1), 22, ox, oy - 2, K.DARK)
            oy = oy + 24
            K.fill(bb, ox, oy, bs, bs - 24, K.LSEQ[l + 1])
            for r = 0, 3 do for c = 0, 3 do
                local i = id(l, r, c)
                local cx, cy = ox + c * cs, oy + r * (cs - 6)
                K.border(bb, cx, cy, cs, cs - 6, 2, K.GRAY)
                if onLine[i] then K.fill(bb, cx + 3, cy + 3, cs - 6, cs - 12, K.C.yellow) end
                if b[i] == 1 then K.drawText(bb, "✕", math.floor(cs * 0.6), cx, cy, cs, cs - 6, K.C.red, true)
                elseif b[i] == 2 then K.ring(bb, cx + cs / 2, cy + (cs - 6) / 2, cs * 0.3, K.C.blue, 6) end
                if last == i then K.border(bb, cx + 2, cy + 2, cs - 4, cs - 10, 4, K.BLACK) end
            end end
        end
    end
    local function tap(tx, ty)
        if turn ~= 1 or winner then return end
        local bs, cs = geo(G.bw, G.bh)
        local l = (tx >= bs + 20 and 1 or 0) + (ty >= bs + 20 and 2 or 0)
        local ox, oy = (l % 2) * (bs + 20), math.floor(l / 2) * (bs + 20) + 24
        local c, r = math.floor((tx - ox) / cs), math.floor((ty - oy) / (cs - 6))
        if c < 0 or c > 3 or r < 0 or r > 3 then return end
        local i = id(l, r, c)
        if b[i] ~= 0 then return end
        b[i] = 1; last = i
        winner, winline = check()
        if not winner then turn = 2; status(); G.redraw(); require("ui/uimanager"):scheduleIn(0.6, function() cpu(); status(); G.redraw(winner ~= nil) end) return end
        status(); G.redraw(true)
    end
    setup()
    -- take back: restores the position before your last move (and the computer's answer to it)
    local U = K.undo(function() return { b = b, turn = turn, winner = winner, last = last } end, 300, function(t) b, turn, winner, last = t.b, t.turn, t.winner, t.last end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup)
    G = K.game{ keep = { app = "qubic",
        get = function() if winner then return nil end if turn == 2 then return false end return { b = b, last = last } end,
        set = function(t) if type(t.b) ~= "table" or #t.b ~= 64 then return false end b, last, turn, winner = t.b, t.last, 1, nil end },
        title = "Qubic", color = K.C.purple, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if turn == 2 then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then winline = nil; status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() setup(); winline = nil; status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Qubic", "The four boards are the four layers of a 4×4×4 cube. Get four in a straight line — within one layer, straight down through the layers (same square on all four boards), or along any diagonal through the cube. There are 76 possible lines.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_qubic", is_doc_only = false }

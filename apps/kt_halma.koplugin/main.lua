-- Halma: Race your ten pieces into the opposite corner by stepping and chain-jumping, against the computer
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.halma = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("halma")
    local diff = st:readSetting("diff", 2)
    local N = 8
    local B, sel, G, over, moves, targetsCache
    local thinking = false -- the computer's move is scheduled
    local function camp(p, r, c) if p == 1 then return (N - r) + (N - c) <= 3 end return (r - 1) + (c - 1) <= 3 end
    local function reset()
        B = {}
        for r = 1, N do B[r] = {} for c = 1, N do if camp(1, r, c) then B[r][c] = 1 elseif camp(2, r, c) then B[r][c] = 2 end end end
        sel, over, moves = nil, false, 0
    end
    local function reach(r, c)
        local out, seen = {}, { [r * 10 + c] = true }
        for dr = -1, 1 do for dc = -1, 1 do
            local rr, cc = r + dr, c + dc
            if (dr ~= 0 or dc ~= 0) and rr >= 1 and rr <= N and cc >= 1 and cc <= N and not B[rr][cc] then out[#out + 1] = { rr, cc }; seen[rr * 10 + cc] = true end
        end end
        local stack = { { r, c } }
        while #stack > 0 do
            local p = table.remove(stack)
            for dr = -1, 1 do for dc = -1, 1 do
                if dr ~= 0 or dc ~= 0 then
                    local mr, mc, jr, jc = p[1] + dr, p[2] + dc, p[1] + 2 * dr, p[2] + 2 * dc
                    if jr >= 1 and jr <= N and jc >= 1 and jc <= N and B[mr][mc] and not B[jr][jc] and not seen[jr * 10 + jc] then
                        seen[jr * 10 + jc] = true; out[#out + 1] = { jr, jc, jump = true }; stack[#stack + 1] = { jr, jc }
                    end
                end
            end end
        end
        return out
    end
    local function dist(p, r, c) if p == 1 then return math.max(r - 1, c - 1) + (r - 1 + c - 1) * 0.1 end return math.max(N - r, N - c) + (N - r + N - c) * 0.1 end
    local function won(p) for r = 1, N do for c = 1, N do if camp(3 - p, r, c) and B[r][c] ~= p then return false end end end return true end
    local function aiMove()
        local best, bm = -1e9, nil
        for r = 1, N do for c = 1, N do if B[r][c] == 2 then
            for _, t in ipairs(reach(r, c)) do
                local gain = dist(2, r, c) - dist(2, t[1], t[2])
                -- don't abandon progress: small bonus for moving rear pieces
                local v = gain * 10 + dist(2, r, c) * 0.5 + (diff == 1 and math.random() * 14 or math.random() * 2)
                if camp(1, t[1], t[2]) and not camp(1, r, c) then v = v + 3 end
                if camp(1, r, c) and not camp(1, t[1], t[2]) then v = v - 50 end
                if v > best then best, bm = v, { r, c, t[1], t[2] } end
            end
        end end end
        if bm then B[bm[3]][bm[4]] = 2; B[bm[1]][bm[2]] = nil end
        if won(2) then over = "The computer filled your corner first. New game to retry." end
    end
    local function status()
        G.set(over or string.format("Move %d · you are blue (to the top-left) · %s", moves, ({ "easy", "normal" })[diff]))
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local bg = (r + c) % 2 == 0 and K.rgb(0xF4, 0xEC, 0xD8) or K.rgb(0xE4, 0xD8, 0xBC)
            if camp(1, r, c) then bg = K.rgb(0xD8, 0xE4, 0xFF) elseif camp(2, r, c) then bg = K.rgb(0xFF, 0xE0, 0xD0) end
            K.fill(bb, ax, ay, gr.cell, gr.cell, bg)
            local p = B[r][c]
            if p then
                K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.36, p == 1 and K.C.blue or K.C.red)
                K.circle(bb, ax + gr.cell / 2 - gr.cell * 0.1, ay + gr.cell / 2 - gr.cell * 0.1, gr.cell * 0.09, K.WHITE)
            end
            if sel and sel[1] == r and sel[2] == c then K.ring(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.44, K.C.yellow, 6) end
        end end
        if sel then for _, t in ipairs(targetsCache or {}) do local ax, ay = gr.xy(t[1], t[2]); K.circle(bb, x + ax + gr.cell / 2, y + ay + gr.cell / 2, gr.cell * 0.14, t.jump and K.C.purple or K.C.green) end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.DARK)
    end
    local function tap(tx, ty)
        if over then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if B[r][c] == 1 then sel = { r, c }; targetsCache = reach(r, c); G.redraw() return end
        if sel then
            for _, t in ipairs(targetsCache) do
                if t[1] == r and t[2] == c then
                    B[r][c] = 1; B[sel[1]][sel[2]] = nil; sel = nil; moves = moves + 1
                    if won(1) then
                        local bestM = st:readSetting("best")
                        over = "You win in " .. moves .. " moves!" .. ((not bestM or moves < bestM) and " New record ★" or "")
                        if not bestM or moves < bestM then st:saveSetting("best", moves); st:flush() end
                        status(); G.redraw(true) return
                    end
                    status(); G.redraw()
                    thinking = true; UIManager:scheduleIn(0.5, function() thinking = false; aiMove(); status(); G.redraw(over ~= false) end)
                    return
                end
            end
        end
    end
    reset()
    -- take back: the position before your last move (and the computer's answer)
    local U = K.undo(function() return { B = B, moves = moves, over = over } end, 300, function(t) B, moves, over, sel = t.B, t.moves, t.over, nil end)
    reset = (function(f) return function(...) U.reset(); return f(...) end end)(reset)
    G = K.game{ keep = { app = "halma",
        get = function() if over then return nil end if thinking then return false end return { B = B, moves = moves } end,
        set = function(t) if type(t.B) ~= "table" or #t.B ~= N then return false end B, moves, over, sel, targetsCache = t.B, t.moves or 0, false, nil, nil end },
        title = "Halma", color = K.C.blue, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Take back", callback = function() if thinking then G.set("Wait for the computer…"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to take back"); G.redraw() end end }, { text = "New game", callback = function() reset(); status(); G.redraw(true) end },
          { text = "Level…", callback = function() K.choose("Computer", { "Easy (wanders)", "Normal (greedy racer)" }, function(i) diff = i; st:saveSetting("diff", i); st:flush(); status() end) end },
          { text = "Rules", callback = function() K.viewer("Halma", "Move all ten of your blue pieces into the red corner at the top-left before the computer fills your corner.\n\nOn your turn, either step one square in any direction, or jump over any piece (yours or the computer's) to the empty square beyond — and keep jumping as long as you can. Green dots show steps, purple dots show jump destinations.\n\nJumps don't capture anything: building 'ladders' of pieces is the key strategy.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_halma", is_doc_only = false }

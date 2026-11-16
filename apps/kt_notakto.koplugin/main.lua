-- Notakto: tic-tac-toe where everybody plays X on several boards. Complete a line and that board dies; kill the last board and you lose.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.notakto = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local LINES = { { 1, 2, 3 }, { 4, 5, 6 }, { 7, 8, 9 }, { 1, 4, 7 }, { 2, 5, 8 }, { 3, 6, 9 }, { 1, 5, 9 }, { 3, 5, 7 } }
    local function dead(cells, base)
        for _, l in ipairs(LINES) do if cells[base + l[1]] and cells[base + l[2]] and cells[base + l[3]] then return l end end
    end
    local function moves(s)
        local out = {}
        for bi = 1, s.nb do if not s.dead[bi] then
            for i = 1, 9 do if not s.x[(bi - 1) * 9 + i] then out[#out + 1] = { bi, i } end end
        end end
        return out
    end
    local function play(s, m)
        local x, dd = D.copy1(s.x), D.copy1(s.dead)
        x[(m[1] - 1) * 9 + m[2]] = true
        if dead(x, (m[1] - 1) * 9) then dd[m[1]] = true end
        return { x = x, dead = dd, nb = s.nb, turn = 3 - s.turn, last = m }
    end
    local function over(s)
        for bi = 1, s.nb do if not s.dead[bi] then return nil end end
        return s.turn -- the player who killed the last board loses
    end
    local function layout(w, h, nb)
        local cols = nb == 1 and 1 or 2
        local rows = math.ceil(nb / cols)
        local size = math.floor(math.min(w / cols, h / rows) * 0.9)
        local out = {}
        for bi = 1, nb do
            local cr, cc = math.floor((bi - 1) / cols), (bi - 1) % cols
            if nb == 3 and bi == 3 then cc = 0.5 end
            out[bi] = { x = math.floor((w - cols * size) / 2 + cc * size + size * 0.05), y = math.floor((h - rows * size) / 2 + cr * size + size * 0.05), s = math.floor(size * 0.9) }
        end
        return out
    end
    D.run{
        app = "notakto", title = "Notakto", color = K.C.pink, on_close = on_close,
        names = { "First", "Second" }, ai = "mcts", ai_time = { 0.3, 1.2, 3 }, easy_iters = 60,
        options = { { key = "nb", label = "Boards", choices = { "1 board", "2 boards", "3 boards", "4 boards" }, values = { 1, 2, 3, 4 }, default = 3 } },
        rules = "Tic-tac-toe turned inside out. Both players play X, on any board that is still alive. When a board gets three X's in a row it is dead — no more moves there.\n\nWhoever kills the LAST board loses. So avoid completing lines, and try to count ahead: who will be forced to make the final, fatal move?\n\nTap an empty square on a live board.",
        new = function(opt) return { x = {}, dead = {}, nb = opt.nb, turn = 1 } end,
        moves = moves, play = play, over = over,
        status = function(s)
            local n = 0
            for bi = 1, s.nb do if not s.dead[bi] then n = n + 1 end end
            return n .. " board" .. (n == 1 and "" or "s") .. " alive"
        end,
        paint = function(bb, x, y, w, h, s, ui)
            for bi, L in ipairs(layout(w, h, s.nb)) do
                local cs = L.s / 3
                local bx, by = x + L.x, y + L.y
                local dl = dead(s.x, (bi - 1) * 9)
                K.fill(bb, bx, by, L.s, L.s, dl and K.LIGHT or K.WHITE)
                for k = 1, 2 do
                    K.line(bb, bx + k * cs, by + 6, bx + k * cs, by + L.s - 6, 5, K.C.pink)
                    K.line(bb, bx + 6, by + k * cs, bx + L.s - 6, by + k * cs, 5, K.C.pink)
                end
                for i = 1, 9 do
                    if s.x[(bi - 1) * 9 + i] then
                        local cx, cy = bx + ((i - 1) % 3) * cs, by + math.floor((i - 1) / 3) * cs
                        local col = (s.last and s.last[1] == bi and s.last[2] == i) and K.C.red or K.BLACK
                        K.line(bb, cx + cs * 0.22, cy + cs * 0.22, cx + cs * 0.78, cy + cs * 0.78, 8, col)
                        K.line(bb, cx + cs * 0.78, cy + cs * 0.22, cx + cs * 0.22, cy + cs * 0.78, 8, col)
                    end
                end
                if dl then
                    local function ctr(i) return bx + ((i - 1) % 3 + 0.5) * cs, by + (math.floor((i - 1) / 3) + 0.5) * cs end
                    local x0, y0 = ctr(dl[1]) local x1, y1 = ctr(dl[3])
                    K.line(bb, x0, y0, x1, y1, 10, K.C.red)
                    K.drawText(bb, "dead", math.floor(cs * 0.35), bx, by + L.s - cs * 0.45, L.s, cs * 0.45, K.C.red, true)
                end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            for bi, L in ipairs(layout(w, h, s.nb)) do
                if not s.dead[bi] and tx >= L.x and tx < L.x + L.s and ty >= L.y and ty < L.y + L.s then
                    local c = math.floor((tx - L.x) / (L.s / 3)) + 1
                    local r = math.floor((ty - L.y) / (L.s / 3))
                    local i = r * 3 + c
                    if i >= 1 and i <= 9 and not s.x[(bi - 1) * 9 + i] then return { bi, i } end
                end
            end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_notakto", is_doc_only = false }

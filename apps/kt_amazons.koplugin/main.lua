-- Amazons: queens that move like chess queens and shoot burning arrows. Wall off the board; the last to move wins.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.amazons = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local DIRS = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function slides(b, N, r, c, fn)
        for _, d in ipairs(DIRS) do
            local rr, cc = r + d[1], c + d[2]
            while rr >= 1 and rr <= N and cc >= 1 and cc <= N and not b[rr][cc] do
                fn(rr, cc); rr, cc = rr + d[1], cc + d[2]
            end
        end
    end
    local function moves(s)
        local b, N, out = s.b, s.n, {}
        for r = 1, N do for c = 1, N do if b[r][c] == s.turn then
            b[r][c] = nil
            slides(b, N, r, c, function(tr, tc)
                slides(b, N, tr, tc, function(ar, ac) out[#out + 1] = { r, c, tr, tc, ar, ac } end)
            end)
            b[r][c] = s.turn
        end end end
        return out
    end
    -- queen-distance territory: cells reached sooner by one side count for it
    local function dist(b, N, p)
        local d, q, h = {}, {}, 1
        for r = 1, N do d[r] = {} for c = 1, N do if b[r][c] == p then d[r][c] = 0; q[#q + 1] = r * 16 + c end end end
        while h <= #q do
            local v = q[h]; h = h + 1
            local r, c = math.floor(v / 16), v % 16
            local nd = d[r][c] + 1
            slides(b, N, r, c, function(rr, cc) if not d[rr][cc] then d[rr][cc] = nd; q[#q + 1] = rr * 16 + cc end end)
        end
        return d
    end
    local function eval(s)
        local b, N = s.b, s.n
        local d1, d2 = dist(b, N, 1), dist(b, N, 2)
        local t = 0
        for r = 1, N do for c = 1, N do if not b[r][c] then
            local a, z = d1[r][c], d2[r][c]
            if a and (not z or a < z) then t = t + 1 elseif z and (not a or z < a) then t = t - 1
            elseif a then t = t + (s.turn == 1 and 0.2 or -0.2) end
        end end end
        return t
    end
    local SEL, ARROW = K.C.yellow, K.C.orange
    D.run{
        app = "amazons", title = "Amazons", color = K.C.green, on_close = on_close,
        names = { "White", "Black" }, noise = 3, ai = "ab", ai_time = { 0.3, 1.5, 4 }, ai_depth = { 1, 2, 3 },
        options = { { key = "n", label = "Board", choices = { "6×6 (quick)", "8×8", "10×10 (classic)" }, values = { 6, 8, 10 }, default = 2 } },
        rules = "Each turn has two parts: move one of your amazons like a chess queen (any distance in a straight or diagonal line, never through anything), then from where it lands shoot an arrow, again like a queen. The arrow burns that square for the rest of the game.\n\nNothing ever gets captured; the board just fills up. The first player who cannot make a full move loses — so fence off a big region for your own amazons and trap the others.\n\nTap an amazon, tap where it goes, then tap where the arrow lands.",
        new = function(opt)
            local N = opt.n
            local b = D.grid(N, N, nil)
            local a = math.floor((N - 1) / 3)
            for _, rc in ipairs({ { a + 1, 1 }, { 1, a + 1 }, { 1, N - a }, { a + 1, N } }) do
                b[rc[1]][rc[2]] = 2
                b[N + 1 - rc[1]][rc[2]] = 1
            end
            return { b = b, n = N, turn = 1 }
        end,
        moves = moves,
        play = function(s, m)
            local b = D.copy(s.b)
            b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil; b[m[5]][m[6]] = 3
            return { b = b, n = s.n, turn = 3 - s.turn }
        end,
        over = function() return nil end,
        eval = eval,
        paint = function(bb, x, y, w, h, s, ui)
            local N = s.n
            local gr = K.grid(w, h, N, N)
            local cs = gr.cell
            local mark = {}
            if ui.sel and not ui.to then
                local b = s.b
                b[ui.sel[1]][ui.sel[2]] = nil
                slides(b, N, ui.sel[1], ui.sel[2], function(r, c) mark[r * 16 + c] = K.C.green end)
                b[ui.sel[1]][ui.sel[2]] = s.turn
            elseif ui.to then
                local b = D.copy(s.b)
                b[ui.to[1]][ui.to[2]] = b[ui.sel[1]][ui.sel[2]]; b[ui.sel[1]][ui.sel[2]] = nil
                slides(b, N, ui.to[1], ui.to[2], function(r, c) mark[r * 16 + c] = ARROW end)
            end
            local last = ui.last
            for r = 1, N do for c = 1, N do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                K.fill(bb, ax, ay, cs, cs, (r + c) % 2 == 0 and K.C.lbrown or K.C.wood)
                local p = s.b[r][c]
                if ui.to and ui.sel then
                    if r == ui.sel[1] and c == ui.sel[2] then p = nil elseif r == ui.to[1] and c == ui.to[2] then p = s.turn end
                end
                local cx, cy = ax + cs / 2, ay + cs / 2
                if p == 3 then
                    K.fill(bb, ax + 4, ay + 4, cs - 8, cs - 8, K.DARK)
                    K.drawText(bb, "✕", math.floor(cs * 0.5), ax, ay, cs, cs, K.C.orange, true)
                elseif p then
                    D.stone(K, bb, cx, cy, cs * 0.4, p == 1 and K.WHITE or K.BLACK)
                    K.drawText(bb, "♛", math.floor(cs * 0.45), ax, ay, cs, cs, p == 1 and K.BLACK or K.WHITE, true)
                end
                if mark[r * 16 + c] then D.dot(K, bb, cx, cy, cs * 0.14, mark[r * 16 + c]) end
                if last and not last.pass and ((last[3] == r and last[4] == c) or (last[5] == r and last[6] == c) or (last[1] == r and last[2] == c)) then
                    K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 3, K.C.blue)
                end
                if (ui.sel and ui.sel[1] == r and ui.sel[2] == c and not ui.to) or (ui.to and ui.to[1] == r and ui.to[2] == c) then
                    K.border(bb, ax + 3, ay + 3, cs - 6, cs - 6, 6, SEL)
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local N = s.n
            local r, c = K.grid(w, h, N, N).hit(tx, ty)
            if not r then return end
            if s.b[r][c] == s.turn then ui.sel, ui.to = { r, c }, nil return true end
            if not ui.sel then return end
            local b = s.b
            if not ui.to then
                local ok = false
                b[ui.sel[1]][ui.sel[2]] = nil
                slides(b, N, ui.sel[1], ui.sel[2], function(rr, cc) if rr == r and cc == c then ok = true end end)
                b[ui.sel[1]][ui.sel[2]] = s.turn
                if ok then ui.to = { r, c } else ui.sel = nil end
                return true
            end
            local nb = D.copy(b)
            nb[ui.to[1]][ui.to[2]] = s.turn; nb[ui.sel[1]][ui.sel[2]] = nil
            local ok = false
            slides(nb, N, ui.to[1], ui.to[2], function(rr, cc) if rr == r and cc == c then ok = true end end)
            if ok then return { ui.sel[1], ui.sel[2], ui.to[1], ui.to[2], r, c } end
            ui.sel, ui.to = nil, nil
            return true
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_amazons", is_doc_only = false }

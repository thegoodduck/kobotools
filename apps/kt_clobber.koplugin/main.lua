-- Clobber: a full board, and every move must smash an enemy stone. Whoever makes the last move wins.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.clobber = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local function moves(s)
        local b, out, p = s.b, {}, s.turn
        for r = 1, s.R do for c = 1, s.C do if b[r][c] == p then
            for _, d in ipairs(ORTH) do
                local tr, tc = r + d[1], c + d[2]
                if b[tr] and b[tr][tc] == 3 - p then out[#out + 1] = { r, c, tr, tc } end
            end
        end end end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = false
        return { b = b, R = s.R, C = s.C, turn = 3 - s.turn }
    end
    -- fast random playout on a flat copy
    local function rollout(s)
        local R, C = s.R, s.C
        local b = {}
        for r = 1, R do for c = 1, C do b[(r - 1) * C + c] = s.b[r][c] end end
        local p = s.turn
        local ms = {}
        while true do
            local n = 0
            for i = 1, R * C do if b[i] == p then
                local r = math.floor((i - 1) / C)
                local c = (i - 1) % C
                if r > 0 and b[i - C] == 3 - p then n = n + 1; ms[n] = i * 4 end
                if r < R - 1 and b[i + C] == 3 - p then n = n + 1; ms[n] = i * 4 + 1 end
                if c > 0 and b[i - 1] == 3 - p then n = n + 1; ms[n] = i * 4 + 2 end
                if c < C - 1 and b[i + 1] == 3 - p then n = n + 1; ms[n] = i * 4 + 3 end
            end end
            if n == 0 then return 3 - p end
            local m = ms[math.random(n)]
            local i, d = math.floor(m / 4), m % 4
            local j = d == 0 and i - C or (d == 1 and i + C or (d == 2 and i - 1 or i + 1))
            b[j] = p; b[i] = false
            p = 3 - p
        end
    end
    local COL = { K.WHITE, K.BLACK }
    D.run{
        app = "clobber", title = "Clobber", color = K.DARK, on_close = on_close,
        names = { "White", "Black" }, ai = "mcts", rollout = rollout, ai_time = { 0.25, 1.2, 3 },
        options = { { key = "size", label = "Board", choices = { "5×6 (quick)", "6×6", "7×7", "8×8" }, values = { 56, 66, 77, 88 }, default = 1 } },
        rules = "The board starts completely full in a chequer pattern. On your turn you must CLOBBER: move one of your stones one square up, down, left or right onto an enemy stone, which is removed. Every move is a capture; you can never move onto an empty square.\n\nStones get stranded as the board empties. The player who makes the LAST move wins — if you can't clobber anything on your turn, you lose.\n\nTap one of your stones, then the enemy stone to clobber.",
        new = function(opt)
            local R, C = math.floor(opt.size / 10), opt.size % 10
            local b = {}
            for r = 1, R do b[r] = {} for c = 1, C do b[r][c] = (r + c) % 2 == 0 and 1 or 2 end end
            return { b = b, R = R, C = C, turn = 1 }
        end,
        moves = moves, play = play, over = function() return nil end,
        status = function(s) return #moves(s) .. " moves available" end,
        paint = function(bb, x, y, w, h, s, ui)
            local gr = K.grid(w, h, s.R, s.C)
            local cs = gr.cell
            local tg = {}
            if ui.sel then for _, m in ipairs(moves(s)) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] then tg[m[3] * 16 + m[4]] = true end end end
            for r = 1, s.R do for c = 1, s.C do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                K.fill(bb, ax, ay, cs, cs, (r + c) % 2 == 0 and K.C.lgreen or K.C.lteal)
                local p = s.b[r][c]
                local cx, cy = ax + cs / 2, ay + cs / 2
                if p then D.stone(K, bb, cx, cy, cs * 0.4, COL[p]) end
                if tg[r * 16 + c] then D.mark(K, bb, cx, cy, cs * 0.44, K.C.red) end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.border(bb, ax + 3, ay + 3, cs - 6, cs - 6, 7, K.C.yellow) end
                local m = ui.last
                if m and not m.pass and m[3] == r and m[4] == c then K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 4, K.C.orange) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local r, c = K.grid(w, h, s.R, s.C).hit(tx, ty)
            if not r then return end
            if s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            if ui.sel then for _, m in ipairs(moves(s)) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then return m end end end
            ui.sel = nil
            return true
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_clobber", is_doc_only = false }

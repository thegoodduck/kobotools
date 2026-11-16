-- Fanorona: Madagascar's national game. Capture by charging at a line of enemies or by backing away from it — in long chains.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fanorona = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local R, C = 5, 9
    local ALL = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function inb(r, c) return r >= 1 and r <= R and c >= 1 and c <= C end
    local function dirsAt(r, c) return (r + c) % 2 == 0 and 8 or 4 end
    local function canStep(r, c, d) return d[1] == 0 or d[2] == 0 or (r + c) % 2 == 0 end
    -- captures for the piece at r,c (owner p); filter(d, tr, tc) may reject moves (chain rules)
    local function caps(b, r, c, p, out, filter)
        local o = 3 - p
        for _, d in ipairs(ALL) do
            if canStep(r, c, d) then
                local tr, tc = r + d[1], c + d[2]
                if inb(tr, tc) and not b[tr][tc] and (not filter or filter(d, tr, tc)) then
                    local ar, ac = tr + d[1], tc + d[2]
                    if inb(ar, ac) and b[ar][ac] == o then out[#out + 1] = { r, c, tr, tc, k = "A" } end
                    local wr, wc = r - d[1], c - d[2]
                    if inb(wr, wc) and b[wr][wc] == o then out[#out + 1] = { r, c, tr, tc, k = "W" } end
                end
            end
        end
        return out
    end
    local function moves(s)
        local b, p, out = s.b, s.turn, {}
        if s.chain then
            local ch = s.chain
            caps(b, ch.r, ch.c, p, out, function(d, tr, tc)
                return not (d[1] == ch.dr and d[2] == ch.dc) and not ch.vis[tr * 16 + tc]
            end)
            out[#out + 1] = { stop = true }
            return out
        end
        for r = 1, R do for c = 1, C do if b[r][c] == p then caps(b, r, c, p, out) end end end
        if #out > 0 then return out end
        for r = 1, R do for c = 1, C do if b[r][c] == p then
            for _, d in ipairs(ALL) do
                if canStep(r, c, d) then
                    local tr, tc = r + d[1], c + d[2]
                    if inb(tr, tc) and not b[tr][tc] then out[#out + 1] = { r, c, tr, tc } end
                end
            end
        end end end
        return out
    end
    local function play(s, m)
        if m.stop then return { b = s.b, turn = 3 - s.turn, quiet = s.quiet, n = s.n } end
        local b = D.copy(s.b)
        local p, o = s.turn, 3 - s.turn
        local dr, dc = m[3] - m[1], m[4] - m[2]
        b[m[3]][m[4]] = p; b[m[1]][m[2]] = nil
        local n = { b = b, turn = 3 - p, quiet = s.quiet + 1, n = { s.n[1], s.n[2] } }
        if m.k then
            local r, c, sr, sc
            if m.k == "A" then r, c, sr, sc = m[3] + dr, m[4] + dc, dr, dc else r, c, sr, sc = m[1] - dr, m[2] - dc, -dr, -dc end
            while inb(r, c) and b[r][c] == o do b[r][c] = nil; n.n[o] = n.n[o] - 1; r, c = r + sr, c + sc end
            n.quiet = 0
            local vis = s.chain and D.copy1(s.chain.vis) or { [m[1] * 16 + m[2]] = true }
            vis[m[3] * 16 + m[4]] = true
            local ch = { r = m[3], c = m[4], dr = dr, dc = dc, vis = vis }
            local more = caps(b, m[3], m[4], p, {}, function(d, tr, tc) return not (d[1] == dr and d[2] == dc) and not vis[tr * 16 + tc] end)
            if #more > 0 and n.n[o] > 0 then n.chain, n.turn = ch, p end
        end
        return n
    end
    local function over(s)
        if s.n[1] == 0 then return 2 elseif s.n[2] == 0 then return 1 end
        if s.quiet >= 60 then return 0 end
    end
    local function eval(s) return (s.n[1] - s.n[2]) * 10 end
    local function geom(w, h)
        local cs = math.floor(math.min(w / (C + 0.2), h / (R + 0.2)))
        return cs, math.floor((w - cs * (C - 1)) / 2), math.floor((h - cs * (R - 1)) / 2)
    end
    local COL = { K.WHITE, K.BLACK }
    D.run{
        app = "fanorona", title = "Fanorona", color = K.C.brown, on_close = on_close, square = false,
        names = { "White", "Black" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 15,
        order = function(s, m) return m.k and 1 or (m.stop and -1 or 0) end,
        rules = "Capture every enemy piece. Pieces move one step along a line to an empty point (diagonals only where lines are drawn).\n\nCapturing is the heart of the game and is compulsory when possible:\n• Approach — move TOWARDS an enemy piece so you land right next to it: it is captured, plus every enemy piece directly behind it in that line.\n• Withdrawal — move straight AWAY from an adjacent enemy piece: it and the line behind it are captured.\n\nAfter a capture the same piece may keep capturing, but never in the same direction twice in a row and never back onto a point it already visited this turn. Stop whenever you like by tapping the piece itself.\n\nTap a piece, then its destination. If a move could approach AND withdraw, you'll be asked which. 60 moves without a capture is a draw.",
        new = function()
            local b = D.grid(R, C, nil)
            for c = 1, C do b[1][c] = 2; b[2][c] = 2; b[4][c] = 1; b[5][c] = 1 end
            local mid = { 2, 1, 2, 1, nil, 2, 1, 2, 1 }
            for c = 1, C do b[3][c] = mid[c] end
            return { b = b, turn = 1, quiet = 0, n = { 22, 22 } }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s)
            if s.chain then return "keep capturing, or tap the piece to stop" end
            return string.format("○ %d  ● %d", s.n[1], s.n[2])
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cs, ox, oy = geom(w, h)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + (r - 1) * cs end
            K.fill(bb, x, y, w, h, K.C.lbrown)
            for r = 1, R do local a, b = P(r, 1) local c2 = P(r, C) K.line(bb, a, b, c2, b, 3, K.C.brown) end
            for c = 1, C do local a, b = P(1, c) local _, d2 = P(R, c) K.line(bb, a, b, a, d2, 3, K.C.brown) end
            for r = 1, R do for c = 1, C do if (r + c) % 2 == 0 then
                for _, d in ipairs({ { 1, 1 }, { 1, -1 } }) do
                    if inb(r + d[1], c + d[2]) then
                        local x0, y0 = P(r, c) local x1, y1 = P(r + d[1], c + d[2])
                        K.line(bb, x0, y0, x1, y1, 3, K.C.brown)
                    end
                end
            end end end
            local targets = {}
            local mine = ctx.human(s.turn) and not ctx.thinking()
            local ms = mine and moves(s) or {}
            local sel = s.chain and { s.chain.r, s.chain.c } or ui.sel
            local movable = {}
            for _, m in ipairs(ms) do
                if m[1] then
                    movable[m[1] * 16 + m[2]] = true
                    if sel and m[1] == sel[1] and m[2] == sel[2] then targets[m[3] * 16 + m[4]] = m.k and true or false end
                end
            end
            for r = 1, R do for c = 1, C do
                local cx, cy = P(r, c)
                local p = s.b[r][c]
                if p then D.stone(K, bb, cx, cy, cs * 0.36, COL[p]) end
                if movable[r * 16 + c] and not sel then K.circle(bb, cx, cy, cs * 0.42, K.C.green, 3) end
                local t = targets[r * 16 + c]
                if t ~= nil then D.stone(K, bb, cx, cy, cs * 0.16, t and K.C.orange or K.C.green) end
                if sel and sel[1] == r and sel[2] == c then K.circle(bb, cx, cy, cs * 0.44, K.C.yellow, 6) end
                local m = ui.last
                if m and m[3] == r and m[4] == c then K.circle(bb, cx, cy, cs * 0.12, K.C.red) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h, ctx)
            local cs, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cs + 0.5) + 1
            local r = math.floor((ty - oy) / cs + 0.5) + 1
            if not inb(r, c) then return end
            local ms = moves(s)
            if s.chain then
                if r == s.chain.r and c == s.chain.c then return { stop = true } end
                ui.sel = { s.chain.r, s.chain.c }
            elseif s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            if not ui.sel then return end
            local opts = {}
            for _, m in ipairs(ms) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then opts[#opts + 1] = m end end
            if #opts == 1 then return opts[1] end
            if #opts == 2 then
                K.choose("Which capture?", { "Approach (capture ahead)", "Withdrawal (capture behind)" }, function(i)
                    for _, m in ipairs(opts) do if m.k == (i == 1 and "A" or "W") then ctx.commit(m) end end
                end)
                return true
            end
            if not s.chain then ui.sel = nil end
            return true
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fanorona", is_doc_only = false }

-- Bridges: Hashi puzzle: connect islands with 1 or 2 bridges so every number is satisfied. Levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bridges = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bridges")
    local level = st:readSetting("level", 1)
    local N, isl, br, G -- isl: list {r, c, n}; br[key] = 0/1/2 for neighbouring pairs
    local pairs_
    local function key(a, b) if a > b then a, b = b, a end return a * 1000 + b end
    local function setup()
        N = math.min(11, 6 + math.floor(level / 2))
        local want = math.min(26, 6 + level * 2)
        for _ = 1, 100 do
            local grid = {}
            for r = 1, N do grid[r] = {} end
            isl = {}
            local sol = {}
            local r0, c0 = math.random(N), math.random(N)
            isl[1] = { r = r0, c = c0, n = 0 }; grid[r0][c0] = 1
            local occ = {} -- cells covered by bridges
            local tries = 0
            while #isl < want and tries < 2000 do
                tries = tries + 1
                local from = isl[math.random(#isl)]
                local d = ({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } })[math.random(4)]
                local len = math.random(2, 4)
                local r, c = from.r + d[1] * len, from.c + d[2] * len
                if r >= 1 and r <= N and c >= 1 and c <= N and not grid[r][c] then
                    local ok = true
                    for k = 1, len - 1 do local rr, cc = from.r + d[1] * k, from.c + d[2] * k; if grid[rr][cc] or occ[rr * 100 + cc] then ok = false end end
                    -- no island adjacent to the new one (keeps the puzzle readable)
                    for _, dd in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do local rr, cc = r + dd[1], c + dd[2]; if grid[rr] and grid[rr][cc] then ok = false end end
                    if ok then
                        isl[#isl + 1] = { r = r, c = c, n = 0 }; grid[r][c] = #isl
                        for k = 1, len - 1 do occ[(from.r + d[1] * k) * 100 + from.c + d[2] * k] = true end
                        local fi
                        for i, s in ipairs(isl) do if s == from then fi = i end end
                        local cnt = math.random(3) == 1 and 2 or 1
                        sol[key(fi, #isl)] = cnt
                        from.n = from.n + cnt; isl[#isl].n = isl[#isl].n + cnt
                    end
                end
            end
            if #isl >= want * 0.7 then break end
        end
        -- candidate pairs: nearest island in each direction
        pairs_ = {}
        local at = {}
        for i, s in ipairs(isl) do at[s.r * 100 + s.c] = i end
        for i, s in ipairs(isl) do
            for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                local r, c = s.r + d[1], s.c + d[2]
                while r <= N and c <= N do
                    local j = at[r * 100 + c]
                    if j then pairs_[#pairs_ + 1] = { i, j, d[1] == 0 }; break end
                    r, c = r + d[1], c + d[2]
                end
            end
        end
        br = {}
    end
    local function count(i) local n = 0 for _, p in ipairs(pairs_) do if p[1] == i or p[2] == i then n = n + (br[key(p[1], p[2])] or 0) end end return n end
    local function crosses(p, q)
        local a1, b1, a2, b2 = isl[p[1]], isl[p[2]], isl[q[1]], isl[q[2]]
        if p[3] == q[3] then return false end
        local h, v = p[3] and { a1, b1 } or { a2, b2 }, p[3] and { a2, b2 } or { a1, b1 }
        local hr, hc1, hc2 = h[1].r, math.min(h[1].c, h[2].c), math.max(h[1].c, h[2].c)
        local vc, vr1, vr2 = v[1].c, math.min(v[1].r, v[2].r), math.max(v[1].r, v[2].r)
        return vc > hc1 and vc < hc2 and hr > vr1 and hr < vr2
    end
    local function solved()
        for i, s in ipairs(isl) do if count(i) ~= s.n then return false end end
        -- connected
        local seen, stack = { [1] = true }, { 1 }
        while #stack > 0 do
            local i = table.remove(stack)
            for _, p in ipairs(pairs_) do
                if (br[key(p[1], p[2])] or 0) > 0 then
                    local j = p[1] == i and p[2] or (p[2] == i and p[1] or nil)
                    if j and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                end
            end
        end
        for i = 1, #isl do if not seen[i] then return false end end
        return true
    end
    local function status()
        local done = solved()
        G.set(done and ("Level " .. level .. " solved! → Next") or ("Level " .. level .. " — tap between two islands to add a bridge"))
        -- keep the puzzle in progress so closing the app loses nothing
        if done then st:delSetting("game") else st:saveSetting("game", { level = level, N = N, isl = isl, br = br, pairs = pairs_ }) end
        st:flush()
    end
    local function restore()
        local g = st:readSetting("game")
        if type(g) ~= "table" or g.level ~= level or type(g.isl) ~= "table" or type(g.pairs) ~= "table" then return false end
        N, isl, br, pairs_ = g.N, g.isl, g.br or {}, g.pairs
        return true
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local function ctr(s) local ax, ay = gr.xy(s.r, s.c); return x + ax + gr.cell / 2, y + ay + gr.cell / 2 end
        K.fill(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, K.C.lblue)
        for _, p in ipairs(pairs_) do
            local n = br[key(p[1], p[2])] or 0
            if n > 0 then
                local x1, y1 = ctr(isl[p[1]]); local x2, y2 = ctr(isl[p[2]])
                local off = n == 2 and 9 or 0
                if p[3] then K.line(bb, x1, y1 - off, x2, y2 - off, 6, K.C.brown); if n == 2 then K.line(bb, x1, y1 + off, x2, y2 + off, 6, K.C.brown) end
                else K.line(bb, x1 - off, y1, x2 - off, y2, 6, K.C.brown); if n == 2 then K.line(bb, x1 + off, y1, x2 + off, y2, 6, K.C.brown) end end
            end
        end
        for i, s in ipairs(isl) do
            local cx, cy = ctr(s)
            local c = count(i)
            K.disc(bb, cx, cy, gr.cell * 0.42, c == s.n and K.C.lgreen or (c > s.n and K.C.lred or K.WHITE), K.BLACK, 3)
            K.drawText(bb, s.n, math.floor(gr.cell * 0.5), cx - gr.cell / 2, cy - gr.cell / 2, gr.cell, gr.cell, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local best, bd
        for _, p in ipairs(pairs_) do
            local a, b = isl[p[1]], isl[p[2]]
            local ax, ay = gr.xy(a.r, a.c); local bx, by = gr.xy(b.r, b.c)
            ax, ay, bx, by = ax + gr.cell / 2, ay + gr.cell / 2, bx + gr.cell / 2, by + gr.cell / 2
            local inside = p[3] and (tx > math.min(ax, bx) and tx < math.max(ax, bx) and math.abs(ty - ay) < gr.cell / 2)
                or (not p[3] and ty > math.min(ay, by) and ty < math.max(ay, by) and math.abs(tx - ax) < gr.cell / 2)
            if inside then local d = p[3] and math.abs(ty - ay) or math.abs(tx - ax); if not bd or d < bd then best, bd = p, d end end
        end
        if not best then return end
        local k = key(best[1], best[2])
        local nv = ((br[k] or 0) + 1) % 3
        if nv > 0 then for _, q in ipairs(pairs_) do if (br[key(q[1], q[2])] or 0) > 0 and crosses(best, q) then G.set("Bridges can't cross"); return end end end
        br[k] = nv
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    if not restore() then setup() end
    local U = K.undo(function() return { br } end)
    G = K.game{ title = "Bridges", color = K.C.blue, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for k in pairs(br) do br[k] = nil end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Bridges (Hashi)", "Connect the islands with straight horizontal or vertical bridges. Each island's number says how many bridges touch it. Two islands can share at most two bridges, bridges never cross, and all islands must end up connected. Tap between two islands: 1 bridge → 2 → none. Islands turn green when satisfied.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bridges", is_doc_only = false }

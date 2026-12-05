-- Nurikabe: Shade the sea so every numbered island has exactly that many squares. Generated levels that grow
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nurikabe = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("nurikabe")
    local level = st:readSetting("level", 1)
    local N, clue, s, G, won
    local function inb(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local D4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    local function seaOK(isl)
        -- sea connected and no 2x2 sea block
        for r = 1, N - 1 do for c = 1, N - 1 do if not isl[r][c] and not isl[r + 1][c] and not isl[r][c + 1] and not isl[r + 1][c + 1] then return false end end end
        local start
        local count = 0
        for r = 1, N do for c = 1, N do if not isl[r][c] then count = count + 1; start = start or { r, c } end end end
        if not start then return false end
        local seen, q, qi = { [start[1] * 20 + start[2]] = true }, { start }, 1
        while qi <= #q do
            local p = q[qi]; qi = qi + 1
            for _, d in ipairs(D4) do local rr, cc = p[1] + d[1], p[2] + d[2]; if inb(rr, cc) and not isl[rr][cc] and not seen[rr * 20 + cc] then seen[rr * 20 + cc] = true; q[#q + 1] = { rr, cc } end end
        end
        return #q == count
    end
    local function generate()
        for _ = 1, 400 do
            local isl, owner = {}, {}
            for r = 1, N do isl[r], owner[r] = {}, {} end
            local seeds = {}
            local k = math.floor(N * N / 6) + math.random(0, 2)
            local tries = 0
            while #seeds < k and tries < 500 do
                tries = tries + 1
                local r, c = math.random(N), math.random(N)
                local ok = not isl[r][c]
                for _, d in ipairs(D4) do local rr, cc = r + d[1], c + d[2]; if inb(rr, cc) and isl[rr][cc] then ok = false end end
                if ok then isl[r][c] = true; owner[r][c] = #seeds + 1; seeds[#seeds + 1] = { r, c, size = 1, target = math.random(1, math.min(6, 2 + math.floor(level / 2))) } end
            end
            -- grow islands without touching other islands
            for _ = 1, 8 do
                for id, sd in ipairs(seeds) do
                    if sd.size < sd.target then
                        local cand = {}
                        for r = 1, N do for c = 1, N do if owner[r][c] == id then
                            for _, d in ipairs(D4) do
                                local rr, cc = r + d[1], c + d[2]
                                if inb(rr, cc) and not isl[rr][cc] then
                                    local ok = true
                                    for _, e in ipairs(D4) do local r3, c3 = rr + e[1], cc + e[2]; if inb(r3, c3) and isl[r3][c3] and owner[r3][c3] ~= id then ok = false end end
                                    if ok then cand[#cand + 1] = { rr, cc } end
                                end
                            end
                        end end end
                        if #cand > 0 then local p = cand[math.random(#cand)]; isl[p[1]][p[2]] = true; owner[p[1]][p[2]] = id; sd.size = sd.size + 1 end
                    end
                end
            end
            -- break 2x2 pools with new single islands where possible
            for r = 1, N - 1 do for c = 1, N - 1 do
                if not isl[r][c] and not isl[r + 1][c] and not isl[r][c + 1] and not isl[r + 1][c + 1] then
                    for _, p in ipairs({ { r, c }, { r + 1, c + 1 }, { r, c + 1 }, { r + 1, c } }) do
                        local ok = true
                        for _, d in ipairs(D4) do local rr, cc = p[1] + d[1], p[2] + d[2]; if inb(rr, cc) and isl[rr][cc] then ok = false end end
                        if ok then isl[p[1]][p[2]] = true; owner[p[1]][p[2]] = #seeds + 1; seeds[#seeds + 1] = { p[1], p[2], size = 1 }; break end
                    end
                end
            end end
            if seaOK(isl) then
                clue = {}
                for r = 1, N do clue[r] = {} end
                for id, sd in ipairs(seeds) do
                    local cells = {}
                    for r = 1, N do for c = 1, N do if owner[r][c] == id then cells[#cells + 1] = { r, c } end end end
                    local p = cells[math.random(#cells)]
                    clue[p[1]][p[2]] = #cells
                end
                return true
            end
        end
        return false
    end
    local function setup()
        N = math.min(10, 5 + math.floor((level - 1) / 2))
        if not generate() then N = 5; generate() end
        s = {}
        for r = 1, N do s[r] = {} for c = 1, N do s[r][c] = 0 end end
        won = false
    end
    local function check()
        local isl = {}
        for r = 1, N do isl[r] = {} for c = 1, N do isl[r][c] = s[r][c] ~= 1 end end
        if not seaOK(isl) then return false end
        local seen = {}
        for r = 1, N do for c = 1, N do if isl[r][c] and not seen[r * 20 + c] then
            local q, qi, nums, val = { { r, c } }, 1, 0, 0
            seen[r * 20 + c] = true
            while qi <= #q do
                local p = q[qi]; qi = qi + 1
                if clue[p[1]][p[2]] then nums = nums + 1; val = clue[p[1]][p[2]] end
                for _, d in ipairs(D4) do local rr, cc = p[1] + d[1], p[2] + d[2]; if inb(rr, cc) and isl[rr][cc] and not seen[rr * 20 + cc] then seen[rr * 20 + cc] = true; q[#q + 1] = { rr, cc } end end
            end
            if nums ~= 1 or val ~= #q then return false end
        end end end
        return true
    end
    local function status()
        G.set(won and ("Level " .. level .. " solved! ★ Next ▶") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · tap: sea → island dot → clear"))
        -- keep the puzzle in progress so closing the app loses nothing
        if won then st:delSetting("game") else st:saveSetting("game", { level = level, N = N, clue = clue, s = s }) end
        st:flush()
    end
    local function restore()
        local g = st:readSetting("game")
        if type(g) ~= "table" or g.level ~= level or type(g.s) ~= "table" or type(g.clue) ~= "table" then return false end
        N, clue, s, won = g.N, g.clue, g.s, false
        for r = 1, N do clue[r] = clue[r] or {} end
        return true
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local v = s[r][c]
            local bg = clue[r][c] and K.rgb(0xFF, 0xF4, 0xD0) or (v == 1 and (won and K.C.blue or K.C.navy) or K.WHITE)
            K.box(bb, ax, ay, gr.cell, gr.cell, bg, K.GRAY, 1)
            if clue[r][c] then K.drawText(bb, clue[r][c], math.floor(gr.cell * 0.55), ax, ay, gr.cell, gr.cell, K.C.brown, true)
            elseif v == 2 then K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.1, K.C.green) end
        end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.BLACK)
    end
    local function tap(tx, ty)
        if won then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r or clue[r][c] then return end
        s[r][c] = (s[r][c] + 1) % 3
        if check() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    if not restore() then setup() end
    local U = K.undo(function() return { s } end)
    G = K.game{ title = "Nurikabe", color = K.C.navy, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do s[r][c] = 0 end end won = false; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Nurikabe", "Shade squares to make the sea (dark blue). The unshaded squares form islands.\n\n• Each island contains exactly one number, equal to the number of squares in that island.\n• All sea squares connect into one sea.\n• No 2×2 block may be all sea.\n\nTap a square to make it sea, tap again for an island dot (a reminder), and again to clear. Grids grow every two levels.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nurikabe", is_doc_only = false }

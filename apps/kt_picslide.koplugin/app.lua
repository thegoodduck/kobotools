-- Picture Slide: Sliding-tile puzzle with generated colour pictures; 3×3 up to 6×6 as you level up
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("picslide")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end -- a damaged level starts again at 1
    local N, tiles, blank, moves, pic, G, won
    local PICS = {
        function(u, v) if (u - 0.7) ^ 2 + (v - 0.3) ^ 2 < 0.02 then return 250, 220, 60 end if v > 0.62 + 0.06 * math.sin(u * 10) then return 40, 120 + math.floor(v * 60), 60 end return math.floor(120 + 120 * v), math.floor(170 + 60 * v), 245 end,
        function(u, v) local r = math.sqrt((u - 0.5) ^ 2 + (v - 0.5) ^ 2); local a = math.atan2(v - 0.5, u - 0.5); local k = (math.floor(r * 10) + math.floor((a + math.pi) / (math.pi / 4))) % 4; local P = { { 230, 50, 60 }, { 250, 200, 40 }, { 40, 90, 200 }, { 40, 170, 90 } }; return P[k + 1][1], P[k + 1][2], P[k + 1][3] end,
        function(u, v) local s = math.floor(u * 4) + math.floor(v * 4); return math.floor(255 * u), math.floor(100 + 100 * ((s % 2 == 0) and 1 or 0)), math.floor(255 * (1 - v)) end,
    }
    local function setup()
        N = math.min(6, 2 + math.ceil(level / 2))
        pic = PICS[(level - 1) % #PICS + 1]
        tiles = {}
        for i = 1, N * N do tiles[i] = i end
        blank = N * N
        -- shuffle by random legal moves so it is always solvable
        local last
        for _ = 1, N * N * 40 do
            local r, c = math.floor((blank - 1) / N), (blank - 1) % N
            local opts = {}
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local rr, cc = r + d[1], c + d[2]
                if rr >= 0 and rr < N and cc >= 0 and cc < N and rr * N + cc + 1 ~= last then opts[#opts + 1] = rr * N + cc + 1 end
            end
            local t = opts[math.random(#opts)]
            tiles[blank], tiles[t] = tiles[t], tiles[blank]
            last, blank = blank, t
        end
        moves, won = 0, false
    end
    local function solved() for i = 1, N * N do if tiles[i] ~= i then return false end end return true end
    local function status() G.set(won and ("Level " .. level .. " done in " .. moves .. " moves! ★ Next ▶") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · " .. moves .. " moves")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local cell = gr.cell
        local B = math.max(5, math.floor(cell / 22))
        local cache = {}
        for i = 1, N * N do
            local t = tiles[i]
            local ax, ay = gr.xy(math.floor((i - 1) / N) + 1, (i - 1) % N + 1)
            ax, ay = x + ax, y + ay
            if t == N * N and not won then K.fill(bb, ax, ay, cell, cell, K.rgb(0x30, 0x30, 0x38))
            else
                local tr, tc = math.floor((t - 1) / N), (t - 1) % N
                for j = 0, cell - 1, B do for k = 0, cell - 1, B do
                    local R, Gc, Bc = pic((tc + (k + B / 2) / cell) / N, (tr + (j + B / 2) / cell) / N)
                    local key = R * 65536 + Gc * 256 + Bc
                    local col = cache[key]
                    if not col then col = K.rgb(R, Gc, Bc); cache[key] = col end
                    K.fill(bb, ax + k, ay + j, math.min(B, cell - k), math.min(B, cell - j), col)
                end end
                if not won then K.border(bb, ax, ay, cell, cell, 2, K.WHITE); K.drawTextL(bb, tostring(t), 18, ax + 6, ay + 4, K.WHITE, true) end
            end
        end
    end
    local U = K.undo(function() return { tiles = tiles, blank = blank, moves = moves } end, 300,
        function(t) tiles, blank, moves = t.tiles, t.blank, t.moves end)
    local tap
    tap = U.wrap(function(tx, ty)
        if won then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local i = (r - 1) * N + c
        local br, bc = math.floor((blank - 1) / N) + 1, (blank - 1) % N + 1
        if r == br and c ~= bc then
            local step = c < bc and -1 or 1
            for cc = bc, c - step, step do local a, b = (r - 1) * N + cc, (r - 1) * N + cc + step; tiles[a], tiles[b] = tiles[b], tiles[a] end
            blank = i; moves = moves + 1
        elseif c == bc and r ~= br then
            local step = r < br and -1 or 1
            for rr = br, r - step, step do local a, b = (rr - 1) * N + c, (rr - 1 + step) * N + c; tiles[a], tiles[b] = tiles[b], tiles[a] end
            blank = i; moves = moves + 1
        else return end
        if solved() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end)
    setup()
    G = K.game{ keep = { app = "picslide",
        get = function() if won then return nil end return { level = level, N = N, tiles = tiles, blank = blank, moves = moves } end,
        set = function(t)
            -- a damaged saved puzzle is checked whole before use (ktkit then makes a new one): the tiles
            -- must be each number once, with the blank where it says
            if t.level ~= level or t.N ~= math.min(6, 2 + math.ceil(level / 2)) or type(t.tiles) ~= "table" or #t.tiles ~= t.N * t.N then return false end
            local n, seen = t.N * t.N, {}
            for i = 1, n do local v = t.tiles[i] if not okn(v, 1, n) or seen[v] then return false end seen[v] = true end
            if not okn(t.blank, 1, n) or t.tiles[t.blank] ~= n then return false end
            N, tiles, blank, moves, won = t.N, t.tiles, t.blank, okn(t.moves, 0, 1e9) and t.moves or 0, false
        end },
        title = "Picture Slide", color = K.C.teal, paint = paint, tap = tap, square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if won then level = level + 1 end setup(); U.reset(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function()
              if won then return end
              if U.pop() then status() else G.set("Nothing to undo") end
              G.redraw() end },
          { text = "Reshuffle", callback = function() setup(); U.reset(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Picture Slide", "Slide tiles into the dark gap to rebuild the picture. Tap any tile in the gap's row or column to slide the whole line. The little numbers show each tile's home order. Grids grow every two levels, up to 6×6.") end } } } }
    status(); G.show()
end

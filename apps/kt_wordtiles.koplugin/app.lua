-- Word Tiles: a crossword tile game against the computer on a 13×13 board
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("wordtiles")
    local LEVELS = { "Easy", "Medium", "Hard" }
    local level = st:readSetting("level") or 2
    local stats = st:readSetting("stats") or { won = { 0, 0, 0 }, lost = { 0, 0, 0 } }
    -- damaged settings: a bad level goes back to Medium, bad counts read as 0 (readable ones are kept)
    if not LEVELS[level] then level = 2 end
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "won", "lost" } do
        if type(stats[k]) ~= "table" then stats[k] = {} end
        for i = 1, #LEVELS do if type(stats[k][i]) ~= "number" or stats[k][i] < 0 then stats[k][i] = 0 end end
    end
    local S, pending, sel, busy, note
    local G
    local W -- words: { set, prep }

    local function words()
        if W then return W end
        local KW = K.words()
        local set = {}
        for w in pairs(KW.set) do set[w] = true end
        for _, w in ipairs(R.TWO) do set[w] = true end
        local ai = {}
        for _, w in ipairs(KW.list) do if K.niceWord(w) then ai[#ai + 1] = w end end
        for _, w in ipairs(R.TWO) do ai[#ai + 1] = w end
        W = { set = set, prep = R.prepare(ai) }
        return W
    end
    local function dict(w) return words().set[w] == true end

    -- pending tiles: { r, c, ch, blank, from = rack index }
    local function pendingAt(r, c)
        for i, t in ipairs(pending) do if t[1] == r and t[2] == c then return i, t end end
    end
    local function rackFree(i)
        for _, t in ipairs(pending) do if t.from == i then return false end end
        return true
    end
    local function preview()
        if #pending == 0 then return nil end
        local tiles = {}
        for i, t in ipairs(pending) do tiles[i] = { t[1], t[2], t[3], t[4] } end
        return R.evaluate(S, tiles, dict)
    end
    local function scoreLine()
        return string.format("You %d · Computer %d · bag %d", S.scores[1], S.scores[2], #S.bag)
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if S.over then
            local a, b = S.scores[1], S.scores[2]
            return G.set(string.format("Game over: you %d, computer %d · %s", a, b, a > b and "you win! ★" or (a < b and "the computer wins" or "a tie")))
        end
        if busy then return G.set("The computer is thinking…") end
        if #pending > 0 then
            local ok, err, info = preview()
            if ok then return G.set(string.format("%s for %d%s · tap Play", info.main:upper(), info.score, #info.words > 1 and (" (" .. #info.words .. " words)") or "")) end
            return G.set(err)
        end
        G.set(note or scoreLine())
    end

    -- ---------------------------------------------------------------- game flow
    local function newGame()
        S = R.new()
        pending, sel, busy, note = {}, {}, false, nil
        if math.random(2) == 2 then S.turn = 2 end
    end
    local function endGame()
        local a, b = S.scores[1], S.scores[2]
        if a > b then stats.won[level] = stats.won[level] + 1 elseif a < b then stats.lost[level] = stats.lost[level] + 1 end
        st:saveSetting("stats", stats); st:flush()
        local f = S.final
        K.info(string.format("Game over\n\nYou %d · Computer %d\n\nLeft on the racks: you −%d, computer −%d%s\n\nWins against %s: %d of %d",
            a, b, f[1], f[2], f.out and ("\n" .. (f.out == 1 and "You" or "The computer") .. " went out and gains the other rack.") or "",
            LEVELS[level], stats.won[level], stats.won[level] + stats.lost[level]), 12)
    end
    local function describe(last)
        if not last then return nil end
        if last.pass then return "The computer passed" end
        if last.swap then return "The computer swapped " .. last.swap .. " tiles" end
        return nil
    end
    local function cpuTurn()
        if not S or S.over or S.turn ~= 2 then busy = false return end
        local ws = words()
        local moves = R.moves(S, S.racks[2], dict, ws.prep)
        local m = R.choose(moves, level, S.racks[2])
        if m then
            -- the word read along the board (it can be longer than m.word through tiles already there)
            local ok, _, info = R.evaluate(S, m.tiles, dict)
            R.apply(S, 2, m.tiles, m.score)
            note = string.format("Computer: %s +%d · You %d · CPU %d", (ok and info.main or m.word):upper(), m.score, S.scores[1], S.scores[2])
        else
            if #S.bag >= R.RACK then
                -- swap the clumsy letters
                local idx = {}
                for i, ch in ipairs(S.racks[2]) do if ch ~= "?" and (R.VALUE[ch] >= 5 or i > 4) then idx[#idx + 1] = i end end
                if #idx == 0 then idx = { 1, 2, 3 } end
                R.exchange(S, 2, idx)
            else R.pass(S, 2) end
            note = describe(S.last) .. " · " .. scoreLine()
        end
        busy = false
        if S.over then status(); G.redraw(true); return endGame() end
        status()
        G.redraw(S.moves % 6 == 0)
    end
    local function startCpu()
        busy = true
        status()
        G.redraw()
        UIManager:scheduleIn(0.4, cpuTurn)
    end
    local function recall()
        pending, sel = {}, {}
    end
    local function play()
        if busy or S.over or S.turn ~= 1 then return end
        local ok, err, info = preview()
        if not ok then return status(err or "Place some tiles first.") end
        local tiles = {}
        for i, t in ipairs(pending) do tiles[i] = { t[1], t[2], t[3], t[4] } end
        R.apply(S, 1, tiles, info.score)
        pending, sel = {}, {}
        note = string.format("You: %s +%d", info.main:upper(), info.score)
        if S.over then status(); G.redraw(true); return endGame() end
        startCpu()
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min(w, h - 100) / R.N)
        L.bs = L.cell * R.N
        L.bx, L.by = math.floor((w - L.bs) / 2), 0
        L.tw, L.gap = 84, 14
        L.rx = math.floor((w - (R.RACK * L.tw + (R.RACK - 1) * L.gap)) / 2)
        L.ry = L.bs + 12
        return L
    end
    local PREM = { W3 = K.rgb(0xF0, 0x8C, 0x7C), W2 = K.rgb(0xF8, 0xC4, 0xC8), L3 = K.rgb(0x70, 0xA8, 0xE8), L2 = K.rgb(0xC0, 0xDC, 0xF8) }
    local PLABEL = { W3 = "3W", W2 = "2W", L3 = "3L", L2 = "2L" }
    local EMPTY = K.rgb(0xF2, 0xEF, 0xE6)
    local WOOD = K.rgb(0xF0, 0xD6, 0x9A)
    local function tile(bb, x, y, s, ch, blank, kind)
        local fillc, bord, t = WOOD, K.rgb(0x8A, 0x60, 0x20), 2
        if kind == "pending" then fillc, bord, t = K.C.lyellow, K.C.orange, 4
        elseif kind == "last" then bord, t = K.C.blue, 4
        elseif kind == "sel" then fillc, bord, t = K.C.lyellow, K.C.orange, 5 end
        K.rbox(bb, x + 2, y + 2, s - 4, s - 4, fillc, bord, t, math.floor(s / 8))
        if ch == "?" then
            K.drawText(bb, "?", math.floor(s * 0.5), x, y, s, s, K.rgb(0x80, 0x80, 0x80), true)
            return
        end
        K.drawText(bb, ch:upper(), math.floor(s * 0.52), x, y - math.floor(s * 0.04), s, s, blank and K.rgb(0x60, 0x60, 0xA0) or K.BLACK, true)
        if not blank then
            local v = tostring(R.VALUE[ch])
            K.drawText(bb, v, math.max(14, math.floor(s * 0.22)), x + s - math.floor(s * 0.34), y + s - math.floor(s * 0.32), math.floor(s * 0.3), math.floor(s * 0.28), K.BLACK, true)
        end
    end
    local function paint(bb, x, y, w, h)
        if not S then return end
        local L = geo(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x4A, 0x3A))
        local lastSet = {}
        if S.last and S.last.p == 2 and S.last.tiles then for _, t in ipairs(S.last.tiles) do lastSet[t[1] * 100 + t[2]] = true end end
        local cell = L.cell
        local bx, by = x + L.bx, y + L.by
        K.fill(bb, bx - 2, by - 2, L.bs + 4, L.bs + 4, K.rgb(0x90, 0x88, 0x78))
        for r = 1, R.N do for c = 1, R.N do
            local px, py = bx + (c - 1) * cell, by + (r - 1) * cell
            local t = S.board[r][c]
            local _, pt = pendingAt(r, c)
            if t then tile(bb, px, py, cell, t.ch, t.blank, lastSet[r * 100 + c] and "last" or nil)
            elseif pt then tile(bb, px, py, cell, pt[3], pt[4], "pending")
            else
                local p = R.PREMIUM[r][c]
                K.fill(bb, px + 1, py + 1, cell - 2, cell - 2, p and PREM[p] or EMPTY)
                if r == R.CENTER and c == R.CENTER then K.drawText(bb, "★", math.floor(cell * 0.5), px, py, cell, cell, K.BLACK, true)
                elseif p then K.drawText(bb, PLABEL[p], math.floor(cell * 0.26), px, py, cell, cell, p == "L3" and K.WHITE or K.rgb(0x40, 0x30, 0x30), true) end
            end
        end end
        -- the rack
        for i, ch in ipairs(S.racks[1]) do
            if rackFree(i) then
                tile(bb, x + L.rx + (i - 1) * (L.tw + L.gap), y + L.ry, L.tw, ch, false, sel[i] and "sel" or nil)
            else
                K.rbox(bb, x + L.rx + (i - 1) * (L.tw + L.gap) + 2, y + L.ry + 2, L.tw - 4, L.tw - 4, nil, K.rgb(0x70, 0x90, 0x80), 2, 10)
            end
        end
    end

    local function placeAt(r, c, i, letter)
        local ch = S.racks[1][i]
        pending[#pending + 1] = { r, c, letter or ch, ch == "?" or nil, from = i }
        sel[i] = nil
        status(); G.redraw()
    end
    local function firstSelected()
        for i = 1, #S.racks[1] do if sel[i] and rackFree(i) then return i end end
    end
    local function tap(tx, ty)
        if not S or busy or S.over then return end
        local L = geo(G.bw, G.bh)
        -- the rack: tap tiles to pick them (several = placed in that order)
        if ty >= L.ry and ty < L.ry + L.tw then
            local i = math.floor((tx - L.rx) / (L.tw + L.gap)) + 1
            if i >= 1 and i <= #S.racks[1] and rackFree(i) then
                sel[i] = not sel[i] or nil
                G.redraw()
            end
            return
        end
        if S.turn ~= 1 then return end
        local c, r = math.floor((tx - L.bx) / L.cell) + 1, math.floor((ty - L.by) / L.cell) + 1
        if r < 1 or c < 1 or r > R.N or c > R.N then return end
        local pi = pendingAt(r, c)
        if pi then table.remove(pending, pi); status(); return G.redraw() end
        if S.board[r][c] then return end
        local i = firstSelected()
        if not i then return status("Tap a tile on your rack first, then a square") end
        if S.racks[1][i] == "?" then
            return K.input("Letter for the blank tile", "a to z", function(t)
                local ch = (t or ""):lower():match("^%s*([a-z])%s*$")
                if not ch then return K.info("One letter, a to z.") end
                placeAt(r, c, i, ch)
            end)
        end
        placeAt(r, c, i)
    end

    -- ---------------------------------------------------------------- saving
    local function packBoard()
        local rows = {}
        for r = 1, R.N do
            local s = {}
            for c = 1, R.N do local t = S.board[r][c] s[c] = t and (t.blank and t.ch:upper() or t.ch) or "." end
            rows[r] = table.concat(s)
        end
        return rows
    end
    G = K.game{ title = "Word Tiles", color = K.rgb(0x2A, 0x4A, 0x3A), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "wordtiles",
            get = function()
                if not S or busy then return false end
                if S.over then return nil end
                return { board = packBoard(), bag = S.bag, racks = S.racks, scores = S.scores, turn = S.turn, scoreless = S.scoreless, moves = S.moves, level = level }
            end,
            set = function(t)
                if type(t.board) ~= "table" or type(t.racks) ~= "table" or type(t.bag) ~= "table" then return false end
                -- a damaged saved game is dropped for a new one: check it all before anything is restored
                local function okTiles(l, max)
                    if type(l) ~= "table" or #l > max then return false end
                    for _, ch in ipairs(l) do if type(ch) ~= "string" or not R.COUNT[ch] then return false end end
                    return true
                end
                if not okTiles(t.bag, 200) or not okTiles(t.racks[1], R.RACK) or not okTiles(t.racks[2], R.RACK) then return false end
                if t.scores ~= nil and (type(t.scores) ~= "table" or type(t.scores[1]) ~= "number" or type(t.scores[2]) ~= "number") then return false end
                if (t.scoreless ~= nil and type(t.scoreless) ~= "number") or (t.moves ~= nil and type(t.moves) ~= "number") then return false end
                if t.level ~= nil and not LEVELS[t.level] then return false end
                for r = 1, R.N do if t.board[r] ~= nil and type(t.board[r]) ~= "string" then return false end end
                S = { bag = t.bag, racks = t.racks, scores = t.scores or { 0, 0 }, turn = t.turn == 2 and 2 or 1, scoreless = t.scoreless or 0,
                    moves = t.moves or 0, over = false, board = {} }
                for r = 1, R.N do
                    S.board[r] = {}
                    local row = t.board[r] or ""
                    for c = 1, R.N do
                        local ch = row:sub(c, c)
                        if ch:match("%a") then S.board[r][c] = { ch = ch:lower(), blank = ch:match("%u") and true or nil } end
                    end
                end
                for p = 1, 2 do S.racks[p] = S.racks[p] or {} end
                level = t.level or level
                pending, sel, busy, note = {}, {}, false, nil
            end },
        rows = { {
            { text = "Play", callback = play },
            { text = "Recall", callback = function() if S and not busy then recall(); status(); G.redraw() end end },
            { text = "Shuffle", callback = function()
                if not S or busy then return end
                recall()
                local rk = S.racks[1]
                for i = #rk, 2, -1 do local j = math.random(i); rk[i], rk[j] = rk[j], rk[i] end
                status(); G.redraw()
            end },
            { text = "Swap", callback = function()
                if not S or busy or S.over or S.turn ~= 1 then return end
                local idx = {}
                for i in pairs(sel) do if rackFree(i) then idx[#idx + 1] = i end end
                if #idx == 0 then return status("Pick the tiles to swap on your rack, then Swap") end
                K.confirm(string.format("Swap %d tile%s with the bag? You score nothing this turn.", #idx, #idx == 1 and "" or "s"), function()
                    recall()
                    local ok, err = R.exchange(S, 1, idx)
                    if not ok then return status(err) end
                    note = nil
                    if S.over then status(); G.redraw(true); return endGame() end
                    startCpu()
                end)
            end },
            { text = "⋯", callback = function()
                if not S or busy then return end
                K.choose("Word Tiles", { "Pass this turn", "New game…", string.format("Level: %s (for new games)", LEVELS[level]) }, function(i)
                    if i == 1 then
                        if S.over or S.turn ~= 1 then return end
                        K.confirm("Pass? Six scoreless turns in a row end the game.", function()
                            recall(); R.pass(S, 1); note = nil
                            if S.over then status(); G.redraw(true); return endGame() end
                            startCpu()
                        end)
                    elseif i == 2 then
                        K.confirm("Start a new game?", function()
                            newGame(); status(); G.redraw(true)
                            if S.turn == 2 then startCpu() end
                        end)
                    else
                        local names = {}
                        for k, l in ipairs(LEVELS) do names[k] = string.format("%s  (won %d of %d)", l, stats.won[k], stats.won[k] + stats.lost[k]) end
                        K.choose("Computer's level", names, function(k)
                            level = k; st:saveSetting("level", level); st:flush()
                            status("Level " .. LEVELS[level] .. ": it plays at this level from now on")
                        end)
                    end
                end)
            end },
        } } }
    if not S then newGame() end
    status()
    G.show()
    if S.turn == 2 and not S.over then startCpu() end
end

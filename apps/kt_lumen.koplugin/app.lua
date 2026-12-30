-- Lumen: a duel of lamps vs the computer. Rules in ktlumen.lua; this file draws the board and handles taps.
return function(on_close)
    local K = require("ktkit")
    local M = require("ktlumen")
    local UIManager = require("ui/uimanager")
    local C = K.C
    local st = K.settings("lumen")

    -- ------------------------------------------------------------ records (checked: the file may be damaged)
    local function num(v) return type(v) == "number" and v == v and v >= 0 and v < 1e9 and math.floor(v) or 0 end
    local rec = st:readSetting("record")
    if type(rec) ~= "table" then rec = {} end
    for l = 1, 3 do
        local r = rec[l]
        if type(r) ~= "table" then r = {} end
        rec[l] = { w = num(r.w), l = num(r.l), d = num(r.d), best = num(r.best), streak = num(r.streak), top = num(r.top) }
    end
    local level = st:readSetting("level")
    if type(level) ~= "number" or level < 1 or level > 3 or level ~= math.floor(level) then level = 2 end
    local nextFirst = st:readSetting("first") == 2 and 2 or 1
    local function save()
        st:saveSetting("record", rec); st:saveSetting("level", level); st:saveSetting("first", nextFirst)
        pcall(st.flush, st)
    end

    local rnd = M.rng(os.time() % 2147483646 + 1)
    local function rand(n) return rnd.int(n) end

    local s, hist, G
    local busy, counted, hint, flipped, peek = false, false, nil, {}, false
    local hits = {}
    local YOU, CPU = 1, 2

    local AMBER = C.orange
    local TEAL = C.teal
    local TINT = { K.bw and K.rgb(0xE8, 0xE8, 0xE8) or K.rgb(0xFF, 0xE0, 0xA8), K.bw and K.rgb(0xB8, 0xB8, 0xB8) or K.rgb(0xB4, 0xE6, 0xE6) }
    local STONE, STONE2 = K.rgb(0x6A, 0x66, 0x60), K.rgb(0x92, 0x8C, 0x84)
    local INK = K.rgb(0x18, 0x18, 0x20)
    local COLS = "ABCDEFG"

    local function newGame()
        s = M.new(rnd.next(), nextFirst)
        nextFirst = 3 - nextFirst
        hist, counted, hint, flipped, busy, peek = {}, false, nil, {}, false, false
        save()
    end

    local function sq(i) local x, y = M.xy(i) return COLS:sub(x, x) .. y end

    local function finished()
        if counted or not s.over then return end
        counted = true
        local a, b = M.score(s)
        local r = rec[level]
        if a > b then
            r.w, r.streak = r.w + 1, r.streak + 1
            r.best = math.max(r.best, a - b)
            r.top = math.max(r.top, r.streak)
        elseif b > a then r.l, r.streak = r.l + 1, 0
        else r.d = r.d + 1 end
        save()
    end

    local function resultLine()
        local a, b = M.score(s)
        if a > b then return "You win " .. a .. "–" .. b .. "!" end
        if b > a then return "The computer wins " .. b .. "–" .. a .. "." end
        return "A draw, " .. a .. "–" .. b .. "."
    end

    local function turnText()
        if s.over then return resultLine() .. " Tap the panel for a new game." end
        if busy or s.turn == CPU then return "The computer is thinking…" end
        local t = "Your move: put a lamp on a white or amber square."
        return t
    end

    -- ------------------------------------------------------------ drawing
    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end

    local function diamond(bb, cx, cy, r, col)
        K.poly(bb, { cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy }, col)
    end
    local function lampYou(bb, cx, cy, r)
        -- a round lamp with a white flame
        K.disc(bb, cx, cy, r, AMBER, INK, 4)
        K.disc(bb, cx, cy, r * 0.42, K.WHITE, K.WHITE, 1)
        K.disc(bb, cx, cy, r * 0.2, AMBER, AMBER, 1)
    end
    local function lampCpu(bb, cx, cy, r)
        -- a diamond lamp with a white centre
        diamond(bb, cx, cy, r * 1.18, INK)
        diamond(bb, cx, cy, r * 1.18 - 6, TEAL)
        diamond(bb, cx, cy, r * 0.5, K.WHITE)
        diamond(bb, cx, cy, r * 0.24, TEAL)
    end
    local function stone(bb, px, py, cs)
        K.rbox(bb, px + cs * 0.1, py + cs * 0.14, cs * 0.8, cs * 0.74, STONE, INK, 2, math.floor(cs * 0.22))
        K.rbox(bb, px + cs * 0.24, py + cs * 0.22, cs * 0.3, cs * 0.16, STONE2, STONE2, 1, math.floor(cs * 0.08))
    end

    local function geo(w, h)
        local top = 124
        local cs = math.floor(math.min(w - 64, h - top - 44) / M.N)
        local bx = math.floor((w - cs * M.N) / 2) + 12
        local by = top + 30
        return cs, bx, by
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        local own, sc, l1, l2 = M.owners(s.b)
        -- score strip: you on the left, the computer on the right
        local half = math.floor((w - 24) / 2)
        for p = 1, 2 do
            local px = x + (p == 1 and 8 or 16 + half)
            local active = not s.over and s.turn == p
            K.rbox(bb, px, y + 6, half, 108, active and TINT[p] or K.WHITE, active and INK or K.GRAY, active and 4 or 2, 18)
            local cx = px + 56
            if p == 1 then lampYou(bb, cx, y + 60, 32) else lampCpu(bb, cx, y + 60, 28) end
            K.drawTextL(bb, p == 1 and "You" or "Computer", 30, px + 104, y + 16, INK, true)
            local left = s.hand[p]
            K.drawTextL(bb, left .. (left == 1 and " lamp" or " lamps") .. " in hand", 24, px + 104, y + 62, K.DARK, false)
            local scs = tostring(sc[p])
            K.drawText(bb, scs, 56, px + half - 110, y + 6, 100, 108, INK, true)
        end

        local cs, bx0, by0 = geo(w, h)
        local bx, by = x + bx0, y + by0
        -- column letters and row numbers
        for k = 1, M.N do
            K.drawText(bb, COLS:sub(k, k), 22, bx + (k - 1) * cs, by - 30, cs, 28, K.DARK, true)
            K.drawText(bb, tostring(k), 22, bx - 36, by + (k - 1) * cs, 32, cs, K.DARK, true)
        end
        for i = 1, M.SIZE do
            local cx, cy = M.xy(i)
            local px, py = bx + (cx - 1) * cs, by + (cy - 1) * cs
            local v = s.b[i]
            local o = own[i]
            local bg = K.WHITE
            if v == 0 and o > 0 then bg = TINT[o] end
            K.fill(bb, px, py, cs, cs, bg)
            K.border(bb, px, py, cs, cs, 1, K.GRAY)
            local mx, my = px + cs / 2, py + cs / 2
            if v == M.ROCK then stone(bb, px, py, cs)
            elseif v == YOU then lampYou(bb, mx, my, cs * 0.34)
            elseif v == CPU then lampCpu(bb, mx, my, cs * 0.3)
            else
                -- light on an empty square: a small mark of whoever owns it, and a tick per lamp shining on it
                if o == YOU then K.disc(bb, mx, my, cs * 0.1, AMBER, AMBER, 1)
                elseif o == CPU then diamond(bb, mx, my, cs * 0.12, TEAL) end
                if o == 0 and l1[i] > 0 then
                    -- lit by both sides equally: nobody's; striped
                    for k = 1, 3 do
                        local q = math.floor(cs * k / 4)
                        K.line(bb, px + q, py + 3, px + 3, py + q, 2, K.GRAY)
                        K.line(bb, px + cs - 3, py + cs - q, px + cs - q, py + cs - 3, 2, K.GRAY)
                    end
                end
                for k = 1, l1[i] do K.disc(bb, px + 12 + (k - 1) * 14, py + cs - 14, 5, AMBER, INK, 1) end
                for k = 1, l2[i] do
                    local qx = px + cs - 12 - (k - 1) * 14
                    diamond(bb, qx, py + cs - 14, 7, INK)
                end
            end
            if s.last == i then K.border(bb, px + 4, py + 4, cs - 8, cs - 8, 5, C.red) end
            if flipped[i] then K.drawText(bb, "↻", math.floor(cs * 0.3), px, py + 2, math.floor(cs * 0.36), math.floor(cs * 0.36), C.red, true) end
            if hint == i then
                K.ring(bb, mx, my, cs * 0.4, C.green, 7)
                K.drawText(bb, "?", math.floor(cs * 0.4), px, py, cs, cs, C.green, true)
            end
            hit(x, y, px, py, cs, cs, function() G.tapSquare(i) end)
        end
        K.border(bb, bx - 3, by - 3, cs * M.N + 6, cs * M.N + 6, 3, INK)

        -- the end of a game: a panel over the board
        if s.over and not peek then
            local pw, ph = math.floor(cs * M.N * 0.86), 330
            local px, py = bx + math.floor((cs * M.N - pw) / 2), by + math.floor((cs * M.N - ph) / 2)
            local a, b = sc[1], sc[2]
            local col = a > b and C.green or (b > a and C.red or C.blue)
            K.rbox(bb, px, py, pw, ph, K.WHITE, col, 6, 24)
            K.drawText(bb, a > b and "You win!" or (b > a and "The computer wins" or "A draw"), 48, px, py + 18, pw, 64, col, true)
            K.drawText(bb, a .. "  –  " .. b, 60, px, py + 84, pw, 72, INK, true)
            local r = rec[level]
            K.drawText(bb, M.LEVELS[level] .. ": won " .. r.w .. " · lost " .. r.l .. " · drawn " .. r.d
                .. (r.streak > 1 and ("  ·  " .. r.streak .. " in a row") or ""), 26, px, py + 164, pw, 40, K.DARK, true)
            K.rbox(bb, px + 40, py + 226, pw - 80, 72, K.lighten(col, 0.8), col, 3, 16)
            K.drawText(bb, "Tap here for a new game", 30, px + 40, py + 226, pw - 80, 72, INK, true)
            hit(x, y, px, py, pw, ph, function() G.fresh() end)
            K.drawText(bb, "Tap the board around this panel to see the final board", 22, px, py + ph - 30, pw, 26, K.DARK, false)
        end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    -- ------------------------------------------------------------ playing
    local function flipSet(fl) local t = {} for _, j in ipairs(fl or {}) do t[j] = true end return t end

    local cpuMove
    local function after(fl, who)
        flipped = flipSet(fl)
        local msg
        if s.over then
            finished()
            msg = resultLine() .. " Tap the panel for a new game."
        else
            local n = #(fl or {})
            local turned = n > 0 and ((who == YOU and "You turned " or "It turned ") .. n .. (n == 1 and " lamp. " or " lamps. ")) or ""
            if s.turn == CPU then msg = turned .. "The computer is thinking…"
            elseif who == YOU then msg = turned .. "The computer has no square to use: you go again."
            else msg = turned .. "The computer put a lamp on " .. sq(s.last) .. ". Your move." end
        end
        G.set(msg)
        G.redraw(s.over or s.ply % 10 == 0)
        if not s.over and s.turn == CPU then cpuMove() end
    end

    function cpuMove()
        busy = true
        UIManager:scheduleIn(0.3, function()
            if not busy then return end
            busy = false
            if s.over or s.turn ~= CPU then return end
            local m = M.choose(s, level, rand)
            local t, fl = M.play(s, m)
            if not t then return end
            s = t
            after(fl, CPU)
        end)
    end

    local function tapSquare(i)
        if s.over then
            -- outside the panel: hide it to look at the final board, or show it again
            peek = not peek
            G.set(peek and (resultLine() .. " Tap the board again for the score panel.") or turnText())
            G.redraw(false)
            return
        end
        if busy or s.turn ~= YOU then
            -- (asks the computer again: a no-op if its move is on the way, and it can't get stuck)
            if s.turn == CPU then cpuMove() end
            G.set("The computer is thinking…") G.redraw(false) return
        end
        if s.b[i] ~= 0 then G.set(s.b[i] == M.ROCK and "A rock: nothing goes there." or "There's a lamp there already.") G.redraw(false) return end
        local t, fl = M.play(s, i)
        if not t then G.set("The computer owns " .. sq(i) .. ": put your lamp on a white or amber square.") G.redraw(false) return end
        hist[#hist + 1] = M.save(s)
        while #hist > 30 do table.remove(hist, 1) end
        s, hint = t, nil
        after(fl, YOU)
    end

    local rules = table.concat({
        "HOW TO PLAY",
        "You and the computer take turns putting lamps on a 7 × 7 board. Your lamps are round and amber; the computer's are teal diamonds. Grey rocks are in the way.",
        "A lamp shines along its row and its column, over empty squares, until a lamp, a rock or the edge stops the light. Under each square, small marks count the lamps shining on it.",
        "An empty square belongs to whoever shines more lamps on it: amber squares are yours, teal ones the computer's. Striped squares get the same light from both sides: nobody's.",
        "On your turn, tap an empty square that the computer does not own: a white, striped or amber one. Teal squares (with a small diamond) are the computer's: you can't use them.",
        "Turn a lamp: when your new lamp and another of yours have one of the computer's lamps between them in a row or column, with only empty squares in between, it becomes yours (marked ↻). The computer can do the same to you.",
        "The first player has 10 lamps, the second 11. Who goes first swaps every game. If one side has no square it may use, the other goes on. When neither can play, the game ends.",
        "Score: your lamps plus the empty squares you own. The higher score wins.",
        "Tips: a lamp in the open lights a lot, but it's easy to box in and to turn. Block the computer's light with your lamps, and keep space where it can't play.",
        "Undo takes back your last move and the computer's answer. Hint marks the square the computer would pick for you. Level changes how far ahead the computer looks. Your game is saved when you leave.",
    }, "\n\n")

    local function records()
        local lines = {}
        for l = 1, 3 do
            local r = rec[l]
            local n = r.w + r.l + r.d
            lines[#lines + 1] = M.LEVELS[l] .. ":  won " .. r.w .. ",  lost " .. r.l .. ",  drawn " .. r.d
                .. (n > 0 and string.format("  (%d%% won)", math.floor(100 * r.w / n + 0.5)) or "")
            lines[#lines + 1] = "    biggest win " .. r.best .. "  ·  longest run of wins " .. r.top .. "  ·  now " .. r.streak
        end
        K.viewer("Lumen: records", table.concat(lines, "\n\n"))
    end

    -- leaving a game you have played in counts as a loss
    local function giveUp(text, fn)
        if s.over or #hist == 0 then fn() return end
        K.confirm(text, function()
            rec[level].l, rec[level].streak = rec[level].l + 1, 0
            fn()
        end, "New game")
    end

    -- a board to draw until we know whether a saved game comes back
    s, hist = M.new(rnd.next(), nextFirst), {}

    G = K.game{ keep = { app = "lumen",
        get = function()
            if busy then return false end -- the computer is about to move: keep the last save
            if s.over then return nil end
            return { s = M.save(s), hist = hist, level = level }
        end,
        set = function(t)
            local r = M.restore(t.s)
            if not r or r.over then return false end
            s, hist = r, {}
            for _, h in ipairs(type(t.hist) == "table" and t.hist or {}) do
                local hs = M.restore(h)
                if hs and not hs.over and hs.turn == YOU then hist[#hist + 1] = M.save(hs) end
            end
            if type(t.level) == "number" and t.level >= 1 and t.level <= 3 and t.level == math.floor(t.level) then level = t.level end
        end },
        title = "Lumen", color = C.orange, paint = paint, tap = tap, on_close = on_close, btn_px = 28, rows = {
        { { text = "Undo", callback = function()
              if busy then return end
              if s.over then G.set("The game is over: tap the panel for a new one.") G.redraw(false) return end
              local h = table.remove(hist)
              local r = h and M.restore(h)
              if not r then G.set("Nothing to undo.") G.redraw(false) return end
              s, hint, flipped = r, nil, {}
              G.set("Took back your last move.")
              G.redraw(false)
          end },
          { text = "Hint", callback = function()
              if busy or s.over or s.turn ~= YOU then return end
              hint = M.choose(s, 2, rand)
              G.set(hint and ("Hint: try " .. sq(hint) .. ".") or "No move.")
              G.redraw(false)
          end },
          { text = "New", callback = function()
              if busy then return end
              giveUp("Give up this game and start a new one? It counts as a loss.", function() G.fresh() end)
          end },
          { text = "Level", callback = function()
              if busy then return end
              local opts = {}
              for l = 1, 3 do opts[l] = M.LEVELS[l] .. (l == level and "  ✓" or "") end
              K.choose("Computer level", opts, function(l)
                  if l == level then return end
                  local function go() level = l save() G.fresh("Level: " .. M.LEVELS[l] .. ". ") end
                  giveUp("Give up this game and start a new one at " .. M.LEVELS[l] .. "? It counts as a loss.", go)
              end)
          end },
          { text = "Records", callback = records },
          { text = "Rules", callback = function() K.viewer("Lumen: how to play", rules) end } } } }

    G.tapSquare = tapSquare
    function G.fresh(prefix)
        newGame()
        local who = s.turn == YOU and "You go first (10 lamps; the computer has 11)." or "The computer goes first; you have 11 lamps."
        G.set((prefix or "") .. "New game at " .. M.LEVELS[level] .. ". " .. who)
        G.redraw(true)
        if s.turn == CPU then cpuMove() end
    end

    if G.resumed then
        G.set("Welcome back. " .. turnText())
        if s.turn == CPU then cpuMove() end
    else
        newGame()
        local total = 0
        for l = 1, 3 do total = total + rec[l].w + rec[l].l + rec[l].d end
        G.set(total == 0 and "Light up more of the board than the computer. New here? Tap Rules." or turnText())
        if s.turn == CPU then cpuMove() end
    end
    G.show()
end

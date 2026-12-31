-- Leadlight: a dice-drafting window of coloured glass. Rules in ktleadlight.lua; this file draws and handles taps.
return function(on_close)
    local K = require("ktkit")
    local M = require("ktleadlight")
    local C = K.C
    local st = K.settings("leadlight")

    -- ------------------------------------------------------------ records (checked: the file may be damaged)
    local function num(v) return type(v) == "number" and v == v and v >= 0 and v < 1e9 and math.floor(v) or 0 end
    local function date(v) return type(v) == "string" and v:match("^%d%d%d%d%-%d%d%-%d%d$") and v or nil end
    local rec = st:readSetting("record")
    if type(rec) ~= "table" then rec = {} end
    rec = { played = num(rec.played), best = num(rec.best), total = num(rec.total), bronze = num(rec.bronze),
        silver = num(rec.silver), gold = num(rec.gold), days = num(rec.days), dayDate = date(rec.dayDate),
        dayBest = num(rec.dayBest), streak = num(rec.streak), topStreak = num(rec.topStreak) }
    if rec.best > rec.total then rec.total = rec.best end
    local function save() st:saveSetting("record", rec) pcall(st.flush, st) end

    local rnd = M.rng(os.time() % 2147483646 + 1)
    local function today() return os.date("%Y-%m-%d") end

    local s, prev, G
    local sel, line, focus, hint, counted, peek = nil, nil, nil, nil, false, false
    local tint = { 0, 0, 0 }
    local hits = {}

    -- glass: 1 ruby, 2 amber, 3 gold, 4 green, 5 blue, 6 violet
    local NAMES = { "ruby", "amber", "gold", "green", "blue", "violet" }
    local GLASS = {
        K.rgb(0xD0, 0x18, 0x30), K.rgb(0xF0, 0x78, 0x10), K.rgb(0xF2, 0xC8, 0x00),
        K.rgb(0x18, 0x98, 0x40), K.rgb(0x18, 0x50, 0xD0), K.rgb(0x80, 0x30, 0xB8),
    }
    local LIGHTER = {}
    for v = 1, 6 do LIGHTER[v] = K.lighten(GLASS[v], 0.45) end
    -- black and white: six greys far apart (the number on each piece tells them apart too)
    local GREY = { 0x38, 0x88, 0xD8, 0x60, 0x10, 0xB0 }
    if K.bw then
        local Blitbuffer = require("ffi/blitbuffer")
        for v = 1, 6 do
            GLASS[v] = Blitbuffer.Color8(GREY[v])
            LIGHTER[v] = Blitbuffer.Color8(math.min(0xF0, GREY[v] + 0x48))
        end
    end
    local LEAD = K.rgb(0x2C, 0x2C, 0x34)
    local FROST = K.bw and K.rgb(0xF4, 0xF4, 0xF4) or K.rgb(0xF3, 0xF1, 0xEA)
    local MARK = K.bw and K.rgb(0xD8, 0xD8, 0xD8) or K.rgb(0xFF, 0xF0, 0x90)
    local JEWEL = K.bw and K.GRAY or K.rgb(0x40, 0xB8, 0xD8)
    local INK = K.rgb(0x18, 0x18, 0x20)
    local function onGlass(v)
        if K.bw then return GREY[v] >= 0x80 and INK or K.WHITE end
        return (v == 2 or v == 3) and INK or K.WHITE
    end
    local RULE = { same = "=", diff = "≠" }

    local function plural(n, a, b) return n .. " " .. (n == 1 and a or b) end
    local function where(c) local x, y = M.xy(c) return "row " .. y .. ", column " .. x end
    local function lineText(lv) return lv == 6 and "any square" or ("row or column " .. lv) end
    local function clearPick() sel, line, focus, hint, tint = nil, nil, nil, nil, { 0, 0, 0 } end

    local function newGame(daily)
        local seed = daily and M.dailySeed(daily) or rnd.next()
        s, prev, counted, peek = M.new(seed, daily), nil, false, false
        clearPick()
    end

    -- ------------------------------------------------------------ the move being put together
    local function val(k) return s.dice[k] + tint[k] end
    local function others(k) local t = {} for j = 1, M.DICE do if j ~= k then t[#t + 1] = j end end return t end
    -- the squares open to the selected colour die, and for each the line die that allows it (least tint first)
    local function targets()
        if not sel then return {} end
        local out = {}
        local cand = line and { line } or others(sel)
        table.sort(cand, function(a, b) if math.abs(tint[a]) ~= math.abs(tint[b]) then return math.abs(tint[a]) < math.abs(tint[b]) end return a < b end)
        for _, l in ipairs(cand) do
            for c in pairs(M.lineCells(s.g, val(l))) do if not out[c] then out[c] = l end end
        end
        return out
    end
    local function cost(l) return math.abs(tint[sel] or 0) + math.abs(l and tint[l] or 0) end

    local function finished()
        if counted or not s.over then return end
        counted = true
        local sc = M.score(s)
        rec.played, rec.total = rec.played + 1, rec.total + sc
        rec.best = math.max(rec.best, sc)
        local _, k = M.ribbon(sc)
        if k >= 1 then rec.bronze = rec.bronze + 1 end
        if k >= 2 then rec.silver = rec.silver + 1 end
        if k >= 3 then rec.gold = rec.gold + 1 end
        if k >= 1 then rec.streak = rec.streak + 1 rec.topStreak = math.max(rec.topStreak, rec.streak) else rec.streak = 0 end
        if s.daily then
            if rec.dayDate ~= s.daily then rec.dayDate, rec.dayBest, rec.days = s.daily, sc, rec.days + 1
            else rec.dayBest = math.max(rec.dayBest, sc) end
        end
        save()
    end

    local function prompt()
        if s.over then
            local sc = M.score(s)
            return "Window done: " .. sc .. " points. Tap the panel for a new one."
        end
        local left = M.ROUNDS - s.round + 1
        local r = "Round " .. s.round .. " of " .. M.ROUNDS .. (left == 1 and " (last)" or "") .. ": "
        if not sel then return r .. "tap a die for the colour." end
        local t = NAMES[val(sel)] .. " glass: tap a marked square"
        if not line then return t .. ", or a die for the line." end
        return t .. " in " .. lineText(val(line)) .. "."
    end

    -- ------------------------------------------------------------ drawing
    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end

    local function geo(w, h)
        local top = 92
        local tray = 196
        local cs = math.floor(math.min(w - 120, h - top - tray - 58) / M.N)
        local gx = math.floor((w - cs * M.N) / 2)
        local gy = top + 42 -- room for the column numbers
        return cs, gx, gy, top, gy + cs * M.N + 16
    end

    local function pips(bb, x, y, sz, v, col)
        local P = { [1] = { { 2, 2 } }, [2] = { { 1, 1 }, { 3, 3 } }, [3] = { { 1, 1 }, { 2, 2 }, { 3, 3 } },
            [4] = { { 1, 1 }, { 3, 1 }, { 1, 3 }, { 3, 3 } }, [5] = { { 1, 1 }, { 3, 1 }, { 2, 2 }, { 1, 3 }, { 3, 3 } },
            [6] = { { 1, 1 }, { 3, 1 }, { 1, 2 }, { 3, 2 }, { 1, 3 }, { 3, 3 } } }
        local r = math.floor(sz * 0.09)
        for _, p in ipairs(P[v]) do K.disc(bb, x + sz * (0.06 + 0.22 * p[1]), y + sz * (0.06 + 0.22 * p[2]), r, col, col, 1) end
    end

    local function glass(bb, px, py, cs, v, small)
        local m = small and math.floor(cs * 0.2) or 5
        K.fill(bb, px + m, py + m, cs - 2 * m, cs - 2 * m, GLASS[v])
        -- a pale streak: the shine on the glass
        K.poly(bb, { px + m + 6, py + m + cs * 0.42, px + m + cs * 0.42, py + m + 6, px + m + cs * 0.52, py + m + 6,
            px + m + 6, py + m + cs * 0.52 }, LIGHTER[v])
        if not small then K.drawText(bb, tostring(v), math.floor(cs * 0.4), px, py + 4, cs, cs, onGlass(v), true) end
    end

    local function diamond(bb, cx, cy, r, col, edge)
        if edge then K.poly(bb, { cx, cy - r - 3, cx + r + 3, cy, cx, cy + r + 3, cx - r - 3, cy }, edge) end
        K.poly(bb, { cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy }, col)
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        local lay = M.layout(s.seed)
        local cs, gx0, gy0, top, ty0 = geo(w, h)
        local gx, gy, ty = x + gx0, y + gy0, y + ty0
        local score, parts = M.score(s)

        -- the strip on top: round, score, tints
        local third = math.floor((w - 32) / 3)
        local boxes = {
            { s.over and "Done" or (s.round .. " / " .. M.ROUNDS), s.daily and ("Today's window") or "Round" },
            { tostring(score), (function()
                for _, r in ipairs(M.RIBBONS) do if score < r[2] then return "Score  ·  " .. r[1]:lower() .. " at " .. r[2] end end
                return "Score  ·  gold!"
            end)() },
            { "", "Tints" },
        }
        for k = 1, 3 do
            local bx = x + 8 + (k - 1) * (third + 8)
            K.rbox(bb, bx, y + 4, third, top - 8, k == 2 and K.lighten(C.orange, 0.82) or K.WHITE, LEAD, 2, 14)
            K.drawTextL(bb, boxes[k][2], 22, bx + 16, y + 12, K.DARK, false)
            if k < 3 then K.drawText(bb, boxes[k][1], 44, bx + 10, y + 28, third - 20, top - 36, INK, true)
            else
                for t = 1, M.MAX_TINTS do
                    local cx = bx + 30 + (t - 1) * math.floor((third - 50) / (M.MAX_TINTS - 1))
                    if t <= s.tints then diamond(bb, cx, y + 58, 15, JEWEL, INK)
                    else K.poly(bb, { cx, y + 43, cx + 15, y + 58, cx, y + 73, cx - 15, y + 58 }, K.LIGHT) end
                end
            end
        end

        -- the window, with its row and column numbers (what a line die points at)
        local tg = (not s.over) and targets() or {}
        local lineDie = (not s.over) and sel and (line and { line } or others(sel)) or {}
        local hot = {}
        for _, l in ipairs(lineDie) do hot[val(l)] = true end
        for k = 1, M.N do
            local col = hot[k] and INK or K.DARK
            K.drawText(bb, tostring(k), hot[k] and 30 or 24, gx + (k - 1) * cs, gy - 44, cs, 30, col, hot[k])
            K.drawText(bb, tostring(k), hot[k] and 30 or 24, gx - 56, gy + (k - 1) * cs, 40, cs, col, hot[k])
        end
        K.fill(bb, gx - 12, gy - 12, cs * M.N + 24, cs * M.N + 24, LEAD)
        local state = {}
        for id, p in ipairs(lay.panels) do state[id] = M.panel(s.g, p) end
        for c = 1, M.SIZE do
            local cx, cy = M.xy(c)
            local px, py = gx + (cx - 1) * cs, gy + (cy - 1) * cs
            local v = s.g[c]
            local pst = state[lay.pid[c]]
            local dead = pst == "broken" or (s.over and pst == "open")
            K.fill(bb, px, py, cs, cs, K.WHITE)
            if v > 0 then glass(bb, px, py, cs, v)
            else
                K.fill(bb, px + 3, py + 3, cs - 6, cs - 6, tg[c] and MARK or FROST)
                if dead then
                    for k = 1, 4 do
                        local q = math.floor(cs * k / 5)
                        K.line(bb, px + q, py + 4, px + 4, py + q, 2, K.LIGHT)
                        K.line(bb, px + cs - 4, py + cs - q, px + cs - q, py + cs - 4, 2, K.LIGHT)
                    end
                end
                if lay.jewel[c] then diamond(bb, px + cs / 2, py + cs / 2, cs * 0.16, JEWEL, INK) end
                if tg[c] then K.ring(bb, px + cs / 2, py + cs / 2, cs * 0.3, K.DARK, 4) end
            end
            if v > 0 and lay.jewel[c] then diamond(bb, px + cs - 18, py + cs - 18, 9, JEWEL, INK) end
            if hint and hint.c == c then
                K.ring(bb, px + cs / 2, py + cs / 2, cs * 0.42, C.green, 8)
                if v == 0 then K.drawText(bb, "?", math.floor(cs * 0.36), px, py, cs, cs, C.green, true) end
            end
            if s.last and s.last[1] == c and not s.over then K.border(bb, px + 2, py + 2, cs - 4, cs - 4, 4, C.red) end
            hit(x, y, px, py, cs, cs, function() G.tapSquare(c) end)
        end
        -- lead lines: thick between panels, hairlines inside one
        for c = 1, M.SIZE do
            local cx, cy = M.xy(c)
            local px, py = gx + (cx - 1) * cs, gy + (cy - 1) * cs
            local r, d = M.STEP[c][2], M.STEP[c][3]
            if r then
                if lay.pid[r] ~= lay.pid[c] then K.fill(bb, px + cs - 4, py - 4, 8, cs + 8, LEAD)
                else K.fill(bb, px + cs - 1, py, 2, cs, K.LIGHT) end
            end
            if d then
                if lay.pid[d] ~= lay.pid[c] then K.fill(bb, px - 4, py + cs - 4, cs + 8, 8, LEAD)
                else K.fill(bb, px, py + cs - 1, cs, 2, K.LIGHT) end
            end
        end
        -- glow across the lead: a little bright diamond on the line
        for c = 1, M.SIZE do
            local v = s.g[c]
            if v > 0 then
                local cx, cy = M.xy(c)
                local px, py = gx + (cx - 1) * cs, gy + (cy - 1) * cs
                local r, d = M.STEP[c][2], M.STEP[c][3]
                if r and s.g[r] == v and lay.pid[r] ~= lay.pid[c] then diamond(bb, px + cs, py + cs / 2, 12, K.WHITE, INK) end
                if d and s.g[d] == v and lay.pid[d] ~= lay.pid[c] then diamond(bb, px + cs / 2, py + cs, 12, K.WHITE, INK) end
            end
        end
        -- each panel's rule, in its first square
        for id, p in ipairs(lay.panels) do
            local c = p.cells[1]
            local cx, cy = M.xy(c)
            local px, py = gx + (cx - 1) * cs + 8, gy + (cy - 1) * cs + 8
            local stt = state[id]
            local lost = stt == "broken" or (s.over and stt == "open")
            local label = (p.kind == "sum" and ("Σ" .. p.target) or RULE[p.kind]) .. " " .. p.points
            if stt == "good" then label = "✓ " .. p.points elseif lost then label = "✗ " .. (p.kind == "sum" and ("Σ" .. p.target) or RULE[p.kind]) end
            local tw = K.textWidth(label, 22, true) + 16
            local bg = stt == "good" and (K.bw and K.WHITE or C.lgreen) or K.WHITE
            K.rbox(bb, px, py, tw, 34, bg, lost and K.GRAY or INK, 2, 8)
            K.drawText(bb, label, 22, px, py, tw, 34, lost and K.DARK or INK, true)
        end

        -- the dice tray
        local dw = math.min(150, cs + 10)
        local gap = math.floor((w - 3 * dw) / 4)
        for k = 1, M.DICE do
            local dx, dy = x + gap + (k - 1) * (dw + gap), ty + 8
            local v = val(k)
            local isSel, isLine = sel == k, line == k
            if s.over then
                K.rbox(bb, dx, dy, dw, dw, K.WHITE, K.LIGHT, 3, 20)
            else
                if isSel or isLine then K.rbox(bb, dx - 10, dy - 10, dw + 20, dw + 20, isSel and C.red or C.blue, false, 0, 26) end
                K.rbox(bb, dx, dy, dw, dw, GLASS[v], INK, 3, 20)
                pips(bb, dx, dy, dw, v, onGlass(v))
                if tint[k] ~= 0 then
                    K.rbox(bb, dx + dw - 52, dy - 14, 62, 38, K.WHITE, INK, 2, 10)
                    K.drawText(bb, (tint[k] > 0 and "+" or "−") .. "1", 24, dx + dw - 52, dy - 14, 62, 38, INK, true)
                end
            end
            local cap = ""
            if not s.over then
                if isSel then cap = "colour: " .. NAMES[v]
                elseif isLine then cap = v == 6 and "line: any" or ("line: " .. v)
                elseif sel then cap = v == 6 and "or any" or ("or line " .. v) end
            end
            if cap ~= "" then K.drawText(bb, cap, 24, dx - gap / 2 + 4, dy + dw + 6, dw + gap - 8, 30, (isSel and C.red) or (isLine and C.blue) or K.DARK, true) end
            hit(x, y, dx - 10, dy - 10, dw + 20, dw + 44, function() G.tapDie(k) end)
        end

        -- the end of the window: a panel over it
        if s.over and not peek then
            local pw, ph = math.floor(cs * M.N * 0.9), 420
            local px, py = gx + math.floor((cs * M.N - pw) / 2), gy + math.floor((cs * M.N - ph) / 2)
            local rib, k = M.ribbon(score)
            local col = k == 3 and C.yellow or (k == 2 and C.blue or (k == 1 and C.orange or K.GRAY))
            K.rbox(bb, px, py, pw, ph, K.WHITE, INK, 6, 24)
            K.rbox(bb, px + 6, py + 6, pw - 12, 70, K.lighten(col, 0.7), false, 0, 18)
            K.drawText(bb, rib and (rib .. " ribbon") or "No ribbon this time", 40, px, py + 8, pw, 66, INK, true)
            K.drawText(bb, score .. " points", 60, px, py + 84, pw, 74, INK, true)
            K.drawText(bb, string.format("panels %d (%d of %d)  ·  glow %d  ·  tints %d", parts.panels, parts.good, parts.count, parts.glow, parts.tints),
                24, px, py + 160, pw, 34, K.DARK, false)
            local nxt
            for _, r in ipairs(M.RIBBONS) do if score < r[2] then nxt = r break end end
            K.drawText(bb, nxt and (nxt[1] .. " at " .. nxt[2] .. "  ·  best " .. rec.best) or ("Top ribbon!  ·  best " .. rec.best),
                24, px, py + 196, pw, 34, K.DARK, false)
            if s.daily then K.drawText(bb, "Today's window: your best " .. (rec.dayDate == s.daily and rec.dayBest or score), 24, px, py + 232, pw, 34, K.DARK, false) end
            K.rbox(bb, px + 40, py + 286, pw - 80, 76, K.lighten(C.orange, 0.75), C.orange, 3, 16)
            K.drawText(bb, "Tap here for a new window", 30, px + 40, py + 286, pw - 80, 76, INK, true)
            K.drawText(bb, "Tap outside this panel to see the window", 20, px, py + ph - 46, pw, 30, K.DARK, false)
            hit(x, y, px, py, pw, ph, function() G.fresh() end)
        end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    local function say(msg, full) G.set(msg) G.redraw(full) end

    -- ------------------------------------------------------------ playing
    local function tapDie(k)
        if s.over then return end
        hint = nil
        if not sel then sel, focus = k, k
        elseif sel == k then tint[k] = 0 if line then tint[line] = 0 end sel, line, focus = nil, nil, nil
        elseif line == k then tint[k] = 0 line, focus = nil, sel
        else
            if line then tint[line] = 0 end
            line, focus = k, k
        end
        say(prompt())
    end

    local function tapSquare(c)
        if s.over then
            peek = not peek
            say(peek and "Tap the window again for the score panel." or prompt())
            return
        end
        if not sel then
            say(s.g[c] > 0 and ("That's " .. NAMES[s.g[c]] .. " glass. First tap a die for the colour.") or "First tap a die: its number is the colour.")
            return
        end
        if s.g[c] > 0 then say("That square has glass already.") return end
        local l = targets()[c]
        if not l then
            say("Not in the line: choose a marked square.")
            return
        end
        if cost(l) > s.tints then say("Not enough tints for that.") return end
        local t, earned = M.play(s, { d = sel, t = tint[sel], l = l, lt = tint[l], c = c })
        if not t then say("That move doesn't fit.") return end
        prev, s = s, t
        local v = s.g[c]
        clearPick()
        local msg = "Set " .. NAMES[v] .. (earned > 0 and ", +1 tint." or ".")
        if s.over then
            finished()
            local sc = M.score(s)
            msg = "Window done: " .. sc .. " points. Tap the panel for a new one."
        else
            msg = msg .. " " .. prompt()
        end
        say(msg, s.over or s.round % 6 == 0)
    end

    local function tintBy(dlt)
        if s.over then return end
        if not focus then say("Tap a die first, then tint it.") return end
        local k = focus
        local nt = tint[k] + dlt
        if nt < -1 or nt > 1 then say("A die can move only one step.") return end
        local v = s.dice[k] + nt
        if v < 1 or v > 6 then say("Dice go from 1 to 6.") return end
        local old = tint[k]
        tint[k] = nt
        -- (focus is the colour die or the line die: only those two can cost tints)
        local used = math.abs(tint[sel] or 0) + math.abs(line and tint[line] or 0)
        if used > s.tints then tint[k] = old say(s.tints == 0 and "No tints left: set glass on a jewel for one." or "Not enough tints.") return end
        hint = nil
        say((nt == 0 and "Tint taken back. " or "") .. prompt())
    end

    local rules = table.concat({
        "HOW TO PLAY",
        "Fill a window of coloured glass. Lead lines split the 5 × 5 window into panels, and each panel has a rule on its tag:",
        "=   every piece in the panel is the same colour\n≠   every piece is a different colour\nΣ9  the numbers on its pieces add up to exactly 9",
        "Each round three dice are rolled. A die's number is a colour: 1 ruby, 2 amber, 3 gold, 4 green, 5 blue, 6 violet.",
        "Give two dice a job. Tap one: it is the COLOUR. Another one sets the LINE: the row or the column with its number (rows and columns count 1 to 5 from the top left). A 6 lets the glass go anywhere, and so does a line with no empty square. The squares you may use are marked with a ring; tap one to set the glass.",
        "If both other dice could set the line, the game picks one for you. Tap a second die to choose the line yourself.",
        "Tints: Tint − and Tint + move the die you tapped last one step down or up. You start with 2; setting glass on a jewel square (◆) earns one back, up to 5.",
        "There are only 18 rounds for 25 squares, so you can't finish every panel: choose which ones to go for.",
        "Score: a finished panel that keeps its rule scores the points on its tag (✓). A broken or unfinished panel scores nothing (✗). Two pieces of the same colour touching across a lead line glow: 1 point each pair (the small white diamonds). Every tint left at the end: 1 point.",
        "Ribbons: bronze at " .. M.RIBBONS[1][2] .. ", silver at " .. M.RIBBONS[2][2] .. ", gold at " .. M.RIBBONS[3][2] .. " points.",
        "New gives you today's window (the same lead lines and dice for everybody today) or a fresh random one. Hint marks a good move. Undo takes back your last move. Your window is saved when you leave.",
    }, "\n\n")

    local function records()
        local avg = rec.played > 0 and math.floor(rec.total / rec.played + 0.5) or 0
        local lines = {
            "Windows finished: " .. rec.played .. (rec.played > 0 and ("   ·   average " .. avg .. " points") or ""),
            "Best: " .. rec.best .. " points",
            "Ribbons: gold " .. rec.gold .. "  ·  silver " .. rec.silver .. "  ·  bronze " .. rec.bronze,
            "Ribbons in a row: " .. rec.streak .. "   (longest " .. rec.topStreak .. ")",
            "Days played: " .. rec.days .. (rec.dayDate and ("   ·   last " .. rec.dayDate .. ", best " .. rec.dayBest) or ""),
        }
        K.viewer("Leadlight: records", table.concat(lines, "\n\n"))
    end

    local function confirmLeave(text, fn)
        if s.over or s.round == 1 then fn() return end
        K.confirm(text, fn, "New window")
    end

    -- a window to draw until we know whether a saved one comes back
    newGame(nil)

    G = K.game{ keep = { app = "leadlight",
        get = function()
            if s.over then return nil end
            return { s = M.save(s), prev = prev and M.save(prev) or nil }
        end,
        set = function(t)
            local r = M.restore(t.s)
            if not r or r.over then return false end
            s, prev, counted, peek = r, nil, false, false
            local p = M.restore(t.prev)
            if p and not p.over and p.seed == r.seed and p.round == r.round - 1 then prev = p end
            clearPick()
        end },
        title = "Leadlight", color = C.purple, paint = paint, tap = tap, on_close = on_close, btn_px = 28, status_px = 30, rows = {
        { { text = "Tint −", callback = function() tintBy(-1) end },
          { text = "Tint +", callback = function() tintBy(1) end },
          { text = "Hint", callback = function()
              if s.over then return end
              local m = M.choose(s)
              if not m then return end
              clearPick()
              sel, line, focus = m.d, m.l, m.d
              tint[m.d], tint[m.l] = m.t, m.lt
              hint = { c = m.c }
              say("Hint: " .. NAMES[val(m.d)] .. " in " .. where(m.c) .. ".")
          end },
          { text = "Undo", callback = function()
              if not prev or s.over then say(s.over and "The window is done: tap the panel for a new one." or "Nothing to undo.") return end
              s, prev = prev, nil
              clearPick()
              say("Took back your last move. " .. prompt())
          end } },
        { { text = "New", callback = function()
              K.choose("New window", { "Today's window (" .. today() .. ")", "A new random window" }, function(i)
                  confirmLeave("Leave this window unfinished and start a new one?", function() G.fresh(nil, i == 1 and today() or nil) end)
              end)
          end },
          { text = "Records", callback = records },
          { text = "How to play", callback = function() K.viewer("Leadlight: how to play", rules) end } } } }

    G.tapSquare, G.tapDie = tapSquare, tapDie
    function G.fresh(prefix, daily)
        newGame(daily)
        say((prefix or "") .. (daily and "Today's window. " or "A new window. ") .. prompt(), true)
    end

    if G.resumed then
        G.set("Welcome back. " .. prompt())
    else
        -- today's window first; once it is done, a random one (New can still replay today's)
        local done = rec.dayDate == today()
        newGame(not done and today() or nil)
        G.set(rec.played == 0 and "Set coloured glass by the dice. New here? Tap How to play."
            or (done and "A fresh window (today's is done). Tap a die for the colour." or ("Today's window. " .. prompt())))
    end
    G.show()
end

-- Prowl: turn-based stealth puzzle. Rules in ktprowl.lua; this file draws the heist and handles taps.
return function(on_close)
    local K = require("ktkit")
    local P = require("ktprowl")
    local C = K.C
    local st = K.settings("prowl")
    local rec = st:readSetting("record") or {}
    rec.stars = type(rec.stars) == "table" and rec.stars or {}
    rec.moves = type(rec.moves) == "table" and rec.moves or {}
    rec.daily = type(rec.daily) == "table" and rec.daily or {}
    rec.cleared, rec.caught = tonumber(rec.cleared) or 0, tonumber(rec.caught) or 0
    for n in pairs(rec.stars) do
        if type(n) ~= "number" or type(rec.stars[n]) ~= "number" or type(rec.moves[n]) ~= "number" then rec.stars[n], rec.moves[n] = nil, nil end
    end
    for dd, v in pairs(rec.daily) do if type(v) ~= "table" or type(v.moves) ~= "number" then rec.daily[dd] = nil end end

    local cur, lv, s, hist, G = nil, nil, nil, {}, nil
    local hits = {}
    local cache = {}
    local WALL = K.rgb(0x4A, 0x4A, 0x58)
    local WALL2 = K.rgb(0x6A, 0x6A, 0x7A)
    local LIGHT = K.bw and K.LIGHT or K.rgb(0xFF, 0xE2, 0x50) -- lantern light: strong enough for Kaleido
    local GUARD = { patrol = C.red, loop = C.orange, sentry = C.purple }

    local function key(c) return c.mode == "daily" and ("d" .. c.date) or ("h" .. c.n) end
    local function load(c)
        cur = c
        local k = key(c)
        if not cache[k] then cache[k] = c.mode == "daily" and P.daily(c.date) or P.heist(c.n) end
        lv = cache[k]
        s, hist = P.newGame(lv), {}
    end
    local function unlocked(n) return n == 1 or (rec.stars[n - 1] or 0) > 0 end
    local function firstOpen()
        for n = 1, P.HEISTS do if (rec.stars[n] or 0) == 0 then return n end end
        return P.HEISTS
    end
    local function title()
        if cur.mode == "daily" then return "Daily heist" end
        return "Heist " .. cur.n .. " of " .. P.HEISTS
    end
    local function starText(n) return string.rep("★", n) .. string.rep("☆", 3 - n) end
    local function save() st:saveSetting("record", rec); pcall(st.flush, st) end

    local function finished()
        if s.counted then return end
        s.counted = true
        local stars = P.stars(lv, s.moves, s.hints)
        if s.state == "won" then
            rec.cleared = rec.cleared + 1
            if cur.mode == "daily" then
                local d = rec.daily[cur.date]
                if type(d) ~= "table" or s.moves < (d.moves or 999) or stars > (d.stars or 0) then
                    rec.daily[cur.date] = { moves = math.min(s.moves, type(d) == "table" and d.moves or 999), stars = math.max(stars, type(d) == "table" and d.stars or 0) }
                end
                local days = {}
                for dd in pairs(rec.daily) do days[#days + 1] = dd end
                table.sort(days)
                for i = 1, #days - 30 do rec.daily[days[i]] = nil end
            else
                rec.stars[cur.n] = math.max(rec.stars[cur.n] or 0, stars)
                rec.moves[cur.n] = math.min(rec.moves[cur.n] or 999, s.moves)
            end
        else
            rec.caught = rec.caught + 1
        end
        save()
    end

    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end

    local function tri(bb, cx, cy, r, d, col)
        -- a small arrowhead pointing in direction d
        local dx, dy = P.DX[d] or 0, P.DY[d] or 0
        if dx == 0 and dy == 0 then return end
        local px, py = -dy, dx
        K.poly(bb, { cx + dx * r, cy + dy * r, cx - dx * r * 0.4 + px * r * 0.6, cy - dy * r * 0.4 + py * r * 0.6,
            cx - dx * r * 0.4 - px * r * 0.6, cy - dy * r * 0.4 - py * r * 0.6 }, col)
    end

    local function hatch(bb, px, py, cs, col)
        -- diagonal stripes: lit after the guards' next step
        for k = 1, 3 do
            local o = math.floor(cs * k / 4)
            K.line(bb, px + o, py + 4, px + 4, py + o, 3, col)
            K.line(bb, px + cs - 4, py + cs - o, px + cs - o, py + cs - 4, 3, col)
        end
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        -- top strip
        K.fill(bb, x, y, w, 66, K.lighten(C.navy, 0.85))
        K.drawTextL(bb, title(), 30, x + 16, y + 14, C.navy, true)
        local left = P.gemsLeft(lv, s)
        K.drawTextL(bb, "◆ " .. (#lv.gems - left) .. "/" .. #lv.gems, 30, x + 330, y + 14, C.blue, true)
        K.drawTextL(bb, "Moves " .. s.moves .. "  ·  par " .. lv.par, 26, x + 470, y + 18, K.BLACK, true)
        local best
        if cur.mode == "daily" then
            local d = rec.daily[cur.date]
            best = type(d) == "table" and ("Best " .. d.moves) or cur.date
        else
            best = (rec.stars[cur.n] or 0) > 0 and starText(rec.stars[cur.n]) or "not cleared"
        end
        K.drawTextL(bb, best, 24, x + w - K.textWidth(best, 24, true) - 16, y + 20, K.DARK, true)

        -- board
        local cs = math.floor(math.min(w / P.W, (h - 80) / P.H))
        local bx, by = x + math.floor((w - cs * P.W) / 2), y + 74
        local now, nxt = P.lit(lv, s.t), P.lit(lv, s.t + 1)
        local route = {}
        for _, g in ipairs(lv.guards) do for _, c in ipairs(g.path or {}) do route[c] = true end end
        local gemAt = {}
        for k, gi in ipairs(lv.gems) do if not P.hasGem(lv, s, k) then gemAt[gi] = true end end
        local open = s.mask == P.allGems(lv)
        for i = 1, P.N do
            local cx, cy = P.xy(i)
            local px, py = bx + (cx - 1) * cs, by + (cy - 1) * cs
            local c = P.cell(lv, i)
            if c == "#" then
                K.fill(bb, px, py, cs, cs, WALL)
                K.fill(bb, px, py + math.floor(cs / 3), cs, 2, WALL2)
                K.fill(bb, px, py + math.floor(2 * cs / 3), cs, 2, WALL2)
                K.fill(bb, px + math.floor(cs / 2), py, 2, math.floor(cs / 3), WALL2)
                K.fill(bb, px + math.floor(cs / 4), py + math.floor(cs / 3), 2, math.floor(cs / 3), WALL2)
                K.fill(bb, px + math.floor(3 * cs / 4), py + math.floor(2 * cs / 3), 2, cs - math.floor(2 * cs / 3), WALL2)
            else
                local bg = K.WHITE
                if c == "h" then bg = C.lgreen elseif now.lit[i] then bg = LIGHT end
                K.fill(bb, px, py, cs, cs, bg)
                K.border(bb, px, py, cs, cs, 1, K.LIGHT)
                if c == "h" then
                    if now.lit[i] then K.border(bb, px + 2, py + 2, cs - 4, cs - 4, 6, C.yellow) end
                    for k = 0, 2 do K.disc(bb, px + cs * (0.28 + 0.22 * k), py + cs * (k == 1 and 0.36 or 0.6), cs * 0.16, C.green, C.green, 1) end
                elseif c == "E" then
                    local dc = open and C.green or C.brown
                    K.rbox(bb, px + cs * 0.18, py + cs * 0.1, cs * 0.64, cs * 0.8, dc, K.BLACK, 2, 8)
                    K.disc(bb, px + cs * 0.68, py + cs * 0.52, cs * 0.05, C.yellow, K.BLACK, 1)
                    K.drawText(bb, open and "EXIT" or "door", math.floor(cs * 0.18), px, py + cs * 0.16, cs, cs * 0.24, K.WHITE, true)
                end
                if nxt.lit[i] then hatch(bb, px, py, cs, C.orange) end
                if route[i] then K.disc(bb, px + cs / 2, py + cs / 2, cs * 0.06, K.GRAY, K.GRAY, 1) end
                if gemAt[i] then
                    local gx, gy, r = px + cs / 2, py + cs / 2, cs * 0.26
                    K.poly(bb, { gx, gy - r, gx + r * 0.8, gy, gx, gy + r, gx - r * 0.8, gy }, C.blue)
                    K.poly(bb, { gx, gy - r * 0.55, gx + r * 0.35, gy, gx, gy + r * 0.2, gx - r * 0.35, gy }, C.lblue)
                end
            end
        end
        -- squares you can step to
        if s.state == "play" then
            for d = 1, 4 do
                local b = P.step(s.pos, d)
                if P.walkable(lv, b) then
                    local cx, cy = P.xy(b)
                    K.border(bb, bx + (cx - 1) * cs + 5, by + (cy - 1) * cs + 5, cs - 10, cs - 10, 3, C.blue)
                end
            end
        end
        -- guards
        for n, g in ipairs(lv.guards) do
            local p, f = P.guardAt(g, s.t)
            local cx, cy = P.xy(p)
            local gx, gy = bx + (cx - 0.5) * cs, by + (cy - 0.5) * cs
            K.disc(bb, gx, gy, cs * 0.34, GUARD[g.kind], K.BLACK, 3)
            tri(bb, gx, gy, cs * 0.24, f, K.WHITE)
            if g.kind == "sentry" then K.drawText(bb, "↻", math.floor(cs * 0.22), gx - cs * 0.5, gy + cs * 0.12, cs, cs * 0.3, K.WHITE, true) end
            if s.state == "caught" and s.by == n then K.ring(bb, gx, gy, cs * 0.44, C.red, 5) end
        end
        -- the thief
        do
            local cx, cy = P.xy(s.pos)
            local tx, ty = bx + (cx - 0.5) * cs, by + (cy - 0.5) * cs
            K.disc(bb, tx, ty, cs * 0.3, K.BLACK, K.BLACK, 1)
            K.ring(bb, tx, ty, cs * 0.18, K.WHITE, 4)
            if s.state == "caught" then K.ring(bb, tx, ty, cs * 0.42, C.red, 6) end
        end
        K.border(bb, bx - 3, by - 3, cs * P.W + 6, cs * P.H + 6, 3, K.BLACK)

        -- taps on squares
        for i = 1, P.N do
            local cx, cy = P.xy(i)
            hit(x, y, bx + (cx - 1) * cs, by + (cy - 1) * cs, cs, cs, function()
                if s.state ~= "play" then
                    G.set(s.state == "won" and "Heist cleared. Tap the panel for the next one." or "Caught. Tap Undo or Restart.")
                    G.redraw(false) return
                end
                local d = P.dirTo(s.pos, i)
                if not d then G.set("Tap a square next to the thief, or the thief to wait.") G.redraw(false) return end
                if not P.walkable(lv, i) then G.set("That's a wall.") G.redraw(false) return end
                G.act(d)
            end)
        end

        -- end panels
        if s.state ~= "play" then
            local pw, ph = math.floor(w * 0.86), 300
            local px, py = x + math.floor((w - pw) / 2), by + math.floor((cs * P.H - ph) / 2)
            local won = s.state == "won"
            K.rbox(bb, px, py, pw, ph, K.WHITE, won and C.green or C.red, 6, 24)
            if won then
                local stars = P.stars(lv, s.moves, s.hints)
                K.drawText(bb, cur.mode == "daily" and "Daily heist cleared!" or ("Heist " .. cur.n .. " cleared!"), 44, px, py + 18, pw, 60, C.green, true)
                K.drawText(bb, starText(stars), 64, px, py + 82, pw, 76, C.orange, true)
                local line = s.moves .. " moves  ·  par " .. lv.par .. (s.hints > 0 and ("  ·  " .. s.hints .. " hint" .. (s.hints == 1 and "" or "s")) or "")
                K.drawText(bb, line, 28, px, py + 166, pw, 40, K.BLACK, true)
                local nexttext
                if cur.mode == "daily" then nexttext = "Tap here to go on with the heists"
                elseif cur.n < P.HEISTS then nexttext = "Tap here for heist " .. (cur.n + 1)
                else nexttext = "All 24 heists done! Tap for the daily heist" end
                K.rbox(bb, px + 40, py + 220, pw - 80, 64, K.lighten(C.green, 0.8), C.green, 3, 16)
                K.drawText(bb, nexttext, 28, px + 40, py + 220, pw - 80, 64, K.BLACK, true)
                hit(x, y, px, py, pw, ph, function()
                    if cur.mode == "daily" then load({ mode = "camp", n = firstOpen() })
                    elseif cur.n < P.HEISTS then load({ mode = "camp", n = cur.n + 1 })
                    else load({ mode = "daily", date = K.today() }) end
                    G.set(title() .. ": " .. #lv.gems .. (#lv.gems == 1 and " gem" or " gems") .. " to take, then the door.")
                    G.redraw(true)
                end)
            else
                K.drawText(bb, "Caught!", 52, px, py + 22, pw, 66, C.red, true)
                K.drawWrapped(bb, "You " .. (s.why or "were seen") .. ".", 30, px + 40, py + 104, pw - 80, K.BLACK, true, 1.2)
                K.rbox(bb, px + 40, py + 220, pw - 80, 64, K.lighten(C.red, 0.85), C.red, 3, 16)
                K.drawText(bb, "Tap here to take that step back", 28, px + 40, py + 220, pw - 80, 64, K.BLACK, true)
                hit(x, y, px, py, pw, ph, function() G.undo() end)
            end
        end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    local function snapshot() return { pos = s.pos, t = s.t, mask = s.mask, moves = s.moves } end

    local rules = table.concat({
        "HOW TO PLAY",
        "You are a thief. Take every blue gem ◆, then leave by the door on the top row. Guards walk fixed routes with lanterns: don't let one see you.",
        "Each turn you move one square (tap a square outlined in blue) or wait (tap the thief, or Wait). Then every guard takes one step.",
        "A guard lights its own square and up to " .. 3 .. " squares straight ahead (2 in the first heists); walls block the light. Yellow squares are lit now. Striped squares will be lit after the guards' next step.",
        "You are caught if you end your move on a lit square, if a guard's next step lights your square, or if you and a guard bump into each other. So: step only onto squares that are neither yellow nor striped, and not onto or in front of a guard.",
        "Hedges (green bushes) hide you: lanterns can't see you there. Guards can still bump into you.",
        "Red guards walk their route to the end and back. Orange guards walk round in a loop. Purple guards (↻) stand still and turn. Grey dots mark the routes; the white arrow shows where a guard looks and steps next.",
        "Par is the fewest moves that can clear the heist. At par or under: ★★★. A few moves over: ★★. Otherwise ★. Hint makes the best next move for you, but a heist cleared with hints scores ★.",
        "Undo takes back a move, also the one that got you caught. Clear a heist to open the next of 24. The daily heist is the same for everyone on the same date. Your heist is saved when you leave.",
    }, "\n\n")

    local function heistMenu()
        local m
        local items = {}
        local d = rec.daily[K.today()]
        items[#items + 1] = { text = "Daily heist  ·  " .. K.today() .. (type(d) == "table" and ("  ·  best " .. d.moves .. " moves " .. starText(d.stars or 1)) or ""),
            callback = function() K.close(m); load({ mode = "daily", date = K.today() }); G.set("Today's heist."); G.redraw(true) end }
        for n = 1, P.HEISTS do
            local sn = rec.stars[n] or 0
            local open = unlocked(n)
            items[#items + 1] = { text = "Heist " .. n .. "   " .. (sn > 0 and (starText(sn) .. "   " .. rec.moves[n] .. " moves") or (open and "open" or "locked")),
                callback = function()
                    if not open then K.info("Clear heist " .. (n - 1) .. " first.") return end
                    K.close(m); load({ mode = "camp", n = n }); G.set(title() .. ": " .. #lv.gems .. (#lv.gems == 1 and " gem" or " gems") .. " to take, then the door."); G.redraw(true)
                end }
        end
        local total = 0
        for n = 1, P.HEISTS do total = total + (rec.stars[n] or 0) end
        m = K.menu{ title = "Heists  ·  " .. total .. " / " .. (3 * P.HEISTS) .. " ★", items = items, per_page = 13 }
    end

    local function confirmLeave(fn)
        if s.state == "play" and s.moves > 0 then K.confirm("Start this heist again from the beginning?", fn, "Restart") else fn() end
    end

    load({ mode = "camp", n = firstOpen() })

    G = K.game{ keep = { app = "prowl",
        get = function()
            if s.state == "won" then return nil end
            return { mode = cur.mode, n = cur.n, date = cur.date, pos = s.pos, t = s.t, mask = s.mask, moves = s.moves,
                hints = s.hints, state = s.state, why = s.why, by = s.by, hist = hist }
        end,
        set = function(t)
            if t.mode ~= "camp" and t.mode ~= "daily" then return false end
            if t.mode == "camp" and (type(t.n) ~= "number" or t.n < 1 or t.n > P.HEISTS or t.n ~= math.floor(t.n)) then return false end
            if t.mode == "daily" and (type(t.date) ~= "string" or not t.date:match("^%d%d%d%d%-%d%d%-%d%d$")) then return false end
            local function int(v) return type(v) == "number" and v >= 0 and v == math.floor(v) and v < 1e9 end
            if not int(t.pos) or t.pos < 1 or t.pos > P.N or not int(t.t) or not int(t.mask) then return false end
            if t.state ~= "play" and t.state ~= "caught" then return false end
            load({ mode = t.mode, n = t.n, date = t.date })
            if not P.walkable(lv, t.pos) or t.mask < 0 or t.mask > P.allGems(lv) then load({ mode = "camp", n = firstOpen() }) return false end
            s.pos, s.t, s.mask, s.moves, s.hints, s.state = t.pos, t.t, t.mask, tonumber(t.moves) or 0, tonumber(t.hints) or 0, t.state
            s.why, s.by = t.why, t.by
            hist = {}
            for _, hh in ipairs(type(t.hist) == "table" and t.hist or {}) do
                if type(hh) == "table" and int(hh.pos) and int(hh.t) and int(hh.mask) and int(hh.moves) and hh.mask >= 0 and hh.mask <= P.allGems(lv) and P.walkable(lv, hh.pos) then
                    hist[#hist + 1] = hh
                end
            end
        end },
        title = "Prowl", color = C.navy, paint = paint, tap = tap, on_close = on_close, btn_px = 28, rows = {
        { { text = "Undo", callback = function() G.undo() end },
          { text = "Wait", callback = function()
              if s.state ~= "play" then G.set(s.state == "won" and "Heist cleared." or "Caught. Tap Undo or Restart.") G.redraw(false) return end
              G.act(0)
          end },
          { text = "Hint", callback = function()
              if s.state == "caught" then G.set("Undo first, then ask for a hint.") G.redraw(false) return end
              if s.state ~= "play" then return end
              local sol = P.solve(lv, s.pos, s.t, s.mask)
              if not sol or #sol == 0 then G.set("No safe way on from here: Undo or Restart.") G.redraw(false) return end
              s.hints = s.hints + 1
              G.act(sol[1], "Hint: " .. (sol[1] == 0 and "wait" or ("go " .. P.DIRNAME[sol[1]])) .. " (" .. #sol .. " moves to go). ")
          end },
          { text = "Restart", callback = function()
              confirmLeave(function() s, hist = P.newGame(lv), {}; G.set("Back to the start of " .. title():lower() .. "."); G.redraw(true) end)
          end },
          { text = "Heists", callback = heistMenu },
          { text = "Rules", callback = function() K.viewer("Prowl: how to play", rules) end } } } }

    function G.act(d, prefix)
        local before = snapshot()
        local had = s.mask
        local ok = P.move(lv, s, d)
        if not ok then G.set("Can't go that way.") G.redraw(false) return end
        hist[#hist + 1] = before
        while #hist > 200 do table.remove(hist, 1) end
        local msg
        if s.state == "caught" then
            finished()
            msg = "Caught: you " .. s.why .. ". Tap Undo."
        elseif s.state == "won" then
            finished()
            msg = "Cleared in " .. s.moves .. " moves (par " .. lv.par .. "). " .. starText(P.stars(lv, s.moves, s.hints))
        elseif s.mask ~= had then
            local left = P.gemsLeft(lv, s)
            msg = left == 0 and "Every gem taken: now slip out by the door." or ("A gem! " .. left .. " to go.")
        else
            msg = d == 0 and "You wait in the shadows." or ("Moved " .. P.DIRNAME[d] .. ".")
        end
        G.set((prefix or "") .. msg)
        G.redraw(s.state ~= "play" or s.moves % 12 == 0)
    end

    function G.undo()
        if s.state == "won" then G.set("Heist cleared: tap the panel for the next one.") G.redraw(false) return end
        local h = table.remove(hist)
        if not h then G.set("Nothing to undo.") G.redraw(false) return end
        local hints = s.hints
        s = P.newGame(lv)
        s.pos, s.t, s.mask, s.moves, s.hints = h.pos, h.t, h.mask, h.moves, hints
        G.set("Took back a move.")
        G.redraw(false)
    end

    if G.resumed then G.set("Welcome back to " .. title():lower() .. ".")
    elseif rec.cleared == 0 then G.set("Take the gem and reach the door unseen. New here? Tap Rules.")
    else G.set(title() .. ": " .. #lv.gems .. (#lv.gems == 1 and " gem" or " gems") .. " to take, then the door.") end
    G.show()
end

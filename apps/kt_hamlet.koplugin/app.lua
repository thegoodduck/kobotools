-- Hamlet: place 36 buildings on a 6 x 6 village for points. Rules in kthamlet.lua.
return function(on_close)
    local K = require("ktkit")
    local H = require("kthamlet")
    local st = K.settings("hamlet")
    local rec = st:readSetting("record") or { best = 0, games = 0, daily = {} }
    rec.daily = type(rec.daily) == "table" and rec.daily or {}
    local s, G, pick, undo = nil, nil, 1, nil
    local hits = {}
    local C = K.C
    local COL = { house = C.orange, park = C.green, shop = C.blue, mill = C.brown, well = C.cyan, tower = C.purple }

    local function daily() s = H.daily(K.today()); pick, undo = 1, nil end
    local function fresh() s = H.new(os.time() % 2147483647); pick, undo = 1, nil end
    daily()

    local function finished()
        if s.counted then return end
        s.counted = true
        local sc = H.score(s)
        rec.games = rec.games + 1
        if sc > rec.best then rec.best = sc end
        if s.daily then rec.daily[s.daily] = math.max(rec.daily[s.daily] or 0, sc) end
        -- keep the last 30 days only
        local days = {}
        for d in pairs(rec.daily) do days[#days + 1] = d end
        table.sort(days)
        for i = 1, #days - 30 do rec.daily[days[i]] = nil end
        st:saveSetting("record", rec); st:flush()
    end

    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end

    local function tile(bb, x, y, w, h, kind, sub, dim)
        local col = COL[kind] or K.DARK
        K.rbox(bb, x, y, w, h, dim and K.GRAY_E or K.lighten(col, 0.75), dim and K.GRAY or col, 3, 14)
        K.disc(bb, x + w / 2, y + h * 0.4, math.min(w, h) * 0.24, col, K.BLACK, 2)
        K.drawText(bb, H.INFO[kind].letter, math.floor(math.min(w, h) * 0.26), x, y + h * 0.4 - math.min(w, h) * 0.2, w, math.min(w, h) * 0.4, K.WHITE, true)
        if sub then K.drawText(bb, sub, math.floor(math.min(w, h) * 0.16), x, y + h * 0.7, w, h * 0.26, K.BLACK, true) end
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        local total = H.score(s)
        K.fill(bb, x, y, w, 64, K.lighten(C.green, 0.8))
        K.drawTextL(bb, "Score " .. total, 32, x + 16, y + 12, K.BLACK, true)
        K.drawTextL(bb, "Turn " .. math.min(s.turn, H.TURNS) .. " / " .. H.TURNS, 26, x + 250, y + 18, K.DARK, true)
        local best = s.daily and ("Today's best " .. (rec.daily[s.daily] or 0)) or ("Best " .. rec.best)
        K.drawTextL(bb, (s.daily and "Daily village · " or "Random village · ") .. best, 22, x + 470, y + 22, K.DARK)
        -- board
        local offer_h = 190
        local cs = math.floor(math.min(w, h - 64 - offer_h - 30) / H.N)
        local bx, by = x + math.floor((w - cs * H.N) / 2), y + 76
        local groups = nil
        for gy = 1, H.N do for gx = 1, H.N do
            local px, py = bx + (gx - 1) * cs, by + (gy - 1) * cs
            local k = H.at(s, gx, gy)
            if k then
                local pts = H.points(s, gx, gy, groups)
                tile(bb, px + 3, py + 3, cs - 6, cs - 6, k, (pts >= 0 and "+" or "") .. pts, false)
                if s.last == (gy - 1) * H.N + gx then K.rbox(bb, px + 1, py + 1, cs - 2, cs - 2, nil, K.BLACK, 3, 14) end
            else
                K.rbox(bb, px + 3, py + 3, cs - 6, cs - 6, K.GRAY_E, K.LIGHT, 1, 14)
                if s.state == "play" and s.offer[pick] then
                    local gn = H.gain(s, pick, gx, gy)
                    K.drawText(bb, (gn >= 0 and "+" or "") .. gn, math.floor(cs * 0.26), px, py, cs, cs,
                        gn > 0 and C.green or gn < 0 and C.red or K.GRAY, true)
                end
            end
            hit(x, y, px, py, cs, cs, function()
                local kk = H.at(s, gx, gy)
                if kk then
                    local pts, why = H.points(s, gx, gy)
                    G.set(H.INFO[kk].name .. ": " .. pts .. " (" .. why .. ")")
                    G.redraw(false) return
                end
                if s.state ~= "play" then return end
                undo = K.copy(s)
                local kind = s.offer[pick]
                local before = H.score(s)
                H.place(s, pick, gx, gy)
                pick = 1
                local d = H.score(s) - before
                if s.state == "done" then finished(); G.set("Village finished: " .. H.score(s) .. " points.")
                else G.set(H.INFO[kind].name .. " placed: " .. (d >= 0 and "+" or "") .. d .. " points.") end
                G.redraw(s.state ~= "play")
            end)
        end end
        -- offer
        local oy = by + cs * H.N + 20
        if s.state == "play" then
            K.drawTextL(bb, "Choose a building, then a square:", 24, x + 16, oy + 4, K.DARK, true)
            local ow = math.floor((w - 60) / 2)
            for k = 1, 2 do
                local kind = s.offer[k]
                if kind then
                    local ox = x + 20 + (k - 1) * (ow + 20)
                    K.rbox(bb, ox, oy + 40, ow, offer_h - 50, k == pick and K.lighten(COL[kind], 0.85) or K.WHITE, k == pick and K.BLACK or K.GRAY, k == pick and 5 or 2, 16)
                    tile(bb, ox + 12, oy + 52, 110, offer_h - 74, kind, nil, false)
                    K.drawTextL(bb, H.INFO[kind].name, 28, ox + 136, oy + 54, K.BLACK, true)
                    K.drawWrapped(bb, H.INFO[kind].text, 19, ox + 136, oy + 92, ow - 150, K.DARK, false, 1.1)
                    hit(x, y, ox, oy + 40, ow, offer_h - 50, function() pick = k; G.set(H.INFO[kind].name .. ": " .. H.INFO[kind].text); G.redraw(false) end)
                end
            end
        else
            K.drawText(bb, "Final score " .. total, 44, x, oy + 4, w, 56, C.green, true)
            local parts = {}
            for _, e in ipairs(H.breakdown(s)) do parts[#parts + 1] = string.format("%d %s %+d", e.n, H.INFO[e.kind].name:lower() .. (e.n == 1 and "" or "s"), e.points) end
            K.drawText(bb, table.concat(parts, " · "), 20, x, oy + 66, w, 34, K.BLACK, true)
            K.drawText(bb, s.daily and "Come back tomorrow for a new daily village, or tap New." or "Tap New for another village.", 22, x, oy + 110, w, 36, K.DARK)
        end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    local rules = { "Build a village of 36 buildings on a 6 × 6 grid. Each turn two buildings are on offer: tap one, then an empty square. The one you didn't take stays on offer next turn.",
        "While a building is chosen, every empty square shows how many points placing it there would add (or cost). Tap a placed building to see its points.",
        "Next to means the four squares beside it (not diagonals). Within 2 squares counts steps sideways and up or down." }
    for _, k in ipairs(H.KINDS) do rules[#rules + 1] = H.INFO[k].name .. ": " .. H.INFO[k].text end
    rules[#rules + 1] = "The daily village is the same for everyone on the same date. Your village is saved when you leave."

    G = K.game{ keep = { app = "hamlet",
        get = function() if s.state ~= "play" then return nil end return s end,
        set = function(t)
            if type(t.grid) ~= "table" or #t.grid ~= H.TURNS or type(t.offer) ~= "table" or t.state ~= "play" then return false end
            for _, k in ipairs(t.offer) do if not H.INFO[k] then return false end end
            for i = 1, H.TURNS do if t.grid[i] and not H.INFO[t.grid[i]] then return false end end
            s = t
        end },
        title = "Hamlet", color = C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
              if not undo then G.set("Nothing to undo.") return end
              s, undo, pick = undo, nil, 1; G.set("Took back the last building."); G.redraw(false)
          end },
          { text = "Daily", callback = function()
              if s.state == "play" and s.turn > 1 then
                  K.confirm("Leave this village for today's daily village?", function() daily(); G.set("Today's village."); G.redraw(true) end, "Daily village")
              else daily(); G.set("Today's village."); G.redraw(true) end
          end },
          { text = "New", callback = function()
              if s.state == "play" and s.turn > 1 then
                  K.confirm("Leave this village for a random one?", function() fresh(); G.set("A random village."); G.redraw(true) end, "New village")
              else fresh(); G.set("A random village."); G.redraw(true) end
          end },
          { text = "Rules", callback = function() K.viewer("Hamlet", table.concat(rules, "\n\n")) end } } } }
    G.set(G.resumed and "Welcome back." or "Today's village: tap a building below, then a square.")
    G.show()
end

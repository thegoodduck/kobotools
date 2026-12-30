-- Outpost: keep a colony alive for 40 sols. Rules in ktoutpost.lua; this file draws the base and handles taps.
return function(on_close)
    local K = require("ktkit")
    local O = require("ktoutpost")
    local st = K.settings("outpost")
    local rec = st:readSetting("record") or { best = 0, thriving = 0, games = 0 }
    local s, G
    local hits = {}
    local C = K.C
    local KINDC = { hab = C.navy, solar = C.yellow, green = C.green, oxy = C.cyan, drill = C.blue, mine = C.brown,
                    lab = C.purple, bar = C.pink }
    local RES = {
        { key = "o2", name = "Oxygen", col = C.cyan }, { key = "water", name = "Water", col = C.blue },
        { key = "food", name = "Food", col = C.green }, { key = "metal", name = "Metal", col = C.brown },
        { key = "science", name = "Science", col = C.purple }, { key = "morale", name = "Morale", col = C.pink },
    }

    local function newColony() s = O.new(os.time() % 2147483647) end
    newColony()

    local function finished()
        if s.counted then return end
        s.counted = true
        rec.games = rec.games + 1
        local sc = O.score(s)
        if sc > rec.best then rec.best = sc end
        if s.state == "won" then rec.thriving = rec.thriving + 1 end
        st:saveSetting("record", rec); st:flush()
    end

    local function hit(x0, y0, x, y, w, h, fn) hits[#hits + 1] = { x = x - x0, y = y - y0, w = w, h = h, fn = fn } end

    local function signed(n) return n > 0 and ("+" .. n) or n < 0 and ("−" .. -n) or "±0" end

    local function paintTop(bb, x, y, w, p)
        -- sol, colonists, power
        K.fill(bb, x, y, w, 64, K.lighten(C.navy, 0.85))
        K.drawTextL(bb, "Sol " .. math.min(s.sol, O.SOLS) .. " / " .. O.SOLS, 30, x + 16, y + 14, C.navy, true)
        K.drawTextL(bb, string.format("Colonists %d  (room %d)", s.colonists, O.room(s)), 26, x + 230, y + 17,
            s.colonists > O.room(s) and C.red or K.BLACK, true)
        local pw = string.format("Power %d / %d", p.used, p.made)
        K.drawTextL(bb, pw, 26, x + 590, y + 17, p.made - p.used < 1 and C.red or K.BLACK, true)
        if s.storm > 0 then
            K.rbox(bb, x + w - 170, y + 10, 156, 44, C.orange, C.orange, 2, 14)
            K.drawText(bb, "Storm " .. s.storm, 22, x + w - 170, y + 10, 156, 44, K.WHITE, true)
        end
        -- stocks with the change next sol will bring
        local tw = math.floor((w - 5 * 10) / 6)
        for i, r in ipairs(RES) do
            local tx, ty = x + (i - 1) * (tw + 10), y + 76
            local v = s[r.key]
            local d = p.delta[r.key] or 0
            local low = (r.key ~= "science" and r.key ~= "metal" and (v + d < 0 or (r.key == "morale" and v < 40)))
            K.rbox(bb, tx, ty, tw, 112, low and K.lighten(C.red, 0.85) or K.WHITE, low and C.red or r.col, 3, 14)
            K.drawText(bb, r.name, 20, tx, ty + 6, tw, 28, K.DARK, true)
            K.drawText(bb, tostring(v), 40, tx, ty + 32, tw, 46, K.BLACK, true)
            K.drawText(bb, signed(d) .. " next sol", 18, tx, ty + 80, tw, 26, d < 0 and C.red or d > 0 and C.green or K.GRAY, true)
        end
    end

    local function lotMenu(i)
        local b = s.lots[i]
        if s.state ~= "play" then return end
        if not b then
            local names, kinds = {}, {}
            for _, k in ipairs(O.ORDER) do
                local d = O.B[k]
                local can = s.metal >= d.cost
                names[#names + 1] = string.format("%s — %d metal%s: %s", d.name, d.cost, can and "" or " (not enough)", d.text)
                kinds[#kinds + 1] = k
            end
            K.choose("Build on this lot (" .. s.metal .. " metal)", names, function(n)
                if O.build(s, i, kinds[n]) then G.set("Built a " .. O.B[kinds[n]].name .. ".")
                else G.set("Not enough metal for a " .. O.B[kinds[n]].name .. ".") end
                G.redraw(false)
            end)
            return
        end
        local d = O.B[b.kind]
        local opts, acts = {}, {}
        if b.broken then opts[#opts + 1] = "Repair (" .. O.REPAIR .. " metal)"; acts[#acts + 1] = function()
            if O.repair(s, i) then G.set(d.name .. " repaired.") else G.set("Repairs need " .. O.REPAIR .. " metal.") end end end
        opts[#opts + 1] = b.on and "Switch off (frees its worker and power)" or "Switch on"
        acts[#acts + 1] = function() O.toggle(s, i); G.set(d.name .. (b.on and " on." or " off.")) end
        opts[#opts + 1] = "Demolish (+" .. math.floor(d.cost / 2) .. " metal)"
        acts[#acts + 1] = function() K.confirm("Demolish the " .. d.name .. "?", function() O.demolish(s, i); G.set(d.name .. " demolished."); G.redraw(false) end, "Demolish") end
        K.choose(d.name .. ": " .. d.text, opts, function(n) acts[n](); G.redraw(false) end)
    end

    local function paintLots(bb, x0, y0, x, y, w, h, p)
        local n = 4
        local gap = 14
        local cw = math.floor((w - (n - 1) * gap) / n)
        local ch = math.floor((h - (n - 1) * gap) / n)
        for i = 1, O.LOTS do
            local r, c = math.floor((i - 1) / n), (i - 1) % n
            local tx, ty = x + c * (cw + gap), y + r * (ch + gap)
            local b = s.lots[i]
            if not b then
                K.rbox(bb, tx, ty, cw, ch, K.GRAY_E, K.LIGHT, 2, 18)
                K.drawText(bb, "+", 64, tx, ty + ch / 2 - 56, cw, 70, K.GRAY, true)
                K.drawText(bb, "Build", 24, tx, ty + ch / 2 + 10, cw, 34, K.GRAY, true)
            else
                local d = O.B[b.kind]
                local col = KINDC[b.kind] or K.DARK
                local run = p.running[i]
                K.rbox(bb, tx, ty, cw, ch, run and K.WHITE or K.GRAY_E, run and col or K.GRAY, run and 4 or 3, 18)
                K.fill(bb, tx + 4, ty + 4, cw - 8, 50, run and K.lighten(col, 0.55) or K.LIGHT)
                K.drawText(bb, d.name, d.name:len() > 10 and 22 or 25, tx + 4, ty + 6, cw - 8, 46, K.BLACK, true)
                -- what it does
                local line = ""
                if b.kind == "solar" then line = "+" .. (run and p.made and (s.storm > 0 and (O.has(s, "panels") and 4 or 3) or (O.has(s, "panels") and 8 or 6)) or 0) .. " power"
                elseif b.kind == "hab" then line = "room " .. d.room
                else
                    local parts = {}
                    for k, v in pairs(d.make or {}) do
                        if b.kind == "green" and O.has(s, "hydro") then v = 7 end
                        if b.kind == "mine" and O.has(s, "smelter") then v = 5 end
                        parts[#parts + 1] = "+" .. v .. " " .. (k == "o2" and "oxygen" or k)
                    end
                    if d.morale then parts[#parts + 1] = "+" .. d.morale .. " morale" end
                    line = table.concat(parts, ", ")
                end
                K.drawText(bb, line, 22, tx, ty + 62, cw, 32, run and K.DARK or K.GRAY, false)
                local why = run and "working" or (p.why[i] or "idle")
                local wc = run and C.green or (b.broken and C.red or C.orange)
                K.rbox(bb, tx + 14, ty + ch - 54, cw - 28, 40, K.lighten(wc, 0.8), wc, 2, 12)
                K.drawText(bb, why, 19, tx + 14, ty + ch - 54, cw - 28, 40, K.BLACK, true)
                if d.workers > 0 then K.drawText(bb, "1 worker", 18, tx, ty + 96, cw, 28, K.GRAY, false) end
            end
            hit(x0, y0, tx, ty, cw, ch, function() lotMenu(i) end)
        end
    end

    local function paintEnd(bb, x, y, w, h)
        local won = s.state == "won"
        local title = won and "A thriving colony!" or s.state == "lost" and "The outpost is empty" or "The colony survived"
        K.drawText(bb, title, 60, x, y + 260, w, 90, won and C.green or s.state == "lost" and C.red or C.navy, true)
        local sub = s.state == "lost" and ("Everyone was gone by sol " .. (s.sol - 1) .. ".")
            or string.format("%d colonists after %d sols%s.", s.colonists, O.SOLS, won and "" or (" (thriving needs " .. O.GOAL .. ")"))
        K.drawText(bb, sub, 32, x, y + 370, w, 50, K.BLACK, true)
        local techs = 0
        for _ in pairs(s.techs) do techs = techs + 1 end
        K.drawText(bb, string.format("Score %d · %d arrived · %d lost · %d research", O.score(s), s.arrived, s.lost, techs), 26, x, y + 430, w, 44, K.DARK)
        K.drawText(bb, string.format("Best score %d · thriving colonies %d of %d", rec.best, rec.thriving, rec.games), 26, x, y + 480, w, 44, K.DARK)
        K.rbox(bb, x + 200, y + 580, w - 400, 150, K.lighten(C.navy, 0.8), C.navy, 5, 22)
        K.drawText(bb, "New colony", 44, x + 200, y + 600, w - 400, 60, C.navy, true)
        K.drawText(bb, "Land again on sol 1.", 24, x + 200, y + 668, w - 400, 40, K.DARK)
        hit(x, y, x + 200, y + 580, w - 400, 150, function() newColony(); G.set("A new landing. Keep everyone breathing."); G.redraw(true) end)
        -- colonists sol by sol, with the thriving line
        local hist = s.hist or {}
        if #hist > 1 and h > 1000 then
            local cx, cy, cw, ch = x + 60, y + 790, w - 120, math.min(260, h - 830)
            K.drawTextL(bb, "Colonists, sol by sol", 22, cx, cy - 34, K.DARK, true)
            K.border(bb, cx, cy, cw, ch, 1, K.LIGHT)
            local mx = O.GOAL + 3
            for _, v in ipairs(hist) do if v + 1 > mx then mx = v + 1 end end
            local bw = cw / O.SOLS
            for i, v in ipairs(hist) do
                local bh = math.floor((ch - 4) * v / mx)
                if bh > 0 then K.fill(bb, math.floor(cx + (i - 1) * bw) + 1, cy + ch - 2 - bh, math.max(2, math.floor(bw) - 2), bh, v >= O.GOAL and C.green or C.navy) end
            end
            local gy = cy + ch - 2 - math.floor((ch - 4) * O.GOAL / mx)
            K.fill(bb, cx, gy, cw, 2, C.orange)
            K.drawTextL(bb, O.GOAL .. " to thrive", 18, cx + cw - 130, gy + 6, C.orange, true)
        end
    end

    local function paint(bb, x, y, w, h)
        hits = {}
        K.fill(bb, x, y, w, h, K.WHITE)
        local p = O.plan(s)
        paintTop(bb, x, y, w, p)
        if s.state == "play" then
            local ly = y + 204
            local free = string.format("%d colonist%s free", p.idle, p.idle == 1 and "" or "s")
            K.drawTextL(bb, free, 24, x + 4, ly, p.idle > 0 and C.orange or K.DARK, true)
            local nextev = 10 - (s.sol - 1) % 10
            K.drawTextL(bb, "Supply ship in " .. nextev .. " sol" .. (nextev == 1 and "" or "s"), 24, x + w - 300, ly, K.DARK, false)
            paintLots(bb, x, y, x, ly + 44, w, h - (ly + 44 - y), p)
        else
            paintEnd(bb, x, y, w, h)
        end
        if G and G.buttons then K.setBtn(G.buttons[1][1], "Next sol", s.state == "play") end
    end

    local function tap(tx, ty)
        for k = #hits, 1, -1 do
            local hh = hits[k]
            if tx >= hh.x and ty >= hh.y and tx < hh.x + hh.w and ty < hh.y + hh.h then hh.fn() return end
        end
    end

    local function research()
        if s.state ~= "play" then return end
        local names = {}
        for k, t in ipairs(O.TECH) do
            local mark = O.has(s, t.id) and "done" or (t.cost .. " science" .. (s.science >= t.cost and "" or " (not enough)"))
            names[k] = string.format("%s — %s: %s", t.name, mark, t.text)
        end
        K.choose("Research (" .. s.science .. " science; Labs make it)", names, function(k)
            if O.research(s, k) then G.set("Researched " .. O.TECH[k].name .. ".")
            elseif O.has(s, O.TECH[k].id) then G.set("Already researched.")
            else G.set("Needs " .. O.TECH[k].cost .. " science.") end
            G.redraw(false)
        end)
    end

    G = K.game{ keep = { app = "outpost",
        get = function() if s.state ~= "play" then return nil end return s end,
        set = function(t)
            if type(t.lots) ~= "table" or #t.lots ~= O.LOTS or type(t.sol) ~= "number" or t.state ~= "play" then return false end
            t.techs = type(t.techs) == "table" and t.techs or {}
            t.log = type(t.log) == "table" and t.log or {}
            t.hist = type(t.hist) == "table" and t.hist or {}
            s = t
        end },
        title = "Outpost", color = C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next sol", callback = function()
              if s.state ~= "play" then return end
              local ev = O.nextSol(s)
              if s.state ~= "play" then finished() end
              G.set(#ev > 0 and ev[#ev] or ("Sol " .. (s.sol - 1) .. " was quiet."))
              G.redraw(s.state ~= "play")
              if #ev > 1 then K.info(table.concat(ev, "\n"), 5) end
          end },
          { text = "Research", callback = research },
          { text = "Log", callback = function() K.viewer("Colony log", #s.log > 0 and table.concat(s.log, "\n") or "Nothing yet.") end },
          { text = "New", callback = function() K.confirm("Abandon this colony and land again?", function() newColony(); G.set("A new landing."); G.redraw(true) end, "New colony") end },
          { text = "Rules", callback = function() K.viewer("Outpost", table.concat({
              "Keep a colony alive for " .. O.SOLS .. " sols (days). End with " .. O.GOAL .. " or more colonists for a thriving colony.",
              "Every colonist breathes 1 oxygen, drinks 1 water and eats 1 food each sol. The six boxes at the top show your stocks and how much each will change at the end of this sol.",
              "Tap an empty lot to build with metal. Most buildings need power and 1 free worker. Life support is served first: habitats, then oxygenators, ice drills and greenhouses, then mines, lounges and labs. Tap a building to switch it off (freeing its worker and power), repair it or demolish it.",
              "Out of oxygen, colonists die. Out of water or food, morale falls; at zero morale someone leaves. A sol without shortages lifts morale back toward " .. O.CALM .. "; lounges raise it more. Too many people for your habitats hurts morale.",
              "Every 10 sols a supply ship brings metal and food, and up to 3 new colonists if you have room and morale is 50 or more. Dust storms cut solar power for 3 sols. Meteors break buildings. Labs make science for research.",
              "Your colony is saved when you leave.",
            }, "\n\n")) end } } } }
    G.set(G.resumed and "Welcome back." or "Your base has landed. Tap a lot to build."); G.show()
end

-- Pocket Pet: A little creature that lives in your Kobo: feed it, play, clean and let it sleep. It grows over real days
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("pocketpet")
    local p = st:readSetting("pet")
    local G
    local KINDS = { { "Blob", K.C.green }, { "Kitty", K.C.orange }, { "Bunny", K.C.pink }, { "Dragon", K.C.purple } }
    local function save() st:saveSetting("pet", p); st:flush() end
    -- a damaged pet file is repaired in place: every readable detail is kept, damaged ones take a starting value
    if type(p) ~= "table" then p = nil end
    if p then
        local now = os.time()
        if not KINDS[p.kind] then p.kind = 1 end
        if type(p.name) ~= "string" then p.name = KINDS[p.kind][1] end
        for _, k in ipairs{ "born", "t" } do if type(p[k]) ~= "number" or p[k] ~= p[k] or math.abs(p[k]) == math.huge then p[k] = now end end
        for _, k in ipairs{ "food", "fun", "clean", "energy" } do
            if type(p[k]) ~= "number" or p[k] ~= p[k] then p[k] = 80 else p[k] = math.min(100, math.max(0, p[k])) end
        end
        if p.asleep ~= nil and type(p.asleep) ~= "boolean" then p.asleep = nil end
    end
    local function decay()
        local now = os.time()
        local hrs = (now - (p.t or now)) / 3600
        p.t = now
        p.food = math.max(0, p.food - hrs * 4)
        p.fun = math.max(0, p.fun - hrs * 3)
        p.clean = math.max(0, p.clean - hrs * 2)
        p.energy = math.min(100, math.max(0, p.energy + (p.asleep and hrs * 12 or -hrs * 2)))
    end
    local function newPet(kind, name) p = { kind = kind, name = name, born = os.time(), t = os.time(), food = 80, fun = 80, clean = 80, energy = 80 }; save() end
    local function mood() local m = (p.food + p.fun + p.clean + p.energy) / 4; return m > 70 and "happy" or (m > 40 and "okay" or "sad") end
    local function paint(bb, x, y, w, h)
        if not p then K.drawText(bb, "Adopt a pet to begin", 34, x, y, w, h, K.GRAY) return end
        local col = KINDS[p.kind][2]
        local days = math.floor((os.time() - p.born) / 86400)
        local sz = 110 + math.min(days, 14) * 6
        local cx, cy = x + w / 2, y + h * 0.36
        K.fill(bb, x, y, w, h, p.asleep and K.rgb(0x30, 0x30, 0x60) or K.rgb(0xF4, 0xFA, 0xFF))
        K.fill(bb, x, cy + sz * 0.9, w, h, p.asleep and K.rgb(0x40, 0x40, 0x70) or K.rgb(0xC8, 0xE8, 0xB0))
        -- body
        if p.kind == 2 then K.poly(bb, { cx - sz * 0.7, cy - sz * 0.5, cx - sz * 0.45, cy - sz * 1.05, cx - sz * 0.2, cy - sz * 0.65 }, col); K.poly(bb, { cx + sz * 0.7, cy - sz * 0.5, cx + sz * 0.45, cy - sz * 1.05, cx + sz * 0.2, cy - sz * 0.65 }, col)
        elseif p.kind == 3 then K.rrect(bb, cx - sz * 0.45, cy - sz * 1.5, sz * 0.25, sz * 0.9, col, 20); K.rrect(bb, cx + sz * 0.2, cy - sz * 1.5, sz * 0.25, sz * 0.9, col, 20)
        elseif p.kind == 4 then K.poly(bb, { cx + sz * 0.6, cy, cx + sz * 1.3, cy - sz * 0.6, cx + sz * 0.8, cy + sz * 0.2 }, K.C.lpurple); K.poly(bb, { cx - sz * 0.2, cy - sz * 0.8, cx, cy - sz * 1.2, cx + sz * 0.2, cy - sz * 0.8 }, K.C.yellow) end
        K.circle(bb, cx, cy, sz * 0.8, col)
        K.circle(bb, cx, cy + sz * 0.2, sz * 0.5, K.rgb(0xFF, 0xFF, 0xFF))
        if p.clean < 30 then for k = 1, 5 do K.circle(bb, cx + (k - 3) * sz * 0.25, cy + sz * 0.5, 8, K.rgb(0x70, 0x50, 0x30)) end end
        local m = mood()
        if p.asleep then
            K.line(bb, cx - sz * 0.4, cy - sz * 0.15, cx - sz * 0.15, cy - sz * 0.15, 5, K.BLACK); K.line(bb, cx + sz * 0.15, cy - sz * 0.15, cx + sz * 0.4, cy - sz * 0.15, 5, K.BLACK)
            K.drawText(bb, "z Z z", 40, cx + sz * 0.6, cy - sz * 1.2, 200, 60, K.WHITE, true)
        else
            K.circle(bb, cx - sz * 0.28, cy - sz * 0.15, sz * 0.12, K.BLACK); K.circle(bb, cx + sz * 0.28, cy - sz * 0.15, sz * 0.12, K.BLACK)
            K.circle(bb, cx - sz * 0.24, cy - sz * 0.2, sz * 0.04, K.WHITE); K.circle(bb, cx + sz * 0.32, cy - sz * 0.2, sz * 0.04, K.WHITE)
            for k = -4, 4 do local t = k / 4; local yy = m == "happy" and (1 - t * t) * sz * 0.12 or (m == "sad" and -(1 - t * t) * sz * 0.12 or 0); K.circle(bb, cx + t * sz * 0.25, cy + sz * 0.15 + yy, 4, K.BLACK) end
        end
        K.drawText(bb, p.name .. " the " .. KINDS[p.kind][1] .. " · " .. days .. " day" .. (days == 1 and "" or "s") .. " old · " .. m, 26, x, cy + sz + 10, w, 36, p.asleep and K.WHITE or K.BLACK, true)
        local bars = { { "Food", p.food, K.C.orange }, { "Fun", p.fun, K.C.pink }, { "Clean", p.clean, K.C.cyan }, { "Energy", p.energy, K.C.yellow } }
        local by = y + h - 200
        for i, b in ipairs(bars) do
            local yy = by + (i - 1) * 46
            K.drawTextL(bb, b[1], 24, x + 30, yy, p.asleep and K.WHITE or K.BLACK, true)
            K.rrect(bb, x + 160, yy + 6, w - 200, 26, K.LIGHT, 13)
            K.rrect(bb, x + 160, yy + 6, math.max(26, math.floor((w - 200) * b[2] / 100)), 26, b[2] < 25 and K.C.red or b[3], 13)
        end
    end
    -- f() returns the message (decided after the action, from the pet's state at that moment)
    local function act(f) if not p then return end decay(); local text = f(); save(); G.set(text or ""); G.redraw() end
    if p then decay(); save() end
    G = K.game{ title = "Pocket Pet", color = K.C.pink, paint = paint, on_close = on_close, rows = {
        { { text = "Feed", callback = function() act(function()
              if p.asleep then return "Shh, " .. p.name .. " is sleeping…" end
              if p.food >= 100 then return p.name .. " is full!" end
              p.food = math.min(100, p.food + 30); return "Yum!" end) end },
          { text = "Play", callback = function() act(function()
              if p.asleep then return "Shh, " .. p.name .. " is sleeping…" end
              if p.energy < 10 then return p.name .. " is too tired to play. Let it sleep." end
              p.fun = math.min(100, p.fun + 30); p.energy = math.max(0, p.energy - 10); return "Whee!" end) end },
          { text = "Clean", callback = function() act(function() p.clean = 100; return "Sparkling!" end) end },
          { text = "Sleep/Wake", callback = function() act(function() p.asleep = not p.asleep; return p.asleep and "Good night…" or "Good morning!" end) end } },
        { { text = "Adopt…", callback = function() local o = {} for i, k in ipairs(KINDS) do o[i] = k[1] end K.choose(p and "Adopt a new pet (replaces " .. p.name .. ")" or "Choose a pet", o, function(i) K.input("Name your " .. KINDS[i][1], "", function(t) newPet(i, t ~= "" and t or KINDS[i][1]); G.set("Welcome, " .. p.name .. "!"); G.redraw(true) end) end) end } } } }
    G.set(p and ("Welcome back! " .. p.name .. " is " .. mood()) or "Tap Adopt to get a pet"); G.show()
    if not p then newPet(1, "Blobby"); G.set("Meet Blobby! Feed, play and clean to keep it happy"); G.redraw(true) end
end

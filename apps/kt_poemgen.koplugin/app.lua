-- Poem Generator: Random little poems from templates: nature, love, city and nonsense verse
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local function r(t) return t[math.random(#t)] end
    local W = {
        adj = { "silver", "quiet", "golden", "restless", "hollow", "tender", "ancient", "electric", "velvet", "broken", "wild", "patient" },
        noun = { "moon", "river", "lantern", "sparrow", "ocean", "garden", "mirror", "harbour", "candle", "forest", "window", "letter" },
        verb = { "whispers", "wanders", "trembles", "glows", "sleeps", "remembers", "dances", "waits", "burns", "drifts", "sings", "listens" },
        place = { "over the hills", "under the bridge", "in the empty station", "beside the sea", "through the rain", "above the rooftops", "inside the old book" },
        time = { "at dawn", "at midnight", "in late November", "before the storm", "after the music", "when the lights go out" },
    }
    local FORMS = {
        function() return string.format("The %s %s %s\n%s, %s.\nA %s %s %s —\nand so do I.", r(W.adj), r(W.noun), r(W.verb), r(W.place), r(W.time), r(W.adj), r(W.noun), r(W.verb)) end,
        function() return string.format("%s %s,\n%s %s,\n%s %s %s.", r(W.adj):gsub("^%l", string.upper), r(W.noun), r(W.adj), r(W.noun), r(W.time):gsub("^%l", string.upper), "the " .. r(W.noun), r(W.verb)) end,
        function() return string.format("I asked the %s\nwhy the %s %s.\nIt only %s\n%s.", r(W.noun), r(W.noun), r(W.verb):gsub("s$", ""), r(W.verb), r(W.place)) end,
        function() return string.format("Here is a %s %s,\nand here, a %s %s;\n%s, %s,\nthe whole world %s.", r(W.adj), r(W.noun), r(W.adj), r(W.noun), r(W.time), r(W.place), r(W.verb)) end,
    }
    local poem
    local st = K.settings("poemgen")
    -- the kept poems survive a damaged file: every readable poem is kept, in order, anything else dropped
    local saved = {}
    do
        local t, keys = st:readSetting("saved"), {}
        if type(t) == "table" then
            for k, v in pairs(t) do if type(k) == "number" and type(v) == "string" then keys[#keys + 1] = k end end
            table.sort(keys)
            for _, k in ipairs(keys) do saved[#saved + 1] = t[k] end
        end
    end
    local G
    local function gen() poem = r(FORMS)() end
    gen()
    G = K.game{ title = "Poem Generator", color = K.C.purple, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lpurple, K.C.purple, 4, 30)
        local yy = y + 80
        for line in (poem .. "\n"):gmatch("(.-)\n") do yy = yy + K.drawWrapped(bb, line, 46, x + 50, yy, w - 100, K.C.navy, false, 1.3) + 10 end
    end, rows = { { { text = "New poem", bg = K.C.lpurple, callback = function() gen(); G.redraw(true) end },
        { text = "Keep", callback = function() saved[#saved + 1] = poem; st:saveSetting("saved", saved); st:flush(); K.info("Kept", 1) end },
        { text = "Kept poems", callback = function() K.viewer("Kept poems", #saved > 0 and table.concat(saved, "\n\n* * *\n\n") or "None yet", { font_size = 28 }) end } } } }
    G.set("Machine-made verse — keep the ones you like"); G.show()
end

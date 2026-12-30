-- Plot Generator: Random story plots: hero, goal, obstacle, twist and setting
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local function r(t) return t[math.random(#t)] end
    local parts = {
        hero = { "a retired lighthouse keeper", "a teenage hacker", "a disgraced chef", "a time-displaced knight", "a shy librarian", "an ambitious robot", "twin sisters who hate each other", "a botanist on Mars", "a street magician", "a widowed detective", "a lighthouse ghost who wants to retire", "an apprentice mapmaker", "a beekeeper with a secret past", "a night-shift nurse", "a washed-up rock star", "a courier who never misses a delivery", "an old woman who collects keys", "a translator for aliens" },
        goal = { "must deliver a mysterious package", "wants to win back a lost love", "is searching for a missing parent", "has to stop an ancient curse", "needs to pay off a gambling debt", "is trying to prove their innocence", "wants to finish the world's longest novel", "must escape a sinking city", "wants to open a tiny restaurant", "must return a stolen painting", "has to win a village baking contest", "needs to find a cure before winter", "wants to see the sea just once", "must keep a promise made to a dying friend" },
        obstacle = { "but a rival will stop at nothing", "but nobody believes them", "but they've lost their memory", "but the clock resets every midnight", "but their only ally is a talking cat", "but the government is watching", "but a storm cuts off all contact", "but they are terrified of crowds", "but they can only tell the truth", "but their twin wants the same thing", "but the map is wrong", "but every door they open leads somewhere else", "but they owe a favour to the wrong person", "but the only witness is a parrot" },
        twist = { "The villain turns out to be their future self.", "It was all a test set by a secret society.", "The package contains a living star.", "Their mentor has been lying from the start.", "The city itself is alive.", "They were the ghost all along.", "The cure is the disease.", "Everyone else has been replaced.", "The letter was never meant for them.", "The war ended years ago; nobody told them.", "Their rival is their long-lost sibling.", "The treasure is a recipe.", "They have done all of this before.", "The narrator is the dog." },
        setting = { "in 1920s Shanghai", "on a generation starship", "in a snowbound mountain village", "in a floating market", "in a near-future Lagos", "in an underwater research station", "in a kingdom where music is illegal", "in a bookshop that never closes", "in a lighthouse at the end of the world", "in a Victorian travelling circus", "on a night train across Siberia", "in a city built on the back of a whale", "in a quiet seaside town in winter", "in a school for retired superheroes" },
    }
    local plot
    local G
    local KEYS = { "hero", "goal", "obstacle", "setting", "twist" }
    local function gen() plot = {} for i, k in ipairs(KEYS) do plot[i] = r(parts[k]) end end
    local function reroll(i) local old = plot[i]; repeat plot[i] = r(parts[KEYS[i]]) until plot[i] ~= old end
    gen()
    local cardH
    -- saved plots from a damaged file: keep every one that is still readable text
    local function savedPlots(st)
        local s = st:readSetting("saved")
        local out = {}
        for _, p in ipairs(type(s) == "table" and s or {}) do if type(p) == "string" then out[#out + 1] = p end end
        return out
    end
    G = K.game{ title = "Plot Generator", color = K.C.red, on_close = on_close, paint = function(bb, x, y, w, h)
        local labels = { "Hero", "Goal", "Obstacle", "Setting", "Twist" }
        cardH = math.floor((h - 10) / 5)
        for i = 1, 5 do
            local yy = y + (i - 1) * cardH + 6
            K.rbox(bb, x + 10, yy, w - 20, cardH - 12, K.LSEQ[i], K.SEQ[i], 3, 16)
            K.drawTextL(bb, labels[i], 26, x + 30, yy + 10, K.DARK, true)
            K.drawTextL(bb, "↻", 30, x + w - 64, yy + 6, K.DARK, true)
            local txt = i == 1 and plot[1]:gsub("^%l", string.upper) or plot[i]
            K.drawWrapped(bb, txt, 42, x + 30, yy + 52, w - 80, K.BLACK)
        end
    end, tap = function(tx, ty)
        if not cardH then return end
        local i = math.floor(ty / cardH) + 1
        if plot[i] then reroll(i); G.redraw() end
    end, rows = { { { text = "New plot", bg = K.C.lred, callback = function() gen(); G.redraw(true) end },
        { text = "Save", callback = function() local st = K.settings("plotgen"); local s = savedPlots(st)
            local p1 = plot[1]:gsub("^%l", string.upper)
            s[#s + 1] = p1 .. " " .. plot[2] .. " " .. plot[4] .. ", " .. plot[3] .. ". " .. plot[5]
            st:saveSetting("saved", s); st:flush(); K.info("Saved", 1) end },
        { text = "Saved", callback = function() local s = savedPlots(K.settings("plotgen")); K.viewer("Saved plots", #s > 0 and table.concat(s, "\n\n") or "None yet") end } } } }
    G.set("Tap a card to re-roll just that part"); G.show()
end

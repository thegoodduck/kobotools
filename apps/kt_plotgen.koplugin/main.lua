-- Plot Generator: Random story plots: hero, goal, obstacle, twist and setting
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.plotgen = function(on_close)
    local K = require("ktkit")
    K.seed()
    local function r(t) return t[math.random(#t)] end
    local parts = {
        hero = { "a retired lighthouse keeper", "a teenage hacker", "a disgraced chef", "a time-displaced knight", "a shy librarian", "an ambitious robot", "twin sisters who hate each other", "a botanist on Mars", "a street magician", "a widowed detective" },
        goal = { "must deliver a mysterious package", "wants to win back a lost love", "is searching for a missing parent", "has to stop an ancient curse", "needs to pay off a gambling debt", "is trying to prove their innocence", "wants to finish the world's longest novel", "must escape a sinking city" },
        obstacle = { "but a rival will stop at nothing", "but nobody believes them", "but they've lost their memory", "but the clock resets every midnight", "but their only ally is a talking cat", "but the government is watching", "but a storm cuts off all contact", "but they are terrified of crowds" },
        twist = { "The villain turns out to be their future self.", "It was all a test set by a secret society.", "The package contains a living star.", "Their mentor has been lying from the start.", "The city itself is alive.", "They were the ghost all along.", "The cure is the disease.", "Everyone else has been replaced." },
        setting = { "in 1920s Shanghai", "on a generation starship", "in a snowbound mountain village", "in a floating market", "in a near-future Lagos", "in an underwater research station", "in a kingdom where music is illegal", "in a bookshop that never closes" },
    }
    local plot
    local G
    local function gen() plot = { r(parts.hero), r(parts.goal), r(parts.obstacle), r(parts.setting), r(parts.twist) } end
    gen()
    G = K.game{ title = "Plot Generator", color = K.C.red, on_close = on_close, paint = function(bb, x, y, w, h)
        local labels = { "Hero", "Goal", "Obstacle", "Setting", "Twist" }
        local yy = y + 10
        for i = 1, 5 do
            K.rbox(bb, x, yy, w, 40, K.SEQ[i], false, 0, 10)
            K.drawTextL(bb, labels[i], 28, x + 16, yy + 4, K.WHITE, true)
            local hgt = K.drawWrapped(bb, (i == 1 and plot[1]:gsub("^%l", string.upper) or plot[i]), 36, x + 16, yy + 52, w - 32, K.BLACK)
            yy = yy + 70 + hgt
        end
    end, rows = { { { text = "New plot", bg = K.C.lred, callback = function() gen(); G.redraw(true) end },
        { text = "Save", callback = function() local st = K.settings("plotgen"); local s = st:readSetting("saved") or {}
            s[#s + 1] = table.concat(plot, " — "); st:saveSetting("saved", s); st:flush(); K.info("Saved", 1) end },
        { text = "Saved", callback = function() local s = K.settings("plotgen"):readSetting("saved") or {}; K.viewer("Saved plots", #s > 0 and table.concat(s, "\n\n") or "None yet") end } } } }
    G.set("Tap New plot for another story seed"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_plotgen", is_doc_only = false }

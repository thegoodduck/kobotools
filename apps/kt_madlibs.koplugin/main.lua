-- Word Libs: Fill in nouns, verbs and adjectives, then read the silly story you made
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.madlibs = function(on_close)
    local K = require("ktkit")
    local STORIES = {
        { "The Picnic", "Last {day}, my {relative} and I went on a picnic in the {adjective} park. We packed {number} {plural noun} and a jar of {food}. Suddenly a {animal} {verb, past tense} out of the bushes and stole our {noun}! We chased it {adverb} until it fell into the {place}. What a {adjective} day!" },
        { "Space Mission", "Captain {name} looked out of the {adjective} window of the spaceship {noun}. Ahead was a planet made entirely of {food}. 'Prepare to {verb}!' shouted the captain. The crew, {number} {adjective} {plural noun}, began to {verb} {adverb}. On the surface they met a {color} alien who only said '{exclamation}!'" },
        { "Job Interview", "I walked into the interview wearing my {adjective} {clothing}. The boss, a {animal} named {name}, asked: 'Why do you want to be a professional {occupation}?' I replied that I had {number} years of experience {verb ending in -ing} {plural noun}. She {verb, past tense} {adverb} and said, 'You start on {day}!'" },
        { "Fairy Tale", "Once upon a time, in a {adjective} kingdom, lived a princess who could {verb} faster than any {animal}. One day a {color} dragon kidnapped her {relative}. She grabbed her trusty {noun} and travelled {number} miles to the {place}. There she defeated the dragon by {verb ending in -ing} it a {food}. They lived {adverb} ever after." },
        { "Weather Report", "Good evening! Tomorrow will be {adjective} with a {number} percent chance of {plural noun}. In the north, expect {color} clouds and winds strong enough to blow away your {noun}. Don't forget your {clothing} and a {adjective} umbrella. Back to you, {name}!" },
    }
    local st = K.settings("madlibs")
    local saved = st:readSetting("saved") or {}
    local function play(s)
        local blanks = {}
        for b in s[2]:gmatch("{(.-)}") do blanks[#blanks + 1] = b end
        local answers = {}
        local function ask(i)
            if i > #blanks then
                local k = 0
                local story = s[2]:gsub("{(.-)}", function() k = k + 1; return answers[k] end)
                saved[#saved + 1] = s[1] .. "\n\n" .. story
                st:saveSetting("saved", saved); st:flush()
                K.viewer(s[1], story, { font_size = 30 })
                return
            end
            local b = blanks[i]
            K.input(string.format("(%d/%d) Give me a %s", i, #blanks, b), b, function(t) answers[i] = t ~= "" and t or b; ask(i + 1) end)
        end
        ask(1)
    end
    local items = {}
    for _, s in ipairs(STORIES) do items[#items + 1] = { text = s[1], callback = function() play(s) end } end
    items[#items + 1] = { text = "My finished stories", callback = function() K.viewer("Stories", #saved > 0 and table.concat(saved, "\n\n――――\n\n") or "None yet", { font_size = 26 }) end }
    K.menu{ title = "Word Libs", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_madlibs", is_doc_only = false }

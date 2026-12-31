-- Writing Prompts: Hundreds of creative writing prompts by genre, with a timer-free journal
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local P = {
        Fantasy = { "A dragon applies for a job at your bakery.", "The last wizard can only cast spells by singing off-key.", "A map that redraws itself each night shows a new country.", "Your shadow starts arriving five minutes before you.", "A knight's armour is haunted by a very polite ghost.", "The forest votes on who may pass through.", "A library where every book is the biography of a living reader.", "Rain falls upward in one village, and only you know why." },
        ["Sci-fi"] = { "The first message from aliens is an apology.", "A colony ship wakes the wrong crew.", "Your e-reader starts suggesting books from the future.", "Time travel is possible, but only to Tuesdays.", "The AI caretaker of a dead city keeps tending the gardens.", "Gravity fails for exactly one minute each day.", "Humans are the galaxy's most feared chefs.", "A robot develops a fear of the dark." },
        Mystery = { "Every clock in town stopped at 3:17.", "A letter arrives, postmarked forty years ago, addressed to you.", "The detective is the only witness, and she can't remember.", "A painting in the museum changes its expression daily.", "Someone keeps returning library books that were never borrowed.", "The lighthouse keeper vanished but the light still turns." },
        ["Real life"] = { "Write about the smell of your grandparents' house.", "Describe your perfect slow Sunday.", "A conversation overheard on a train changes your plans.", "The best meal you've ever eaten — and who you shared it with.", "A lesson you learned too late.", "Your neighbourhood fifty years from now.", "Write a letter to yourself at age ten." },
        Poetry = { "A poem in the voice of an old bicycle.", "Ten lines, each starting with “Remember”.", "An ode to a common object in your pocket.", "A poem where the last word of each line rhymes with “light”.", "Describe snow to someone who has never seen it.", "A love poem to a city." },
        Humour = { "A cat writes a complaint letter to the management.", "Two pigeons argue about a sandwich.", "The world's most boring superhero saves the day.", "A sentient GPS has opinions about your life choices.", "Your houseplants hold a meeting while you're away." },
    }
    local genres = {} for g in pairs(P) do genres[#genres + 1] = g end
    table.sort(genres)
    local G
    local cur, genre = nil, nil
    local function pick(g) genre = g or genres[math.random(#genres)]; local l = P[genre]; cur = l[math.random(#l)] end
    pick()
    -- the journal from a damaged file: keep every entry that still has readable words
    local function journal(st)
        local j = st:readSetting("journal")
        local out = {}
        for _, e in ipairs(type(j) == "table" and j or {}) do
            if type(e) == "table" and (type(e.prompt) == "string" or type(e.text) == "string") then
                out[#out + 1] = { date = type(e.date) == "string" and e.date or "?", prompt = type(e.prompt) == "string" and e.prompt or "", text = type(e.text) == "string" and e.text or "" }
            end
        end
        return out
    end
    G = K.game{ title = "Writing Prompts", color = K.C.blue, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lblue, K.C.blue, 4, 30)
        K.drawText(bb, genre, 40, x, y + 40, w, 60, K.C.blue, true)
        K.drawWrapped(bb, cur, 50, x + 50, y + 160, w - 100, K.BLACK, false, 1.35)
    end, rows = {
        { { text = "Another", bg = K.C.lblue, callback = function() pick(genre); G.redraw(true) end }, { text = "Any genre", callback = function() pick(); G.redraw(true) end },
          { text = "Genre…", callback = function() K.choose("Genre", genres, function(_, g) pick(g); G.redraw(true) end) end } },
        { { text = "Write now", callback = function() K.input(cur, "", function(t)
            local st = K.settings("prompts"); local j = journal(st)
            j[#j + 1] = { date = K.today(), prompt = cur, text = t }; st:saveSetting("journal", j); st:flush(); K.info("Saved to your journal", 2) end, "", false, true) end },
          { text = "Journal", callback = function()
            local j = journal(K.settings("prompts"))
            local t = {} for i = #j, 1, -1 do t[#t + 1] = j[i].date .. " — " .. j[i].prompt .. "\n\n" .. j[i].text end
            K.viewer("Prompt journal", #t > 0 and table.concat(t, "\n\n――――\n\n") or "Nothing written yet") end } } } }
    G.set("Tap Another for a new prompt"); G.show()
end

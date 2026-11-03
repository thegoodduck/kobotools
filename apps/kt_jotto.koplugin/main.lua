-- Jotto: Find the secret 5-letter word: each guess tells you how many letters it shares. Use the alphabet board to deduce
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.jotto = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("jotto")
    local wins = st:readSetting("wins", 0)
    local W = K.words()
    local secret, guesses, marks, G, over
    local function uniq(w) local s = {} for i = 1, #w do s[w:sub(i, i)] = true end local n = 0 for _ in pairs(s) do n = n + 1 end return n == #w end
    local function setup()
        local pool = {}
        for _, w in ipairs(W.byLen[5] or {}) do if uniq(w) and K.niceWord(w) then pool[#pool + 1] = w end end
        secret = pool[math.random(#pool)]
        guesses, marks, over = {}, {}, false
    end
    local function common(a, b) local n = 0 for i = 1, #a do if b:find(a:sub(i, i), 1, true) then n = n + 1 end end return n end
    local function status() G.set(over or string.format("%d guesses · tap letters to mark them (in / out / ?) · wins %d", #guesses, wins)) end
    local function paint(bb, x, y, w, h)
        local rh = 56
        local start = math.max(1, #guesses - 9)
        for i = start, #guesses do
            local g = guesses[i]
            local yy = y + 10 + (i - start) * rh
            for k = 1, 5 do
                local ch = g[1]:sub(k, k)
                local m = marks[ch]
                K.rrect(bb, x + 40 + (k - 1) * 70, yy, 62, rh - 8, m == 1 and K.C.green or (m == 2 and K.C.lred or K.C.lblue), 10)
                K.drawText(bb, ch:upper(), 30, x + 40 + (k - 1) * 70, yy, 62, rh - 8, m == 1 and K.WHITE or K.BLACK, true)
            end
            K.circle(bb, x + 460, yy + rh / 2 - 4, 24, g[2] == 5 and K.C.green or K.C.navy)
            K.drawText(bb, tostring(g[2]), 28, x + 436, yy - 4, 48, rh, K.WHITE, true)
        end
        -- alphabet board
        local ay = y + h - 330
        local cw = math.floor((w - 40) / 9)
        for i = 0, 25 do
            local ch = string.char(97 + i)
            local m = marks[ch]
            local px, py = x + 20 + (i % 9) * cw, ay + math.floor(i / 9) * 100
            K.rrect(bb, px + 4, py, cw - 8, 90, m == 1 and K.C.green or (m == 2 and K.LIGHT or (m == 3 and K.C.yellow or K.WHITE)), 14)
            K.border(bb, px + 4, py, cw - 8, 90, 2, K.GRAY, 14)
            K.drawText(bb, ch:upper(), 36, px, py, cw, 90, m == 2 and K.GRAY or K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        local ay = G.bh - 330
        if ty < ay then return end
        local cw = math.floor((G.bw - 40) / 9)
        local i = math.floor((ty - ay) / 100) * 9 + math.floor((tx - 20) / cw)
        if i < 0 or i > 25 then return end
        local ch = string.char(97 + i)
        marks[ch] = ((marks[ch] or 0) + 1) % 4
        if marks[ch] == 0 then marks[ch] = nil end
        G.redraw()
    end
    local function guess(t)
        t = (t or ""):lower():gsub("[^a-z]", "")
        if #t ~= 5 then K.info("Guess a 5-letter word.") return end
        if not W.set[t] then K.info(t:upper() .. " isn't in the dictionary.") return end
        local n = common(t, secret)
        if t == secret then n = 5; over = "You found it: " .. secret:upper() .. " in " .. (#guesses + 1) .. " guesses! ★"; wins = wins + 1; st:saveSetting("wins", wins); st:flush() end
        guesses[#guesses + 1] = { t, n }
        status(); G.redraw(over ~= false)
    end
    setup()
    G = K.game{ title = "Jotto", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Guess…", callback = function() if not over then K.input("Your 5-letter guess", "", guess) end end },
          { text = "Give up", callback = function() if not over then over = "The word was " .. secret:upper() .. "."; status(); G.redraw() end end },
          { text = "New game", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Jotto", "The computer picks a secret 5-letter word with no repeated letters. Guess any 5-letter word; the circle shows how many of your letters appear anywhere in the secret word (position doesn't matter).\n\nUse logic: if APPLE scores 0, none of A, P, L, E are in it. Tap letters on the board to mark them green (in), grey (out) or yellow (maybe).") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_jotto", is_doc_only = false }

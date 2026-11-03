-- Word Chain: Take turns with the computer: each word starts with the last letter of the one before. Levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordchain = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("wordchain")
    local level = st:readSetting("level", 1)
    local W = K.words()
    local chain, used, lives, mine, G, over
    local function minLen() return math.min(6, 2 + level) end
    local function compWord(letter)
        local opts = {}
        for _, w in ipairs(W.list) do
            if w:sub(1, 1) == letter and not used[w] and #w >= minLen() and K.niceWord(w) then
                -- avoid ending in letters that are very hard for the player early on
                local e = w:sub(-1)
                if level > 3 or not ("xqzjv"):find(e, 1, true) then opts[#opts + 1] = w end
            end
        end
        if #opts == 0 then return nil end
        -- prefer everyday-length words
        local short = {}
        for _, w in ipairs(opts) do if #w <= minLen() + 2 then short[#short + 1] = w end end
        if #short > 0 then opts = short end
        return opts[math.random(#opts)]
    end
    local function setup()
        chain, used, lives, mine, over = {}, {}, 3, 0, false
        local w = compWord(string.char(math.random(97, 118)))
        chain[1] = { w, "cpu" }; used[w] = true
    end
    local function need() return chain[#chain][1]:sub(-1) end
    local function status()
        if over then G.set(over) return end
        G.set(string.format("Level %d · words of %d+ letters · your words %d/10 · lives %s · next: %s…", level, minLen(), mine, string.rep("♥", lives), need():upper()))
    end
    local function paint(bb, x, y, w, h)
        local fx, fy = x + 20, y + 20
        local start = math.max(1, #chain - 30)
        for i = start, #chain do
            local c = chain[i]
            local label = c[1]:upper()
            local fw = K.textWidth(label, 30, true) + 36
            if fx + fw > x + w - 20 then fx = x + 20; fy = fy + 66 end
            K.rrect(bb, fx, fy, fw, 54, c[2] == "you" and K.C.blue or K.C.orange, 27)
            K.drawText(bb, label, 30, fx, fy, fw, 54, K.WHITE, true)
            fx = fx + fw + 12
            if i < #chain then K.drawTextL(bb, "→", 24, fx - 10, fy + 12, K.GRAY) end
        end
        if not over then
            K.drawText(bb, "Your word must start with", 28, x, y + h - 220, w, 40, K.DARK)
            K.circle(bb, x + w / 2, y + h - 110, 70, K.C.blue)
            K.drawText(bb, need():upper(), 80, x + w / 2 - 70, y + h - 180, 140, 140, K.WHITE, true)
        end
        K.drawTextL(bb, "■ you", 22, x + 20, y + h - 36, K.C.blue, true)
        K.drawTextL(bb, "■ computer", 22, x + 130, y + h - 36, K.C.orange, true)
    end
    local function play(t)
        if over then return end
        t = (t or ""):lower():gsub("[^a-z]", "")
        local bad
        if t:sub(1, 1) ~= need() then bad = "must start with " .. need():upper()
        elseif #t < minLen() then bad = "needs at least " .. minLen() .. " letters"
        elseif used[t] then bad = "already used"
        elseif not W.set[t] then bad = "isn't in the dictionary" end
        if bad then
            lives = lives - 1
            K.info((t ~= "" and t:upper() or "That") .. " " .. bad .. ". (" .. lives .. " lives left)")
            if lives <= 0 then over = "Out of lives! You played " .. mine .. " words. New game to retry." end
            status(); G.redraw() return
        end
        chain[#chain + 1] = { t, "you" }; used[t] = true; mine = mine + 1
        if mine >= 10 then
            over = "Level " .. level .. " won — 10 words! ★ New game for level " .. (level + 1)
            level = level + 1; st:saveSetting("level", level); st:flush()
            status(); G.redraw(true) return
        end
        local c = compWord(t:sub(-1))
        if not c then over = "The computer is stumped — you win this round! ★"; level = level + 1; st:saveSetting("level", level); st:flush()
        else chain[#chain + 1] = { c, "cpu" }; used[c] = true end
        status(); G.redraw()
    end
    setup()
    G = K.game{ title = "Word Chain", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "My word…", callback = function() if not over then K.input("Word starting with " .. need():upper(), minLen() .. "+ letters", play) end end },
          { text = "Pass (−♥)", callback = function() if over then return end lives = lives - 1; if lives <= 0 then over = "Out of lives! You played " .. mine .. " words." else local c = compWord(need()) if c then chain[#chain + 1] = { c, "cpu" }; used[c] = true end end status(); G.redraw() end },
          { text = "New game", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Word Chain", "You and the computer take turns. Each word must begin with the last letter of the previous word, can't be repeated, and must have at least the minimum length for your level.\n\nPlay 10 valid words to win the level. A wrong word or a pass costs a life (♥); lose all 3 and the game ends.\n\nEach level raises the minimum word length.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wordchain", is_doc_only = false }

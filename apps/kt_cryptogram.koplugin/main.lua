-- Cryptogram: Decode famous quotes written in a letter-substitution cipher
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.cryptogram = function(on_close)
    local K = require("ktkit")
    K.seed()
    local QUOTES = {
        { "The only way to do great work is to love what you do.", "Steve Jobs" }, { "A reader lives a thousand lives before he dies.", "George R. R. Martin" },
        { "Not all those who wander are lost.", "J. R. R. Tolkien" }, { "It is never too late to be what you might have been.", "George Eliot" },
        { "The journey of a thousand miles begins with one step.", "Lao Tzu" }, { "Imagination is more important than knowledge.", "Albert Einstein" },
        { "So many books, so little time.", "Frank Zappa" }, { "Whatever you are, be a good one.", "Abraham Lincoln" },
        { "The best time to plant a tree was twenty years ago.", "Proverb" }, { "Simplicity is the ultimate sophistication.", "Leonardo da Vinci" },
        { "Fortune favours the bold.", "Virgil" }, { "There is no friend as loyal as a book.", "Ernest Hemingway" },
        { "Be yourself; everyone else is already taken.", "Oscar Wilde" }, { "Stay hungry, stay foolish.", "Stewart Brand" },
        { "The unexamined life is not worth living.", "Socrates" }, { "Knowledge is power.", "Francis Bacon" },
        { "Life is what happens when you are busy making other plans.", "John Lennon" }, { "To be or not to be, that is the question.", "William Shakespeare" },
    }
    local st = K.settings("cryptogram")
    local solvedN = st:readSetting("solved", 0)
    local q, key, guess, sel, hinted, G
    local function newPuzzle()
        q = QUOTES[math.random(#QUOTES)]
        local letters = {}
        for i = 65, 90 do letters[#letters + 1] = string.char(i) end
        local perm
        repeat
            perm = K.shuffle(K.copy(letters))
            local fixed = false
            for i = 1, 26 do if perm[i] == letters[i] then fixed = true end end
        until not fixed
        key = {}
        for i = 1, 26 do key[letters[i]] = perm[i] end -- plain -> cipher
        guess, sel, hinted = {}, nil, 0
    end
    local function cipherText() return q[1]:upper():gsub("%a", function(c) return key[c] end) end
    local function solved()
        for c in q[1]:upper():gmatch("%a") do if guess[key[c]] ~= c then return false end end
        return true
    end
    local function layout(w)
        local words = {}
        for wd in cipherText():gmatch("%S+") do words[#words + 1] = wd end
        local cw = 68
        local lines, line, lw = {}, {}, 0
        for _, wd in ipairs(words) do
            local need = #wd * cw + cw
            if lw + need > w and #line > 0 then lines[#lines + 1] = line; line, lw = {}, 0 end
            line[#line + 1] = wd; lw = lw + need
        end
        lines[#lines + 1] = line
        return lines, cw
    end
    local function paint(bb, x, y, w, h)
        local lines, cw = layout(w)
        local yy = y + 10
        for _, line in ipairs(lines) do
            local xx = x
            for _, wd in ipairs(line) do
                for ch in wd:gmatch(".") do
                    if ch:match("%a") then
                        local g = guess[ch]
                        if sel == ch then K.fill(bb, xx, yy, cw - 4, 100, K.C.lyellow) end
                        if g then K.drawText(bb, g, 50, xx, yy, cw - 4, 58, K.C.blue, true) else K.fill(bb, xx + 8, yy + 50, cw - 20, 4, K.GRAY) end
                        K.drawText(bb, ch, 30, xx, yy + 58, cw - 4, 38, K.C.red, true)
                    else K.drawText(bb, ch, 40, xx, yy, cw - 4, 56, K.BLACK, true) end
                    xx = xx + cw
                end
                xx = xx + cw / 2
            end
            yy = yy + 112
        end
        if solved() then K.drawText(bb, "— " .. q[2], 32, x, yy + 10, w, 50, K.C.green, true) end
        -- keyboard
        local ky = y + h - 230
        local kw = math.floor(w / 9)
        for i = 0, 25 do
            local kx, kyy = x + (i % 9) * kw, ky + math.floor(i / 9) * 76
            local L = string.char(65 + i)
            local used = false for _, v in pairs(guess) do if v == L then used = true end end
            K.rbox(bb, kx + 3, kyy, kw - 6, 70, used and K.GRAY_E or K.WHITE, K.C.blue, 2, 10)
            K.drawText(bb, L, 32, kx + 3, kyy, kw - 6, 70, used and K.GRAY or K.C.blue, true)
        end
        K.rbox(bb, x + 8 * kw + 3, ky + 152, kw - 6, 70, K.C.lred, false, 0, 10)
        K.drawText(bb, "⌫", 32, x + 8 * kw + 3, ky + 152, kw - 6, 70, K.BLACK, true)
    end
    local function tap(tx, ty)
        local ky = G.bh - 230
        if ty >= ky then
            if not sel then G.set("First tap a cipher letter in the quote"); return end
            local kw = math.floor(G.bw / 9)
            local i = math.floor((ty - ky) / 76) * 9 + math.floor(tx / kw)
            if i == 26 then guess[sel] = nil
            elseif i >= 0 and i < 26 then
                local L = string.char(65 + i)
                for c, v in pairs(guess) do if v == L then guess[c] = nil end end
                guess[sel] = L
            end
            if solved() then solvedN = solvedN + 1; st:saveSetting("solved", solvedN); st:flush(); G.set("Solved! (" .. solvedN .. " total) — tap New") end
            G.redraw(solved()); return
        end
        local lines, cw = layout(G.bw)
        local row = math.floor((ty - 10) / 112) + 1
        local line = lines[row]
        if not line then return end
        local xx = 0
        for _, wd in ipairs(line) do
            for ch in wd:gmatch(".") do
                if tx >= xx and tx < xx + cw and ch:match("%a") then sel = ch; G.set("Cipher " .. ch .. " = ?"); G.redraw(); return end
                xx = xx + cw
            end
            xx = xx + cw / 2
        end
    end
    newPuzzle()
    G = K.game{ keep = { app = "cryptogram",
        get = function() if solved() then return nil end local qi for i, v in ipairs(QUOTES) do if v == q then qi = i end end if not qi then return nil end return { qi = qi, key = key, guess = guess, h = hinted } end,
        set = function(t) if not QUOTES[t.qi] or type(t.key) ~= "table" or type(t.guess) ~= "table" then return false end for i = 65, 90 do if type(t.key[string.char(i)]) ~= "string" then return false end end q, key, guess, hinted, sel = QUOTES[t.qi], t.key, t.guess, tonumber(t.h) or 0, nil end },
        title = "Cryptogram", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New", callback = function() newPuzzle(); G.set("Tap a cipher letter, then its real letter"); G.redraw(true) end },
          { text = "Hint", callback = function()
            for c in q[1]:upper():gmatch("%a") do if guess[key[c]] ~= c then for k, v in pairs(guess) do if v == c then guess[k] = nil end end guess[key[c]] = c; hinted = hinted + 1; break end end
            G.redraw() end },
          { text = "Clear", callback = function() guess = {}; G.redraw() end } } } }
    G.set("Tap a cipher letter, then its real letter (solved " .. solvedN .. ")"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_cryptogram", is_doc_only = false }

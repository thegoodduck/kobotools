-- Ghost: the spelling game. Take turns adding letters; don't finish a word, and don't make a start no word has. Lose five rounds and you're a GHOST.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ghost = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local PREFIX, WORD
    local function dict()
        if PREFIX then return end
        PREFIX, WORD = {}, {}
        for _, w in ipairs(K.words().list) do
            if #w >= 4 then
                WORD[w] = true
                for i = 1, #w do PREFIX[w:sub(1, i)] = true end
            end
        end
    end
    local LETTERS = {}
    for i = 0, 25 do LETTERS[i + 1] = string.char(97 + i) end
    local memo = {}
    -- true if the player to move at fragment f (a live prefix) can force a win
    local function wins(f)
        local v = memo[f]
        if v ~= nil then return v end
        v = false
        for _, l in ipairs(LETTERS) do
            local g = f .. l
            if PREFIX[g] and not WORD[g] and not wins(g) then v = true break end
        end
        memo[f] = v
        return v
    end
    local function example(f)
        for _, w in ipairs(K.words().list) do
            if #w >= 4 and w:sub(1, #f) == f and #w > #f and K.niceWord(w) then return w end
        end
    end
    local WORDNAME = { [3] = "PIG", [5] = "GHOST" }
    local function moves() local out = {} for _, l in ipairs(LETTERS) do out[#out + 1] = { l } end return out end
    local function play(s, m)
        dict()
        local p = s.turn
        local f = s.frag .. m[1]
        local n = { frag = f, turn = 3 - p, lost = { s.lost[1], s.lost[2] }, lives = s.lives, word = s.word, msg = nil, rounds = s.rounds }
        local lose
        if WORD[f] then lose = string.format("'%s' is a word", f:upper())
        elseif not PREFIX[f] then
            local ex = example(s.frag)
            lose = string.format("no word starts with '%s'%s", f:upper(), ex and (" (e.g. " .. ex:upper() .. ")") or "")
        end
        if lose then
            n.lost[p] = n.lost[p] + 1
            n.msg = { p, lose }
            n.frag = ""
            n.turn = p -- the loser of the round starts the next one
            n.rounds = s.rounds + 1
        end
        return n
    end
    local function over(s)
        if s.lost[1] >= s.lives then return 2 end
        if s.lost[2] >= s.lives then return 1 end
    end
    local function ai(s, level)
        dict()
        local safe, winning = {}, {}
        for _, l in ipairs(LETTERS) do
            local g = s.frag .. l
            if PREFIX[g] and not WORD[g] then
                safe[#safe + 1] = l
                if not wins(g) then winning[#winning + 1] = l end
            end
        end
        local pw = ({ 0.15, 0.6, 1 })[level]
        if #winning > 0 and math.random() < pw then return { winning[math.random(#winning)] } end
        if #safe > 0 and (level > 1 or math.random() < 0.85) then
            -- among safe letters prefer ones that lead to long words (more chances for the opponent to slip)
            if level == 3 then
                local best, bl = safe[1], -1
                for _, l in ipairs(safe) do
                    local g = s.frag .. l
                    local longest = 0
                    for _, w in ipairs(K.words().byLen[8] or {}) do if w:sub(1, #g) == g then longest = 8 break end end
                    longest = longest + math.random()
                    if longest > bl then bl, best = longest, l end
                end
                return { best }
            end
            return { safe[math.random(#safe)] }
        end
        return { LETTERS[math.random(26)] }
    end
    local function keyGeo(w, h)
        local cols = 7
        local kw = math.floor((w - 20) / cols)
        local kh = math.floor(math.min(kw * 0.9, h * 0.11))
        local top = h - kh * 4 - 10
        return kw, kh, top, cols
    end
    local COL = { K.C.blue, K.C.red }
    D.run{
        app = "ghost", title = "Ghost", color = K.C.purple, on_close = on_close, square = false, version = 1,
        names = { "Blue", "Red" }, ai = ai,
        options = { { key = "lives", label = "Lose after", choices = { "G-H-O-S-T (5 rounds)", "P-I-G (3 rounds)" }, values = { 5, 3 }, default = 1 } },
        rules = "Take turns adding one letter to the end of a growing word fragment.\n\nYou lose the round if your letter:\n• completes a real word of 4 or more letters, or\n• makes a fragment that no word begins with.\n\nSo you want to keep the fragment alive while steering towards a word that will end on your opponent's turn. Short 3-letter words don't count.\n\nEach lost round earns you a letter of G-H-O-S-T; spell the whole word and you're out. The loser of a round starts the next one. Words up to 8 letters from the built-in English dictionary.\n\nTap a letter.",
        new = function(opt) return { frag = "", turn = 1, lost = { 0, 0 }, lives = opt.lives, word = WORDNAME[opt.lives], rounds = 0 } end,
        moves = moves, play = play, over = over,
        status = function(s) return s.frag == "" and "start a new word" or "add a letter" end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local kw, kh, top, cols = keyGeo(w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            local fs = math.floor(kh * 0.45)
            -- GHOST letters per player
            for p = 1, 2 do
                local yy = y + 10 + (p - 1) * fs * 2
                K.drawTextL(bb, ctx.name(p), fs, x + 20, yy, COL[p], true)
                for i = 1, s.lives do
                    local cx = x + w - (s.lives - i + 1) * fs * 1.6 - 10
                    local got = i <= s.lost[p]
                    K.rrect(bb, cx, yy - 4, fs * 1.4, fs * 1.6, got and COL[p] or K.GRAY_E, 6)
                    K.drawText(bb, s.word:sub(i, i), fs, cx, yy - 4, fs * 1.4, fs * 1.6, got and K.WHITE or K.LIGHT, true)
                end
            end
            -- the fragment
            local fy = y + fs * 5
            local frag = s.frag == "" and "…" or s.frag:upper()
            K.drawText(bb, frag, math.floor(math.min(w / math.max(#frag, 3) * 1.3, fs * 3.2)), x, fy, w, fs * 4, K.BLACK, true)
            if s.msg then
                local who = ctx.mode() == 3 and ({ "Blue", "Red" })[s.msg[1]] or (ctx.human(s.msg[1]) and "You" or "The computer")
                K.drawWrapped(bb, string.format("%s lost that round: %s.", who, s.msg[2]), math.floor(fs * 0.8), x + 20, fy + fs * 4.5, w - 40, K.DARK)
            end
            for i, l in ipairs(LETTERS) do
                local r, c = math.floor((i - 1) / cols), (i - 1) % cols
                if i > 21 then c = c + 1 end -- centre the last row of five
                local kx, ky = x + 10 + c * kw, y + top + r * kh
                K.rrect(bb, kx + 4, ky + 4, kw - 8, kh - 8, K.C.lpurple, 10)
                K.drawText(bb, l:upper(), math.floor(kh * 0.5), kx, ky, kw, kh, K.BLACK, true)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local kw, kh, top, cols = keyGeo(w, h)
            if ty < top then return end
            local r = math.floor((ty - top) / kh)
            local c = math.floor((tx - 10) / kw)
            if r == 3 then c = c - 1 end
            local i = r * cols + c + 1
            if r >= 0 and r <= 3 and c >= 0 and c < cols and LETTERS[i] then return { LETTERS[i] } end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ghost", is_doc_only = false }

-- Letters Round: Pick vowels and consonants to make nine letters, then find the longest word — the computer shows its best
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lettersround = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("lettersround")
    local total = st:readSetting("total", 0)
    local W = K.words()
    local VOW = "aaaaaaaaaeeeeeeeeeeeeiiiiiiiiioooooooouuuuu"
    local CON = "bbccdddddfggghhjklllllmmmmnnnnnnnnppppqrrrrrrrrrssssssssstttttttttvwxyz"
    local letters, best, mine, G, phase
    local function newRound() letters, best, mine, phase = {}, nil, nil, "pick" end
    local function canMake(w) local c = {} for _, l in ipairs(letters) do c[l] = (c[l] or 0) + 1 end for i = 1, #w do local ch = w:sub(i, i); c[ch] = (c[ch] or 0) - 1; if c[ch] < 0 then return false end end return true end
    local function findBest()
        local b = ""
        for _, w in ipairs(W.list) do if #w > #b and canMake(w) and K.niceWord(w) then b = w end end
        return b
    end
    local function add(pool) if #letters < 9 then local k = math.random(#pool); letters[#letters + 1] = pool:sub(k, k) end if #letters == 9 then phase = "play" end G.redraw() end
    local function paint(bb, x, y, w, h)
        local tw = math.floor((w - 40) / 9)
        for i = 1, 9 do
            local l = letters[i]
            K.rrect(bb, x + 20 + (i - 1) * tw + 4, y + 30, tw - 8, tw * 1.2, l and K.C.navy or K.rgb(0xDD, 0xDD, 0xE4), 10)
            if l then K.drawText(bb, l:upper(), math.floor(tw * 0.6), x + 20 + (i - 1) * tw, y + 30, tw, tw * 1.2, K.WHITE, true) end
        end
        local ty = y + 60 + tw * 1.2
        if phase == "pick" then K.drawText(bb, "Choose " .. (9 - #letters) .. " more: vowel or consonant (at least 3 vowels is wise)", 24, x, ty, w, 40, K.DARK)
        else
            if mine then K.drawText(bb, "You: " .. mine:upper() .. " (" .. #mine .. ")", 40, x, ty, w, 56, W.set[mine] and canMake(mine) and K.C.green or K.C.red, true) end
            if best then K.drawText(bb, "Computer's best: " .. best:upper() .. " (" .. #best .. ")", 34, x, ty + 70, w, 50, K.C.purple, true) end
        end
        K.drawText(bb, "Total score " .. total, 26, x, y + h - 50, w, 36, K.DARK)
    end
    local function submit(t)
        t = (t or ""):lower():gsub("[^a-z]", "")
        mine = t
        best = findBest()
        local ok = W.set[t] and canMake(t)
        local pts = ok and (#t == 9 and 18 or #t) or 0
        total = total + pts; st:saveSetting("total", total); st:flush()
        G.set(ok and ("✓ " .. pts .. " points") or ((canMake(t) and "Not in the dictionary" or "Uses letters you don't have") .. " — 0 points"))
        phase = "done"; G.redraw(true)
    end
    newRound()
    G = K.game{ title = "Letters Round", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Vowel", callback = function() if phase == "pick" then add(VOW) end end }, { text = "Consonant", callback = function() if phase == "pick" then add(CON) end end },
          { text = "My word…", callback = function() if phase == "play" then K.input("Your longest word", "", submit) end end },
          { text = "New round", callback = function() newRound(); G.set("Pick nine letters"); G.redraw(true) end } } } }
    G.set("Pick nine letters"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lettersround", is_doc_only = false }

-- Word Rack: Make the best-scoring word from seven letter tiles, then see the computer's best. 10 rounds
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordrack = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("wordrack")
    local best = st:readSetting("best", 0)
    local W = K.words()
    local VAL = { a = 1, b = 3, c = 3, d = 2, e = 1, f = 4, g = 2, h = 4, i = 1, j = 8, k = 5, l = 1, m = 3, n = 1, o = 1, p = 3, q = 10, r = 1, s = 1, t = 1, u = 1, v = 4, w = 4, x = 8, y = 4, z = 10 }
    local BAG = "aaaaaaaaabbccddddeeeeeeeeeeeeffggghhiiiiiiiiijkllllmmnnnnnnooooooooppqrrrrrrssssttttttuuuuvvwwxyyz"
    local rack, sel, round, total, cpuTotal, last, G, done
    local function score(w) local s = 0 for i = 1, #w do s = s + VAL[w:sub(i, i)] end if #w == 7 then s = s + 20 end return s end
    local function canMake(w, counts)
        local c = {}
        for i = 1, #w do local ch = w:sub(i, i); c[ch] = (c[ch] or 0) + 1; if c[ch] > (counts[ch] or 0) then return false end end
        return true
    end
    local function bestWord()
        local counts = {}
        for _, ch in ipairs(rack) do counts[ch] = (counts[ch] or 0) + 1 end
        local bw, bs = nil, -1
        for _, w in ipairs(W.list) do if #w <= 7 and canMake(w, counts) then local s = score(w); if s > bs then bw, bs = w, s end end end
        return bw, bs
    end
    local function deal()
        for _ = 1, 50 do
            rack = {}
            local v = 0
            for i = 1, 7 do local k = math.random(#BAG); rack[i] = BAG:sub(k, k); if ("aeiou"):find(rack[i], 1, true) then v = v + 1 end end
            if v >= 2 and v <= 4 then break end
        end
        sel = {}
    end
    local function newGame() round, total, cpuTotal, last, done = 1, 0, 0, nil, false; deal() end
    local function word() local s = "" for _, i in ipairs(sel) do s = s .. rack[i] end return s end
    local function status()
        if done then G.set(string.format("Game over: you %d · computer %d · best %d", total, cpuTotal, best))
        else G.set(string.format("Round %d/10 · you %d · computer %d · best game %d", round, total, cpuTotal, best)) end
    end
    local function geom(w) local ts = math.floor((w - 80) / 7); return ts, math.floor((w - ts * 7) / 2) end
    local function tile(bb, tx, ty, ts, ch, hl)
        K.rrect(bb, tx + 4, ty + 4, ts - 8, ts - 8, hl and K.C.orange or K.rgb(0xF2, 0xD8, 0xA0), 12)
        K.border(bb, tx + 4, ty + 4, ts - 8, ts - 8, 3, K.rgb(0xA0, 0x70, 0x30), 12)
        K.drawText(bb, ch:upper(), math.floor(ts * 0.5), tx, ty, ts, ts * 0.9, hl and K.WHITE or K.BLACK, true)
        K.drawText(bb, tostring(VAL[ch]), math.floor(ts * 0.2), tx + ts * 0.55, ty + ts * 0.6, ts * 0.4, ts * 0.3, hl and K.WHITE or K.DARK, true)
    end
    local function paint(bb, x, y, w, h)
        local ts, ox = geom(w)
        K.fill(bb, x, y, w, h, K.rgb(0x2E, 0x6B, 0x45))
        local used = {}
        for _, i in ipairs(sel) do used[i] = true end
        -- the word being built
        K.drawText(bb, "Your word", 24, x, y + 20, w, 30, K.WHITE)
        for k = #sel + 1, 7 do K.rbox(bb, x + ox + (k - 1) * ts + 4, y + 64, ts - 8, ts - 8, K.rgb(0x26, 0x5A, 0x3A), K.rgb(0x6F, 0xA0, 0x80), 2, 10) end
        for k, i in ipairs(sel) do tile(bb, x + ox + (k - 1) * ts, y + 60, ts, rack[i], true) end
        if #sel == 0 then K.drawText(bb, "Tap tiles on your rack below to spell a word", 26, x, y + 80 + ts, w, 40, K.LIGHT) end
        local cur = word()
        if #cur >= 2 then K.drawText(bb, (W.set[cur] and "✓ " or "✗ ") .. score(cur) .. " points", 28, x, y + 70 + ts, w, 40, W.set[cur] and K.C.lgreen or K.C.lred, true) end
        -- rack
        K.fill(bb, x + ox - 10, y + 160 + ts * 2 - 10, ts * 7 + 20, ts + 20, K.rgb(0x7A, 0x4A, 0x20))
        for i = 1, 7 do if not used[i] then tile(bb, x + ox + (i - 1) * ts, y + 160 + ts * 2, ts, rack[i], false) end end
        if last then
            local ly = y + 200 + ts * 3
            K.drawWrapped(bb, string.format("Last round: you played %s (%d). Computer's best: %s (%d).", last[1] ~= "" and last[1]:upper() or "nothing", last[2], last[3] and last[3]:upper() or "—", last[4]), 26, x + 30, ly, w - 60, K.WHITE, true)
        end
    end
    local function tap(tx, ty)
        if done then return end
        local ts, ox = geom(G.bw)
        local i = math.floor((tx - ox) / ts) + 1
        if i < 1 or i > 7 then return end
        if ty >= 160 + ts * 2 and ty <= 160 + ts * 3 then
            for _, s in ipairs(sel) do if s == i then return end end
            sel[#sel + 1] = i
        elseif ty >= 60 and ty <= 60 + ts and sel[i] then
            table.remove(sel, i)
        end
        G.redraw()
    end
    local function play()
        if done then return end
        local wd = word()
        if #wd > 0 and (#wd < 2 or not W.set[wd]) then K.info(wd:upper() .. " isn't a word in the dictionary.") return end
        local s = #wd > 0 and score(wd) or 0
        local bw, bs = bestWord()
        total = total + s; cpuTotal = cpuTotal + math.max(0, bs)
        last = { wd, s, bw, math.max(0, bs) }
        round = round + 1
        if round > 10 then
            done = true
            if total > best then best = total; st:saveSetting("best", best); st:flush() end
        else deal() end
        status(); G.redraw(true)
    end
    newGame()
    G = K.game{ title = "Word Rack", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Play word", callback = play }, { text = "Clear", callback = function() sel = {}; G.redraw() end },
          { text = "Shuffle", callback = function() sel = {}; K.shuffle(rack); G.redraw() end }, { text = "New game", callback = function() newGame(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wordrack", is_doc_only = false }

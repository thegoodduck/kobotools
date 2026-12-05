-- Word Wheel: Make as many words as you can from eight letters on a wheel, always using the centre letter. Find the 8-letter word!
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordwheel = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("wordwheel")
    local best = st:readSetting("best", 0)
    local W = K.words()
    local target, letters, centre, all, found, G
    local function canMake(w, counts) local c = {} for i = 1, #w do local ch = w:sub(i, i); c[ch] = (c[ch] or 0) + 1; if c[ch] > (counts[ch] or 0) then return false end end return true end
    local function setup()
        local pool = W.byLen[8] or {}
        for _ = 1, 50 do
            target = pool[math.random(#pool)]
            if K.niceWord(target) then
                local counts = {}
                for i = 1, 8 do local ch = target:sub(i, i); counts[ch] = (counts[ch] or 0) + 1 end
                centre = target:sub(math.random(8), math.random(8)):sub(1, 1)
                local idx = math.random(8); centre = target:sub(idx, idx)
                all = {}
                for _, w in ipairs(W.list) do if #w >= 4 and w:find(centre, 1, true) and canMake(w, counts) and K.niceWord(w) then all[#all + 1] = w end end
                if #all >= 12 then
                    letters = {}
                    for i = 1, 8 do if i ~= idx then letters[#letters + 1] = target:sub(i, i) end end
                    K.shuffle(letters)
                    break
                end
            end
        end
        table.sort(all, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
        found = {}
    end
    local function nfound() local n = 0 for _ in pairs(found) do n = n + 1 end return n end
    local function status() G.set(string.format("%d of %d words%s · best %d", nfound(), #all, found[target] and " · ★ 8-letter word found!" or "", best)) end
    local function paint(bb, x, y, w, h)
        -- wheel as big as leaves room for the found words below it
        local R = math.floor(math.min(w * 0.42, 330, (h - 380) / 2))
        local cx, cy = x + w / 2, y + R + 20
        local rc = math.floor(R * 0.32)
        K.circle(bb, cx, cy, R, K.C.lyellow); K.ring(bb, cx, cy, R, K.C.orange, 6)
        for i = 1, 7 do
            local a = (i - 1) / 7 * 2 * math.pi - math.pi / 2
            K.line(bb, cx + math.cos(a + math.pi / 7) * rc, cy + math.sin(a + math.pi / 7) * rc, cx + math.cos(a + math.pi / 7) * R, cy + math.sin(a + math.pi / 7) * R, 4, K.C.orange)
            local lr, bs = R * 0.67, math.floor(R * 0.4)
            K.drawText(bb, letters[i]:upper(), math.floor(R * 0.27), cx + math.cos(a) * lr - bs / 2, cy + math.sin(a) * lr - bs / 2, bs, bs, K.C.navy, true)
        end
        K.circle(bb, cx, cy, rc, K.C.red)
        K.drawText(bb, centre:upper(), math.floor(R * 0.32), cx - rc, cy - rc, 2 * rc, 2 * rc, K.WHITE, true)
        local list = {}
        for _, wd in ipairs(all) do if found[wd] then list[#list + 1] = wd end end
        local fx, fy = x + 20, cy + R + 30
        for _, wd in ipairs(list) do
            local fw = K.textWidth(wd, 26) + 26
            if fx + fw > x + w - 20 then fx = x + 20; fy = fy + 50 end
            if fy > y + h - 46 then break end
            K.rrect(bb, fx, fy, fw, 42, #wd == 8 and K.C.red or K.SEQ[(#wd - 4) % #K.SEQ + 1], 21)
            K.drawText(bb, wd, 26, fx, fy, fw, 42, K.WHITE, true)
            fx = fx + fw + 10
        end
    end
    local function try(t)
        t = (t or ""):lower():gsub("[^a-z]", "")
        for _, wd in ipairs(all) do
            if wd == t then
                if found[t] then K.info("Already found.") return end
                found[t] = true
                if nfound() > best then best = nfound(); st:saveSetting("best", best); st:flush() end
                status(); G.redraw() return
            end
        end
        K.info(#t < 4 and "Words need at least 4 letters." or (not t:find(centre, 1, true) and ("Every word must use the centre letter " .. centre:upper() .. ".") or (t:upper() .. " isn't in this wheel's word list.")))
    end
    setup()
    G = K.game{ keep = { app = "wordwheel",
        get = function() return { t = target, l = letters, c = centre, a = all, f = found } end,
        set = function(t) if type(t.t) ~= "string" or type(t.l) ~= "table" or #t.l ~= 7 or type(t.a) ~= "table" or type(t.f) ~= "table" or type(t.c) ~= "string" then return false end target, letters, centre, all, found = t.t, t.l, t.c, t.a, t.f end },
        title = "Word Wheel", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Enter word…", callback = function() K.input("Word (4+ letters, uses " .. centre:upper() .. ")", "", try) end },
          { text = "Shuffle", callback = function() K.shuffle(letters); G.redraw() end },
          { text = "Reveal", callback = function() local t = {} for _, wd in ipairs(all) do t[#t + 1] = (found[wd] and "✓ " or "   ") .. wd end K.viewer(#all .. " words", table.concat(t, "\n"), { mono = true, font_size = 24 }) end },
          { text = "New wheel", callback = function() setup(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wordwheel", is_doc_only = false }

-- Blackout Poetry: Find a poem hidden in a page of classic prose by blacking out the other words
return function(on_close)
    local K = require("ktkit")
    local PAGES = {
        "It was the best of times, it was the worst of times, it was the age of wisdom, it was the age of foolishness, it was the epoch of belief, it was the epoch of incredulity, it was the season of Light, it was the season of Darkness, it was the spring of hope, it was the winter of despair, we had everything before us, we had nothing before us.",
        "Call me Ishmael. Some years ago, never mind how long precisely, having little or no money in my purse, and nothing particular to interest me on shore, I thought I would sail about a little and see the watery part of the world. It is a way I have of driving off the spleen and regulating the circulation.",
        "Alice was beginning to get very tired of sitting by her sister on the bank, and of having nothing to do: once or twice she had peeped into the book her sister was reading, but it had no pictures or conversations in it, and what is the use of a book, thought Alice, without pictures or conversations?",
        "It is a truth universally acknowledged, that a single man in possession of a good fortune, must be in want of a wife. However little known the feelings or views of such a man may be on his first entering a neighbourhood, this truth is so well fixed in the minds of the surrounding families.",
        "The sun shone, having no alternative, on the nothing new. Happy families are all alike; every unhappy family is unhappy in its own way. In my younger and more vulnerable years my father gave me some advice that I have been turning over in my mind ever since, whenever you feel like criticizing anyone.",
    }
    local st = K.settings("blackout")
    local page = st:readSetting("page", 1)
    if not PAGES[page] then page = 1 end
    local keep = {}
    local words, boxes = {}, {}
    local G
    -- a damaged set of kept words keeps the marks that are still readable
    local function load()
        words = {} for w in PAGES[page]:gmatch("%S+") do words[#words + 1] = w end
        keep = st:readSetting("keep_" .. page)
        if type(keep) ~= "table" then keep = {} end
        for k, v in pairs(keep) do if v ~= true or type(k) ~= "number" then keep[k] = nil end end
    end
    local function paint(bb, x, y, w, h)
        boxes = {}
        local px, lh = 38, 64
        local cx, cy = x + 10, y + 10
        for i, wd in ipairs(words) do
            local tw = K.textWidth(wd, px, false)
            if cx + tw > x + w - 10 then cx = x + 10; cy = cy + lh end
            if keep[i] then
                K.fill(bb, cx - 4, cy - 2, tw + 8, lh - 8, K.C.lyellow)
                K.drawTextL(bb, wd, px, cx, cy + 4, K.C.red, true)
            else
                K.drawTextL(bb, wd, px, cx, cy + 4, K.BLACK)
                if next(keep) then K.fill(bb, cx - 2, cy, tw + 4, lh - 12, K.BLACK) end
            end
            boxes[i] = { cx - x, cy - y, tw, lh }
            cx = cx + tw + K.textWidth(" ", px, false) + 6
        end
    end
    local function tap(tx, ty)
        for i, b in ipairs(boxes) do
            if tx >= b[1] - 4 and tx < b[1] + b[3] + 4 and ty >= b[2] and ty < b[2] + b[4] then
                keep[i] = not keep[i] or nil
                st:saveSetting("keep_" .. page, keep); st:flush()
                G.redraw(); return
            end
        end
    end
    local function poem() local t = {} for i, wd in ipairs(words) do if keep[i] then t[#t + 1] = wd:gsub("[%p]+$", "") end end return table.concat(t, " ") end
    load()
    G = K.game{ title = "Blackout Poetry", color = K.BLACK, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next page", callback = function() page = page % #PAGES + 1; st:saveSetting("page", page); st:flush(); load(); G.redraw(true) end },
          { text = "Read poem", callback = function() K.viewer("Your poem", poem() ~= "" and poem() or "Tap words to keep them", { font_size = 36 }) end },
          { text = "Clear", callback = function() keep = {}; st:saveSetting("keep_" .. page, keep); st:flush(); G.redraw(true) end } } } }
    G.set("Tap words to keep — everything else gets blacked out"); G.show()
end

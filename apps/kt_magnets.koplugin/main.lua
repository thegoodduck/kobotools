-- Poetry Magnets: Fridge-magnet poetry: tap a word, tap the board to place it
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.magnets = function(on_close)
    local K = require("ktkit")
    K.seed()
    local WORDS = { "the", "a", "and", "of", "my", "your", "we", "I", "you", "is", "was", "will", "not", "in", "under", "over", "with", "like", "after", "before",
        "moon", "sea", "light", "dream", "fire", "silver", "slow", "quiet", "storm", "garden", "heart", "night", "morning", "river", "stone", "bird", "glass",
        "whisper", "dance", "burn", "fall", "sing", "forget", "remember", "wild", "soft", "blue", "golden", "broken", "sweet", "cold", "ink", "page", "song",
        "s", "ing", "ed", "ly", "!", "?", "love", "time", "home", "away", "always", "never", "secret", "shadow", "breath", "rain", "honey", "rust", "velvet", "echo" }
    local st = K.settings("magnets")
    local placed = st:readSetting("placed") or {}
    local tray, sel = {}, nil
    local G
    local function deal() tray = {} local pool = K.shuffle(K.copy(WORDS)) for i = 1, 18 do tray[i] = pool[i] end end
    local function save() st:saveSetting("placed", placed); st:flush() end
    local TRAY_H = 300
    local function paint(bb, x, y, w, h)
        local bh = h - TRAY_H
        K.fill(bb, x, y, w, bh, K.C.lteal)
        for i, p in ipairs(placed) do
            local tw = K.textWidth(p.w, 36, false) + 24
            K.fill(bb, x + p.x + 4, y + p.y + 4, tw, 54, K.GRAY)
            K.box(bb, x + p.x, y + p.y, tw, 54, K.WHITE, K.BLACK, 2)
            K.drawTextL(bb, p.w, 36, x + p.x + 12, y + p.y + 6, K.BLACK)
        end
        local tx, ty = x + 10, y + bh + 20
        for i, word in ipairs(tray) do
            local tw = K.textWidth(word, 32, false) + 24
            if tx + tw > x + w then tx = x + 10; ty = ty + 66 end
            K.box(bb, tx, ty, tw, 54, sel == i and K.C.yellow or K.WHITE, sel == i and K.C.orange or K.BLACK, sel == i and 5 or 2)
            K.drawTextL(bb, word, 32, tx + 12, ty + 8, K.BLACK)
            tray[i .. "_r"] = { tx - x, ty - y, tw }
            tx = tx + tw + 12
        end
    end
    local function tap(px, py)
        local bh = G.bh - TRAY_H
        if py > bh then
            for i = 1, #tray do local r = tray[i .. "_r"]; if r and px >= r[1] and px < r[1] + r[3] and py >= r[2] and py < r[2] + 54 then sel = i; G.redraw(); return end end
            return
        end
        for i, p in ipairs(placed) do
            local tw = K.textWidth(p.w, 36, false) + 24
            if px >= p.x and px < p.x + tw and py >= p.y and py < p.y + 54 then
                if sel then return end
                table.remove(placed, i); save(); G.set("Removed “" .. p.w .. "”"); G.redraw(); return
            end
        end
        if sel then
            placed[#placed + 1] = { w = tray[sel], x = math.max(0, px - 30), y = math.max(0, math.min(bh - 60, py - 27)) }
            sel = nil; save(); G.redraw()
        end
    end
    deal()
    G = K.game{ title = "Poetry Magnets", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New words", callback = function() deal(); sel = nil; G.redraw() end }, { text = "Clear fridge", callback = function() K.confirm("Remove all magnets?", function() placed = {}; save(); G.redraw(true) end) end },
          { text = "Read poem", callback = function()
            local t = K.copy(placed)
            table.sort(t, function(a, b) if math.abs(a.y - b.y) > 30 then return a.y < b.y end return a.x < b.x end)
            local lines, cur, lastY = {}, {}, nil
            for _, p in ipairs(t) do if lastY and math.abs(p.y - lastY) > 30 then lines[#lines + 1] = table.concat(cur, " "); cur = {} end cur[#cur + 1] = p.w; lastY = p.y end
            lines[#lines + 1] = table.concat(cur, " ")
            K.viewer("Your poem", table.concat(lines, "\n"), { font_size = 36 }) end } } } }
    G.set("Tap a word below, then tap the fridge. Tap a magnet to remove it."); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_magnets", is_doc_only = false }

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
    -- tray words and fridge magnets: big enough to tap (>= 80 px), laid out to fit the width
    local FS, MH, GAP = 40, 80, 14       -- tray font, tile height, gap
    local MFS, MMH = 40, 70              -- magnet font, magnet height
    local moving                         -- index of a placed magnet picked up to move
    local function mw(word) return K.textWidth(word, MFS, false) + 28 end
    local function trayLayout(w)
        local out, tx, ty = {}, 10, 16
        for i, word in ipairs(tray) do
            local tw = K.textWidth(word, FS, false) + 32
            if tx + tw > w - 10 then tx = 10; ty = ty + MH + GAP end
            out[i] = { tx, ty, tw }
            tx = tx + tw + GAP
        end
        return out, ty + MH + 16
    end
    local function paint(bb, x, y, w, h)
        local lay, trayH = trayLayout(w)
        local bh = h - trayH
        K.rrect(bb, x, y, w, bh, K.C.lteal, 18)
        for i, p in ipairs(placed) do
            local tw = mw(p.w)
            local mx, my = x + math.min(p.x, w - tw), y + math.min(p.y, bh - MMH)
            K.fill(bb, mx + 5, my + 5, tw, MMH, K.GRAY)
            K.box(bb, mx, my, tw, MMH, moving == i and K.C.yellow or K.WHITE, moving == i and K.C.orange or K.BLACK, moving == i and 5 or 2)
            K.drawText(bb, p.w, MFS, mx, my, tw, MMH, K.BLACK)
        end
        for i, word in ipairs(tray) do
            local r = lay[i]
            K.rrect(bb, x + r[1], y + bh + r[2], r[3], MH, sel == i and K.C.yellow or K.WHITE, 12)
            K.border(bb, x + r[1], y + bh + r[2], r[3], MH, sel == i and 5 or 2, sel == i and K.C.orange or K.DARK, 12)
            K.drawText(bb, word, FS, x + r[1], y + bh + r[2], r[3], MH, K.BLACK)
        end
    end
    local function hint()
        if sel then G.set("Now tap the fridge to place “" .. tray[sel] .. "”")
        elseif moving and placed[moving] then G.set("Tap where “" .. placed[moving].w .. "” goes · tap it again to remove it")
        else G.set("Tap a word, then the fridge · tap a magnet to move it") end
    end
    local function tap(px, py)
        local lay, trayH = trayLayout(G.bw)
        local bh = G.bh - trayH
        if py > bh then
            moving = nil
            for i = 1, #tray do local r = lay[i]; if px >= r[1] and px < r[1] + r[3] and py >= bh + r[2] and py < bh + r[2] + MH then sel = (sel ~= i) and i or nil; break end end
            hint(); G.redraw(); return
        end
        -- topmost magnet under the finger (later ones are drawn on top)
        for i = #placed, 1, -1 do
            local p = placed[i]
            local tw = mw(p.w)
            local mx, my = math.min(p.x, G.bw - tw), math.min(p.y, bh - MMH)
            if not sel and px >= mx and px < mx + tw and py >= my and py < my + MMH then
                if moving == i then
                    table.remove(placed, i); moving = nil; save(); G.set("Removed “" .. p.w .. "”")
                else moving = i; hint() end
                G.redraw(); return
            end
        end
        local function at(word) return math.max(0, math.min(G.bw - mw(word), px - math.floor(mw(word) / 2))), math.max(0, math.min(bh - MMH, py - math.floor(MMH / 2))) end
        if sel then
            local nx, ny = at(tray[sel])
            placed[#placed + 1] = { w = tray[sel], x = nx, y = ny }
            sel = nil; save(); hint(); G.redraw()
        elseif moving and placed[moving] then
            local p = table.remove(placed, moving)
            p.x, p.y = at(p.w)
            placed[#placed + 1] = p -- moved magnets go on top
            moving = nil; save(); hint(); G.redraw()
        end
    end
    deal()
    G = K.game{ title = "Poetry Magnets", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New words", callback = function() deal(); sel = nil; moving = nil; hint(); G.redraw() end }, { text = "Clear fridge", callback = function() K.confirm("Remove all magnets?", function() placed = {}; moving = nil; save(); hint(); G.redraw(true) end) end },
          { text = "Read poem", callback = function()
            local t = K.copy(placed)
            table.sort(t, function(a, b) if math.abs(a.y - b.y) > 30 then return a.y < b.y end return a.x < b.x end)
            local lines, cur, lastY = {}, {}, nil
            for _, p in ipairs(t) do if lastY and math.abs(p.y - lastY) > 30 then lines[#lines + 1] = table.concat(cur, " "); cur = {} end cur[#cur + 1] = p.w; lastY = p.y end
            lines[#lines + 1] = table.concat(cur, " ")
            K.viewer("Your poem", table.concat(lines, "\n"), { font_size = 36 }) end } } } }
    hint(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_magnets", is_doc_only = false }

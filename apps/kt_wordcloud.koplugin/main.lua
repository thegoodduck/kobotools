-- Word Cloud: Turn any text into a colourful word cloud sized by word frequency
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordcloud = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("wordcloud")
    local text = st:readSetting("text", "kobo reading books colour screen e-ink library story chapter page bookmark reading books books story colour colour light night dictionary highlight notes reading reading")
    local G
    local STOP = {}
    for w in ("the a an and or but of to in on at for with is are was were be been it this that as by from i you he she we they my your his her its our their not no so if then than too very can will just"):gmatch("%a+") do STOP[w] = true end
    local placed = {}
    local function layout(w, h)
        local cnt = {}
        for wd in text:lower():gmatch("[%a']+") do if #wd > 2 and not STOP[wd] then cnt[wd] = (cnt[wd] or 0) + 1 end end
        local list = {}
        for k, v in pairs(cnt) do list[#list + 1] = { k, v } end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        local mx = list[1] and list[1][2] or 1
        local n = math.min(#list, 60)
        local PAL = { K.C.red, K.C.blue, K.C.green, K.C.purple, K.C.orange, K.C.teal, K.C.pink, K.C.brown, K.C.navy }
        -- lay out at a big scale and shrink until every word fits, so the cloud fills the board
        local function try(scale)
            local out, boxes = {}, {}
            for i = 1, n do
                local e = list[i]
                local px = math.floor(math.min(240, (18 + 80 * (e[2] / mx) ^ 0.8) * scale))
                local tw, th = K.textWidth(e[1], px, true), math.floor(px * 1.2)
                if tw > w then return nil end
                local ok = false
                for t = 0, 3000, 2 do
                    local a = t * 0.1
                    local r = t * 0.3
                    local x, y = w / 2 + r * math.cos(a) - tw / 2, h / 2 + r * math.sin(a) * (h / w) - th / 2
                    if x >= 0 and y >= 0 and x + tw <= w and y + th <= h then
                        local hit = false
                        for _, bx in ipairs(boxes) do if x < bx[1] + bx[3] and x + tw > bx[1] and y < bx[2] + bx[4] and y + th > bx[2] then hit = true break end end
                        if not hit then boxes[#boxes + 1] = { x, y, tw, th }; out[#out + 1] = { e[1], px, x, y, PAL[(i - 1) % #PAL + 1] }; ok = true break end
                    end
                end
                if not ok then return nil end
            end
            return out
        end
        local scale = 3
        placed = {}
        while scale > 0.4 do
            local out = try(scale)
            if out then placed = out break end
            scale = scale * 0.85
        end
    end
    local lw, lh
    local function paint(bb, x, y, w, h)
        if lw ~= w or lh ~= h or #placed == 0 then layout(w, h); lw, lh = w, h end
        for _, p in ipairs(placed) do K.drawTextL(bb, p[1], p[2], x + p[3], y + p[4], p[5], true) end
    end
    G = K.game{ title = "Word Cloud", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Edit text", callback = function() K.input("Text for the cloud", "", function(t) text = t; st:saveSetting("text", t); st:flush(); placed = {}; G.redraw(true) end, text, false, true) end },
          { text = "Shuffle colours", callback = function() for _, p in ipairs(placed) do p[5] = ({ K.C.red, K.C.blue, K.C.green, K.C.purple, K.C.orange, K.C.teal, K.C.pink, K.C.brown, K.C.navy })[math.random(9)] end G.redraw(true) end } } } }
    G.set("Bigger words appear more often"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wordcloud", is_doc_only = false }

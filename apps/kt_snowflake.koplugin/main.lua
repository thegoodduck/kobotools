-- Paper Snowflakes: Cut shapes into a folded paper wedge and unfold a unique 6-fold snowflake
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.snowflake = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local S = math.min(L.bw, L.avail)
    local cuts = {}
    local mode = "fold"
    local G
    local function inWedge(px, py, cx, cy, R)
        local dx, dy = px - cx, py - cy
        local a = math.deg(math.atan2(dy, dx))
        return math.sqrt(dx * dx + dy * dy) <= R and a >= -90 and a <= -60
    end
    local function paint(bb, x, y, w, h)
        local cx, cy = x + w / 2, y + h / 2
        local R = S / 2 - 20
        K.fill(bb, x, y, w, h, K.C.navy)
        if mode == "fold" then
            local pts = { cx, cy }
            for a = -90, -60, 3 do pts[#pts + 1] = cx + R * math.cos(math.rad(a)); pts[#pts + 1] = cy + R * math.sin(math.rad(a)) end
            K.poly(bb, pts, K.WHITE)
            for _, c in ipairs(cuts) do K.circle(bb, cx + c[1], cy + c[2], c[3], K.C.navy) end
            K.drawText(bb, "Tap inside the white wedge to cut holes", 26, x, y + h - 60, w, 40, K.WHITE)
        else
            -- 12 copies (6 rotations x mirror)
            local pts = {}
            for a = 0, 360, 2 do pts[#pts + 1] = cx + R * math.cos(math.rad(a)); pts[#pts + 1] = cy + R * math.sin(math.rad(a)) end
            local hex = {}
            for k = 0, 5 do local a = math.rad(k * 60 - 90); hex[#hex + 1] = cx + R * math.cos(a); hex[#hex + 1] = cy + R * math.sin(a) end
            K.poly(bb, hex, K.WHITE)
            for _, c in ipairs(cuts) do
                local rr = math.sqrt(c[1] ^ 2 + c[2] ^ 2)
                local a0 = math.atan2(c[2], c[1])
                for k = 0, 5 do
                    local rot = math.rad(k * 60)
                    local a1 = a0 + rot
                    local mirror = math.rad(-150) - a0 + rot -- reflect across the wedge's centre line (-75 deg)
                    K.circle(bb, cx + rr * math.cos(a1), cy + rr * math.sin(a1), c[3], K.C.navy)
                    K.circle(bb, cx + rr * math.cos(mirror), cy + rr * math.sin(mirror), c[3], K.C.navy)
                end
            end
        end
    end
    local function tap(tx, ty)
        if mode ~= "fold" then return end
        local cx, cy = G.bw / 2, G.bh / 2
        if inWedge(tx, ty, cx, cy, S / 2 - 20) then cuts[#cuts + 1] = { tx - cx, ty - cy, math.random(14, 36) }; G.redraw() end
    end
    G = K.game{ title = "Paper Snowflakes", color = K.C.cyan, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Unfold ✿", bg = K.C.lteal, callback = function() mode = mode == "fold" and "open" or "fold"; G.set(mode == "fold" and "Folded wedge" or "Unfolded!"); G.redraw(true) end },
          { text = "Undo cut", callback = function() table.remove(cuts); G.redraw() end }, { text = "New paper", callback = function() cuts = {}; mode = "fold"; G.redraw(true) end } },
        { { text = "Random cuts", callback = function()
            cuts = {}
            local R = S / 2 - 20
            for _ = 1, 14 do local a = math.rad(math.random(-89, -61)); local r = math.random(math.floor(R * 0.15), math.floor(R * 0.95)); cuts[#cuts + 1] = { r * math.cos(a), r * math.sin(a), math.random(10, 34) } end
            mode = "open"; G.set("Unfolded!"); G.redraw(true) end } } } }
    G.set("Folded wedge — cut holes, then unfold"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_snowflake", is_doc_only = false }

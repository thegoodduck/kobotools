-- Zen Garden: Place rocks in raked sand and watch the ripples form around them. Calm, slow, saved automatically
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.zengarden = function(on_close)
    local K = require("ktkit")
    local st = K.settings("zengarden")
    local rocks = st:readSetting("rocks") or { { 360, 420, 70 }, { 700, 760, 50 } }
    local style = st:readSetting("style", 1)
    local G
    local STY = { "Straight rake", "Diagonal rake", "Circles only" }
    local function save() st:saveSetting("rocks", rocks); st:saveSetting("style", style); st:flush() end
    local function paint(bb, x, y, w, h)
        local sand, line = K.rgb(0xEC, 0xE0, 0xC4), K.rgb(0xC8, 0xB8, 0x98)
        K.fill(bb, x, y, w, h, sand)
        local step = 4
        local gap = 26
        -- for each sample row, draw raked line points unless inside a ripple zone
        local function nearRock(px, py)
            for _, r in ipairs(rocks) do local d = math.sqrt((px - r[1]) ^ 2 + (py - r[2]) ^ 2); if d < r[3] + 6 * gap then return r, d end end
        end
        if style ~= 3 then
            for row = 0, h, gap do
                for px = 0, w, step do
                    local py = style == 1 and row or (row + px * 0.5) % (h + gap)
                    if py <= h and not nearRock(px, py) then K.fill(bb, x + px, y + py, step, 3, line) end
                end
            end
        end
        for _, r in ipairs(rocks) do
            for k = 1, 6 do
                local rr = r[3] + k * gap
                local n = math.floor(rr * 0.6)
                for i = 0, n do
                    local a = i / n * 2 * math.pi
                    local px, py = r[1] + math.cos(a) * rr, r[2] + math.sin(a) * rr
                    -- don't draw rings inside other rocks' zones closer to them
                    local other = false
                    for _, q in ipairs(rocks) do if q ~= r and math.sqrt((px - q[1]) ^ 2 + (py - q[2]) ^ 2) < q[3] + 6 * gap and math.sqrt((px - q[1]) ^ 2 + (py - q[2]) ^ 2) - q[3] < rr - r[3] then other = true break end end
                    if not other and px >= 0 and px <= w and py >= 0 and py <= h then K.fill(bb, x + px - 1, y + py - 1, 4, 3, line) end
                end
            end
        end
        for _, r in ipairs(rocks) do
            K.circle(bb, x + r[1] + 8, y + r[2] + 10, r[3], K.rgb(0xB0, 0xA0, 0x80))
            K.circle(bb, x + r[1], y + r[2], r[3], K.rgb(0x70, 0x70, 0x78))
            K.circle(bb, x + r[1] - r[3] * 0.3, y + r[2] - r[3] * 0.3, r[3] * 0.4, K.rgb(0x90, 0x90, 0x98))
            K.circle(bb, x + r[1] + r[3] * 0.5, y + r[2] + r[3] * 0.4, r[3] * 0.25, K.rgb(0x60, 0x80, 0x50))
        end
    end
    local function tap(tx, ty)
        for i, r in ipairs(rocks) do if (tx - r[1]) ^ 2 + (ty - r[2]) ^ 2 < r[3] ^ 2 then table.remove(rocks, i); save(); G.redraw() return end end
        K.seed()
        rocks[#rocks + 1] = { tx, ty, math.random(30, 80) }
        save(); G.redraw()
    end
    G = K.game{ title = "Zen Garden", color = K.C.brown, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Rake…", callback = function() K.choose("Rake pattern", STY, function(i) style = i; save(); G.redraw(true) end) end },
          { text = "Smooth sand", callback = function() rocks = {}; save(); G.redraw(true) end } } } }
    G.set("Tap sand to place a rock; tap a rock to remove it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_zengarden", is_doc_only = false }

-- Ship, Captain & Crew: Dice game: roll for a 6 (ship), 5 (captain) and 4 (crew) in order, then score your cargo. 3 rolls
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.shipcaptain = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("shipcaptain")
    local best = st:readSetting("best", 0)
    local dice, kept, rolls, have, cargo, G, done
    local function start() dice, kept, rolls, have, cargo, done = { 1, 1, 1, 1, 1 }, {}, 0, { false, false, false }, nil, false end
    local function roll()
        if done or rolls >= 3 then return end
        rolls = rolls + 1
        for i = 1, 5 do if not kept[i] then dice[i] = math.random(6) end end
        -- claim ship (6), captain (5), crew (4) in order
        for k, want in ipairs({ 6, 5, 4 }) do
            if not have[k] and (k == 1 or have[k - 1]) then
                for i = 1, 5 do if not kept[i] and dice[i] == want then kept[i] = want; have[k] = true; break end end
            end
        end
        if have[3] then cargo = 0; for i = 1, 5 do if kept[i] ~= 6 and kept[i] ~= 5 and kept[i] ~= 4 then cargo = cargo + dice[i] end end end
        -- crew complete: keep fixed ones, re-roll the cargo dice next time unless the player stops
        if rolls == 3 then done = true end
        if done then
            local score = have[3] and cargo or 0
            if score > best then best = score; st:saveSetting("best", best); st:flush() end
        end
    end
    local function status()
        if done then G.set(have[3] and ("Cargo " .. cargo .. " points! best " .. best) or ("No full crew — 0 points · best " .. best))
        else G.set(string.format("Roll %d/3 · %s%s%s%s", rolls, have[1] and "ship ✓ " or "need ship (6) ", have[2] and "captain ✓ " or "", have[3] and "crew ✓ " or "", have[3] and ("· cargo " .. cargo) or "")) end
    end
    local function pip(bb, cx, cy, s, n, col)
        local P = { { { 0, 0 } }, { { -1, -1 }, { 1, 1 } }, { { -1, -1 }, { 0, 0 }, { 1, 1 } }, { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }, { { -1, -1 }, { 1, -1 }, { 0, 0 }, { -1, 1 }, { 1, 1 } }, { { -1, -1 }, { 1, -1 }, { -1, 0 }, { 1, 0 }, { -1, 1 }, { 1, 1 } } }
        for _, p in ipairs(P[n]) do K.circle(bb, cx + p[1] * s * 0.28, cy + p[2] * s * 0.28, s * 0.09, col) end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x10, 0x50, 0x80))
        local s = math.floor((w - 80) / 5)
        for i = 1, 5 do
            local dx, dy = x + 20 + (i - 1) * (s + 10), y + h / 2 - s / 2
            local k = kept[i]
            local col = k == 6 and K.C.yellow or (k == 5 and K.C.orange or (k == 4 and K.C.lime or K.WHITE))
            K.rrect(bb, dx, dy, s, s, col, 18)
            if rolls > 0 then pip(bb, dx + s / 2, dy + s / 2, s, dice[i], K.BLACK) end
            if k then K.drawText(bb, k == 6 and "ship" or (k == 5 and "captain" or "crew"), 22, dx, dy + s + 10, s, 30, K.WHITE, true) end
        end
    end
    start()
    G = K.game{ title = "Ship, Captain & Crew", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Roll", callback = function() roll(); status(); G.redraw() end },
          { text = "Keep cargo", callback = function() if have[3] and not done then done = true; if cargo > best then best = cargo; st:saveSetting("best", best); st:flush() end status(); G.redraw() end end },
          { text = "New game", callback = function() start(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Ship, Captain & Crew", "You get three rolls of five dice. You must first get a 6 (the ship), then a 5 (the captain), then a 4 (the crew) — in that order. They are set aside automatically.\n\nOnce you have all three, the other two dice are your cargo and score their total. You can keep the cargo or use remaining rolls to try for more. No full crew after three rolls scores 0.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_shipcaptain", is_doc_only = false }

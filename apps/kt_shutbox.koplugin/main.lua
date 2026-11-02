-- Shut the Box: Roll two dice and shut tiles that add up to the total
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.shutbox = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("shutbox")
    local best = st:readSetting("best", 45)
    local open, dice, picked, over, G
    local function reset() open = {} for i = 1, 9 do open[i] = true end dice, picked, over = nil, {}, false end
    local function sumPicked() local s = 0 for i in pairs(picked) do s = s + i end return s end
    local function canMake(total)
        local function rec(i, rem) if rem == 0 then return true end if i > 9 or rem < 0 then return false end return (open[i] and rec(i + 1, rem - i)) or rec(i + 1, rem) end
        return rec(1, total)
    end
    local function scoreLeft() local s = 0 for i = 1, 9 do if open[i] then s = s + i end end return s end
    local function status()
        if over then G.set("No move! Score " .. scoreLeft() .. " (lower is better, best " .. best .. ")")
        elseif scoreLeft() == 0 then G.set("You shut the box! Perfect game!")
        elseif dice then G.set("Roll " .. (dice[1] + (dice[2] or 0)) .. " — pick tiles: " .. sumPicked())
        else G.set("Roll the dice   (open tiles " .. scoreLeft() .. ")") end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local tw = math.floor(w / 9)
        for i = 1, 9 do
            local tx = x + (i - 1) * tw
            if open[i] then K.rbox(bb, tx + 4, y + 20, tw - 8, 260, picked[i] and K.C.yellow or K.C.wood, K.BLACK, 3, 10); K.drawText(bb, i, 70, tx, y + 20, tw, 260, K.BLACK, true)
            else K.rbox(bb, tx + 4, y + 220, tw - 8, 60, K.C.brown, K.BLACK, 2, 8) end
        end
        if dice then
            local ds = 220
            for k, v in ipairs(dice) do
                local dx = x + math.floor(w / 2) + (k == 1 and -ds - 30 or 30)
                local dy = y + 380
                K.rbox(bb, dx, dy, ds, ds, K.WHITE, K.BLACK, 4, 30)
                local pips = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
                for _, p in ipairs(pips[v]) do K.circle(bb, dx + math.floor(ds * (0.25 + ((p - 1) % 3) * 0.25)), dy + math.floor(ds * (0.25 + math.floor((p - 1) / 3) * 0.25)), 18, K.C.red) end
            end
        end
    end
    local function tap(tx, ty)
        if not dice or over or ty > 300 then return end
        local i = math.floor(tx / (G.bw / 9)) + 1
        if not open[i] then return end
        picked[i] = not picked[i] or nil
        local total = dice[1] + (dice[2] or 0)
        if sumPicked() == total then
            for k in pairs(picked) do open[k] = false end
            picked, dice = {}, nil
            if scoreLeft() == 0 then best = 0; st:saveSetting("best", 0); st:flush() end
        end
        status(); G.redraw()
    end
    reset()
    G = K.game{ title = "Shut the Box", color = K.C.felt, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lgreen, callback = function()
            if dice or over or scoreLeft() == 0 then return end
            local one = not open[7] and not open[8] and not open[9]
            dice = one and { math.random(6) } or { math.random(6), math.random(6) }
            if not canMake(dice[1] + (dice[2] or 0)) then
                over = true
                if scoreLeft() < best then best = scoreLeft(); st:saveSetting("best", best); st:flush() end
            end
            status(); G.redraw() end },
          { text = "Clear picks", callback = function() picked = {}; status(); G.redraw() end },
          { text = "New", callback = function() reset(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_shutbox", is_doc_only = false }

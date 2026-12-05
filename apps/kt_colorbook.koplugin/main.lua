-- Colouring Book: Generated stained-glass pictures to colour in, or colour-by-number
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.colorbook = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(2)
    local W, H = L.bw, L.avail - 100
    local SC = 4
    local GW, GH = math.floor(W / SC), math.floor(H / SC)
    local PAL = { K.C.red, K.C.orange, K.C.yellow, K.C.lime, K.C.green, K.C.teal, K.C.cyan, K.C.blue, K.C.purple, K.C.pink, K.C.brown, K.WHITE }
    local cur = 1
    local labels, nreg, fills, target, byNumber, centers
    local G, pad
    local function generate(kind)
        labels, fills, target, centers = {}, {}, {}, {}
        local seeds = {}
        local n = 28 + math.random(0, 20)
        if kind == "rings" then
            for i = 1, n do local a = i / n * math.pi * 2 * 3; local rr = (i / n) * math.min(GW, GH) * 0.5; seeds[i] = { GW / 2 + math.cos(a) * rr, GH / 2 + math.sin(a) * rr } end
        else
            for i = 1, n do seeds[i] = { math.random() * GW, math.random() * GH } end
        end
        nreg = #seeds
        for y = 0, GH - 1 do
            for x = 0, GW - 1 do
                local best, bd = 1, math.huge
                for i, s in ipairs(seeds) do
                    local dx, dy = s[1] - x, s[2] - y
                    local d = dx * dx + dy * dy
                    if d < bd then best, bd = i, d end
                end
                labels[y * GW + x] = best
            end
        end
        for i = 1, nreg do target[i] = math.random(1, 11); centers[i] = seeds[i] end
    end
    local function render()
        local c = pad.canvas
        for y = 0, GH - 1 do
            for x = 0, GW - 1 do
                local l = labels[y * GW + x]
                local edge = (x > 0 and labels[y * GW + x - 1] ~= l) or (y > 0 and labels[(y - 1) * GW + x] ~= l)
                K.fill(c, x * SC, y * SC, SC, SC, edge and K.BLACK or (fills[l] and PAL[fills[l]] or K.WHITE))
            end
        end
        K.border(c, 0, 0, GW * SC, GH * SC, 4, K.BLACK)
        if byNumber then
            for i = 1, nreg do
                if not fills[i] then
                    local s = centers[i]
                    K.drawText(c, tostring(target[i]), 22, math.floor(s[1] * SC) - 20, math.floor(s[2] * SC) - 15, 40, 30, K.DARK, true)
                end
            end
        end
        local pw = math.floor(W / #PAL)
        for i, col in ipairs(PAL) do
            K.fill(c, (i - 1) * pw + 3, H + 20, pw - 6, 70, col)
            K.border(c, (i - 1) * pw + 3, H + 20, pw - 6, 70, i == cur and 7 or 2, i == cur and K.BLACK or K.GRAY)
            if byNumber and i <= 11 then K.drawText(c, tostring(i), 26, (i - 1) * pw, H + 20, pw, 70, i == 3 and K.BLACK or K.WHITE, true) end
        end
    end
    local function fillRegion(l)
        local c = pad.canvas
        for y = 0, GH - 1 do for x = 0, GW - 1 do
            if labels[y * GW + x] == l then
                local edge = (x > 0 and labels[y * GW + x - 1] ~= l) or (y > 0 and labels[(y - 1) * GW + x] ~= l)
                if not edge then K.fill(c, x * SC, y * SC, SC, SC, PAL[fills[l]]) end
            end
        end end
    end
    local function done() for i = 1, nreg do if not fills[i] then return false end end return true end
    local U = K.undo(function() return { fills } end)
    pad = K.drawpad(W, H + 100, K.WHITE, {
        tap = U.wrap(function(x, y)
            if y > H + 10 then
                local i = math.floor(x / math.floor(W / #PAL)) + 1
                if PAL[i] then cur = i; render(); pad:refreshAll() end
                return
            end
            local gx, gy = math.floor(x / SC), math.floor(y / SC)
            local l = labels[gy * GW + gx]
            if not l then return end
            if byNumber and target[l] ~= cur then G.set("That area wants colour " .. target[l]); return end
            fills[l] = cur
            if byNumber then render() else fillRegion(l) end
            pad:refreshAll()
            if byNumber and done() then G.set("Picture complete!") end
        end),
    })
    local function new(kind, num)
        byNumber = num
        K.work("Drawing a new picture…", function() generate(kind) end, function() render(); G.set(num and "Colour by number: pick a colour, tap its areas" or "Pick a colour, tap an area"); G.redraw(true) end)
    end
    G = K.game{ title = "Colouring Book", color = K.C.orange, board_widget = pad, on_close = on_close, rows = {
        { { text = "New mosaic", callback = function() new("random", false) end }, { text = "New spiral", callback = function() new("rings", false) end },
          { text = "By number", callback = function() new("random", true) end } },
        { { text = "Save PNG", callback = function() pad:save("colorbook") end }, { text = "↶ Undo", callback = function() if U.pop() then render(); G.redraw(true) else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Reveal", callback = U.wrap(function() for i = 1, nreg do fills[i] = target[i] end render(); G.redraw(true) end) } } } }
    generate("random"); byNumber = false; render()
    G.set("Pick a colour, tap an area"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_colorbook", is_doc_only = false }

-- Lights Row: Turn every lamp on: tapping a lamp flips it and its neighbours in a line. Longer rows each level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lightsrows = function(on_close)
    local K = require("ktkit")
    local seed = K.seed()
    local st = K.settings("lightsrows")
    local level = st:readSetting("level", 1)
    local N, on, moves, G, won
    local function setup()
        N = math.min(12, 4 + level)
        on = {}
        for i = 1, N do on[i] = true end
        for _ = 1, N * 2 do local i = math.random(N); for d = -1, 1 do if on[i + d] ~= nil then on[i + d] = not on[i + d] end end end
        local all = true
        for i = 1, N do if not on[i] then all = false end end
        if all then on[1] = not on[1]; on[2] = not on[2] end
        moves, won = 0, false
    end
    local function solved() for i = 1, N do if not on[i] then return false end end return true end
    local function status() G.set(won and ("Level " .. level .. " lit in " .. moves .. " taps! ★ Next ▶") or ("Level " .. level .. " · " .. N .. " lamps · " .. moves .. " taps")) end
    local function paint(bb, x, y, w, h)
        local cw = math.floor((w - 40) / N)
        local r = math.min(cw * 0.42, 70)
        local cy = y + h / 2
        K.fill(bb, x + 20, cy - 4, w - 40, 8, K.DARK)
        for i = 1, N do
            local cx = x + 20 + (i - 0.5) * cw
            if on[i] then K.circle(bb, cx, cy, r * 1.35, K.C.lyellow) end
            K.circle(bb, cx, cy, r, on[i] and K.C.yellow or K.rgb(0x40, 0x40, 0x50))
            K.ring(bb, cx, cy, r, K.DARK, 3)
        end
    end
    local function tap(tx)
        if won then return end
        local cw = math.floor((G.bw - 40) / N)
        local i = math.floor((tx - 20) / cw) + 1
        if i < 1 or i > N then return end
        for d = -1, 1 do if on[i + d] ~= nil then on[i + d] = not on[i + d] end end
        moves = moves + 1
        if solved() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    seed = K.seed(); setup()
    G = K.game{ keep = { app = "lightsrows",
        get = function() if won then return nil end return { on = on, m = moves, lv = level } end,
        set = function(t) if t.lv ~= level or type(t.on) ~= "table" or #t.on ~= N then return false end on, moves, won = t.on, tonumber(t.m) or 0, false end },
        title = "Lights Row", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if won then level = level + 1 end seed = K.seed(); setup(); status(); G.redraw(true) end },
          { text = "Restart", callback = function() K.seed(seed); setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Lights Row", "Tapping a lamp switches it and the lamps on either side (on becomes off, off becomes on). Light every lamp. Each level adds a lamp.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lightsrows", is_doc_only = false }

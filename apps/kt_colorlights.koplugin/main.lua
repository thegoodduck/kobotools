-- Colour Lights: Lights Out with three colours: each tap cycles a cell and its neighbours. 25 levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.colorlights = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("colorlights")
    local level = st:readSetting("level", 1)
    local N, g, moves, G
    local COLS = { K.C.red, K.C.green, K.C.blue }
    local function press(r, c, times)
        for _, d in ipairs({ { 0, 0 }, { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
            local rr, cc = r + d[1], c + d[2]
            if rr >= 1 and rr <= N and cc >= 1 and cc <= N then g[rr][cc] = (g[rr][cc] + times) % 3 end
        end
    end
    local function setup()
        N = level < 6 and 3 or (level < 14 and 4 or 5)
        g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = 0 end end
        for _ = 1, 2 + level do press(math.random(N), math.random(N), 2) end -- reverse presses keep it solvable
        moves = 0
    end
    local function solved() for r = 1, N do for c = 1, N do if g[r][c] ~= 0 then return false end end end return true end
    local function status() G.set(solved() and ("All red! Level " .. level .. " in " .. moves .. " taps → Next") or ("Level " .. level .. "   taps " .. moves .. "   make every cell red")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            K.rbox(bb, x + ax + 8, y + ay + 8, gr.cell - 16, gr.cell - 16, COLS[g[r][c] + 1], K.BLACK, 3, 20)
        end end
    end
    local function tap(tx, ty)
        if solved() then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        press(r, c, 1)
        moves = moves + 1
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    setup()
    G = K.game{ keep = { app = "colorlights",
        get = function() if solved() then return nil end return { g = g, m = moves, lv = level } end,
        set = function(t) if t.lv ~= level or type(t.g) ~= "table" or #t.g ~= N then return false end for r = 1, N do if type(t.g[r]) ~= "table" or #t.g[r] ~= N then return false end end g, moves = t.g, tonumber(t.m) or 0 end },
        title = "Colour Lights", color = K.C.red, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Restart level", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Colour Lights", "Each tap advances the tapped cell and its four neighbours one step: red → green → blue → red. Turn the whole board red.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_colorlights", is_doc_only = false }

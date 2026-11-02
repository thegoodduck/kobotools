-- Fractal Plants: L-system fractals: ferns, trees, dragon and Koch curves in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lsystem = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local SYS = {
        { name = "Fern", axiom = "X", rules = { X = "F+[[X]-X]-F[-FX]+X", F = "FF" }, angle = 25, iter = 5, start = -80 },
        { name = "Bush", axiom = "F", rules = { F = "FF+[+F-F-F]-[-F+F+F]" }, angle = 22.5, iter = 4, start = -90 },
        { name = "Tree", axiom = "X", rules = { X = "F[+X][-X]FX", F = "FF" }, angle = 26, iter = 6, start = -90 },
        { name = "Dragon", axiom = "FX", rules = { X = "X+YF+", Y = "-FX-Y" }, angle = 90, iter = 11, start = 0 },
        { name = "Koch snowflake", axiom = "F--F--F", rules = { F = "F+F--F+F" }, angle = 60, iter = 4, start = 0 },
        { name = "Sierpinski", axiom = "F-G-G", rules = { F = "F-G+F+G-F", G = "GG" }, angle = 120, iter = 6, start = 0 },
        { name = "Hilbert", axiom = "A", rules = { A = "+BF-AFA-FB+", B = "-AF+BFB+FA-" }, angle = 90, iter = 5, start = 0 },
    }
    local cur = 1
    local G, pad
    local function expand(s)
        local str = s.axiom
        for _ = 1, s.iter do str = str:gsub(".", function(ch) return s.rules[ch] or ch end) end
        return str
    end
    local function draw()
        local s = SYS[cur]
        local str = expand(s)
        -- pass 1: bounds
        local function walk(fn)
            local x, y, a = 0, 0, s.start
            local stack, depth = {}, 0
            for ch in str:gmatch(".") do
                if ch == "F" or ch == "G" then
                    local nx, ny = x + math.cos(math.rad(a)), y + math.sin(math.rad(a))
                    fn(x, y, nx, ny, depth); x, y = nx, ny
                elseif ch == "+" then a = a + s.angle elseif ch == "-" then a = a - s.angle
                elseif ch == "[" then stack[#stack + 1] = { x, y, a }; depth = depth + 1
                elseif ch == "]" then local t = table.remove(stack); x, y, a = t[1], t[2], t[3]; depth = depth - 1 end
            end
        end
        local mnx, mny, mxx, mxy = 0, 0, 0, 0
        walk(function(_, _, x, y) mnx = math.min(mnx, x); mny = math.min(mny, y); mxx = math.max(mxx, x); mxy = math.max(mxy, y) end)
        local sc = math.min((W - 40) / math.max(1, mxx - mnx), (H - 40) / math.max(1, mxy - mny))
        local ox, oy = 20 - mnx * sc + ((W - 40) - (mxx - mnx) * sc) / 2, 20 - mny * sc + ((H - 40) - (mxy - mny) * sc) / 2
        pad:clear(K.WHITE)
        local n, total = 0, select(2, str:gsub("[FG]", ""))
        walk(function(x0, y0, x1, y1, depth)
            n = n + 1
            local col = (cur <= 3) and (depth <= 1 and K.C.brown or (depth <= 3 and K.C.green or K.C.lime)) or K.SEQ[math.floor(n / total * 6) % 6 + 1]
            K.line(pad.canvas, ox + x0 * sc, oy + y0 * sc, ox + x1 * sc, oy + y1 * sc, cur <= 3 and math.max(2, 5 - depth) or 3, col)
        end)
    end
    pad = K.drawpad(W, H, K.WHITE, {})
    local function redo() K.work("Growing " .. SYS[cur].name .. "…", draw, function() G.set(SYS[cur].name .. "  (" .. SYS[cur].iter .. " iterations)"); G.redraw(true) end) end
    G = K.game{ title = "Fractal Plants", color = K.C.green, board_widget = pad, on_close = on_close, rows = {
        { { text = "◀", callback = function() cur = (cur - 2) % #SYS + 1; redo() end }, { text = "▶", callback = function() cur = cur % #SYS + 1; redo() end },
          { text = "Detail −", callback = function() SYS[cur].iter = math.max(1, SYS[cur].iter - 1); redo() end }, { text = "Detail +", callback = function() SYS[cur].iter = math.min(SYS[cur].iter + 1, cur == 4 and 14 or 7); redo() end } },
        { { text = "Angle −", callback = function() SYS[cur].angle = SYS[cur].angle - 2; redo() end }, { text = "Angle +", callback = function() SYS[cur].angle = SYS[cur].angle + 2; redo() end },
          { text = "Save PNG", callback = function() pad:save("lsystem") end } } } }
    draw(); G.set(SYS[cur].name); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lsystem", is_doc_only = false }

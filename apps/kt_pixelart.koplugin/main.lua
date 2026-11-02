-- Pixel Art: Colour pixel-art editor: 16x16 or 32x32, palette, fill, save as PNG
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pixelart = function(on_close)
    local K = require("ktkit")
    local st = K.settings("pixelart")
    local N = st:readSetting("n", 16)
    local PAL = { K.BLACK, K.WHITE, K.C.red, K.C.orange, K.C.yellow, K.C.lime, K.C.green, K.C.teal, K.C.cyan, K.C.blue, K.C.navy, K.C.purple, K.C.pink, K.C.brown, K.GRAY, K.C.lbrown }
    local px = st:readSetting("px_" .. N) or {}
    local cur = 1
    local L = K.layout(2)
    local S = math.min(L.bw, L.avail - 90)
    local G, pad
    local function idx(r, c) return (r - 1) * N + c end
    local function cell() return math.floor(S / N) end
    local function drawCell(r, c)
        local cs = cell()
        local v = px[idx(r, c)] or 2
        K.fill(pad.canvas, (c - 1) * cs, (r - 1) * cs, cs, cs, PAL[v])
        if N <= 32 then K.border(pad.canvas, (c - 1) * cs, (r - 1) * cs, cs, cs, 1, K.LIGHT) end
    end
    local function redrawAll()
        pad:clear(K.WHITE)
        for r = 1, N do for c = 1, N do drawCell(r, c) end end
        -- palette strip
        local pw = math.floor(S / #PAL)
        for i, col in ipairs(PAL) do
            K.fill(pad.canvas, (i - 1) * pw + 3, S + 15, pw - 6, 60, col)
            K.border(pad.canvas, (i - 1) * pw + 3, S + 15, pw - 6, 60, i == cur and 6 or 2, i == cur and K.C.red or K.BLACK)
        end
    end
    local mode = "pen"
    local function save() st:saveSetting("px_" .. N, px); st:saveSetting("n", N); st:flush() end
    local function paintAt(x, y)
        if y > S + 10 then
            local i = math.floor(x / math.floor(S / #PAL)) + 1
            if PAL[i] then cur = i; redrawAll(); return { 0, S, S, 90 } end
            return
        end
        local cs = cell()
        local r, c = math.floor(y / cs) + 1, math.floor(x / cs) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        if mode == "fill" then
            local old = px[idx(r, c)] or 2
            if old == cur then return end
            local stack = { { r, c } }
            while #stack > 0 do
                local p = table.remove(stack)
                local rr, cc = p[1], p[2]
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N and (px[idx(rr, cc)] or 2) == old then
                    px[idx(rr, cc)] = cur
                    stack[#stack + 1] = { rr + 1, cc }; stack[#stack + 1] = { rr - 1, cc }; stack[#stack + 1] = { rr, cc + 1 }; stack[#stack + 1] = { rr, cc - 1 }
                end
            end
            redrawAll()
            return { 0, 0, S, S }
        end
        px[idx(r, c)] = cur
        drawCell(r, c)
        return { (c - 1) * cs, (r - 1) * cs, cs, cs }
    end
    pad = K.drawpad(S, S + 90, K.WHITE, {
        start = function(x, y) return paintAt(x, y) end,
        move = function(_, _, x, y) if mode == "pen" then return paintAt(x, y) end end,
        finish = function() save() end,
    })
    G = K.game{ title = "Pixel Art", color = K.C.pink, board_widget = pad, on_close = on_close, rows = {
        { { text = "Pen", callback = function() mode = "pen"; G.set("Pen") end }, { text = "Fill", callback = function() mode = "fill"; G.set("Fill bucket") end },
          { text = "16 / 32", callback = function() save(); N = N == 16 and 32 or 16; px = st:readSetting("px_" .. N) or {}; redrawAll(); G.redraw(true) end },
          { text = "Clear", callback = function() K.confirm("Clear the picture?", function() px = {}; save(); redrawAll(); G.redraw(true) end) end } },
        { { text = "Save PNG", callback = function()
            local up = 16
            local Blitbuffer = require("ffi/blitbuffer")
            local out = Blitbuffer.new(N * up, N * up, Blitbuffer.TYPE_BBRGB32)
            for r = 1, N do for c = 1, N do K.fill(out, (c - 1) * up, (r - 1) * up, up, up, PAL[px[idx(r, c)] or 2]) end end
            local path = K.dataDir("pixelart") .. "/pixelart-" .. os.date("%Y%m%d-%H%M%S") .. ".png"
            local ok = pcall(function() out:writePNG(path) end)
            out:free()
            K.info(ok and ("Saved " .. path) or "Save failed") end },
          { text = "Mirror ↔", callback = function() for r = 1, N do for c = 1, math.floor(N / 2) do px[idx(r, N - c + 1)] = px[idx(r, c)] end end save(); redrawAll(); G.redraw() end } } } }
    redrawAll(); G.set("Draw with your finger; tap the palette to change colour"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pixelart", is_doc_only = false }

-- Iso Blocks: Build 3-D-looking pictures by stacking colour cubes on an isometric grid
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("isoblocks")
    local blocks = st:readSetting("blocks") or {}
    local N = 10
    local col, erase = 1, false
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local G
    local CUBE = { { K.C.red, K.rgb(0xB0, 0x10, 0x10), K.rgb(0x80, 0x08, 0x08) }, { K.C.blue, K.rgb(0x18, 0x3C, 0xA0), K.rgb(0x10, 0x28, 0x70) },
        { K.C.green, K.rgb(0x18, 0x78, 0x24), K.rgb(0x10, 0x50, 0x18) }, { K.C.yellow, K.rgb(0xC8, 0xA8, 0x00), K.rgb(0x90, 0x78, 0x00) },
        { K.C.orange, K.rgb(0xC0, 0x60, 0x08), K.rgb(0x88, 0x44, 0x04) }, { K.C.purple, K.rgb(0x60, 0x20, 0x90), K.rgb(0x40, 0x14, 0x60) },
        { K.rgb(0xF0, 0xF0, 0xF0), K.rgb(0xC0, 0xC0, 0xC0), K.rgb(0x90, 0x90, 0x90) }, { K.C.brown, K.rgb(0x68, 0x3C, 0x18), K.rgb(0x48, 0x28, 0x10) } }
    local tw = math.floor(W / (N + 1))
    local th = math.floor(tw / 2)
    local ox, oy = W / 2, H - th * (N + 1) - 40
    local function key(gx, gy) return gx * 100 + gy end
    local function save() st:saveSetting("blocks", blocks); st:flush() end
    -- a damaged picture file is repaired in place: every readable cube is kept, damaged ones and stacks are left out
    do
        if type(blocks) ~= "table" then blocks = {} end
        local good = {}
        for k, stack in pairs(blocks) do
            if type(k) == "number" and k % 1 == 0 and k >= 0 and math.floor(k / 100) < N and k % 100 < N and type(stack) == "table" then
                local s2 = {}
                for z = 1, math.min(table.maxn(stack), 64) do local c = stack[z] if type(c) == "number" and CUBE[c] and #s2 < 8 then s2[#s2 + 1] = c end end
                if #s2 > 0 then good[k] = s2 end
            end
        end
        blocks = good
    end
    local function iso(gx, gy, z) return ox + (gx - gy) * tw / 2, oy + (gx + gy) * th / 2 - z * th end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.lblue)
        for gx = 0, N - 1 do for gy = 0, N - 1 do
            local px, py = iso(gx, gy, 0)
            K.poly(bb, { x + px, y + py, x + px + tw / 2, y + py + th / 2, x + px, y + py + th, x + px - tw / 2, y + py + th / 2 }, (gx + gy) % 2 == 0 and K.C.lgreen or K.rgb(0xA8, 0xE0, 0xA0))
        end end
        -- draw back to front
        for s = 0, 2 * N do for gx = 0, N - 1 do
            local gy = s - gx
            if gy >= 0 and gy < N then
                local stack = blocks[key(gx, gy)]
                for z, c in ipairs(stack or {}) do
                    local px, py = iso(gx, gy, z)
                    local cc = CUBE[c]
                    K.poly(bb, { x + px, y + py, x + px + tw / 2, y + py + th / 2, x + px, y + py + th, x + px - tw / 2, y + py + th / 2 }, cc[1])
                    K.poly(bb, { x + px - tw / 2, y + py + th / 2, x + px, y + py + th, x + px, y + py + 2 * th, x + px - tw / 2, y + py + 1.5 * th }, cc[2])
                    K.poly(bb, { x + px + tw / 2, y + py + th / 2, x + px, y + py + th, x + px, y + py + 2 * th, x + px + tw / 2, y + py + 1.5 * th }, cc[3])
                end
            end
        end end
        for i, cc in ipairs(CUBE) do K.fill(bb, x + 10 + (i - 1) * 70, y + 10, 60, 50, cc[1]); if i == col and not erase then K.border(bb, x + 10 + (i - 1) * 70, y + 10, 60, 50, 5, K.BLACK) end end
    end
    local function tap(tx, ty)
        if ty < 70 then local i = math.floor((tx - 10) / 70) + 1; if CUBE[i] then col = i; erase = false; G.set("Colour " .. i); G.redraw() end return end
        -- inverse iso on the ground plane
        local dx, dy = tx - ox, ty - oy - th / 2
        local gx = math.floor((dx / (tw / 2) + dy / (th / 2)) / 2)
        local gy = math.floor((dy / (th / 2) - dx / (tw / 2)) / 2)
        if gx < 0 or gx >= N or gy < 0 or gy >= N then return end
        local k = key(gx, gy)
        blocks[k] = blocks[k] or {}
        if erase then table.remove(blocks[k]) elseif #blocks[k] < 8 then table.insert(blocks[k], col) end
        if #blocks[k] == 0 then blocks[k] = nil end
        save(); G.redraw()
    end
    G = K.game{ title = "Iso Blocks", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Build", callback = function() erase = false; G.set("Tap the floor to stack cubes") end }, { text = "Remove", callback = function() erase = true; G.set("Tap a stack to remove its top cube") end },
          { text = "Clear", callback = function() K.confirm("Clear everything?", function() blocks = {}; save(); G.redraw(true) end) end } },
        { { text = "Random city", callback = function() blocks = {} for gx = 0, N - 1 do for gy = 0, N - 1 do if math.random() < 0.3 then local s = {} for _ = 1, math.random(1, 5) do s[#s + 1] = math.random(#CUBE) end blocks[key(gx, gy)] = s end end end save(); G.redraw(true) end } } } }
    G.set("Tap the floor to stack cubes (taps go to the ground square)"); G.show()
end

-- Jigsaw Swap: Restore a scrambled colour picture by swapping tiles; 3x3 up to 8x8
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.jigsaw = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("jigsaw")
    local level = st:readSetting("level", 1)
    local L = K.layout(1)
    local S = math.min(L.bw, L.avail)
    local Blitbuffer = require("ffi/blitbuffer")
    local pic, N, perm, sel, moves, G, pstyle
    local function picture(want)
        if pic then pic:free() end
        pic = Blitbuffer.new(S, S, Blitbuffer.TYPE_BBRGB32)
        pic:paintRectRGB32(0, 0, S, S, K.WHITE:getColorRGB32())
        local style = want or math.random(3)
        pstyle = style
        local cx, cy = S / 2, S / 2
        if style == 1 then
            for ring = 8, 1, -1 do K.circle(pic, cx, cy, S * 0.07 * ring, K.SEQ[ring]) end
            for k = 0, 11 do local a = k * math.pi / 6; K.poly(pic, { cx, cy, cx + S * 0.6 * math.cos(a), cy + S * 0.6 * math.sin(a), cx + S * 0.6 * math.cos(a + 0.2), cy + S * 0.6 * math.sin(a + 0.2) }, K.LSEQ[k % #K.LSEQ + 1]) end
        elseif style == 2 then
            K.fill(pic, 0, 0, S, S * 0.6, K.C.sky)
            K.circle(pic, S * 0.75, S * 0.2, S * 0.1, K.C.yellow)
            K.poly(pic, { 0, S * 0.6, S * 0.3, S * 0.25, S * 0.55, S * 0.6 }, K.C.brown)
            K.poly(pic, { S * 0.35, S * 0.6, S * 0.7, S * 0.3, S, S * 0.6 }, K.rgb(0x70, 0x50, 0x40))
            K.fill(pic, 0, S * 0.6, S, S * 0.4, K.C.green)
            for i = 0, 6 do K.circle(pic, S * (0.1 + i * 0.13), S * 0.75, S * 0.05, K.C.red) end
            K.fill(pic, 0, S * 0.85, S, S * 0.15, K.C.blue)
        else
            local n = 6
            for r = 0, n - 1 do for c = 0, n - 1 do
                K.fill(pic, c * S / n, r * S / n, S / n + 1, S / n + 1, K.SEQ[(r * 2 + c) % #K.SEQ + 1])
                K.circle(pic, (c + 0.5) * S / n, (r + 0.5) * S / n, S / n * 0.3, K.LSEQ[(r + c * 3) % #K.LSEQ + 1])
            end end
        end
    end
    local function setup()
        N = math.min(8, 2 + level)
        picture()
        perm = {}
        for i = 1, N * N do perm[i] = i end
        repeat K.shuffle(perm) local same = true for i = 1, N * N do if perm[i] ~= i then same = false end end until not same
        sel, moves = nil, 0
    end
    local function solved() for i = 1, N * N do if perm[i] ~= i then return false end end return true end
    local function status() G.set(solved() and ("Level " .. level .. " done in " .. moves .. " swaps! → Next") or ("Level " .. level .. " (" .. N .. "×" .. N .. ")  swaps " .. moves)) end
    local function paint(bb, x, y, w, h)
        local cs = math.floor(S / N)
        for i = 1, N * N do
            local p = perm[i]
            local dx, dy = ((i - 1) % N) * cs, math.floor((i - 1) / N) * cs
            local sx, sy = ((p - 1) % N) * cs, math.floor((p - 1) / N) * cs
            bb:blitFrom(pic, x + dx, y + dy, sx, sy, cs, cs)
            if not solved() then K.border(bb, x + dx, y + dy, cs, cs, 1, K.WHITE) end
            if sel == i then K.border(bb, x + dx, y + dy, cs, cs, 8, K.C.red) end
        end
    end
    local function tap(tx, ty)
        if solved() then return end
        local cs = math.floor(S / N)
        local i = math.floor(ty / cs) * N + math.floor(tx / cs) + 1
        if i < 1 or i > N * N then return end
        if not sel then sel = i
        elseif sel == i then sel = nil
        else
            perm[sel], perm[i] = perm[i], perm[sel]
            sel = nil; moves = moves + 1
            if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        end
        status(); G.redraw(solved())
    end
    setup()
    G = K.game{ keep = { app = "jigsaw",
        get = function() if solved() then return nil end return { p = perm, m = moves, lv = level, ps = pstyle } end,
        set = function(t) if t.lv ~= level or type(t.p) ~= "table" or #t.p ~= N * N or not (t.ps == 1 or t.ps == 2 or t.ps == 3) then return false end picture(t.ps); perm, moves, sel = t.p, tonumber(t.m) or 0, nil end },
        title = "Jigsaw Swap", color = K.C.orange, square = true, paint = paint, tap = tap, on_close = on_close, on_exit = function() if pic then pic:free(); pic = nil end end, rows = {
        { { text = "Next ▶", callback = function() if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Peek", callback = function() local save = perm; perm = {} for i = 1, N * N do perm[i] = i end G.redraw(); require("ui/uimanager"):scheduleIn(2, function() perm = save; G.redraw() end) end },
          { text = "Level 1", callback = function() level = 1; st:saveSetting("level", 1); st:flush(); setup(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_jigsaw", is_doc_only = false }

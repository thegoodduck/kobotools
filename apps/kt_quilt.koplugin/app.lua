-- Quilt Designer: Design a patchwork quilt: tap squares to cycle block patterns and fabric colours
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("quilt")
    local N = 6
    local q = st:readSetting("q") or {}
    local pal = { K.C.red, K.C.navy, K.C.lyellow, K.C.teal, K.C.orange, K.C.lpink, K.C.green, K.C.lbrown }
    -- a damaged quilt file is repaired in place: every readable square and colour is kept, damaged ones take the starting design
    if type(q) ~= "table" then q = {} end
    for k, b in pairs(q) do
        if type(b) ~= "table" then q[k] = nil
        else
            local r, c = math.floor((tonumber(k) or 0) / 10), (tonumber(k) or 0) % 10
            if type(b.p) ~= "number" or b.p % 1 ~= 0 or b.p < 1 or b.p > 7 then b.p = (r + c) % 5 + 1 end
            if not pal[b.a] then b.a = (r % 4) + 1 end
            if not pal[b.b] then b.b = 3 end
        end
    end
    local tool = "pattern"
    local G
    local function cell(r, c) local k = r * 10 + c; q[k] = q[k] or { p = (r + c) % 5 + 1, a = (r % 4) + 1, b = 3 }; return q[k] end
    local function block(bb, x, y, s, b)
        local A, B = pal[b.a], pal[b.b]
        K.fill(bb, x, y, s, s, B)
        if b.p == 1 then K.poly(bb, { x, y, x + s, y, x, y + s }, A)
        elseif b.p == 2 then K.fill(bb, x + s / 4, y + s / 4, s / 2, s / 2, A)
        elseif b.p == 3 then K.poly(bb, { x + s / 2, y, x + s, y + s / 2, x + s / 2, y + s, x, y + s / 2 }, A)
        elseif b.p == 4 then for i = 0, 3 do if i % 2 == 0 then K.fill(bb, x, y + i * s / 4, s, s / 4, A) end end
        elseif b.p == 5 then K.fill(bb, x, y, s / 2, s / 2, A); K.fill(bb, x + s / 2, y + s / 2, s / 2, s / 2, A)
        elseif b.p == 6 then K.circle(bb, x + s / 2, y + s / 2, s * 0.38, A)
        else K.poly(bb, { x, y, x + s / 2, y + s / 2, x, y + s }, A); K.poly(bb, { x + s, y, x + s / 2, y + s / 2, x + s, y + s }, A) end
        K.border(bb, x, y, s, s, 1, K.GRAY)
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        K.fill(bb, x + gr.ox - 12, y + gr.oy - 12, gr.cell * N + 24, gr.cell * N + 24, K.C.brown)
        for r = 1, N do for c = 1, N do local ax, ay = gr.xy(r, c); block(bb, x + ax, y + ay, gr.cell, cell(r, c)) end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local b = cell(r, c)
        if tool == "pattern" then b.p = b.p % 7 + 1 elseif tool == "colour A" then b.a = b.a % #pal + 1 else b.b = b.b % #pal + 1 end
        st:saveSetting("q", q); st:flush(); G.redraw()
    end
    local function setTool(t) tool = t; G.set("Tap squares to change " .. t) end
    G = K.game{ title = "Quilt Designer", color = K.C.brown, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Pattern", callback = function() setTool("pattern") end }, { text = "Colour A", callback = function() setTool("colour A") end }, { text = "Colour B", callback = function() setTool("colour B") end },
          { text = "Copy all", callback = function() local b = cell(1, 1); for r = 1, N do for c = 1, N do q[r * 10 + c] = { p = b.p, a = b.a, b = b.b } end end st:saveSetting("q", q); st:flush(); G.redraw(true) end },
          { text = "Random", callback = function() for r = 1, N do for c = 1, N do q[r * 10 + c] = { p = math.random(7), a = math.random(#pal), b = math.random(#pal) } end end st:saveSetting("q", q); st:flush(); G.redraw(true) end } } } }
    setTool("pattern"); G.show()
end

-- Function Grapher: Plot up to four functions of x in colour; zoom, pan and trace values
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("grapher")
    local fns = st:readSetting("fns") or { "sin(x)", "x^2/4 - 1", "", "" }
    local view = st:readSetting("view") or { -6, 6, -4, 4 }
    -- damaged settings: keep every readable function, a damaged one reads as empty; a bad view goes back to the default
    if type(fns) ~= "table" then fns = {} end
    for i = 1, 4 do if type(fns[i]) ~= "string" then fns[i] = "" end end
    local function okv(v) return type(v) == "number" and v == v and v > -1e12 and v < 1e12 end
    if type(view) ~= "table" or not (okv(view[1]) and okv(view[2]) and okv(view[3]) and okv(view[4]))
        or view[1] >= view[2] or view[3] >= view[4] then view = { -6, 6, -4, 4 } end
    local COLS = { K.C.red, K.C.blue, K.C.green, K.C.purple }
    local compiled, traceX = {}, nil
    local G
    local ENV = {}
    for k, v in pairs(math) do ENV[k] = v end
    ENV.pi, ENV.e, ENV.ln, ENV.log10 = math.pi, math.exp(1), math.log, function(v) return math.log(v) / math.log(10) end
    ENV.sec = function(v) return 1 / math.cos(v) end
    ENV.cot = function(v) return 1 / math.tan(v) end
    local function compile()
        compiled = {}
        for i, src in ipairs(fns) do
            if src ~= "" and not src:find("function") and not src:find("while") and not src:find("repeat") and not src:find("for") then
                local f = loadstring("local x = ...; return " .. src)
                if f then
                    local env = setmetatable({}, { __index = ENV })
                    setfenv(f, env)
                    compiled[i] = function(x) local ok, v = pcall(f, x); if ok and type(v) == "number" and v == v and v > -1e12 and v < 1e12 then return v end end
                end
            end
        end
    end
    local function save() st:saveSetting("fns", fns); st:saveSetting("view", view); st:flush() end
    local function tick(span)
        local raw = span / 8
        local p = 10 ^ math.floor(math.log10(raw))
        for _, m in ipairs({ 1, 2, 5, 10 }) do if p * m >= raw then return p * m end end
        return p * 10
    end
    local function paint(bb, x, y, w, h)
        local x0, x1, y0, y1 = view[1], view[2], view[3], view[4]
        local function sx(v) return x + (v - x0) / (x1 - x0) * w end
        local function sy(v) return y + h - (v - y0) / (y1 - y0) * h end
        K.fill(bb, x, y, w, h, K.WHITE)
        local tx, ty = tick(x1 - x0), tick(y1 - y0)
        for v = math.ceil(x0 / tx) * tx, x1, tx do
            local px = sx(v)
            K.fill(bb, px, y, 1, h, K.rgb(0xDD, 0xDD, 0xEE))
            if math.abs(v) > tx / 2 then K.drawTextL(bb, K.fmt(v, 3), 18, px + 3, math.min(math.max(sy(0) + 4, y + 2), y + h - 24), K.DARK) end
        end
        for v = math.ceil(y0 / ty) * ty, y1, ty do
            local py = sy(v)
            K.fill(bb, x, py, w, 1, K.rgb(0xDD, 0xDD, 0xEE))
            if math.abs(v) > ty / 2 then K.drawTextL(bb, K.fmt(v, 3), 18, math.min(math.max(sx(0) + 4, x + 2), x + w - 60), py - 20, K.DARK) end
        end
        if x0 < 0 and x1 > 0 then K.fill(bb, sx(0) - 1, y, 3, h, K.BLACK) end
        if y0 < 0 and y1 > 0 then K.fill(bb, x, sy(0) - 1, w, 3, K.BLACK) end
        for i = 1, 4 do
            local f = compiled[i]
            if f then
                local px, py
                for p = 0, w, 2 do
                    local xv = x0 + p / w * (x1 - x0)
                    local yv = f(xv)
                    local qy = yv and sy(yv)
                    if qy and py and math.abs(qy - py) < h and not (qy < y and py < y) and not (qy > y + h and py > y + h) then
                        K.line(bb, x + p - 2, math.max(y, math.min(y + h, py)), x + p, math.max(y, math.min(y + h, qy)), 4, COLS[i])
                    end
                    px, py = p, qy
                end
            end
        end
        -- legend
        local ly = y + 8
        for i = 1, 4 do if fns[i] ~= "" then
            K.rrect(bb, x + 10, ly, w * 0.6, 34, K.rgb(0xFF, 0xFF, 0xFF), 6)
            K.fill(bb, x + 16, ly + 14, 30, 6, COLS[i])
            K.drawTextL(bb, "y = " .. fns[i] .. (compiled[i] and "" or "  (error)"), 22, x + 54, ly + 2, compiled[i] and K.BLACK or K.C.red, true)
            ly = ly + 36
        end end
        if traceX then
            local px = sx(traceX)
            K.fill(bb, px - 1, y, 3, h, K.C.orange)
            local parts = { "x = " .. K.fmt(traceX, 3) }
            for i = 1, 4 do local f = compiled[i]; if f then
                local yv = f(traceX)
                if yv then K.circle(bb, px, sy(yv), 9, COLS[i]); parts[#parts + 1] = "y" .. i .. " = " .. K.fmt(yv, 3) end
            end end
            local s = table.concat(parts, "   ")
            K.rrect(bb, x + 10, y + h - 50, w - 20, 42, K.C.lyellow, 8)
            K.drawText(bb, s, 22, x + 10, y + h - 50, w - 20, 42, K.BLACK, true)
        end
        K.border(bb, x, y, w, h, 2, K.BLACK)
    end
    local function zoom(f)
        local cx, cy = (view[1] + view[2]) / 2, (view[3] + view[4]) / 2
        local hw, hh = (view[2] - view[1]) / 2 * f, (view[4] - view[3]) / 2 * f
        view = { cx - hw, cx + hw, cy - hh, cy + hh }; save(); G.redraw()
    end
    local function pan(dx, dy)
        local w, h = view[2] - view[1], view[4] - view[3]
        view = { view[1] + dx * w * 0.25, view[2] + dx * w * 0.25, view[3] + dy * h * 0.25, view[4] + dy * h * 0.25 }; save(); G.redraw()
    end
    local function editFns()
        local items = {}
        for i = 1, 4 do items[i] = "y" .. i .. " = " .. (fns[i] ~= "" and fns[i] or "(empty)") end
        K.choose("Edit which function?", items, function(i)
            K.input("y" .. i .. " = (use x, sin cos tan sqrt abs exp ln log10 pi e ^)", "e.g. 2*x + 1", function(t) fns[i] = t; compile(); save(); G.redraw() end, fns[i])
        end)
    end
    compile()
    G = K.game{ title = "Function Grapher", color = K.C.indigo or K.C.navy, paint = paint, on_close = on_close,
        tap = function(tx) traceX = view[1] + tx / G.bw * (view[2] - view[1]); G.redraw() end, rows = {
        { { text = "Functions…", callback = editFns }, { text = "Zoom +", callback = function() zoom(0.5) end }, { text = "Zoom −", callback = function() zoom(2) end },
          { text = "Reset", callback = function() view = { -6, 6, -4, 4 }; traceX = nil; save(); G.redraw() end } },
        { { text = "◀", callback = function() pan(-1, 0) end }, { text = "▲", callback = function() pan(0, 1) end }, { text = "▼", callback = function() pan(0, -1) end }, { text = "▶", callback = function() pan(1, 0) end } } } }
    G.set("Tap the graph to trace values"); G.show()
end

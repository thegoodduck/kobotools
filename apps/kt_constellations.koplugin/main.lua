-- Constellations: Invent your own star patterns: connect stars on a night sky, name them, build a sky atlas
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.constellations = function(on_close)
    local K = require("ktkit")
    local st = K.settings("constellations")
    local seed = st:readSetting("seed") or os.time()
    local figs = st:readSetting("figs") or {}
    local stars, cur, last
    local G
    local COLS = { K.C.yellow, K.C.cyan, K.C.pink, K.C.lime, K.C.orange, K.rgb(0xB0, 0x90, 0xFF), K.C.lblue }
    local function makeSky(w, h)
        math.randomseed(seed)
        stars = {}
        for i = 1, 140 do stars[i] = { math.random(10, w - 10), math.random(10, h - 10), math.random() } end
        K.seed()
    end
    local function save() st:saveSetting("seed", seed); st:saveSetting("figs", figs); st:flush() end
    local function paint(bb, x, y, w, h)
        if not stars then makeSky(w, h) end
        K.fill(bb, x, y, w, h, K.rgb(0x0A, 0x10, 0x28))
        for i = 1, 400 do K.fill(bb, x + (i * 7919) % w, y + (i * 6271) % h, 2, 2, K.rgb(0x50, 0x58, 0x80)) end
        for fi, f in ipairs(figs) do
            local c = COLS[(fi - 1) % #COLS + 1]
            for _, seg in ipairs(f.lines) do
                local a, b = stars[seg[1]], stars[seg[2]]
                if a and b then K.line(bb, x + a[1], y + a[2], x + b[1], y + b[2], f == cur and 4 or 3, c) end
            end
            if f.name and #f.lines > 0 then
                local sx, sy, n = 0, 0, 0
                for _, seg in ipairs(f.lines) do local a = stars[seg[1]]; sx = sx + a[1]; sy = sy + a[2]; n = n + 1 end
                K.drawText(bb, f.name, 24, x + sx / n - 150, y + sy / n + 16, 300, 30, c, true)
            end
        end
        for i, s in ipairs(stars) do
            local r = 3 + math.floor(s[3] * 7)
            K.circle(bb, x + s[1], y + s[2], r, s[3] > 0.85 and K.rgb(0xFF, 0xF0, 0xC0) or K.WHITE)
            if last == i then K.ring(bb, x + s[1], y + s[2], r + 10, K.C.yellow, 3) end
        end
    end
    local function nearest(tx, ty)
        local best, bd = nil, 60 * 60
        for i, s in ipairs(stars) do local d = (s[1] - tx) ^ 2 + (s[2] - ty) ^ 2; if d < bd then bd, best = d, i end end
        return best
    end
    local function tap(tx, ty)
        local i = nearest(tx, ty)
        if not i then return end
        if not cur then cur = { name = nil, lines = {} }; figs[#figs + 1] = cur end
        if last and last ~= i then cur.lines[#cur.lines + 1] = { last, i } end
        last = i
        save(); G.redraw()
    end
    local function finish()
        if cur and #cur.lines > 0 then
            K.input("Name this constellation", "e.g. The Teapot", function(t) cur.name = t ~= "" and t or ("Figure " .. #figs); cur = nil; last = nil; save(); G.set(#figs .. " constellations"); G.redraw() end)
        else cur, last = nil, nil; G.redraw() end
    end
    G = K.game{ title = "Constellations", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Lift pen", callback = function() last = nil; G.set("Pen lifted — tap a star to start a new branch"); G.redraw() end },
          { text = "Finish & name", callback = finish },
          { text = "Undo", callback = function() if cur and #cur.lines > 0 then local seg = table.remove(cur.lines); last = seg[1] elseif #figs > 0 then table.remove(figs); cur, last = nil, nil end save(); G.redraw() end },
          { text = "Sky…", callback = function() K.choose("Sky", { "List my constellations", "New sky (clears all)" }, function(i)
              if i == 1 then local t = {} for k, f in ipairs(figs) do t[k] = (f.name or "(unnamed)") .. " — " .. #f.lines .. " lines" end K.viewer("My sky atlas", #t > 0 and table.concat(t, "\n") or "No constellations yet.")
              else K.confirm("Start a new sky? Your constellations will be cleared.", function() seed = os.time(); figs = {}; cur, last, stars = nil, nil, nil; save(); G.redraw(true) end, "New sky") end
          end) end } } } }
    G.set("Tap stars one after another to connect them"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_constellations", is_doc_only = false }

-- Light: screen brightness (frontlight) and warmth (ComfortLight PRO), big tap-to-set bars.
-- Uses KOReader's PowerD, so the level is saved like KOReader saves it: on exit it goes to KOReader's
-- settings and, with KOReader's default KOBO_SYNC_BRIGHTNESS_WITH_NICKEL, to Kobo's own config, which
-- every app (and Nickel) reads at start. Changes apply instantly; the app only redraws its bars.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.light = function(on_close)
    local K = require("ktkit")
    local Device = require("device")
    local UIManager = require("ui/uimanager")
    local powerd = Device:getPowerDevice()
    local G

    local has_fl = Device:hasFrontlight() and powerd ~= nil
    local has_nl = has_fl and Device:hasNaturalLight()
    local fl_min, fl_max = has_fl and powerd.fl_min or 0, has_fl and powerd.fl_max or 100

    local PRESETS = { 1, 10, 25, 50, 75, 100 }
    local WARM_PRESETS = { 0, 25, 50, 75, 100 } -- KOReader warmth scale 0..100

    -- remembered across "Off" so "On" brings the same level back
    local function level() return has_fl and powerd:frontlightIntensity() or 0 end
    local function isOn() return has_fl and powerd:isFrontlightOn() end
    local function warmth() return has_nl and powerd:frontlightWarmth() or 0 end

    local function setLevel(v)
        if not has_fl then return end
        v = math.max(fl_min, math.min(fl_max, math.floor(v + 0.5)))
        if v <= fl_min then
            if powerd:isFrontlightOn() then powerd:turnOffFrontlight() end
        else
            if not powerd:isFrontlightOn() then powerd:turnOnFrontlight() end
            powerd:setIntensity(v)
        end
        powerd:updateResumeFrontlightState()
    end
    local function setWarm(v)
        if not has_nl then return end
        powerd:setWarmth(math.max(0, math.min(100, math.floor(v + 0.5))))
    end

    -- geometry of the board, computed in paint and reused by tap
    local geo = {}

    local function bar(bb, x, y, w, h, frac, c_fill, c_bg)
        K.rrect(bb, x, y, w, h, c_bg, math.floor(h / 2))
        local fw = math.floor(w * math.max(0, math.min(1, frac)))
        if fw > 0 then K.rrect(bb, x, y, math.max(fw, h), h, c_fill, math.floor(h / 2)) end
        K.rrect(bb, x + math.max(0, fw - math.floor(h * 0.6)), y - math.floor(h * 0.15),
            math.floor(h * 1.2), math.floor(h * 1.3), K.WHITE, math.floor(h * 0.6))
        K.rrect(bb, x + math.max(0, fw - math.floor(h * 0.6)) + 6, y - math.floor(h * 0.15) + 6,
            math.floor(h * 1.2) - 12, math.floor(h * 1.3) - 12, c_fill, math.floor(h * 0.6) - 6)
    end

    local function chips(bb, x, y, w, h, values, cur, fmt, color, key)
        local n = #values
        local gap = 14
        local cw = math.floor((w - (n - 1) * gap) / n)
        geo[key] = { y = y, h = h, x = x, cw = cw, gap = gap, values = values }
        for i, v in ipairs(values) do
            local cx = x + (i - 1) * (cw + gap)
            local sel = cur == v
            K.rrect(bb, cx, y, cw, h, sel and color or K.rgb(0xEE, 0xEE, 0xEE), 14)
            K.drawText(bb, fmt(v), 30, cx, y, cw, h, sel and K.WHITE or K.DARK, true)
        end
    end

    local function paint(bb, x, y, w, h)
        geo.ox, geo.oy = x, y -- taps arrive board-local; geo is in screen coordinates
        K.fill(bb, x, y, w, h, K.WHITE)
        if not has_fl then
            K.drawText(bb, "This device has no front light.", 36, x, y, w, h, K.DARK, true)
            return
        end
        local pad = 50
        local bx, bw = x + pad, w - 2 * pad
        local bh = 70
        local yy = y + 30
        -- brightness
        local on = isOn()
        local lv = level()
        K.drawTextL(bb, "☀ Brightness", 40, bx, yy, K.DARK, true)
        local t = on and (lv .. "%") or "Off"
        K.drawTextL(bb, t, 44, bx + bw - K.textWidth(t, 44, true), yy - 4, on and K.C.orange or K.GRAY, true)
        yy = yy + 90
        bar(bb, bx, yy, bw, bh, on and (lv - fl_min) / (fl_max - fl_min) or 0, K.C.orange, K.rgb(0xE6, 0xE6, 0xE6))
        geo.fl = { x = bx, y = yy - 40, w = bw, h = bh + 80 }
        yy = yy + bh + 50
        chips(bb, bx, yy, bw, 80, PRESETS, on and lv or -1, function(v) return v .. "%" end, K.C.orange, "flp")
        yy = yy + 80 + 70
        -- warmth
        if has_nl then
            local wm = warmth()
            K.drawTextL(bb, "♨ Warmth", 40, bx, yy, K.DARK, true)
            local t = wm .. "%"
            K.drawTextL(bb, t, 44, bx + bw - K.textWidth(t, 44, true), yy - 4, K.C.red, true)
            yy = yy + 90
            -- cool (blue-white) -> warm (amber)
            bar(bb, bx, yy, bw, bh, wm / 100, K.C.red, K.rgb(0xD6, 0xE8, 0xFF))
            geo.nl = { x = bx, y = yy - 40, w = bw, h = bh + 80 }
            yy = yy + bh + 50
            chips(bb, bx, yy, bw, 80, WARM_PRESETS, wm, function(v)
                return ({ [0] = "Cool", [25] = "25%", [50] = "50%", [75] = "75%", [100] = "Warm" })[v] end, K.C.red, "nlp")
            yy = yy + 80 + 60
        else
            geo.nl, geo.nlp = nil, nil
        end
        K.drawText(bb, "Tap anywhere on a bar to set it. Your level is kept for every app.", 26, x, yy, w, 40, K.GRAY)
    end

    local function hitChip(g, tx, ty)
        if not g or ty < g.y or ty > g.y + g.h then return nil end
        local i = math.floor((tx - g.x) / (g.cw + g.gap)) + 1
        if i >= 1 and i <= #g.values then return g.values[i] end
    end
    local function inBar(g, tx, ty) return g and tx >= g.x - 40 and tx <= g.x + g.w + 40 and ty >= g.y and ty <= g.y + g.h end
    local function frac(g, tx) return math.max(0, math.min(1, (tx - g.x) / g.w)) end

    local function status()
        if not has_fl then G.set("No front light on this device"); return end
        G.set(isOn() and string.format("Light on · %d%%%s", level(), has_nl and (" · warmth " .. warmth() .. "%") or "")
            or "Light off")
    end
    local function changed() status(); G.redraw() end

    local function tap(tx, ty)
        if not has_fl then return end
        tx, ty = tx + (geo.ox or 0), ty + (geo.oy or 0)
        if inBar(geo.fl, tx, ty) then
            setLevel(fl_min + frac(geo.fl, tx) * (fl_max - fl_min))
        elseif inBar(geo.nl, tx, ty) then
            setWarm(frac(geo.nl, tx) * 100)
        else
            local v = hitChip(geo.flp, tx, ty)
            if v then setLevel(v)
            else
                v = hitChip(geo.nlp, tx, ty)
                if v then setWarm(v) else return end
            end
        end
        changed()
    end

    local function step(d)
        if not has_fl then return end
        local cur = isOn() and level() or fl_min
        local s = cur < 10 and 1 or 5 -- fine steps at the dim end, where they matter
        if d < 0 and cur <= 10 then s = 1 end
        setLevel(cur + d * s)
        changed()
    end
    local function warmStep(d) setWarm(warmth() + d * 10); changed() end

    local rows = {
        { { text = "☀ −", callback = function() step(-1) end },
          { text = "☀ +", callback = function() step(1) end },
          { text = "On / Off", callback = function()
              if has_fl then powerd:toggleFrontlight(); powerd:updateResumeFrontlightState(); changed() end end } },
    }
    if has_nl then
        rows[2] = {
            { text = "Cooler", callback = function() warmStep(-1) end },
            { text = "Warmer", callback = function() warmStep(1) end },
            { text = "Exit", callback = function() G.exit() end } }
    else
        rows[1][4] = { text = "Exit", callback = function() G.exit() end }
    end

    G = K.game{ title = "Light", color = K.C.orange, paint = paint, tap = tap, rows = rows,
        on_close = function()
            -- write the level now (KOReader also does it on exit) so a crash later can't lose it
            pcall(function() Device:saveSettings(); G_reader_settings:flush() end)
            on_close()
        end }
    status()
    G.show()
end

local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_light", is_doc_only = false }

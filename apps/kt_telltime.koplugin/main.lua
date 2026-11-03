-- Tell the Time: Read the analogue clock and pick the right time. Levels: hours, half hours, quarters, 5 minutes, minutes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.telltime = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("telltime")
    local level = st:readSetting("level", 1)
    local hh, mm, opts, score, total, G, feedback
    local LV = { "o'clock", "half past", "quarters", "5 minutes", "any minute" }
    local function fmt(hr, mi) return string.format("%d:%02d", hr, mi) end
    local function rndTime()
        local hr = math.random(1, 12)
        local mi = 0
        local L = math.min(level, 5)
        if L == 2 then mi = math.random(0, 1) * 30 elseif L == 3 then mi = math.random(0, 3) * 15 elseif L == 4 then mi = math.random(0, 11) * 5 elseif L == 5 then mi = math.random(0, 59) end
        return hr, mi
    end
    local function newQ()
        hh, mm = rndTime()
        local set = { [fmt(hh, mm)] = true }
        opts = { fmt(hh, mm) }
        -- tempting wrong answers: swapped hands, off by an hour, off by some minutes
        local m5 = math.floor(mm / 5)
        local cand = { fmt(m5 == 0 and 12 or m5, (hh % 12) * 5 % 60) }
        for _ = 1, 20 do
            local a, b = rndTime()
            if math.random() < 0.5 then a = (hh % 12) + 1; b = mm end
            cand[#cand + 1] = fmt(a, b)
        end
        for _, c in ipairs(cand) do if #opts < 4 and not set[c] then set[c] = true; opts[#opts + 1] = c end end
        K.shuffle(opts)
    end
    local function paint(bb, x, y, w, h)
        local cx, cy = x + w / 2, y + h * 0.36
        local R = math.min(w, h) * 0.32
        K.circle(bb, cx, cy, R + 14, K.C.blue)
        K.circle(bb, cx, cy, R, K.WHITE)
        for i = 1, 60 do
            local a = math.rad(i * 6)
            local big = i % 5 == 0
            local r1 = big and R * 0.88 or R * 0.94
            K.line(bb, cx + math.sin(a) * r1, cy - math.cos(a) * r1, cx + math.sin(a) * R * 0.98, cy - math.cos(a) * R * 0.98, big and 5 or 2, K.DARK)
            if big then K.drawText(bb, tostring(i / 5), math.floor(R * 0.16), cx + math.sin(a) * R * 0.74 - 40, cy - math.cos(a) * R * 0.74 - 22, 80, 44, K.BLACK, true) end
        end
        local ma = math.rad(mm * 6)
        local ha = math.rad((hh % 12) * 30 + mm * 0.5)
        K.line(bb, cx, cy, cx + math.sin(ha) * R * 0.5, cy - math.cos(ha) * R * 0.5, 14, K.C.red)
        K.line(bb, cx, cy, cx + math.sin(ma) * R * 0.8, cy - math.cos(ma) * R * 0.8, 8, K.C.navy)
        K.circle(bb, cx, cy, 14, K.BLACK)
        local by = y + h * 0.72
        local bw = math.floor((w - 60) / 2)
        for i, o in ipairs(opts) do
            local bx = x + 20 + ((i - 1) % 2) * (bw + 20)
            local yy = by + math.floor((i - 1) / 2) * 110
            K.rrect(bb, bx, yy, bw, 96, feedback and o == fmt(hh, mm) and K.C.green or K.C.lblue, 20)
            K.drawText(bb, o, 44, bx, yy, bw, 96, K.BLACK, true)
        end
    end
    local function status() G.set(string.format("Level %d (%s) · %d / %d correct%s", level, LV[math.min(level, 5)], score, total, feedback and (" · " .. feedback) or "")) end
    local function tap(tx, ty)
        local by = G.bh * 0.72
        local bw = math.floor((G.bw - 60) / 2)
        if ty < by then return end
        local col = tx < 20 + bw + 10 and 1 or 2
        local row = math.floor((ty - by) / 110)
        local i = row * 2 + col
        if not opts[i] then return end
        total = total + 1
        if opts[i] == fmt(hh, mm) then
            score = score + 1; feedback = "✓ " .. opts[i]
            if score % 5 == 0 and score > 0 and level < 5 then level = level + 1; st:saveSetting("level", level); st:flush(); feedback = feedback .. " · level up!" end
        else feedback = "✗ it was " .. fmt(hh, mm) end
        newQ(); status(); G.redraw()
    end
    score, total = 0, 0
    newQ()
    G = K.game{ title = "Tell the Time", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Level…", callback = function() K.choose("Level", { "1 · o'clock", "2 · half past", "3 · quarter past / to", "4 · five minutes", "5 · any minute" }, function(i) level = i; st:saveSetting("level", i); st:flush(); newQ(); status(); G.redraw() end) end },
          { text = "Help", callback = function() K.viewer("Tell the Time", "The short red hand shows the hour; the long blue hand shows the minutes. Each number on the clock stands for 5 minutes for the long hand.\n\nPick the time the clock shows. Every 5 correct answers takes you to the next level.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_telltime", is_doc_only = false }

-- Interval Timer: Work/rest interval timer for workouts (HIIT, Tabata) with rounds
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hiit = function(on_close)
    local K = require("ktkit")
    K.keepAwake(true) -- nobody taps while it runs: AutoSuspend must not sleep the Kobo
    local st = K.settings("hiit")
    local cfg = st:readSetting("cfg") or { work = 40, rest = 20, rounds = 8 }
    local running, phase, left, round, alive = false, "work", cfg.work, 1, true
    local G
    local function status() G.set(running and string.format("Round %d/%d — %s", round, cfg.rounds, phase:upper()) or string.format("Work %ds · Rest %ds · %d rounds", cfg.work, cfg.rest, cfg.rounds)) end
    local function paint(bb, x, y, w, h)
        local col = phase == "work" and K.C.red or (phase == "rest" and K.C.green or K.C.blue)
        K.rbox(bb, x, y, w, h - 40, col, K.BLACK, 3, 40)
        K.drawText(bb, phase == "done" and "DONE!" or phase:upper(), 90, x, y + 40, w, 120, K.WHITE, true)
        K.drawText(bb, string.format("%d:%02d", math.floor(left / 60), left % 60), 260, x, y + 170, w, 320, K.WHITE, true)
        K.drawText(bb, "Round " .. round .. " of " .. cfg.rounds, 50, x, y + h - 200, w, 80, K.WHITE, true)
        local bw = math.floor((w - 80) / cfg.rounds)
        for i = 1, cfg.rounds do K.fill(bb, x + 40 + (i - 1) * bw, y + h - 100, bw - 6, 30, i < round and K.WHITE or (i == round and K.C.yellow or K.rgb(0, 0, 0))) end
    end
    local function tick()
        if not running then return end
        left = left - 1
        if left <= 0 then
            if phase == "work" then phase, left = "rest", cfg.rest
            else
                round = round + 1
                if round > cfg.rounds then running, phase, left, round = false, "done", 0, cfg.rounds end
                if running then phase, left = "work", cfg.work end
            end
            G.redraw(true)
        else G.redraw() end
        status()
    end
    G = K.game{ title = "Interval Timer", color = K.C.red, paint = paint, on_close = on_close, on_exit = function() K.keepAwake(false); alive = false; running = false end, rows = {
        { { text = "Start/Pause", bg = K.C.lred, callback = function() running = not running; if phase == "done" then phase, left, round = "work", cfg.work, 1 end status(); G.redraw() end },
          { text = "Reset", callback = function() running, phase, left, round = false, "work", cfg.work, 1; status(); G.redraw(true) end },
          { text = "Settings", callback = function() K.form("Intervals", { { "Work seconds", cfg.work, num = true }, { "Rest seconds", cfg.rest, num = true }, { "Rounds", cfg.rounds, num = true } }, function(v)
                cfg = { work = math.max(5, tonumber(v[1]) or 40), rest = math.max(0, tonumber(v[2]) or 20), rounds = K.clamp(tonumber(v[3]) or 8, 1, 30) }
                st:saveSetting("cfg", cfg); st:flush(); running, phase, left, round = false, "work", cfg.work, 1; status(); G.redraw(true) end) end },
          { text = "Tabata", callback = function() cfg = { work = 20, rest = 10, rounds = 8 }; st:saveSetting("cfg", cfg); st:flush(); running, phase, left, round = false, "work", 20, 1; status(); G.redraw(true) end } } } }
    status(); G.show()
    K.every(1, tick, function() return alive end)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hiit", is_doc_only = false }

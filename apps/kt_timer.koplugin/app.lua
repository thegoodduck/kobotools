-- kobotools: stopwatch / countdown / Pomodoro
-- All timers store absolute os.time() stamps, so sleeping or restarting never loses time.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Device = require("device")
    local Font = require("ui/font")
    local Geom = require("ui/geometry")
    local InfoMessage = require("ui/widget/infomessage")
    local UIManager = require("ui/uimanager")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = Device.screen

    local settings = UI.settings(KT, "timer")
    local st = settings:readSetting("state")
    if type(st) ~= "table" then st = {} end
    -- a damaged state file falls back to the defaults instead of stopping the app from opening
    if type(st.sw) ~= "table" or type(st.sw.acc) ~= "number" or type(st.sw.laps) ~= "table" then st.sw = { acc = 0, laps = {} } end
    if type(st.cd) ~= "table" or type(st.cd.total) ~= "number" or type(st.cd.left) ~= "number" then st.cd = { total = 300, left = 300 } end
    if type(st.pomo) ~= "table" or type(st.pomo.work) ~= "number" or type(st.pomo.brk) ~= "number" or type(st.pomo.done) ~= "number" then
        st.pomo = { work = 25, brk = 5, phase = "work", done = 0 }
    end
    if type(st.pomo.left) ~= "number" then st.pomo.left = st.pomo.work * 60 end
    st.tab = st.tab or "sw"
    local app

    local function save() settings:saveSetting("state", st); settings:flush() end
    local function now() return os.time() end

    ---------------------------------------------------------------- time maths
    local function swElapsed()
        local s = st.sw
        return s.acc + (s.start and math.max(0, now() - s.start) or 0)
    end
    local function leftOf(t)
        if t.end_at then return math.max(0, t.end_at - now()) end
        return t.left
    end
    local function fmt(sec)
        sec = math.max(0, math.floor(sec))
        local h, m, s = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
        if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
        return string.format("%02d:%02d", m, s)
    end

    ---------------------------------------------------------------- keep-awake + RTC wakeup
    local standby_blocked = false
    local function anyRunning()
        return st.sw.start or st.cd.end_at or st.pomo.end_at
    end
    local wake_cb
    local function updatePower()
        local running = anyRunning()
        if running and not standby_blocked then
            pcall(function() require("ktkit").keepAwake(true) end)
            standby_blocked = true
        elseif not running and standby_blocked then
            pcall(function() require("ktkit").keepAwake(false) end)
            standby_blocked = false
        end
        -- Best effort: wake the device from suspend when the next alarm is due.
        pcall(function()
            local wm = Device.wakeup_mgr
            if not wm then return end
            if wake_cb then wm:removeTasks(nil, wake_cb); wake_cb = nil end
            local nxt
            for _, t in ipairs({ st.cd, st.pomo }) do
                if t.end_at and (not nxt or t.end_at < nxt) then nxt = t.end_at end
            end
            if nxt then
                wake_cb = function() UIManager:nextTick(function() if app then app:tick() end end) end
                wm:addTask(math.max(1, nxt - now()), wake_cb)
            end
        end)
    end

    ---------------------------------------------------------------- alarm: full-screen message + light flash
    local flash_gen = 0
    local function flashLight()
        local ok, powerd = pcall(function() return Device:getPowerDevice() end)
        local has_fl = Device:hasFrontlight()
        if not ok or not powerd or not has_fl then return function() end end
        local orig_on = powerd:isFrontlightOn()
        local orig_level = powerd.fl_intensity or 0
        local max, min = powerd.fl_max or 100, powerd.fl_min or 0
        flash_gen = flash_gen + 1
        local gen = flash_gen
        local active = true
        local step = 0
        local stepFn
        local function restore()
            if not active then return end
            active = false
            UIManager:unschedule(stepFn)
            pcall(function()
                powerd:setIntensity(orig_level)
                if not orig_on then powerd:turnOffFrontlight() end
            end)
        end
        stepFn = function()
            if not active or gen ~= flash_gen then return end
            step = step + 1
            if step > 6 then restore() return end -- 3 flashes, 1 s per phase
            pcall(function() powerd:setIntensity(step % 2 == 1 and max or min) end)
            UIManager:scheduleIn(1, stepFn)
        end
        stepFn()
        return restore
    end

    local function alarm(title, text)
        local restore = flashLight()
        local msg
        msg = InfoMessage:new{
            text = "\n\n\n\n" .. title .. "\n\n" .. text .. "\n\n\n(tap anywhere to dismiss)",
            alignment = "center",
            face = Font:getFace("cfont", 48),
            width = Screen:getWidth(),
            height = Screen:getHeight(),
            show_icon = false,
            dismiss_callback = function() restore(); if app then app:rebuild() end end,
        }
        UIManager:show(msg)
    end

    ---------------------------------------------------------------- state changes
    local function swToggle()
        local s = st.sw
        if s.start then s.acc = s.acc + math.max(0, now() - s.start); s.start = nil
        else s.start = now() end
        save(); updatePower(); app:rebuild()
    end
    local function swLap()
        local s = st.sw
        if not s.start then return end
        local total = swElapsed()
        local last = s.laps[1] and s.laps[1].total or 0
        table.insert(s.laps, 1, { lap = total - last, total = total })
        save(); app:rebuild()
    end
    local function swReset()
        st.sw = { acc = 0, laps = {} }
        save(); updatePower(); app:rebuild()
    end

    local function cdToggle()
        local c = st.cd
        if c.end_at then c.left = leftOf(c); c.end_at = nil
        else
            if c.left <= 0 then c.left = c.total end
            if c.left <= 0 then return end
            c.end_at = now() + c.left
        end
        save(); updatePower(); app:rebuild()
    end
    local function cdSet(sec)
        local c = st.cd
        c.total = math.max(0, math.min(sec, 99 * 3600)); c.left = c.total; c.end_at = nil
        save(); updatePower(); app:rebuild()
    end
    local function cdAdjust(delta)
        local c = st.cd
        if c.end_at then
            c.end_at = math.max(now() + 1, c.end_at + delta)
        else
            c.left = math.max(0, math.min(c.left + delta, 99 * 3600)); c.total = c.left
        end
        save(); updatePower(); app:rebuild()
    end

    local function pomoPhaseSeconds(p) return (p.phase == "work" and p.work or p.brk) * 60 end
    local function pomoToggle()
        local p = st.pomo
        if p.end_at then p.left = leftOf(p); p.end_at = nil
        else
            if p.left <= 0 then p.left = pomoPhaseSeconds(p) end
            p.end_at = now() + p.left
        end
        save(); updatePower(); app:rebuild()
    end
    local function pomoNext(finished)
        local p = st.pomo
        if finished and p.phase == "work" then p.done = p.done + 1 end
        p.phase = (p.phase == "work") and "break" or "work"
        p.end_at = nil
        p.left = pomoPhaseSeconds(p)
    end
    local function pomoReset()
        local p = st.pomo
        p.phase = "work"; p.end_at = nil; p.left = p.work * 60; p.done = 0
        save(); updatePower(); app:rebuild()
    end
    local function pomoConf(field, delta)
        local p = st.pomo
        p[field] = math.max(1, math.min(120, p[field] + delta))
        if not p.end_at and p.phase == (field == "work" and "work" or "break") then p.left = p[field] * 60 end
        save(); app:rebuild()
    end

    -- Called every second and after wake-up: fires any finished alarms.
    local function checkAlarms()
        local fired = false
        local c = st.cd
        if c.end_at and c.end_at <= now() then
            c.end_at = nil; c.left = c.total
            fired = true
            alarm("Time's up!", "Countdown of " .. fmt(c.total) .. " finished.")
        end
        local p = st.pomo
        if p.end_at and p.end_at <= now() then
            local was = p.phase
            pomoNext(true)
            fired = true
            if was == "work" then
                alarm("Focus session done!", "Take a " .. p.brk .. " min break.\nCompleted today: " .. p.done)
            else
                alarm("Break over!", "Time to focus for " .. p.work .. " min.")
            end
        end
        if fired then save(); updatePower() end
        return fired
    end

    ---------------------------------------------------------------- UI
    local TAB_Y = UI.title_h + 2 + 14 + 96 + 14
    local TIME_H = 250

    local function timeBlock(bw, label, value, sub)
        local big = UI.text(value, 96, { bold = true, max_width = bw - 40 })
        local lab = UI.text(label, 30, { fg = Blitbuffer.COLOR_GRAY_7, max_width = bw - 40 })
        return UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = bw, h = TIME_H },
            UI.vcol({ CenterContainer:new{ dimen = Geom:new{ w = bw, h = 56 }, lab },
                      CenterContainer:new{ dimen = Geom:new{ w = bw, h = 200 }, big } }, 0) }, bw, TIME_H)
    end

    local function buildTabs(inner)
        local names = { { "sw", "Stopwatch" }, { "cd", "Countdown" }, { "pomo", "Pomodoro" } }
        local w = math.floor((inner - 2 * 12) / 3)
        local r = {}
        for _, n in ipairs(names) do
            local selected = st.tab == n[1]
            table.insert(r, UI.btn{ text = n[2], w = w, h = 96, size = 28, dark = selected,
                cb = function() st.tab = n[1]; save(); app:rebuild() end })
        end
        return UI.hrow(r, 12)
    end

    local function bigBtn(text, w, cb, o)
        o = o or {}
        return UI.btn{ text = text, w = w, h = o.h or 130, size = o.size or 38, dark = o.dark, enabled = o.enabled, cb = cb, bg = o.bg }
    end

    local function buildSW(bw, bh, inner)
        local s = st.sw
        local el = swElapsed()
        local running = s.start ~= nil
        local third = math.floor((inner - 24) / 3)
        local ctrl = UI.hrow({
            bigBtn(running and "Stop" or "Start", inner - 2 * third - 24, swToggle, { dark = true }),
            bigBtn("Lap", third, swLap, { enabled = running }),
            bigBtn("Reset", third, swReset, { enabled = el > 0 or #s.laps > 0 }),
        }, 12)
        local rows = {}
        local per = 8
        for i = 1, math.min(per, #s.laps) do
            local l = s.laps[i]
            local n = #s.laps - i + 1
            table.insert(rows, UI.vcol({
                UI.hrow({
                    UI.fixed(UI.text("Lap " .. n, 34, { bold = true }), 260, 86),
                    UI.fixed(UI.text("+" .. fmt(l.lap), 34, {}), 330, 86),
                    UI.fixed(UI.text(fmt(l.total), 34, { fg = UI.GRAY }), 330, 86),
                }, 0),
                UI.hline(inner),
            }, 0))
        end
        if #s.laps == 0 then
            table.insert(rows, UI.text("Tap Lap while running to record splits.", 28, { fg = UI.GRAY }))
        elseif #s.laps > per then
            table.insert(rows, UI.text("(" .. (#s.laps - per) .. " older laps hidden)", 26, { fg = UI.GRAY }))
        end
        return UI.vcol({
            timeBlock(inner, running and "Running" or (el > 0 and "Paused" or "Stopwatch"), fmt(el)),
            ctrl, UI.vspace(20), UI.vcol(rows, 0),
        }, 0)
    end

    local function buildCD(bw, bh, inner)
        local c = st.cd
        local left = leftOf(c)
        local running = c.end_at ~= nil
        local gap = 12
        local ctrl = UI.hrow({
            bigBtn(running and "Pause" or "Start", inner - math.floor((inner - gap) / 3) - gap, cdToggle,
                { dark = true, enabled = left > 0 or c.total > 0 }),
            bigBtn("Reset", math.floor((inner - gap) / 3), function() cdSet(c.total) end, { enabled = running or left ~= c.total }),
        }, gap)
        local pw = math.floor((inner - 2 * gap) / 3)
        local presets = { 1, 5, 10, 15, 30, 60 }
        local prow = {}
        for r = 0, 1 do
            local cells = {}
            for k = 1, 3 do
                local m = presets[r * 3 + k]
                table.insert(cells, UI.btn{ text = m .. " min", w = pw, h = 100, size = 30,
                    enabled = not running, cb = function() cdSet(m * 60) end })
            end
            table.insert(prow, UI.hrow(cells, gap))
        end
        local aw = math.floor((inner - 3 * gap) / 4)
        local adj = {}
        for _, a in ipairs({ { "\u{2212}5m", -300 }, { "\u{2212}1m", -60 }, { "+1m", 60 }, { "+5m", 300 } }) do
            table.insert(adj, UI.btn{ text = a[1], w = aw, h = 100, size = 30, cb = function() cdAdjust(a[2]) end })
        end
        return UI.vcol({
            timeBlock(inner, running and "Remaining" or (left == 0 and "Finished" or "Set a time"), fmt(left)),
            ctrl, UI.vspace(24),
            UI.text("Quick set", 26, { fg = UI.GRAY }), UI.vspace(6),
            UI.vcol(prow, gap), UI.vspace(24),
            UI.text("Adjust", 26, { fg = UI.GRAY }), UI.vspace(6),
            UI.hrow(adj, gap),
        }, 0)
    end

    local function buildPomo(bw, bh, inner)
        local p = st.pomo
        local left = leftOf(p)
        local running = p.end_at ~= nil
        local gap = 12
        local third = math.floor((inner - 2 * gap) / 3)
        local ctrl = UI.hrow({
            bigBtn(running and "Pause" or "Start", inner - 2 * third - 2 * gap, pomoToggle, { dark = true }),
            bigBtn("Skip", third, function() pomoNext(false); save(); updatePower(); app:rebuild() end),
            bigBtn("Reset", third, pomoReset),
        }, gap)
        local function stepper(label, field)
            local sw_ = inner - 2 * 120 - 2 * gap
            return UI.hrow({
                UI.btn{ text = "\u{2212}", w = 120, h = 100, size = 40, cb = function() pomoConf(field, -1) end },
                UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = sw_, h = 100 },
                    UI.text(label .. ": " .. p[field] .. " min", 34, { bold = true }) }, sw_, 100),
                UI.btn{ text = "+", w = 120, h = 100, size = 40, cb = function() pomoConf(field, 1) end },
            }, gap)
        end
        local dots = {}
        for i = 1, math.min(p.done, 12) do dots[#dots + 1] = "\u{25cf}" end
        local label = (p.phase == "work" and "Focus" or "Break") .. (running and "" or " (paused)")
        return UI.vcol({
            timeBlock(inner, label, fmt(left)),
            ctrl, UI.vspace(20),
            UI.text("Completed today: " .. p.done .. "  " .. table.concat(dots, " "), 30, { max_width = inner }),
            UI.vspace(24),
            stepper("Focus", "work"), UI.vspace(gap), stepper("Break", "brk"),
        }, 0)
    end

    app = UI.app{
        title = "Timer",
        on_exit = on_close,
        before_exit = function()
            save()
            UIManager:unschedule(app._tick)
            if standby_blocked then pcall(function() require("ktkit").keepAwake(false) end) standby_blocked = false end
        end,
        build = function(a, bw, bh)
            local m = UI.margin
            local inner = bw - 2 * m
            local body
            if st.tab == "cd" then body = buildCD(bw, bh, inner)
            elseif st.tab == "pomo" then body = buildPomo(bw, bh, inner)
            else body = buildSW(bw, bh, inner) end
            return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
                UI.vcol({ UI.vspace(14), buildTabs(inner), UI.vspace(14), body }, 0) }
        end,
    }

    -- 1 Hz tick: refresh only the time display (and everything else when an alarm fired).
    app._tick = function()
        if not app then return end
        local fired = checkAlarms()
        local running_here = (st.tab == "sw" and st.sw.start) or (st.tab == "cd" and st.cd.end_at)
            or (st.tab == "pomo" and st.pomo.end_at)
        if fired then
            app:rebuild()
        elseif running_here then
            app:rebuild(Geom:new{ x = 0, y = TAB_Y, w = UI.sw, h = TIME_H })
        end
        if anyRunning() then UIManager:scheduleIn(1, app._tick) end
    end
    function app:tick()
        UIManager:unschedule(self._tick)
        self._tick()
    end
    -- (re)start ticking whenever something starts running
    local orig_rebuild = app.rebuild
    function app:rebuild(region)
        orig_rebuild(self, region)
        if anyRunning() and not region then
            UIManager:unschedule(self._tick)
            UIManager:scheduleIn(1, self._tick)
        end
    end

    -- Resume state saved by a previous session.
    updatePower()
    if checkAlarms() then app:rebuild() end
    if anyRunning() then UIManager:scheduleIn(1, app._tick) end
end

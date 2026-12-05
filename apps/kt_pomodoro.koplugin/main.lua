-- kobotools: Pomodoro timer
-- Work / short break / long break with a cycle counter. All phases store absolute os.time()
-- stamps, so sleeping or restarting never loses time. The screen is refreshed at most once a
-- minute (when the displayed minute changes) plus one full refresh at each phase change.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pomodoro = function(on_close)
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

    local settings = UI.settings(KT, "pomodoro")
    local cfg = settings:readSetting("cfg")
    if type(cfg) ~= "table" then cfg = {} end
    cfg.work = cfg.work or 25
    cfg.short = cfg.short or 5
    cfg.long = cfg.long or 15
    cfg.every = cfg.every or 4 -- work sessions before a long break
    local st = settings:readSetting("st")
    if type(st) ~= "table" then st = {} end
    st.phase = st.phase or "work" -- work | short | long
    st.cycle = st.cycle or 0      -- work sessions completed in the current set
    st.today = type(st.today) == "table" and st.today or { date = "", n = 0 }
    local app

    local function now() return os.time() end
    local function today()
        local d = os.date("%Y-%m-%d")
        if st.today.date ~= d then st.today = { date = d, n = 0 } end
        return st.today
    end
    local function save()
        settings:saveSetting("cfg", cfg)
        settings:saveSetting("st", st)
        settings:flush()
    end
    local function phaseSecs(ph)
        return (ph == "work" and cfg.work or ph == "short" and cfg.short or cfg.long) * 60
    end
    if not st.left then st.left = phaseSecs(st.phase) end
    today()

    local function leftSecs()
        if st.end_at then return math.max(0, st.end_at - now()) end
        return st.left
    end
    local function running() return st.end_at ~= nil end

    ---------------------------------------------------------------- keep-awake + RTC wakeup
    local standby_blocked = false
    local wake_cb
    local function updatePower()
        local r = running()
        -- running: no standby and no AutoSuspend (its 15 idle minutes are shorter than a focus block)
        if r and not standby_blocked then
            pcall(function() require("ktkit").keepAwake(true) end)
            standby_blocked = true
        elseif not r and standby_blocked then
            pcall(function() require("ktkit").keepAwake(false) end)
            standby_blocked = false
        end
        pcall(function()
            local wm = Device.wakeup_mgr
            if not wm then return end
            if wake_cb then wm:removeTasks(nil, wake_cb); wake_cb = nil end
            if st.end_at then
                wake_cb = function() UIManager:nextTick(function() if app then app:tick() end end) end
                wm:addTask(math.max(1, st.end_at - now()), wake_cb)
            end
        end)
    end

    ---------------------------------------------------------------- phase logic
    local PHASE_NAME = { work = "Focus", short = "Short break", long = "Long break" }

    local function setPhase(ph)
        st.phase = ph
        st.end_at = nil
        st.left = phaseSecs(ph)
    end
    -- Advance to the next phase. finished = true when the timer ran out (counts a session).
    local function advance(finished)
        local prev = st.phase
        if prev == "work" then
            if finished then
                st.cycle = st.cycle + 1
                today().n = today().n + 1
            end
            if st.cycle >= cfg.every then
                st.cycle = 0
                setPhase("long")
            else
                setPhase("short")
            end
        else
            setPhase("work")
        end
        return prev
    end

    local function alarm(prev)
        local title, text
        if prev == "work" then
            title = "Focus session done!"
            text = "Next: " .. PHASE_NAME[st.phase]:lower() .. " (" .. math.floor(st.left / 60) .. " min).\nToday: " .. today().n
        else
            title = "Break over!"
            text = "Time to focus for " .. cfg.work .. " min."
        end
        UIManager:show(InfoMessage:new{
            text = "\n\n" .. title .. "\n\n" .. text .. "\n\n(tap to dismiss)",
            alignment = "center",
            face = Font:getFace("cfont", 44),
            width = Screen:getWidth(), height = Screen:getHeight(),
            show_icon = false,
            dismiss_callback = function() if app then app:fullRefresh() end end,
        })
    end

    ---------------------------------------------------------------- UI helpers
    local gap = 12
    local function fmt(sec)
        sec = math.max(0, math.floor(sec))
        return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
    end

    local function toggleRun()
        if running() then
            st.left = leftSecs(); st.end_at = nil
        else
            if st.left <= 0 then st.left = phaseSecs(st.phase) end
            st.end_at = now() + st.left
        end
        save(); updatePower(); app:fullRefresh()
    end
    local function skip()
        advance(false); save(); updatePower(); app:fullRefresh()
    end
    local function resetPhase()
        setPhase(st.phase); save(); updatePower(); app:fullRefresh()
    end
    local function resetAll()
        st.cycle = 0; setPhase("work"); save(); updatePower(); app:fullRefresh()
    end
    local function conf(field, d, lo, hi)
        cfg[field] = math.max(lo, math.min(hi, cfg[field] + d))
        if not running() then
            local ph = (field == "work" and "work") or (field == "short" and "short") or (field == "long" and "long")
            if ph == st.phase then st.left = phaseSecs(ph) end
        end
        save(); app:rebuild()
    end

    local TIME_H = 500
    local COUNT_Y = UI.title_h + 2 + 10

    local function countdownBlock(inner)
        local left = leftSecs()
        local big, unit
        if running() then
            big = tostring(math.ceil(left / 60))
            unit = "min left"
        else
            big = fmt(left)
            unit = st.phase == "work" and "ready to focus" or "break, ready"
            if left < phaseSecs(st.phase) then unit = "paused" end
        end
        local label = PHASE_NAME[st.phase]
        local sub = unit
        if running() then sub = unit .. "  -  ends " .. os.date("%H:%M", st.end_at) end
        return UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = inner, h = TIME_H },
            UI.vcol({
                CenterContainer:new{ dimen = Geom:new{ w = inner, h = 80 }, UI.text(label, 44, { bold = true }) },
                CenterContainer:new{ dimen = Geom:new{ w = inner, h = 330 }, UI.text(big, 200, { bold = true, max_width = inner }) },
                CenterContainer:new{ dimen = Geom:new{ w = inner, h = 80 }, UI.text(sub, 34, { fg = UI.GRAY, max_width = inner }) },
            }, 0) }, inner, TIME_H)
    end

    local function cycleLine(inner)
        local function sessionText(cur)
            if st.phase == "long" then return "Set of " .. cfg.every .. " complete" end
            if st.phase == "short" then return "Session " .. cur .. " of " .. cfg.every .. " done" end
            return "Session " .. cur .. " of " .. cfg.every
        end
        local dots = {}
        for i = 1, cfg.every do
            dots[#dots + 1] = (i <= st.cycle or st.phase == "long") and "\u{25cf}" or "\u{25cb}"
        end
        local cur = st.cycle + ((st.phase == "work") and 1 or 0)
        if cur > cfg.every then cur = cfg.every end
        return UI.vcol({
            CenterContainer:new{ dimen = Geom:new{ w = inner, h = 90 },
                UI.text(table.concat(dots, "  "), 46, { max_width = inner }) },
            CenterContainer:new{ dimen = Geom:new{ w = inner, h = 70 },
                UI.text(sessionText(cur) .. "   -   done today: " .. today().n, 32, { max_width = inner }) },
        }, 0)
    end

    local function stepper(inner, label, field, lo, hi, step)
        local sw_ = inner - 2 * 120 - 2 * gap
        return UI.hrow({
            UI.btn{ text = "\u{2212}", w = 120, h = 96, size = 40, cb = function() conf(field, -step, lo, hi) end },
            UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = sw_, h = 96 },
                UI.text(label .. ": " .. cfg[field] .. (field == "every" and "" or " min"), 34, { bold = true }) }, sw_, 96),
            UI.btn{ text = "+", w = 120, h = 96, size = 40, cb = function() conf(field, step, lo, hi) end },
        }, gap)
    end

    local function build(a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local third = math.floor((inner - 2 * gap) / 3)
        local ctrl = UI.hrow({
            UI.btn{ text = running() and "Pause" or "Start", w = inner - 2 * third - 2 * gap, h = 130, size = 40, dark = true, cb = toggleRun },
            UI.btn{ text = "Skip", w = third, h = 130, size = 36, cb = skip },
            UI.btn{ text = "Reset", w = third, h = 130, size = 36, cb = resetPhase,
                hold = resetAll },
        }, gap)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({
                UI.vspace(10), countdownBlock(inner),
                cycleLine(inner), UI.vspace(16),
                ctrl, UI.vspace(20),
                stepper(inner, "Focus", "work", 1, 120, 1), UI.vspace(gap),
                stepper(inner, "Short break", "short", 1, 60, 1), UI.vspace(gap),
                stepper(inner, "Long break", "long", 1, 90, 5), UI.vspace(gap),
                stepper(inner, "Sessions per set", "every", 2, 8, 1), UI.vspace(14),
                UI.text("Hold Reset to restart the whole set.", 24, { fg = UI.GRAY, max_width = inner }),
            }, 0) }
    end

    app = UI.app{
        title = "Pomodoro",
        on_exit = on_close,
        before_exit = function()
            save()
            UIManager:unschedule(app._tick)
            if standby_blocked then pcall(function() require("ktkit").keepAwake(false) end) standby_blocked = false end
            pcall(function()
                local wm = Device.wakeup_mgr
                if wm and wake_cb then wm:removeTasks(nil, wake_cb) end
            end)
        end,
        build = build,
    }

    ---------------------------------------------------------------- scheduling
    -- Next tick: when the displayed minute changes (remaining time hits a whole minute) or the
    -- phase ends, never sooner than 1 s.
    local function scheduleNext()
        UIManager:unschedule(app._tick)
        if not running() then return end
        local rem = st.end_at - now()
        local d = rem % 60
        if d == 0 then d = 60 end
        UIManager:scheduleIn(math.max(1, math.min(d, rem)), app._tick)
    end

    app._tick = function()
        if not app or not running() then return end
        if st.end_at <= now() then
            local prev = advance(true)
            save(); updatePower()
            app:fullRefresh() -- one full refresh at the phase change
            alarm(prev)
            return
        end
        -- minute changed: refresh just the countdown block
        app:rebuild(Geom:new{ x = 0, y = COUNT_Y, w = UI.sw, h = TIME_H })
        scheduleNext()
    end
    function app:tick()
        self._tick()
    end
    local orig_rebuild, orig_full = app.rebuild, app.fullRefresh
    function app:rebuild(region)
        orig_rebuild(self, region)
        if not region then scheduleNext() end
    end
    function app:fullRefresh()
        orig_full(self)
        scheduleNext()
    end

    -- Resume state from a previous session (a phase may have ended while we were away).
    updatePower()
    if running() and st.end_at <= now() then
        local prev = advance(true)
        save(); updatePower()
        app:fullRefresh()
        alarm(prev)
    else
        scheduleNext()
    end
end

return WidgetContainer:extend{ name = "kt_pomodoro", is_doc_only = false }

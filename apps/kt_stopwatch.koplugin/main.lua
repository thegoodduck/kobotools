-- kobotools: Stopwatch with laps
-- The big display refreshes at most once per second, only over the time region, using the
-- "fast" e-ink waveform. "Freeze" stops refreshing the screen while time keeps running.
-- State stores wall-clock stamps, so it survives sleeping and restarts.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.stopwatch = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Device = require("device")
    local Geom = require("ui/geometry")
    local UIManager = require("ui/uimanager")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local gettime = require("socket").gettime

    local settings = UI.settings(KT, "stopwatch")
    local st = settings:readSetting("st")
    if type(st) ~= "table" then st = {} end
    st.base = tonumber(st.base) or 0          -- seconds accumulated before run_since
    st.laps = type(st.laps) == "table" and st.laps or {} -- cumulative totals (seconds)
    local app
    local frozen = false       -- display frozen: no refresh while running
    local page = 1
    local last_refresh = 0
    local gap = 12

    local function save()
        settings:saveSetting("st", st)
        settings:flush()
    end
    local function running() return st.run_since ~= nil end
    local function elapsed()
        if st.run_since then return st.base + math.max(0, gettime() - st.run_since) end
        return st.base
    end

    local function fmtBig(sec)
        sec = math.floor(sec)
        local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
        if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
        return string.format("%02d:%02d", m, s)
    end
    local function fmtLap(sec)
        local cs = math.floor(sec * 100 + 0.5)
        local h = math.floor(cs / 360000)
        local m = math.floor(cs / 6000) % 60
        local s = math.floor(cs / 100) % 60
        local c = cs % 100
        if h > 0 then return string.format("%d:%02d:%02d.%02d", h, m, s, c) end
        return string.format("%d:%02d.%02d", m, s, c)
    end

    ---------------------------------------------------------------- keep awake
    local standby_blocked = false
    local function updatePower()
        local r = running()
        if r and not standby_blocked then
            pcall(function() require("ktkit").keepAwake(true) end)
            standby_blocked = true
        elseif not r and standby_blocked then
            pcall(function() require("ktkit").keepAwake(false) end)
            standby_blocked = false
        end
    end

    ---------------------------------------------------------------- laps
    local function splits()
        local out = {}
        local prev = 0
        for i, t in ipairs(st.laps) do
            out[i] = t - prev
            prev = t
        end
        return out
    end
    local function lastLapTotal() return st.laps[#st.laps] or 0 end

    ---------------------------------------------------------------- layout
    local TIME_H = 340
    local TIME_Y = UI.title_h + 2 + 10
    local ROW_H = 64
    local PAGER_H = 90

    local function timeBlock(inner)
        local e = elapsed()
        local status
        if running() then
            status = frozen and "Running  -  display frozen" or "Running"
        elseif e > 0 then
            status = "Stopped"
        else
            status = "Ready"
        end
        local lapline = " "
        if e > 0 then
            lapline = "Lap " .. (#st.laps + 1) .. ":  " .. fmtLap(e - lastLapTotal())
        end
        return UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = inner, h = TIME_H },
            UI.vcol({
                CenterContainer:new{ dimen = Geom:new{ w = inner, h = 70 }, UI.text(status, 34, { fg = UI.GRAY, max_width = inner }) },
                CenterContainer:new{ dimen = Geom:new{ w = inner, h = 200 }, UI.text(fmtBig(e), 130, { bold = true, max_width = inner }) },
                CenterContainer:new{ dimen = Geom:new{ w = inner, h = 70 }, UI.text(lapline, 38, { max_width = inner }) },
            }, 0) }, inner, TIME_H)
    end

    local function lapRows(inner, nrows)
        local sp = splits()
        local n = #sp
        local best, worst
        if n >= 2 then
            best, worst = 1, 1
            for i = 2, n do
                if sp[i] < sp[best] then best = i end
                if sp[i] > sp[worst] then worst = i end
            end
            if sp[best] == sp[worst] then best, worst = nil, nil end
        end
        local pages = math.max(1, math.ceil(n / nrows))
        if page > pages then page = pages end
        if page < 1 then page = 1 end
        local cw = { 110, 270, 270, inner - 650 }
        local function cell(txt, w, o)
            o = o or {}
            o.max_width = w - 8
            return UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = w, h = ROW_H },
                UI.text(txt, o.size or 32, o) }, w, ROW_H)
        end
        local rows = {}
        rows[#rows + 1] = UI.hrow({
            cell("Lap", cw[1], { fg = UI.GRAY, size = 28 }),
            cell("Split", cw[2], { fg = UI.GRAY, size = 28 }),
            cell("Total", cw[3], { fg = UI.GRAY, size = 28 }),
            cell(" ", cw[4], { size = 28 }),
        }, 0)
        rows[#rows + 1] = UI.hline(inner, UI.GRAY)
        if n == 0 then
            rows[#rows + 1] = UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = inner, h = ROW_H },
                UI.text("No laps yet. Tap Lap while running.", 30, { fg = UI.GRAY, max_width = inner }) }, inner, ROW_H)
        end
        -- newest first
        local first = n - (page - 1) * nrows
        for i = first, math.max(1, first - nrows + 1), -1 do
            local tag, bold = " ", false
            if i == best then tag, bold = "BEST", true
            elseif i == worst then tag, bold = "WORST", true end
            rows[#rows + 1] = UI.hrow({
                cell(tostring(i), cw[1], { bold = bold }),
                cell(fmtLap(sp[i]), cw[2], { bold = bold }),
                cell(fmtLap(st.laps[i]), cw[3], { fg = UI.GRAY }),
                cell(tag, cw[4], { bold = true, size = 30 }),
            }, 0)
        end
        return rows, pages
    end

    local function scheduleTick() end -- replaced below

    local function toggleRun()
        if running() then
            st.base = elapsed(); st.run_since = nil
        else
            st.run_since = gettime()
        end
        save(); updatePower()
        app:fullRefresh()
    end
    local function doLap()
        local e = elapsed()
        if e <= 0 then return end
        st.laps[#st.laps + 1] = e
        page = 1
        save()
        app:rebuild()
    end
    local function doReset()
        st.base = 0; st.run_since = nil; st.laps = {}
        page = 1
        save(); updatePower()
        app:fullRefresh()
    end
    local function resetPressed()
        if #st.laps > 0 or elapsed() > 0 then
            UI.confirm("Reset the stopwatch and clear all laps?", "Reset", doReset)
        end
    end
    local function toggleFreeze()
        frozen = not frozen
        app:rebuild()
    end

    local function build(a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local half = math.floor((inner - gap) / 2)
        local ctrl1 = UI.hrow({
            UI.btn{ text = running() and "Stop" or "Start", w = half, h = 130, size = 44, dark = true, cb = toggleRun },
            UI.btn{ text = "Lap", w = half, h = 130, size = 44, enabled = running() or elapsed() > 0, cb = doLap },
        }, gap)
        local ctrl2 = UI.hrow({
            UI.btn{ text = "Reset", w = half, h = 96, size = 34, cb = resetPressed },
            UI.btn{ text = frozen and "Unfreeze display" or "Freeze display", w = half, h = 96, size = 30,
                bg = frozen and UI.LGRAY or nil, cb = toggleFreeze },
        }, gap)
        local used = 10 + TIME_H + 130 + gap + 96 + 16 + PAGER_H + 10
        local nrows = math.max(3, math.floor((bh - used - ROW_H - 4) / ROW_H))
        local rows, pages = lapRows(inner, nrows)
        local col = {
            UI.vspace(10), timeBlock(inner),
            ctrl1, UI.vspace(gap), ctrl2, UI.vspace(16),
        }
        for _, r in ipairs(rows) do col[#col + 1] = r end
        col[#col + 1] = UI.vspace(10)
        col[#col + 1] = UI.pager(inner, PAGER_H, page, pages, function(pg) page = pg; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol(col, 0) }
    end

    app = UI.app{
        title = "Stopwatch",
        on_exit = on_close,
        before_exit = function()
            save()
            UIManager:unschedule(app._tick)
            if standby_blocked then pcall(function() require("ktkit").keepAwake(false) end) standby_blocked = false end
        end,
        build = build,
    }

    ---------------------------------------------------------------- ticking
    -- One refresh per second at most: only the time block, "fast" waveform.
    scheduleTick = function()
        UIManager:unschedule(app._tick)
        if not running() or frozen then return end
        local e = elapsed()
        local to_boundary = 1 - (e % 1) + 0.03
        local since = gettime() - last_refresh
        local d = math.max(to_boundary, 1.0 - since, 0.2)
        UIManager:scheduleIn(d, app._tick)
    end
    app._tick = function()
        if not running() or frozen then return end
        app:_compose()
        last_refresh = gettime()
        local region = Geom:new{ x = 0, y = TIME_Y, w = UI.sw, h = TIME_H }
        UIManager:setDirty(app, function() return "fast", region end)
        scheduleTick()
    end
    local orig_rebuild, orig_full = app.rebuild, app.fullRefresh
    function app:rebuild(region)
        orig_rebuild(self, region)
        last_refresh = gettime()
        scheduleTick()
    end
    function app:fullRefresh()
        orig_full(self)
        last_refresh = gettime()
        scheduleTick()
    end

    updatePower()
    scheduleTick()
end

return WidgetContainer:extend{ name = "kt_stopwatch", is_doc_only = false }

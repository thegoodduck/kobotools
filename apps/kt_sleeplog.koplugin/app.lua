-- Sleep Log: Log bed and wake times, see hours slept and a 2-week chart

-- ENGINE START
-- clock time -> minutes after midnight: "23:00", "23h30", "23.30", "7", "11pm", "12:15 am"
-- (only "HH:MM" was read before: a night logged as "23h30" counted 0 hours and pulled the average down)
local function clockMin(t)
    t = tostring(t or ""):lower()
    local h, m, ap = t:match("^%s*(%d%d?)[:%.h]?(%d?%d?)%s*([ap]?)")
    if not h then return nil end
    h, m = tonumber(h), tonumber(m) or 0
    if ap == "p" and h < 12 then h = h + 12 elseif ap == "a" and h == 12 then h = 0 end
    if h > 24 or m > 59 then return nil end
    return (h % 24) * 60 + m
end
-- hours slept from bed to wake, across midnight; 0 when a time can't be read. With the
-- (morning) date known, the clocks' own time is used, so the night the clocks go forward
-- counts one hour less and the night they go back one hour more.
local function hours(r)
    local b, w = clockMin(r.bed), clockMin(r.wake)
    if not b or not w then return 0 end
    local m = w - b
    if m < 0 then m = m + 1440 end
    local y, mo, d = tostring(r.date or ""):match("^(%d%d%d%d)-(%d%d?)-(%d%d?)")
    if y and m > 0 then
        local wt = os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = math.floor(w / 60), min = w % 60 }
        local bt = os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d) - (b > w and 1 or 0), hour = math.floor(b / 60), min = b % 60 }
        local real = (wt - bt) / 60
        if real > 0 and math.abs(real - m) <= 60 then m = real end
    end
    return m / 60
end
-- average hours of the newest n nights that have readable times (nil if none)
local function average(recs, n)
    local s, c = 0, 0
    for _, r in ipairs(recs) do
        if c >= n then break end
        if clockMin(r.bed) and clockMin(r.wake) then s = s + hours(r); c = c + 1 end
    end
    if c == 0 then return nil end
    return s / c, c
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.records{ app = "sleeplog", title = "Sleep Log", noun = "night", on_close = on_close,
        fields = { { key = "date", label = "Date (morning)", default = K.today }, { key = "bed", label = "Bed time HH:MM", default = "23:00" }, { key = "wake", label = "Wake time HH:MM", default = "07:00" },
            { key = "q", label = "Quality 1-5", num = true, default = 3 } },
        text = function(r) return string.format("%s   %s → %s", r.date, r.bed, r.wake) end,
        mandatory = function(r) return string.format("%.1f h  %s", hours(r), string.rep("★", r.q or 0)) end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            local avg, n = average(recs, 7)
            if not avg then return #recs > 0 and "Times as HH:MM to see your average" or nil end
            return string.format("Average last %d nights: %.1f h  (tap for chart)", n, avg)
        end,
        on_summary = function(recs)
            local pts = {}
            for i = math.min(14, #recs), 1, -1 do pts[#pts + 1] = hours(recs[i]) end
            K.picture("Sleep — last nights", K.C.navy, function(bb, x, y, w, h) K.lineChart(bb, x, y, w, h, pts, K.C.purple, function(v) return K.fmt(v, 1) .. " h" end) end, nil)
        end,
    }
end

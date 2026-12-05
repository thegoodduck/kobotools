-- Meeting Notes: Structured notes: attendees, agenda, decisions and action items
return function(on_close)
    local K = require("ktkit")
    K.records{ app = "meetingnotes", title = "Meeting Notes", noun = "meeting", on_close = on_close,
        fields = { { key = "title", label = "Meeting" }, { key = "date", label = "Date", default = K.today }, { key = "who", label = "Attendees" }, { key = "agenda", label = "Agenda / notes" },
            { key = "decisions", label = "Decisions" }, { key = "actions", label = "Action items (who: what)" } },
        text = function(r) return r.date .. "  " .. (r.title or "") end,
        mandatory = function(r) local n = 0 for _ in (r.actions or ""):gmatch("[^;\n]+") do n = n + 1 end return n > 0 and (n .. " actions") or nil end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        actions = { { text = "Read", fn = function(r) K.viewer(r.title or "Meeting", string.format("%s\nAttendees: %s\n\nAGENDA / NOTES\n%s\n\nDECISIONS\n%s\n\nACTIONS\n%s", r.date or "", r.who or "", r.agenda or "", r.decisions or "", (r.actions or ""):gsub(";", "\n")), { font_size = 26 }) end } },
    }
end

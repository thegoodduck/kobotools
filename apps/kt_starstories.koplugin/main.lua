-- STAR Stories: Prepare interview answers with the STAR method: situation, task, action, result — tagged by skill
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.starstories = function(on_close)
    local K = require("ktkit")
    K.records{ app = "starstories", title = "STAR Stories", noun = "story", on_close = on_close,
        fields = { { key = "title", label = "Short title" }, { key = "skill", label = "Skill shown (leadership, conflict…)" }, { key = "s", label = "Situation" }, { key = "t", label = "Task" }, { key = "a", label = "Action (what YOU did)" }, { key = "r", label = "Result (numbers if possible)" } },
        text = function(r) return r.title ~= "" and r.title or "(untitled story)" end,
        mandatory = function(r) return r.skill end,
        sort = function(p, q) return (p.skill or "") < (q.skill or "") end,
        summary = function(recs) local sk = {} for _, r in ipairs(recs) do if r.skill and r.skill ~= "" then sk[r.skill] = true end end local n = 0 for _ in pairs(sk) do n = n + 1 end return #recs .. " stories covering " .. n .. " skills · tap to rehearse" end,
        on_summary = function(recs) local t = {} for _, r in ipairs(recs) do t[#t + 1] = string.format("%s [%s]\nS: %s\nT: %s\nA: %s\nR: %s", r.title or "", r.skill or "", r.s or "", r.t or "", r.a or "", r.r or "") end K.viewer("Rehearse your stories", #t > 0 and table.concat(t, "\n\n— — —\n\n") or "Add a story first.", { font_size = 26 }) end,
        actions = { { text = "Rehearse this one", fn = function(r) K.viewer(r.title or "Story", string.format("Situation\n%s\n\nTask\n%s\n\nAction\n%s\n\nResult\n%s", r.s or "", r.t or "", r.a or "", r.r or ""), { font_size = 28 }) end } } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_starstories", is_doc_only = false }

-- Job Hunt: Track job applications through stages — applied, interview, offer — on a colour pipeline
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.jobhunt = function(on_close)
    local K = require("ktkit")
    local st = K.settings("jobhunt")
    local apps = st:readSetting("apps") or {}
    local STAGES = { "Wishlist", "Applied", "Interview", "Offer", "Rejected" }
    local SC = { K.C.lblue, K.C.blue, K.C.purple, K.C.green, K.GRAY }
    local G
    local function save() st:saveSetting("apps", apps); st:flush() end
    local function paint(bb, x, y, w, h)
        local cw = math.floor((w - 20) / #STAGES)
        for i, sname in ipairs(STAGES) do
            local cx = x + 10 + (i - 1) * cw
            local n = 0
            for _, a in ipairs(apps) do if a.stage == i then n = n + 1 end end
            K.rrect(bb, cx + 4, y + 6, cw - 8, 56, SC[i], 12)
            K.drawText(bb, sname .. " " .. n, 20, cx + 4, y + 6, cw - 8, 56, i == 1 and K.BLACK or K.WHITE, true)
            local yy = y + 72
            for _, a in ipairs(apps) do
                if a.stage == i then
                    if yy + 100 > y + h then K.drawText(bb, "…", 30, cx, yy, cw, 40, K.DARK) break end
                    K.rbox(bb, cx + 4, yy, cw - 8, 96, K.WHITE, SC[i], 3, 10)
                    K.drawWrapped(bb, a.company, 20, cx + 12, yy + 8, cw - 24, K.BLACK, true)
                    K.drawWrapped(bb, a.role, 16, cx + 12, yy + 40, cw - 24, K.DARK)
                    K.drawTextL(bb, a.d:sub(6), 14, cx + 12, yy + 74, K.GRAY)
                    a._box = { cx, yy, cw, 96 }
                    yy = yy + 104
                end
            end
        end
    end
    local function tap(tx, ty)
        for i, a in ipairs(apps) do
            local b = a._box
            if b and tx >= b[1] and tx < b[1] + b[3] and ty >= b[2] and ty < b[2] + b[4] then
                K.choose(a.company .. " — " .. a.role, { "Move to next stage ▶", "Move back ◀", "Rejected", "Notes…", "Delete" }, function(j)
                    if j == 1 then a.stage = math.min(4, a.stage + 1); a.d = K.today()
                    elseif j == 2 then a.stage = math.max(1, a.stage - 1)
                    elseif j == 3 then a.stage = 5; a.d = K.today()
                    elseif j == 4 then K.input("Notes for " .. a.company, "contacts, salary, interview dates…", function(t) a.notes = t; save() end, a.notes or "", false, true) return
                    else table.remove(apps, i) end
                    save(); G.redraw()
                end)
                return
            end
        end
    end
    G = K.game{ title = "Job Hunt", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Job", callback = function() K.form("New job", { { "Company", "" }, { "Role", "" }, { "Stage (1 wishlist, 2 applied)", "2", num = true } }, function(v)
              if v[1] == "" then return end
              apps[#apps + 1] = { company = v[1], role = v[2], stage = K.clamp(tonumber(v[3]) or 2, 1, 5), d = K.today() }; save(); G.redraw()
          end) end },
          { text = "Stats", callback = function()
              local c = {}
              for _, a in ipairs(apps) do c[a.stage] = (c[a.stage] or 0) + 1 end
              local applied = #apps - (c[1] or 0)
              K.viewer("Pipeline", string.format("Applications sent: %d\nInterviews reached: %d\nOffers: %d\nRejections: %d\n\nInterview rate: %s%%", applied, (c[3] or 0) + (c[4] or 0), c[4] or 0, c[5] or 0, applied > 0 and K.fmt(((c[3] or 0) + (c[4] or 0)) * 100 / applied, 0) or "0"))
          end } } } }
    G.set("Tap a card to move it along"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_jobhunt", is_doc_only = false }

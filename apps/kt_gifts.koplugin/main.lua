-- Gift Planner: Plan presents per person with budgets: ideas, bought, wrapped, given — colour-coded
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gifts = function(on_close)
    local K = require("ktkit")
    local st = K.settings("gifts")
    local people = st:readSetting("people") or { { name = "Mum", budget = 60, gifts = {} }, { name = "Dad", budget = 60, gifts = {} } }
    local G
    local STAT = { "idea", "bought", "wrapped", "given" }
    local SC = { idea = K.C.lblue, bought = K.C.orange, wrapped = K.C.purple, given = K.C.green }
    local function save() st:saveSetting("people", people); st:flush() end
    local function spent(p) local s = 0 for _, g in ipairs(p.gifts) do if g.status ~= "idea" then s = s + (tonumber(g.price) or 0) end end return s end
    local function geom(w, h) return math.floor(math.min(240, (h - 100) / math.max(1, #people))) end
    local function paint(bb, x, y, w, h)
        local tb, ts = 0, 0
        for _, p in ipairs(people) do tb = tb + (tonumber(p.budget) or 0); ts = ts + spent(p) end
        K.drawText(bb, string.format("Spent %s of %s budget", K.fmt(ts, 2), K.fmt(tb, 2)), 30, x, y + 4, w, 44, ts > tb and K.C.red or K.C.green, true)
        local rh = geom(w, h)
        for i, p in ipairs(people) do
            local ry = y + 56 + (i - 1) * rh
            local col = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.rbox(bb, x + 14, ry + 6, w - 28, rh - 12, K.WHITE, col, 4, 16)
            K.drawTextL(bb, p.name, 30, x + 34, ry + 14, col, true)
            local sp = spent(p)
            local s = K.fmt(sp, 2) .. " / " .. K.fmt(tonumber(p.budget) or 0, 2)
            K.drawTextL(bb, s, 24, x + w - 40 - K.textWidth(s, 24, true), ry + 18, sp > (tonumber(p.budget) or 0) and K.C.red or K.DARK, true)
            local bw = w - 68
            K.rrect(bb, x + 34, ry + 58, bw, 14, K.LIGHT, 7)
            K.rrect(bb, x + 34, ry + 58, math.max(14, math.floor(bw * math.min(1, sp / math.max(1, tonumber(p.budget) or 1)))), 14, sp > (tonumber(p.budget) or 0) and K.C.red or col, 7)
            -- gift chips, wrapping onto as many lines as the card has room for, then "+N more"
            local gx, gy = x + 34, ry + 84
            local lines = math.max(1, math.floor((rh - 96) / 42))
            local line = 1
            if #p.gifts == 0 then K.drawTextL(bb, "No gifts yet — tap to add an idea", 24, gx, gy + 2, K.GRAY) end
            for n, g in ipairs(p.gifts) do
                local label = g.what:sub(1, 22)
                local gw = K.textWidth(label, 22) + 28
                if gx + gw > x + w - 30 then
                    if line >= lines then
                        K.drawTextL(bb, "+" .. (#p.gifts - n + 1) .. " more", 22, gx, gy + 4, K.DARK, true); break
                    end
                    line = line + 1; gx, gy = x + 34, gy + 42
                end
                K.rrect(bb, gx, gy, gw, 36, SC[g.status] or K.LIGHT, 18)
                K.drawText(bb, label, 22, gx, gy, gw, 36, g.status == "idea" and K.BLACK or K.WHITE, true)
                gx = gx + gw + 8
            end
        end
        local lx = x + 20
        for _, sname in ipairs(STAT) do
            K.rrect(bb, lx, y + h - 40, 30, 30, SC[sname], 15); K.drawTextL(bb, sname, 26, lx + 38, y + h - 42, K.BLACK)
            lx = lx + math.floor((w - 40) / 4)
        end
    end
    local function personMenu(p)
        local items = { "＋ Add gift idea", "Edit budget / name", "Remove person" }
        for _, g in ipairs(p.gifts) do items[#items + 1] = g.what .. " — " .. g.status .. ((g.price and g.price ~= 0) and (" · " .. K.fmt(tonumber(g.price) or 0, 2)) or "") end
        K.choose(p.name, items, function(j)
            if j == 1 then K.form("Gift for " .. p.name, { { "Gift", "" }, { "Price", "", num = true } }, function(v) if v[1] ~= "" then p.gifts[#p.gifts + 1] = { what = v[1], price = tonumber(v[2]) or 0, status = "idea" }; save(); G.redraw() end end)
            elseif j == 2 then K.form("Person", { { "Name", p.name }, { "Budget", p.budget, num = true } }, function(v) p.name = v[1]; p.budget = tonumber(v[2]) or 0; save(); G.redraw() end)
            elseif j == 3 then K.confirm("Remove " .. p.name .. "?", function() for k, q in ipairs(people) do if q == p then table.remove(people, k) end end save(); G.redraw() end, "Remove")
            else
                local g = p.gifts[j - 3]
                K.choose(g.what, { "Mark: idea", "Mark: bought", "Mark: wrapped", "Mark: given", "Delete" }, function(k)
                    if k <= 4 then g.status = STAT[k] else for n, q in ipairs(p.gifts) do if q == g then table.remove(p.gifts, n) end end end
                    save(); G.redraw()
                end)
            end
        end)
    end
    local function tap(tx, ty)
        local rh = geom(G.bw, G.bh)
        local i = math.floor((ty - 56) / rh) + 1
        if ty >= 56 and people[i] then personMenu(people[i]) end
    end
    G = K.game{ title = "Gift Planner", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Person", callback = function() K.form("New person", { { "Name", "" }, { "Budget", 50, num = true } }, function(v) if v[1] ~= "" then people[#people + 1] = { name = v[1], budget = tonumber(v[2]) or 0, gifts = {} }; save(); G.redraw() end end) end },
          { text = "Shopping list", callback = function()
              local t = {}
              for _, p in ipairs(people) do for _, g in ipairs(p.gifts) do if g.status == "idea" then t[#t + 1] = "☐ " .. g.what .. " (" .. p.name .. ")" .. ((tonumber(g.price) or 0) > 0 and (" ~" .. K.fmt(tonumber(g.price), 2)) or "") end end end
              K.viewer("Still to buy", #t > 0 and table.concat(t, "\n") or "Everything is bought! ✓")
          end } } } }
    G.set("Tap a person to add gifts and update their status"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gifts", is_doc_only = false }

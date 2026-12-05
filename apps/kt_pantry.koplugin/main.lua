-- Pantry: Track food and expiry dates; colour shows what to use first (red expired, orange soon)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pantry = function(on_close)
    local K = require("ktkit")
    local st = K.settings("pantry")
    local items = st:readSetting("items") or {}
    local page = 1
    local G
    local PER = 9
    local function save() st:saveSetting("items", items); st:flush() end
    local function left(it) return (K.dayNum(it.exp) or 99999) - K.dayNum(K.today()) end
    local function sortIt() table.sort(items, function(a, b) return left(a) < left(b) end) end
    local function colOf(d) if d < 0 then return K.C.red, "expired " .. (-d) .. "d ago" elseif d == 0 then return K.C.red, "today" elseif d <= 3 then return K.C.orange, "in " .. d .. "d" elseif d <= 7 then return K.C.yellow, "in " .. d .. "d" end return K.C.green, "in " .. d .. "d" end
    local function paint(bb, x, y, w, h)
        sortIt()
        if #items == 0 then K.empty(bb, x, y, w, h, "◫", "Pantry is empty", "Tap ＋ Add for food with an expiry date; the ones to use soon rise to the top.") return end
        local pages = math.max(1, math.ceil(#items / PER))
        page = math.min(page, pages)
        local rh = math.floor((h - 40) / PER)
        for k = 1, PER do
            local it = items[(page - 1) * PER + k]
            if not it then break end
            local ry = y + (k - 1) * rh
            local d = left(it)
            local c, txt = colOf(d)
            K.rbox(bb, x + 14, ry + 6, w - 28, rh - 12, K.WHITE, c, 4, 14)
            K.rrect(bb, x + 14, ry + 6, 24, rh - 12, c, 12)
            K.drawTextL(bb, it.name .. ((it.qty and it.qty ~= "") and ("  ×" .. it.qty) or ""), 30, x + 56, ry + rh / 2 - 22, K.BLACK, true)
            K.drawTextL(bb, it.exp, 20, x + 56, ry + rh / 2 + 12, K.DARK)
            K.drawTextL(bb, txt, 26, x + w - 40 - K.textWidth(txt, 26, true), ry + rh / 2 - 18, c, true)
        end
        K.drawText(bb, "Page " .. page .. " / " .. pages, 22, x, y + h - 34, w, 30, K.DARK)
    end
    local function add()
        K.form("Add food", { { "Item", "" }, { "Expires (YYYY-MM-DD) or days from now", "7" }, { "Quantity (optional)", "" } }, function(v)
            if v[1] == "" then return end
            local e = v[2]
            if not K.dayNum(e) then local n = tonumber(e) or 7; e = K.ymd(K.dayNum(K.today()) + math.floor(n)) end
            items[#items + 1] = { name = v[1], exp = e, qty = v[3] }
            save(); G.redraw()
        end)
    end
    local function tap(tx, ty)
        local rh = math.floor((G.bh - 40) / PER)
        local idx = (page - 1) * PER + math.floor(ty / rh) + 1
        local it = items[idx]
        if not it then return end
        K.choose(it.name, { "Used it up (remove)", "Edit", "+3 days (opened later)" }, function(j)
            if j == 1 then table.remove(items, idx)
            elseif j == 2 then K.form("Edit", { { "Item", it.name }, { "Expires (YYYY-MM-DD)", it.exp }, { "Quantity", it.qty or "" } }, function(v) it.name = v[1]; if K.dayNum(v[2]) then it.exp = v[2] end it.qty = v[3]; save(); G.redraw() end) return
            else it.exp = K.ymd(K.dayNum(it.exp) + 3) end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Pantry", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "＋ Add", callback = add }, { text = "◀", callback = function() page = math.max(1, page - 1); G.redraw() end }, { text = "▶", callback = function() page = page + 1; G.redraw() end },
          { text = "Use soon", callback = function()
              local t = {}
              for _, it in ipairs(items) do if left(it) <= 3 then t[#t + 1] = it.name .. " — " .. select(2, colOf(left(it))) end end
              K.viewer("Use these first", #t > 0 and table.concat(t, "\n") or "Nothing expires in the next 3 days. ✓")
          end } } } }
    G.set(#items .. " items · soonest first"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pantry", is_doc_only = false }

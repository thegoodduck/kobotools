-- Reading Challenge: Yearly book goal with a colour shelf of finished books and pace tracking
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.readchallenge = function(on_close)
    local K = require("ktkit")
    local st = K.settings("readchallenge")
    local year = tostring(os.date("%Y"))
    local data = st:readSetting("data") or {}
    data[year] = data[year] or { goal = 24, books = {} }
    local G
    local function D() return data[year] end
    local function save() st:saveSetting("data", data); st:flush() end
    local function paint(bb, x, y, w, h)
        local d = D()
        local n = #d.books
        local doy = tonumber(os.date("%j"))
        local expected = d.goal * (year == os.date("%Y") and doy / 365 or 1)
        K.drawText(bb, string.format("%d of %d books", n, d.goal), 56, x, y, w, 80, K.C.navy, true)
        local ahead = n - expected
        K.drawText(bb, (ahead >= 0 and string.format("%.1f books ahead of pace", ahead) or string.format("%.1f books behind pace", -ahead)), 30, x, y + 80, w, 44, ahead >= 0 and K.C.green or K.C.red, true)
        K.fill(bb, x + 20, y + 140, w - 40, 30, K.GRAY_E)
        K.fill(bb, x + 20, y + 140, math.floor((w - 40) * math.min(1, n / math.max(1, d.goal))), 30, K.C.green)
        K.fill(bb, x + 20 + math.floor((w - 40) * math.min(1, expected / math.max(1, d.goal))), y + 132, 4, 46, K.C.red)
        -- shelf
        local sy = y + 210
        local bw = 46
        local per = math.floor((w - 40) / bw)
        for i, b in ipairs(d.books) do
            local col, row = (i - 1) % per, math.floor((i - 1) / per)
            local hgt = 150 + ((#b.t * 7) % 60)
            local bx, by = x + 20 + col * bw, sy + row * 240 + (220 - hgt)
            K.fill(bb, bx, by, bw - 4, hgt, K.SEQ[(i - 1) % #K.SEQ + 1])
            K.fill(bb, bx + 6, by + 14, bw - 16, 4, K.WHITE)
        end
        for r = 0, 2 do K.fill(bb, x + 10, sy + 220 + r * 240, w - 20, 10, K.C.brown) end
    end
    G = K.game{ title = "Reading Challenge " .. year, color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "＋ Finished a book", bg = K.C.lgreen, callback = function() K.form("Finished book", { { "Title", "" }, { "Author", "" } }, function(v)
            if v[1] ~= "" then table.insert(D().books, { t = v[1], a = v[2], d = K.today() }); save(); G.redraw() end end) end },
          { text = "Goal…", callback = function() K.input("Books this year", "", function(t) D().goal = math.max(1, math.floor(tonumber(t) or D().goal)); save(); G.redraw(true) end, tostring(D().goal), true) end },
          { text = "List", callback = function()
            local t = {} for i, b in ipairs(D().books) do t[i] = i .. ". " .. b.t .. (b.a ~= "" and (" — " .. b.a) or "") .. "  (" .. b.d .. ")" end
            K.viewer("Books " .. year, #t > 0 and table.concat(t, "\n") or "None yet") end },
          { text = "Undo", callback = function() table.remove(D().books); save(); G.redraw(true) end } } } }
    G.set("Red marker = where you should be by today"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_readchallenge", is_doc_only = false }

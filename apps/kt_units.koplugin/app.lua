-- kobotools: unit converter
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local CATS = dofile(plugin_dir .. "/unitdata.lua")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Blitbuffer = require("ffi/blitbuffer")

    local settings = UI.settings(KT, "units")
    local st = settings:readSetting("state")
    if type(st) ~= "table" then st = {} end
    if type(st.pick) ~= "table" then st.pick = {} end   -- per category: { from = idx, to = idx }
    if type(st.value) ~= "string" then st.value = "1" end
    local view = st.cat and "conv" or "cats"
    local picking, page = nil, 1
    local app

    local function save() settings:saveSetting("state", st); settings:flush() end

    local function cat() for _, c in ipairs(CATS) do if c.id == st.cat then return c end end end
    local function sel(c)
        local p = st.pick[c.id]
        if type(p) ~= "table" then p = { from = 1, to = math.min(2, #c.units) }; st.pick[c.id] = p end
        local function bad(i) return type(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > #c.units end
        if bad(p.from) then p.from = 1 end
        if bad(p.to) then p.to = 1 end
        return p
    end

    local function toCelsius(v, u)
        if u == 1 then return v elseif u == 2 then return (v - 32) * 5 / 9
        elseif u == 3 then return v - 273.15 else return (v - 491.67) * 5 / 9 end
    end
    local function fromCelsius(c, u)
        if u == 1 then return c elseif u == 2 then return c * 9 / 5 + 32
        elseif u == 3 then return c + 273.15 else return (c + 273.15) * 9 / 5 end
    end
    local function convert(c, v, from, to)
        if c.special == "temp" then return fromCelsius(toCelsius(v, from), to) end
        return v * c.units[from][3] / c.units[to][3]
    end

    local function fmt(v)
        if v ~= v or v == math.huge or v == -math.huge then return "n/a" end
        if math.abs(v) < 1e-12 then return "0" end
        local a = math.abs(v)
        local s
        if a >= 1e12 or a < 1e-4 then
            s = string.format("%.7g", v)
            local m, e = s:match("^(.-)e([%+%-]%d+)$")
            if m then s = m .. "e" .. tonumber(e) end
        else
            s = string.format("%.9g", v)
            if s:find("e") then s = string.format("%.0f", v) end
        end
        return s
    end

    local function press(k)
        local v = st.value
        if k == "C" then v = "0"
        elseif k == "DEL" then
            v = v:sub(1, -2)
            if v == "" or v == "-" then v = "0" end
        elseif k == "NEG" then
            if v:sub(1, 1) == "-" then v = v:sub(2) else v = (v == "0" or v == "0.") and v or "-" .. v end
        elseif k == "." then
            if not v:find("%.") then v = v .. "." end
        else
            if #v:gsub("[%-%.]", "") >= 15 then return end
            if v == "0" then v = k elseif v == "-0" then v = "-" .. k else v = v .. k end
        end
        st.value = v
        save()
        app:rebuild()
    end

    local function buildCats(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local gap = 16
        local cw = math.floor((inner - gap) / 2)
        local ch = math.floor((bh - 40 - 4 * gap) / 5) - 4
        local rows = {}
        for i = 1, #CATS, 2 do
            local r = {}
            for j = i, math.min(i + 1, #CATS) do
                local c = CATS[j]
                table.insert(r, UI.btn{ text = c.name, w = cw, h = ch, size = 36,
                    cb = function() st.cat = c.id; view = "conv"; save(); app:rebuild() end })
            end
            table.insert(rows, UI.hrow(r, gap))
        end
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(24), UI.vcol(rows, gap) }, 0) }
    end

    local function buildPick(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local c = cat()
        local p = sel(c)
        local cur = p[picking]
        local row_h = 120
        local per = math.max(1, math.floor((bh - 90 - 100 - 80) / row_h))
        local pages = math.max(1, math.ceil(#c.units / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#c.units, page * per) do
            local u = c.units[i]
            local label = UI.hrow({
                UI.text((i == cur and "\u{2022} " or "") .. u[1], 34, { bold = i == cur, max_width = inner - 260 }),
                UI.hspace(16),
                UI.text(u[2], 30, { fg = UI.GRAY }),
            }, 0)
            table.insert(rows, UI.vcol({
                UI.tappable(label, inner, row_h - 4, function()
                    p[picking] = i; picking = nil; save(); app:rebuild()
                end),
                UI.hline(inner),
            }, 0))
        end
        local top = UI.btn{ text = "< Back", w = inner, h = 90, size = 28,
            cb = function() picking = nil; app:rebuild() end }
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), top, UI.vspace(10), UI.fixed(UI.vcol(rows, 0), inner, per * row_h),
                UI.vspace(8), UI.pager(inner, 100, page, pages, function(pg) page = pg; app:rebuild() end) }, 0) }
    end

    local function buildConv(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local c = cat()
        local p = sel(c)
        local v = tonumber(st.value) or 0
        local from_u, to_u = c.units[p.from], c.units[p.to]
        local res = fmt(convert(c, v, p.from, p.to))
        local gap = 12

        local function unitBtn(which, u)
            return UI.btn{ text = u[1] .. " (" .. u[2] .. ")", w = inner, h = 84, size = 28,
                cb = function() picking = which; page = math.ceil(p[which] / 6); if page < 1 then page = 1 end; app:rebuild() end }
        end
        local function valueBox(txt, bold, fg)
            return UI.fixed(UI.text(txt, 46, { bold = bold, max_width = inner - 10, fg = fg }), inner, 100)
        end
        local top = UI.hrow({
            UI.btn{ text = "< Categories", w = math.floor(inner * 0.55), h = 80, size = 26,
                cb = function() view = "cats"; app:rebuild() end },
            UI.btn{ text = "Swap \u{21c5}", w = inner - math.floor(inner * 0.55) - gap, h = 80, size = 26,
                cb = function() p.from, p.to = p.to, p.from; save(); app:rebuild() end },
        }, gap)

        local display = UI.vcol({
            UI.text("From", 22, { fg = UI.GRAY }),
            valueBox(st.value, true),
            unitBtn("from", from_u),
            UI.vspace(10),
            UI.text("To", 22, { fg = UI.GRAY }),
            valueBox(res, true, UI.BLACK),
            unitBtn("to", to_u),
        }, 4)

        local used = 14 + 80 + gap + display:getSize().h + 16 + 44
        local kh = math.floor((bh - used - 3 * gap) / 4)
        local kw = math.floor((inner - 3 * gap) / 4)
        local function key(label, o)
            o = o or {}
            return UI.btn{ text = label, w = o.span and (kw * o.span + gap * (o.span - 1)) or kw, h = kh,
                size = 40, bg = o.bg, cb = function() press(o.key or label) end }
        end
        local GR = Blitbuffer.COLOR_GRAY_E
        local layout = {
            { key("7"), key("8"), key("9"), key("\u{232b}", { key = "DEL", bg = GR }) },
            { key("4"), key("5"), key("6"), key("C", { bg = GR }) },
            { key("1"), key("2"), key("3"), key("\u{b1}", { key = "NEG", bg = GR }) },
            { key("0", { span = 2 }), key(".") },
        }
        table.insert(layout[4], UI.btn{ text = "", w = kw, h = kh, enabled = false })
        local rows = {}
        for _, r in ipairs(layout) do table.insert(rows, UI.hrow(r, gap)) end
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), top, UI.vspace(gap), display, UI.vspace(16), UI.vcol(rows, gap) }, 0) }
    end

    app = UI.app{
        title = "Units",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            if picking then
                a.title = "Pick unit"
                return buildPick(bw, bh)
            elseif view == "conv" and cat() then
                a.title = cat().name
                return buildConv(bw, bh)
            end
            view = "cats"
            a.title = "Unit converter"
            return buildCats(bw, bh)
        end,
    }
end

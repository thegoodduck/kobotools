-- kobotools: scientific calculator with history
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Parser = dofile(plugin_dir .. "/exprparser.lua")
    local Geom = require("ui/geometry")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local RightContainer = require("ui/widget/container/rightcontainer")
    local Blitbuffer = require("ffi/blitbuffer")

    local settings = UI.settings(KT, "calc")
    local history = settings:readSetting("history")
    if type(history) ~= "table" then history = {} end
    local deg = settings:readSetting("deg")
    if deg == nil then deg = true end
    local ans = tonumber(settings:readSetting("ans")) or 0

    local expr = ""       -- expression being typed
    local result = nil    -- string shown big
    local fresh = false   -- last action was "=": next digit starts over
    local view = "calc"
    local hist_page = 1
    local app

    local function save()
        settings:saveSetting("history", history)
        settings:saveSetting("deg", deg)
        settings:saveSetting("ans", ans)
        settings:flush()
    end

    local function evalNow()
        return Parser.eval(expr, { deg = deg, ans = ans })
    end

    local OPS = { ["+"] = true, ["\u{2212}"] = true, ["\u{d7}"] = true, ["\u{f7}"] = true, ["^"] = true }
    local function lastChar() return expr:match("[%z\1-\127\194-\244][\128-\191]*$") or "" end

    local display_h = 300
    local function refreshDisplay() app:rebuild() end

    local function press(key)
        if key == "C" then
            expr = ""; result = nil; fresh = false
        elseif key == "DEL" then
            if fresh then expr = ""; result = nil; fresh = false
            else
                expr = expr:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")
                -- also drop a function name left dangling, e.g. "sin(" -> ""
                local f = expr:match("(%a+)%($")
                local _ = f
                result = nil
            end
        elseif key == "=" then
            if expr == "" then return end
            local v, err = evalNow()
            if v then
                result = Parser.format(v)
                ans = v
                table.insert(history, 1, { expr = expr, res = result })
                while #history > 20 do table.remove(history) end
                fresh = true
                save()
            else
                result = "Error: " .. tostring(err)
            end
        elseif key == "DEG" then
            deg = not deg; save()
        elseif key == "HIST" then
            view = "hist"; hist_page = 1
        else
            local ins = key
            local isop = OPS[key]
            if fresh then
                if isop or key == "%" then
                    expr = result or ""
                elseif key ~= "Ans" or true then
                    expr = ""
                end
                fresh = false
                result = nil
            end
            if ins == "Ans" then
                ins = Parser.format(ans)
                -- after a number, ")" or a constant, Ans multiplies: "2" Ans(=5) is 2(5), not 25
                local lc = lastChar()
                if lc:match("^[%d%.%)%%e]$") or lc == "\u{3c0}" then ins = "(" .. ins .. ")" end
            end
            if isop and expr == "" and key ~= "\u{2212}" then return end
            if isop and OPS[lastChar()] and key ~= "\u{2212}" then
                expr = expr:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")
            end
            expr = expr .. ins
            result = nil
        end
        app:rebuild()
    end

    local function funcKey(name) return function() press(name .. "(") end end

    local function buildCalc(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        -- display
        local live = nil
        if expr ~= "" and not result then
            local v = evalNow()
            if v then live = Parser.format(v) end
        end
        local expr_txt = expr == "" and "0" or expr
        -- keep the tail of long expressions visible
        local shown = expr_txt
        local line1 = UI.text(shown, 44, { max_width = inner, bold = false,
            fg = expr == "" and UI.GRAY or UI.BLACK })
        local big = result or live or ""
        local line2 = UI.text(big, #big > 11 and 60 or 72, { bold = true, max_width = inner,
            fg = result and UI.BLACK or Blitbuffer.COLOR_GRAY_7 })
        -- truncate the left side of overly long expressions
        local function shorten(s)
            local t = s
            while #t > 3 do
                local w = UI.text(t, 44, {}):getSize().w
                if w <= inner then return t end
                t = "\u{2026}" .. (t:sub(#t - math.max(1, #t - 6) + 1):gsub("^[\128-\191]+", "")) -- never start inside a UTF-8 character
            end
            return t
        end
        local max_probe = UI.text(expr_txt, 44, {}):getSize().w
        if max_probe > inner then
            line1 = UI.text(shorten(expr_txt), 44, { max_width = inner })
        end
        local mode = UI.text(deg and "DEG" or "RAD", 24, { fg = UI.GRAY })
        local disp = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({
                UI.vspace(10),
                UI.fixed(RightContainer:new{ dimen = Geom:new{ w = inner, h = 70 }, line1 }, inner, 80),
                UI.fixed(RightContainer:new{ dimen = Geom:new{ w = inner, h = 110 }, line2 }, inner, 120),
                UI.hline(inner, UI.GRAY),
            }, 0) }
        local disp_box = UI.fixed(disp, bw, display_h - 80)

        -- keypad
        local gap = 12
        local cols = 5
        local kw = math.floor((inner - gap * (cols - 1)) / cols)
        local rows_n = 7
        local kh = math.floor((bh - (display_h - 80) - gap * (rows_n + 1)) / rows_n)
        local function key(label, o)
            o = o or {}
            return UI.btn{
                text = label, w = o.span and (kw * o.span + gap * (o.span - 1)) or kw, h = kh,
                size = o.size or (o.dark and 44 or 40), dark = o.dark, bg = o.bg, cb = o.cb or function() press(o.key or label) end,
            }
        end
        local GR = Blitbuffer.COLOR_GRAY_E
        local D = "\u{2212}"
        local layout = {
            { key(deg and "DEG" or "RAD", { key = "DEG", size = 28, bg = GR }), key("sin", { cb = funcKey("sin"), size = 30, bg = GR }),
              key("cos", { cb = funcKey("cos"), size = 30, bg = GR }), key("tan", { cb = funcKey("tan"), size = 30, bg = GR }),
              key("\u{232b}", { key = "DEL", size = 36, bg = GR }) },
            { key("ln", { cb = funcKey("ln"), size = 30, bg = GR }), key("log", { cb = funcKey("log"), size = 30, bg = GR }),
              key("\u{221a}", { cb = funcKey("\u{221a}"), bg = GR }), key("^", { bg = GR }), key("C", { bg = GR }) },
            { key("\u{3c0}", { bg = GR }), key("e", { bg = GR }), key("(", { bg = GR }), key(")", { bg = GR }),
              key("\u{f7}", { dark = true }) },
            { key("7"), key("8"), key("9"), key("%", { bg = GR }), key("\u{d7}", { dark = true }) },
            { key("4"), key("5"), key("6"), key("Hist", { key = "HIST", size = 28, bg = GR }), key(D, { dark = true }) },
            { key("1"), key("2"), key("3"), key("Ans", { size = 28, bg = GR }), key("+", { dark = true }) },
            { key("0", { span = 2 }), key("."), key("=", { span = 2, dark = true, size = 44 }) },
        }
        local vg = {}
        for _, r in ipairs(layout) do table.insert(vg, UI.hrow(r, gap)) end
        local pad = FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol(vg, gap) }
        return UI.vcol({ disp_box, UI.vspace(gap), pad }, 0)
    end

    local function buildHist(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local row_h = 175
        local rows = {}
        local per = math.max(1, math.floor((bh - 90 - 100 - 130 - 100) / row_h))
        local pages = math.max(1, math.ceil(#history / per))
        if hist_page > pages then hist_page = pages end
        for i = (hist_page - 1) * per + 1, math.min(#history, hist_page * per) do
            local h = history[i]
            local label = UI.vcol({
                UI.text(h.expr, 28, { max_width = inner - 20, bold = false, fg = UI.GRAY }),
                UI.text("= " .. h.res, 38, { max_width = inner - 20, bold = true }),
            }, 2)
            table.insert(rows, UI.vcol({
                UI.tappable(label, inner, row_h - 4, function()
                    expr = h.res; result = nil; fresh = false; view = "calc"; app:rebuild()
                end),
                UI.hline(inner),
            }, 0))
        end
        if #history == 0 then table.insert(rows, UI.text("No results yet.", 32, { fg = UI.GRAY })) end
        local top = UI.hrow({
            UI.btn{ text = "< Back", w = math.floor(inner * 0.5) - 6, h = 90, size = 28,
                cb = function() view = "calc"; app:rebuild() end },
            UI.btn{ text = "Clear history", w = inner - math.floor(inner * 0.5) - 6, h = 90, size = 28,
                enabled = #history > 0, cb = function() history = {}; save(); app:rebuild() end },
        }, 12)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), top, UI.vspace(10),
                UI.text("Last " .. #history .. " results (tap to reuse)", 24, { fg = UI.GRAY }),
                UI.vspace(6), UI.fixed(UI.vcol(rows, 0), inner, per * row_h),
                UI.vspace(8), UI.pager(inner, 100, hist_page, pages, function(p) hist_page = p; app:rebuild() end) }, 0) }
    end

    app = UI.app{
        title = "Calculator",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            a.title = view == "hist" and "History" or "Calculator"
            return view == "hist" and buildHist(bw, bh) or buildCalc(bw, bh)
        end,
    }
end

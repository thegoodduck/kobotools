-- RPN Calculator: Reverse Polish notation calculator with a visible stack, like classic HP calculators
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rpncalc = function(on_close)
    local K = require("ktkit")
    local stack, entry = {}, ""
    local G
    local function push() if entry ~= "" then stack[#stack + 1] = tonumber(entry) or 0; entry = "" end end
    local function op(f, n)
        push()
        if #stack < n then G.set("Need " .. n .. " values on the stack"); return end
        local args = {}
        for i = n, 1, -1 do args[i] = table.remove(stack) end
        local ok, r = pcall(f, table.unpack and table.unpack(args) or unpack(args))
        stack[#stack + 1] = ok and r or 0
        G.redraw()
    end
    local function paint(bb, x, y, w, h)
        local rows = 5
        local rh = math.floor(h / (rows + 1))
        for i = 1, rows do
            local v = stack[#stack - rows + i]
            K.rbox(bb, x, y + (i - 1) * rh + 4, w, rh - 8, K.C.lteal, false, 0, 10)
            K.drawTextL(bb, ({ "T", "Z", "Y", "X", "" })[i] or "", 26, x + 10, y + (i - 1) * rh + 14, K.DARK)
            if v then local s = K.fmt(v, 8); K.drawTextL(bb, s, 44, x + w - 30 - K.textWidth(s, 44), y + (i - 1) * rh + math.floor(rh / 2) - 26, K.BLACK, true) end
        end
        K.rbox(bb, x, y + rows * rh + 4, w, rh - 8, K.WHITE, K.C.teal, 3, 10)
        K.drawTextL(bb, entry == "" and "_" or entry, 50, x + w - 40 - K.textWidth(entry == "" and "_" or entry, 50), y + rows * rh + math.floor(rh / 2) - 28, K.C.teal, true)
    end
    local function key(k) return { text = k, callback = function() entry = entry .. k; G.redraw() end } end
    G = K.game{ title = "RPN Calculator", color = K.C.teal, paint = paint, on_close = on_close, btn_px = 36, rows = {
        { key("7"), key("8"), key("9"), { text = "÷", callback = function() op(function(a, b) return a / b end, 2) end }, { text = "√", callback = function() op(math.sqrt, 1) end } },
        { key("4"), key("5"), key("6"), { text = "×", callback = function() op(function(a, b) return a * b end, 2) end }, { text = "yˣ", callback = function() op(function(a, b) return a ^ b end, 2) end } },
        { key("1"), key("2"), key("3"), { text = "−", callback = function() op(function(a, b) return a - b end, 2) end }, { text = "1/x", callback = function() op(function(a) return 1 / a end, 1) end } },
        { key("0"), key("."), { text = "±", callback = function() if entry ~= "" then entry = entry:sub(1, 1) == "-" and entry:sub(2) or ("-" .. entry) elseif #stack > 0 then stack[#stack] = -stack[#stack] end G.redraw() end },
          { text = "+", callback = function() op(function(a, b) return a + b end, 2) end }, { text = "Enter", bg = K.C.lteal, callback = function() if entry == "" and #stack > 0 then stack[#stack + 1] = stack[#stack] else push() end G.redraw() end } },
        { { text = "Drop", callback = function() if entry ~= "" then entry = "" else table.remove(stack) end G.redraw() end },
          { text = "Swap", callback = function() push(); local n = #stack; if n >= 2 then stack[n], stack[n - 1] = stack[n - 1], stack[n] end G.redraw() end },
          { text = "⌫", callback = function() entry = entry:sub(1, -2); G.redraw() end }, { text = "Clear", callback = function() stack, entry = {}, ""; G.redraw() end } } } }
    G.set("Type a number, Enter, type another, then an operator"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rpncalc", is_doc_only = false }

-- Truth Table: Type a Boolean expression (a and not b, a xor b or c) and get its colour truth table and minterms
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.truthtable = function(on_close)
    local K = require("ktkit")
    local st = K.settings("truthtable")
    local expr = st:readSetting("expr", "(a and b) or (not a and c)")
    local rows, vars, err
    local G
    local function compile(src)
        local toks = {}
        local s = src:lower()
        local i = 1
        while i <= #s do
            local ch = s:sub(i, i)
            if ch:match("%s") then i = i + 1
            elseif ch:match("[a-z]") then
                local w = s:match("^[a-z]+", i)
                if w == "and" or w == "or" or w == "not" or w == "xor" or w == "nand" or w == "nor" then toks[#toks + 1] = w
                elseif #w == 1 then toks[#toks + 1] = { var = w }
                else error("Unknown word: " .. w) end
                i = i + #w
            elseif ch == "&" or ch == "*" then toks[#toks + 1] = "and"; i = i + 1
            elseif ch == "|" or ch == "+" then toks[#toks + 1] = "or"; i = i + 1
            elseif ch == "!" or ch == "~" or ch == "'" then toks[#toks + 1] = "not"; i = i + 1
            elseif ch == "^" then toks[#toks + 1] = "xor"; i = i + 1
            elseif ch == "(" or ch == ")" then toks[#toks + 1] = ch; i = i + 1
            elseif ch == "0" or ch == "1" then toks[#toks + 1] = { const = ch == "1" }; i = i + 1
            else error("Unexpected character: " .. ch) end
        end
        local p = 1
        local orE
        local function atom()
            local t = toks[p]
            if t == "not" then p = p + 1; local a = atom(); return function(e) return not a(e) end end
            if t == "(" then p = p + 1; local e = orE(); if toks[p] ~= ")" then error("Missing )") end p = p + 1; return e end
            if type(t) == "table" and t.var then p = p + 1; return function(e) return e[t.var] end end
            if type(t) == "table" then p = p + 1; return function() return t.const end end
            error("Expression ends unexpectedly")
        end
        local function andE()
            local a = atom()
            while toks[p] == "and" or toks[p] == "nand" do
                local op = toks[p]; p = p + 1; local b = atom(); local l = a
                if op == "and" then a = function(e) return l(e) and b(e) end else a = function(e) return not (l(e) and b(e)) end end
            end
            return a
        end
        local function xorE()
            local a = andE()
            while toks[p] == "xor" do p = p + 1; local b = andE(); local l = a; a = function(e) return l(e) ~= b(e) end end
            return a
        end
        orE = function()
            local a = xorE()
            while toks[p] == "or" or toks[p] == "nor" do
                local op = toks[p]; p = p + 1; local b = xorE(); local l = a
                if op == "or" then a = function(e) return l(e) or b(e) end else a = function(e) return not (l(e) or b(e)) end end
            end
            return a
        end
        local f = orE()
        if p <= #toks then error("Unexpected '" .. tostring(type(toks[p]) == "table" and (toks[p].var or "const") or toks[p]) .. "'") end
        local vs = {}
        local seen = {}
        for _, t in ipairs(toks) do if type(t) == "table" and t.var and not seen[t.var] then seen[t.var] = true; vs[#vs + 1] = t.var end end
        table.sort(vs)
        return f, vs
    end
    local function run()
        err, rows, vars = nil, nil, nil
        local ok, f, vs = pcall(compile, expr)
        if not ok then err = tostring(f):gsub("^.-:%d+: ", "") return end
        if #vs > 6 then err = "Use at most 6 variables" return end
        vars, rows = vs, {}
        for m = 0, 2 ^ #vs - 1 do
            local e = {}
            local bits = {}
            for i, v in ipairs(vs) do local b = math.floor(m / 2 ^ (#vs - i)) % 2 == 1; e[v] = b; bits[i] = b end
            rows[#rows + 1] = { bits, f(e) and true or false, m }
        end
    end
    local function paint(bb, x, y, w, h)
        K.rrect(bb, x + 20, y + 10, w - 40, 60, K.C.lblue, 12)
        K.drawText(bb, expr, 28, x + 20, y + 10, w - 40, 60, K.BLACK, true)
        if err then K.drawText(bb, err, 30, x, y + 100, w, 60, K.C.red, true) return end
        local n = #vars
        local cols = n + 1
        local rh = math.floor(math.min(56, (h - 200) / (#rows + 1)))
        local cw = math.floor(math.min(110, (w - 80) / cols))
        local ox = x + math.floor((w - cw * cols) / 2)
        local oy = y + 90
        for i, v in ipairs(vars) do K.drawText(bb, v, 28, ox + (i - 1) * cw, oy, cw, rh, K.C.navy, true) end
        K.drawText(bb, "out", 26, ox + n * cw, oy, cw, rh, K.C.purple, true)
        local mins = {}
        for r, row in ipairs(rows) do
            local ry = oy + r * rh
            for i, b in ipairs(row[1]) do
                K.box(bb, ox + (i - 1) * cw + 2, ry + 2, cw - 4, rh - 4, b and K.C.lgreen or K.rgb(0xF0, 0xF0, 0xF0), K.LIGHT, 1)
                K.drawText(bb, b and "1" or "0", math.floor(rh * 0.55), ox + (i - 1) * cw, ry, cw, rh, b and K.C.green or K.GRAY, true)
            end
            K.box(bb, ox + n * cw + 2, ry + 2, cw - 4, rh - 4, row[2] and K.C.yellow or K.rgb(0xF0, 0xF0, 0xF0), K.DARK, 2)
            K.drawText(bb, row[2] and "1" or "0", math.floor(rh * 0.6), ox + n * cw, ry, cw, rh, K.BLACK, true)
            if row[2] then mins[#mins + 1] = tostring(row[3]) end
        end
        local ty = oy + (#rows + 1) * rh + 10
        local ones = #mins
        local kind = ones == 0 and "a contradiction (always 0)" or (ones == #rows and "a tautology (always 1)" or (ones .. " of " .. #rows .. " rows are true"))
        K.drawWrapped(bb, "Minterms: Σm(" .. table.concat(mins, ", ") .. ") — " .. kind, 24, x + 20, ty, w - 40, K.DARK)
    end
    run()
    G = K.game{ title = "Truth Table", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "Expression…", callback = function() K.input("Boolean expression", "and or not xor nand nor & | ! ^ ( ) a–f", function(t) expr = t; st:saveSetting("expr", t); st:flush(); run(); G.redraw(true) end, expr) end },
          { text = "Examples…", callback = function()
              local ex = { "(a and b) or (not a and c)", "a xor b xor c", "not (a or b)", "(not a or b) and (a or not b)", "a and (b or c) and not d", "a nand b", "(a | b) & !(a & b)" }
              K.choose("Examples", ex, function(i) expr = ex[i]; st:saveSetting("expr", expr); st:flush(); run(); G.redraw(true) end)
          end } } } }
    G.set("Variables are single letters; up to 6"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_truthtable", is_doc_only = false }

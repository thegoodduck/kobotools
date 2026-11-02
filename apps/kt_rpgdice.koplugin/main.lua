-- RPG Dice: Roll dice with notation like 3d6+2, d20 advantage, d100; history and colours
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rpgdice = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("rpgdice")
    local hist = st:readSetting("hist") or {}
    local G
    local last
    local function roll(expr)
        local total, parts = 0, {}
        expr = expr:lower():gsub("%s", "")
        for sign, n, d, mod in expr:gmatch("([%+%-]?)(%d*)d(%d+)") do end
        local pos = 1
        local s = expr
        local results = {}
        for sign, term in s:gmatch("([%+%-]?)([^%+%-]+)") do
            local mult = sign == "-" and -1 or 1
            local n, d, adv = term:match("^(%d*)d(%d+)(%a*)$")
            if d then
                n = tonumber(n) or 1
                d = tonumber(d)
                local rolls = {}
                if adv == "adv" or adv == "dis" then
                    local a, b = math.random(d), math.random(d)
                    local pick = adv == "adv" and math.max(a, b) or math.min(a, b)
                    rolls = { a, b }
                    total = total + mult * pick
                    parts[#parts + 1] = string.format("d%d %s [%d, %d] → %d", d, adv, a, b, pick)
                else
                    local sum = 0
                    for _ = 1, math.min(n, 100) do local r = math.random(d); rolls[#rolls + 1] = r; sum = sum + r end
                    total = total + mult * sum
                    parts[#parts + 1] = string.format("%dd%d [%s]", n, d, table.concat(rolls, ", "))
                end
                for _, r in ipairs(rolls) do results[#results + 1] = { r, d } end
            elseif tonumber(term) then
                total = total + mult * tonumber(term)
                parts[#parts + 1] = (mult < 0 and "−" or "+") .. term
            end
        end
        return total, table.concat(parts, "  "), results
    end
    local function doRoll(expr)
        local t, detail, res = roll(expr)
        last = { expr = expr, total = t, detail = detail, res = res }
        table.insert(hist, 1, expr .. " = " .. t)
        while #hist > 30 do table.remove(hist) end
        st:saveSetting("hist", hist); st:flush()
        G.set(detail); G.redraw()
    end
    local function paint(bb, x, y, w, h)
        if not last then K.drawText(bb, "Choose dice below", 40, x, y, w, h / 2, K.GRAY) return end
        K.drawText(bb, last.expr, 40, x, y + 10, w, 60, K.DARK, true)
        K.drawText(bb, tostring(last.total), 180, x, y + 70, w, 220, K.C.red, true)
        local ds = 110
        local per = math.floor(w / (ds + 14))
        for i, r in ipairs(last.res) do
            if i > per * 3 then break end
            local cx, cy = x + ((i - 1) % per) * (ds + 14), y + 320 + math.floor((i - 1) / per) * (ds + 14)
            local crit = r[1] == r[2]
            K.rbox(bb, cx, cy, ds, ds, crit and K.C.lgreen or (r[1] == 1 and K.C.lred or K.LSEQ[(r[2] % #K.LSEQ) + 1]), K.BLACK, 3, 16)
            K.drawText(bb, r[1], 44, cx, cy, ds, ds - 20, K.BLACK, true)
            K.drawText(bb, "d" .. r[2], 20, cx, cy + ds - 34, ds, 30, K.DARK)
        end
        for i = 1, math.min(5, #hist) do K.drawTextL(bb, hist[i], 24, x + 10, y + h - 200 + i * 36, K.DARK) end
    end
    G = K.game{ title = "RPG Dice", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "d4", callback = function() doRoll("1d4") end }, { text = "d6", callback = function() doRoll("1d6") end }, { text = "d8", callback = function() doRoll("1d8") end },
          { text = "d10", callback = function() doRoll("1d10") end }, { text = "d12", callback = function() doRoll("1d12") end }, { text = "d20", bg = K.C.lpurple, callback = function() doRoll("1d20") end } },
        { { text = "3d6", callback = function() doRoll("3d6") end }, { text = "Adv", callback = function() doRoll("d20adv") end }, { text = "Dis", callback = function() doRoll("d20dis") end },
          { text = "d100", callback = function() doRoll("1d100") end }, { text = "Custom…", callback = function() K.input("Dice expression", "e.g. 2d8+1d6+3", function(t) doRoll(t) end, last and last.expr or "2d6+3") end } } } }
    G.set("Notation: NdS+M, d20adv, d20dis"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rpgdice", is_doc_only = false }

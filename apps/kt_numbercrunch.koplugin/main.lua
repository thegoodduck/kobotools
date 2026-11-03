-- Number Crunch: Reach the target number from a start using +, −, × and ÷ buttons in as few steps as possible. Levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.numbercrunch = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("numbercrunch")
    local level = st:readSetting("level", 1)
    local cur, target, ops, steps, par, G, won
    local function bfs(a, b, opl)
        local seen, q, qi = { [a] = 0 }, { a }, 1
        while qi <= #q do
            local v = q[qi]; qi = qi + 1
            if v == b then return seen[v] end
            if seen[v] < 8 then
                for _, o in ipairs(opl) do
                    local n
                    if o[1] == "+" then n = v + o[2] elseif o[1] == "-" then n = v - o[2] elseif o[1] == "×" then n = v * o[2] elseif v % o[2] == 0 then n = v / o[2] end
                    if n and n >= 0 and n <= 2000 and not seen[n] then seen[n] = seen[v] + 1; q[#q + 1] = n end
                end
            end
        end
    end
    local function setup()
        for _ = 1, 200 do
            local pool = { { "+", math.random(1, 9) }, { "-", math.random(1, 9) }, { "×", math.random(2, 5) }, { "÷", math.random(2, 4) } }
            K.shuffle(pool)
            ops = { pool[1], pool[2], pool[3] }
            cur = math.random(1, 20)
            target = math.random(2, 60 + level * 20)
            par = bfs(cur, target, ops)
            if par and par >= math.min(7, 2 + math.floor(level / 2)) then break end
        end
        steps, won = 0, false

    end
    local function status() G.set(won and ("Level " .. level .. " in " .. steps .. " steps (best possible " .. par .. ") ★ Next ▶") or string.format("Level %d · reach %d · steps %d · can be done in %d", level, target, steps, par or 0)) end
    local function paint(bb, x, y, w, h)
        K.drawText(bb, "target", 26, x, y + 20, w, 30, K.DARK)
        K.drawText(bb, tostring(target), 90, x, y + 50, w, 110, K.C.red, true)
        K.rrect(bb, x + w / 2 - 200, y + 200, 400, 180, won and K.C.lgreen or K.C.lblue, 30)
        K.drawText(bb, tostring(cur), 110, x + w / 2 - 200, y + 200, 400, 180, K.C.navy, true)
        local bw = math.floor((w - 60) / 3)
        for i, o in ipairs(ops) do
            K.rrect(bb, x + 20 + (i - 1) * (bw + 10), y + 440, bw, 160, K.SEQ[i], 26)
            K.drawText(bb, o[1] .. " " .. o[2], 60, x + 20 + (i - 1) * (bw + 10), y + 440, bw, 160, K.WHITE, true)
        end
    end
    local function tap(tx, ty)
        if won or ty < 440 or ty > 600 then return end
        local bw = math.floor((G.bw - 60) / 3)
        local i = math.floor((tx - 20) / (bw + 10)) + 1
        local o = ops[i]
        if not o then return end
        local n
        if o[1] == "+" then n = cur + o[2] elseif o[1] == "-" then n = cur - o[2] elseif o[1] == "×" then n = cur * o[2] elseif cur % o[2] == 0 then n = cur / o[2] end
        if not n then G.set(cur .. " isn't divisible by " .. o[2]) return end
        if n < 0 then G.set("No negative numbers!") return end
        cur, steps = n, steps + 1
        if cur == target then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    local startVal = cur
    G = K.game{ title = "Number Crunch", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if won then level = level + 1 end setup(); startVal = cur; status(); G.redraw(true) end },
          { text = "Restart", callback = function() cur, steps, won = startVal, 0, false; status(); G.redraw() end },
          { text = "Rules", callback = function() K.viewer("Number Crunch", "Change the blue number into the red target using only the three buttons. Division only works when it comes out even, and the number can't go below zero. Try to match the fewest possible steps shown in the status line.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_numbercrunch", is_doc_only = false }

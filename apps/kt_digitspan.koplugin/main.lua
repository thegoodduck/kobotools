-- Digit Span: How many digits can you hold in mind? Memorise the number, then type it back. Grows with each success
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.digitspan = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("digitspan")
    local best = st:readSetting("best", 0)
    local len, num, phase, G, msg, backwards = 3, "", "idle", nil, nil, false
    local function newNum() num = "" for i = 1, len do num = num .. tostring(math.random(i == 1 and 1 or 0, 9)) end end
    local function show()
        newNum(); phase = "show"; msg = nil
        G.set(len .. " digits" .. (backwards and " · type them BACKWARDS" or "") .. " · memorise…"); G.redraw(true)
        UIManager:scheduleIn(math.max(2, len * 0.8), function()
            if phase ~= "show" then return end
            phase = "ask"; G.redraw(true)
            K.input("Type the number" .. (backwards and " backwards" or ""), "", function(t)
                local want = backwards and num:reverse() or num
                if t:gsub("%s", "") == want then
                    msg = "✓ Correct!"
                    if len > best then best = len; st:saveSetting("best", best); st:flush() end
                    len = len + 1
                else msg = "✗ It was " .. num .. (backwards and (" → " .. want) or ""); len = math.max(3, len - 1) end
                phase = "idle"; G.set(msg .. " · best " .. best); G.redraw()
            end, "", true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if phase == "show" then
            local px = math.min(160, math.floor((w - 40) / (#num * 0.62)))
            K.rrect(bb, x + 30, y + h * 0.3, w - 60, px + 80, K.C.lyellow, 30)
            K.drawText(bb, num, px, x + 30, y + h * 0.3, w - 60, px + 80, K.C.navy, true)
        elseif phase == "ask" then
            K.drawText(bb, "?", 200, x, y + h * 0.25, w, 260, K.LIGHT, true)
        else
            K.drawText(bb, msg or "Tap Go when ready", 40, x, y + h * 0.3, w, 60, msg and (msg:find("✓") and K.C.green or K.C.red) or K.DARK, true)
            K.drawText(bb, "Next: " .. len .. " digits · best " .. best, 28, x, y + h * 0.3 + 80, w, 40, K.GRAY)
            K.drawText(bb, "Most people manage 7 ± 2 forwards", 24, x, y + h * 0.3 + 140, w, 40, K.GRAY)
        end
    end
    G = K.game{ title = "Digit Span", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Go", callback = function() if phase == "idle" then show() end end },
          { text = "Backwards: off", callback = function() backwards = not backwards; K.setBtn(G.buttons[1][2], backwards and "Backwards: on" or "Backwards: off") end },
          { text = "Reset", callback = function() len = 3; phase = "idle"; msg = nil; G.redraw() end } } } }
    G.set("Best: " .. best .. " digits"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_digitspan", is_doc_only = false }

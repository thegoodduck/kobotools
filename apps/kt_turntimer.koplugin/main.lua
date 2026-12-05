-- Turn Timer: Board-game turn timer for up to 6 players: tap to pass the turn; each player's total time in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.turntimer = function(on_close)
    local K = require("ktkit")
    K.keepAwake(true) -- nobody taps while it runs: AutoSuspend must not sleep the Kobo
    local UIManager = require("ui/uimanager")
    local st = K.settings("turntimer")
    local players = st:readSetting("players") or { "Red", "Blue", "Green", "Yellow" }
    local limit = st:readSetting("limit", 60)
    local tot, turnStart, cur, running, rounds, G = {}, 0, 1, false, 1, nil
    for i = 1, #players do tot[i] = 0 end
    local COLS = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.purple, K.C.orange }
    local function now() return os.time() end
    local function elapsed() return running and (now() - turnStart) or 0 end
    local function fmt(t) return string.format("%d:%02d", math.floor(t / 60), t % 60) end
    local function paint(bb, x, y, w, h)
        local e = elapsed()
        local c = COLS[(cur - 1) % #COLS + 1]
        K.rrect(bb, x + 20, y + 10, w - 40, math.floor(h * 0.42), c, 30)
        local fg = K.lum(c) > 175 and K.BLACK or K.WHITE
        K.drawText(bb, players[cur] .. "'s turn", 44, x + 20, y + 30, w - 40, 60, fg, true)
        K.drawText(bb, fmt(e), 120, x + 20, y + 100, w - 40, 160, fg, true)
        if limit > 0 then
            local left = limit - e
            K.drawText(bb, left >= 0 and (fmt(left) .. " left of " .. fmt(limit)) or ("over by " .. fmt(-left)), 30, x + 20, y + 270, w - 40, 44, fg, true)
            K.fill(bb, x + 60, y + h * 0.42 - 30, math.floor((w - 120) * math.min(1, e / limit)), 10, fg)
        end
        local ty = y + math.floor(h * 0.42) + 40
        local rh = math.floor((h - (ty - y) - 50) / #players)
        for i, p in ipairs(players) do
            local ry = ty + (i - 1) * rh
            local pc = COLS[(i - 1) % #COLS + 1]
            K.rrect(bb, x + 30, ry + 6, 30, rh - 12, pc, 8)
            K.drawTextL(bb, p, 28, x + 76, ry + rh / 2 - 18, i == cur and K.BLACK or K.DARK, i == cur)
            local t = fmt(tot[i] + (i == cur and e or 0))
            K.drawTextL(bb, t, 28, x + w - 40 - K.textWidth(t, 28, true), ry + rh / 2 - 18, pc, true)
        end
        K.drawText(bb, "Round " .. rounds, 22, x, y + h - 36, w, 30, K.DARK)
    end
    local function tick() if running then G.redraw(); UIManager:scheduleIn(5, tick) end end
    local function pass()
        if running then tot[cur] = tot[cur] + elapsed() end
        cur = cur % #players + 1
        if cur == 1 and running then rounds = rounds + 1 end
        turnStart = now()
        if not running then running = true; UIManager:scheduleIn(5, tick) end
        G.redraw()
    end
    G = K.game{ title = "Turn Timer", color = K.C.purple, paint = paint, tap = pass, on_close = on_close, on_exit = function() K.keepAwake(false); running = false end, rows = {
        { { text = "Next player ▶", callback = pass },
          { text = "Pause", callback = function() if running then tot[cur] = tot[cur] + elapsed(); running = false end G.redraw() end },
          { text = "Players…", callback = function() K.form("Players and turn limit", { { "Names, comma separated (max 6)", table.concat(players, ", ") }, { "Seconds per turn (0 = no limit)", limit, num = true } }, function(v)
              local n = {} for p in v[1]:gmatch("[^,]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" and #n < 6 then n[#n + 1] = p end end
              if #n >= 2 then players = n; tot = {} for i = 1, #n do tot[i] = 0 end cur, rounds, running = 1, 1, false end
              limit = math.max(0, tonumber(v[2]) or 0); st:saveSetting("players", players); st:saveSetting("limit", limit); st:flush(); G.redraw(true)
          end) end },
          { text = "Reset", callback = function() for i = 1, #players do tot[i] = 0 end cur, rounds, running = 1, 1, false; G.redraw(true) end } } } }
    G.set("Tap anywhere to pass the turn · clock updates every 5 s"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_turntimer", is_doc_only = false }

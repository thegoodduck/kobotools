-- NHL Hockey: Latest NHL scores and the standings by division, with points drawn as colour bars
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nhl = function(on_close)
    local K = require("ktkit")
    local mode = "scores"
    local score, standings, G
    local function load()
        K.work("Loading NHL…", function()
            local a = K.getJSON("https://api-web.nhle.com/v1/score/now")
            local b = K.getJSON("https://api-web.nhle.com/v1/standings/now")
            return a, b
        end, function(a, b)
            if not a and not b then K.info("Could not reach the NHL feed.") return end
            score, standings = a, b and b.standings
            G.set(mode == "scores" and ("Games for " .. (score and score.currentDate or "")) or "Standings"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if mode == "scores" then
            local games = score and score.games or {}
            if #games == 0 then K.drawText(bb, score and "No games today" or "Loading…", 34, x, y, w, h / 2, K.GRAY) return end
            local rh = math.floor(math.min(140, (h - 20) / #games))
            for i, g in ipairs(games) do
                local ry = y + 10 + (i - 1) * rh
                if ry + rh > y + h then break end
                local a, hm = g.awayTeam or {}, g.homeTeam or {}
                local live = g.gameState == "LIVE" or g.gameState == "CRIT"
                local fin = g.gameState == "OFF" or g.gameState == "FINAL"
                K.rbox(bb, x + 14, ry + 4, w - 28, rh - 8, K.WHITE, live and K.C.red or (fin and K.GRAY or K.C.blue), 3, 14)
                K.drawTextL(bb, (a.abbrev or "?") .. "  @  " .. (hm.abbrev or "?"), 34, x + 40, ry + rh / 2 - 22, K.BLACK, true)
                local sc = (a.score and hm.score) and (a.score .. " – " .. hm.score) or ((g.startTimeUTC or ""):sub(12, 16) .. " UTC")
                K.drawTextL(bb, sc, 36, x + w - 60 - K.textWidth(sc, 36, true), ry + rh / 2 - 24, live and K.C.red or K.C.navy, true)
                K.drawTextL(bb, live and "LIVE" or (fin and "final" or "scheduled"), 22, x + w - 60 - K.textWidth(sc, 36, true), ry + rh / 2 + 18, K.DARK)
            end
        else
            if not standings then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
            local divs, order = {}, {}
            for _, t in ipairs(standings) do local d = t.divisionName or "?"; if not divs[d] then divs[d] = {}; order[#order + 1] = d end table.insert(divs[d], t) end
            local colw = (w - 30) / 2
            local maxp = 1
            for _, t in ipairs(standings) do maxp = math.max(maxp, t.points or 0) end
            for di, d in ipairs(order) do
                local cx = x + 10 + ((di - 1) % 2) * (colw + 10)
                local cy = y + 10 + math.floor((di - 1) / 2) * (h / 2)
                local col = K.SEQ[di]
                K.rrect(bb, cx, cy, colw, 36, col, 10)
                K.drawText(bb, d, 22, cx, cy, colw, 36, K.lum(col) > 175 and K.BLACK or K.WHITE, true)
                table.sort(divs[d], function(p, q) return (p.points or 0) > (q.points or 0) end)
                local rh = math.floor((h / 2 - 60) / 8)
                for i, t in ipairs(divs[d]) do
                    local ty = cy + 44 + (i - 1) * rh
                    local bw = math.floor((colw - 130) * (t.points or 0) / maxp)
                    K.drawTextL(bb, t.teamAbbrev and t.teamAbbrev.default or "?", 20, cx + 4, ty, K.BLACK, true)
                    K.fill(bb, cx + 64, ty + 4, bw, rh - 10, col)
                    K.drawTextL(bb, tostring(t.points or 0), 22, cx + 70 + bw, ty, K.DARK)
                end
            end
        end
    end
    G = K.game{ title = "NHL Hockey", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Scores", callback = function() mode = "scores"; G.set("Games for " .. (score and score.currentDate or "")); G.redraw(true) end },
          { text = "Standings", callback = function() mode = "standings"; G.set("Points by division"); G.redraw(true) end },
          { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nhl", is_doc_only = false }

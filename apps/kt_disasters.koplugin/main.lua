-- Disaster Alerts: Live global disaster alerts (earthquakes, cyclones, floods, volcanoes, fires) colour-coded by severity
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.disasters = function(on_close)
    local K = require("ktkit")
    local events, page
    local G
    local TYPES = { EQ = "Earthquake", TC = "Tropical cyclone", FL = "Flood", VO = "Volcano", DR = "Drought", WF = "Wildfire", TS = "Tsunami" }
    local LEVEL = { Red = K.C.red, Orange = K.C.orange, Green = K.C.green }
    local PER = 7
    local function load()
        K.work("Loading GDACS alerts…", function() return K.fetch("https://www.gdacs.org/xml/rss.xml") end, function(body)
            if not body then K.info("Could not reach GDACS.") return end
            events = {}
            for item in body:gmatch("<item>(.-)</item>") do
                local function tag(t) return K.unescape((item:match("<" .. t .. "[^>]*>(.-)</" .. t .. ">") or ""):gsub("<!%[CDATA%[(.-)%]%]>", "%1")) end
                events[#events + 1] = { title = tag("title"), desc = K.strip(tag("description")), level = tag("gdacs:alertlevel"), kind = tag("gdacs:eventtype"), country = tag("gdacs:country"), date = tag("pubDate"):sub(1, 22), link = tag("link") }
            end
            local rank = { Red = 1, Orange = 2, Green = 3 }
            table.sort(events, function(a, b) return (rank[a.level] or 4) < (rank[b.level] or 4) end)
            page = 1
            local r, o = 0, 0
            for _, e in ipairs(events) do if e.level == "Red" then r = r + 1 elseif e.level == "Orange" then o = o + 1 end end
            G.set(#events .. " events · " .. r .. " red · " .. o .. " orange"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not events then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local rh = math.floor((h - 40) / PER)
        for k = 1, PER do
            local e = events[(page - 1) * PER + k]
            if not e then break end
            local ry = y + (k - 1) * rh
            local c = LEVEL[e.level] or K.GRAY
            K.rbox(bb, x + 12, ry + 6, w - 24, rh - 12, K.WHITE, c, 4, 14)
            K.rrect(bb, x + 12, ry + 6, 120, rh - 12, c, 14)
            K.drawText(bb, e.kind ~= "" and e.kind or "?", 36, x + 12, ry + 6, 120, rh * 0.55, K.WHITE, true)
            K.drawText(bb, e.level, 18, x + 12, ry + rh * 0.5, 120, rh * 0.35, K.WHITE)
            local t = e.title
            K.drawWrapped(bb, t, 22, x + 146, ry + 14, w - 180, K.BLACK, true)
            K.drawTextL(bb, (TYPES[e.kind] or "") .. " · " .. e.date, 18, x + 146, ry + rh - 40, K.DARK)
        end
        K.drawText(bb, "Page " .. page .. " / " .. math.max(1, math.ceil(#events / PER)) .. " · tap an event for details", 20, x, y + h - 32, w, 28, K.DARK)
    end
    local function tap(tx, ty)
        if not events then return end
        local rh = math.floor((G.bh - 40) / PER)
        local e = events[(page - 1) * PER + math.floor(ty / rh) + 1]
        if not e then return end
        K.choose(e.title:sub(1, 60), { "Details", "Open report in Lite Web" }, function(i)
            if i == 1 then K.viewer(TYPES[e.kind] or "Event", e.title .. "\n\n" .. e.desc .. "\n\nCountry: " .. e.country .. "\nAlert level: " .. e.level .. "\n" .. e.date, { font_size = 26 })
            else K.web(e.link) end
        end)
    end
    G = K.game{ title = "Disaster Alerts", color = K.C.red, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀", callback = function() if page then page = math.max(1, page - 1); G.redraw() end end }, { text = "▶", callback = function() if events then page = math.min(math.max(1, math.ceil(#events / PER)), page + 1); G.redraw() end end },
          { text = "Refresh", callback = load }, { text = "About", callback = function() K.viewer("Disaster Alerts", "Data from GDACS, the Global Disaster Alert and Coordination System (UN and European Commission).\n\nRed = likely to need international help; orange = possible; green = small impact.\n\nEQ earthquake · TC tropical cyclone · FL flood · VO volcano · WF wildfire · DR drought.") end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_disasters", is_doc_only = false }

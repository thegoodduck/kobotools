-- kspot_lyrics: song lyrics for the Spotify remote, from lrclib.net (free, no account or key).
-- Synced lyrics ("[mm:ss.xx] line") follow the song line by line; plain lyrics are shown in pages.
local L = {}

local BASE = "https://lrclib.net/api/"

-- "[01:02.50][02:10.00] text" -> { {t = ms, s = "text"}, ... } sorted by time
function L.parseLRC(text)
    local out = {}
    for line in (tostring(text) .. "\n"):gmatch("([^\n]*)\n") do
        local stamps, rest = {}, line
        while true do
            local m, s, frac, r = rest:match("^%s*%[(%d+):(%d+)[%.:]?(%d*)%](.*)$")
            if not m then break end
            local f = frac ~= "" and tonumber("0." .. frac) or 0
            stamps[#stamps + 1] = math.floor((tonumber(m) * 60 + tonumber(s) + f) * 1000)
            rest = r
        end
        rest = (rest:gsub("^%s+", ""):gsub("%s+$", ""))
        for _, t in ipairs(stamps) do out[#out + 1] = { t = t, s = rest } end
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    return out
end

function L.plainLines(text)
    local out = {}
    for line in (tostring(text):gsub("\r", "") .. "\n"):gmatch("([^\n]*)\n") do
        out[#out + 1] = (line:gsub("^%s+", ""):gsub("%s+$", ""))
    end
    while #out > 0 and out[#out] == "" do out[#out] = nil end
    return out
end

-- index of the line being sung at pos ms (0 = before the first line)
function L.current(lines, pos)
    local lo, hi = 1, #lines
    if hi == 0 or pos < lines[1].t then return 0 end
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if lines[mid].t <= pos then lo = mid else hi = mid - 1 end
    end
    return lo
end

-- it = Spotify track. Blocking (call from a scheduled task). Returns
-- { synced = {...} } | { plain = {...} } | { instrumental = true } | nil, "why"
function L.fetch(K, it)
    if type(it) ~= "table" or it.type == "episode" or not it.name then return nil, "No lyrics for podcasts." end
    local artist = type(it.artists) == "table" and it.artists[1] and it.artists[1].name or ""
    local dur = (it.duration_ms or 0) / 1000
    local q = "track_name=" .. K.urlencode(it.name) .. "&artist_name=" .. K.urlencode(artist)
    local function usable(d)
        return type(d) == "table" and (d.instrumental == true or type(d.syncedLyrics) == "string" or type(d.plainLyrics) == "string")
    end
    local album = type(it.album) == "table" and it.album.name or ""
    local d = K.getJSON(BASE .. "get?" .. q .. "&album_name=" .. K.urlencode(album) .. "&duration=" .. math.floor(dur + 0.5))
    if not usable(d) then
        -- not an exact match (other album / edit): search, prefer synced lyrics of about the same length
        local list, err2 = K.getJSON(BASE .. "search?" .. q)
        d = nil
        if type(list) == "table" then
            local best
            for _, c in ipairs(list) do
                if usable(c) then
                    local score = math.abs((tonumber(c.duration) or 0) - dur) + (type(c.syncedLyrics) == "string" and 0 or 15)
                    if not best or score < best[1] then best = { score, c } end
                end
            end
            if best and math.abs((tonumber(best[2].duration) or dur) - dur) < 20 then d = best[2] end
        elseif err2 and not tostring(err2):find("404") then
            return nil, "Lyrics: " .. tostring(err2)
        end
    end
    if not d then return nil, "No lyrics found for this song." end
    if type(d.syncedLyrics) == "string" and d.syncedLyrics ~= "" then
        local s = L.parseLRC(d.syncedLyrics)
        if #s > 0 then return { synced = s } end
    end
    if type(d.plainLyrics) == "string" and d.plainLyrics ~= "" then return { plain = L.plainLines(d.plainLyrics) } end
    if d.instrumental then return { instrumental = true } end
    return nil, "No lyrics found for this song."
end

-- split text into lines no wider than w
local function wrap(K, text, px, bold, w)
    local out, line = {}, ""
    for wd in tostring(text):gmatch("%S+") do
        local try = line == "" and wd or (line .. " " .. wd)
        if line ~= "" and K.textWidth(try, px, bold) > w then out[#out + 1] = line; line = wd else line = try end
    end
    if line ~= "" then out[#out + 1] = line end
    if #out == 0 then out[1] = "♪" end
    return out
end

-- Draw lyrics into the box. ly = result of L.fetch plus .page (plain lyrics); pos = ms.
-- Returns the time (ms) of the next line change for synced lyrics, or nil.
function L.paint(K, bb, ly, x, y, w, h, pos, accent)
    K.rrect(bb, x, y, w, h, K.rgb(0xEE, 0xF7, 0xF1), 24)
    local pad = 28
    local iw = w - 2 * pad
    if ly.msg then
        K.drawText(bb, ly.msg, 28, x, y, w, h, K.GRAY)
        return
    end
    if ly.instrumental then
        K.drawText(bb, "♫  Instrumental", 34, x, y, w, h, accent, true)
        return
    end
    local CUR, OTH = 38, 28
    if ly.plain then
        -- a page of plain lyrics; tap the box for the next page
        local yy, i = y + pad, ly.page or 1
        local lh = math.floor(OTH * 1.45)
        while i <= #ly.plain do
            local parts = ly.plain[i] == "" and { "" } or wrap(K, ly.plain[i], OTH, false, iw)
            if yy + #parts * lh > y + h - pad - 30 then break end
            for _, p in ipairs(parts) do
                if p ~= "" then K.drawText(bb, p, OTH, x + pad, yy, iw, lh, K.BLACK) end
                yy = yy + (p == "" and math.floor(lh / 2) or lh)
            end
            i = i + 1
        end
        ly.next_page = i <= #ly.plain and i or 1
        local note = (ly.page or 1) > 1 and "tap for more · from the top after the last page" or "not synced · tap for more"
        if i > #ly.plain and (ly.page or 1) == 1 then note = "not synced to the song" end
        K.drawText(bb, note, 20, x, y + h - pad - 26, w, 26, K.GRAY)
        return
    end
    local S = ly.synced
    local cur = L.current(S, pos)
    -- the current line sits at 40 % of the box; earlier lines above, later ones below, while they fit
    local blocks = {}
    local function block(i)
        if not blocks[i] then
            local isc = i == cur
            local px = isc and CUR or OTH
            local txt = S[i].s ~= "" and S[i].s or "♪"
            blocks[i] = { lines = wrap(K, txt, px, isc, iw), px = px, lh = math.floor(px * 1.35) }
        end
        return blocks[i]
    end
    local top, bottom = y + pad, y + h - pad
    local cy = y + math.floor(h * 0.4)
    local function draw(i, yy)
        local b = block(i)
        local col = i == cur and accent or (i < cur and K.GRAY or K.DARK)
        for k, l in ipairs(b.lines) do K.drawText(bb, l, b.px, x + pad, yy + (k - 1) * b.lh, iw, b.lh, col, i == cur) end
        return #b.lines * b.lh
    end
    local gap = 14
    if cur == 0 then
        -- before the first line: show the first lines from the top, with a ♪ marker
        K.drawText(bb, "♪", CUR, x, top, w, math.floor(CUR * 1.35), accent, true)
        local yy = top + math.floor(CUR * 1.35) + gap
        for i = 1, #S do
            local b = block(i)
            if yy + #b.lines * b.lh > bottom then break end
            yy = yy + draw(i, yy) + gap
        end
    else
        local cb = block(cur)
        local ch = #cb.lines * cb.lh
        local cyy = math.max(top, math.min(cy - math.floor(ch / 2), bottom - ch))
        draw(cur, cyy)
        local yy = cyy - gap
        for i = cur - 1, 1, -1 do
            local b = block(i)
            local bh = #b.lines * b.lh
            if yy - bh < top then break end
            yy = yy - bh
            draw(i, yy)
            yy = yy - gap
        end
        yy = cyy + ch + gap
        for i = cur + 1, #S do
            local b = block(i)
            if yy + #b.lines * b.lh > bottom then break end
            yy = yy + draw(i, yy) + gap
        end
    end
    return S[cur + 1] and S[cur + 1].t or nil
end

return L

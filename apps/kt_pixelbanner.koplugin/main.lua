-- Pixel Banner: Type a word and see it in a chunky retro pixel font with rainbow, fire or neon colouring
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pixelbanner = function(on_close)
    local K = require("ktkit")
    local st = K.settings("pixelbanner")
    local s = st:readSetting("s") or { text = "HELLO", style = 1 }
    local STYLES = { "Rainbow", "Fire", "Ocean", "Neon", "Retro green" }
    -- 5x7 font, rows top to bottom as 5-bit masks
    local F = {
        A = { 14, 17, 17, 31, 17, 17, 17 }, B = { 30, 17, 17, 30, 17, 17, 30 }, C = { 14, 17, 16, 16, 16, 17, 14 }, D = { 30, 17, 17, 17, 17, 17, 30 }, E = { 31, 16, 16, 30, 16, 16, 31 },
        F = { 31, 16, 16, 30, 16, 16, 16 }, G = { 14, 17, 16, 23, 17, 17, 15 }, H = { 17, 17, 17, 31, 17, 17, 17 }, I = { 14, 4, 4, 4, 4, 4, 14 }, J = { 7, 2, 2, 2, 2, 18, 12 },
        K = { 17, 18, 20, 24, 20, 18, 17 }, L = { 16, 16, 16, 16, 16, 16, 31 }, M = { 17, 27, 21, 21, 17, 17, 17 }, N = { 17, 17, 25, 21, 19, 17, 17 }, O = { 14, 17, 17, 17, 17, 17, 14 },
        P = { 30, 17, 17, 30, 16, 16, 16 }, Q = { 14, 17, 17, 17, 21, 18, 13 }, R = { 30, 17, 17, 30, 20, 18, 17 }, S = { 15, 16, 16, 14, 1, 1, 30 }, T = { 31, 4, 4, 4, 4, 4, 4 },
        U = { 17, 17, 17, 17, 17, 17, 14 }, V = { 17, 17, 17, 17, 17, 10, 4 }, W = { 17, 17, 17, 21, 21, 21, 10 }, X = { 17, 17, 10, 4, 10, 17, 17 }, Y = { 17, 17, 10, 4, 4, 4, 4 },
        Z = { 31, 1, 2, 4, 8, 16, 31 }, ["0"] = { 14, 17, 19, 21, 25, 17, 14 }, ["1"] = { 4, 12, 4, 4, 4, 4, 14 }, ["2"] = { 14, 17, 1, 2, 4, 8, 31 }, ["3"] = { 31, 2, 4, 2, 1, 17, 14 },
        ["4"] = { 2, 6, 10, 18, 31, 2, 2 }, ["5"] = { 31, 16, 30, 1, 1, 17, 14 }, ["6"] = { 6, 8, 16, 30, 17, 17, 14 }, ["7"] = { 31, 1, 2, 4, 8, 8, 8 }, ["8"] = { 14, 17, 17, 14, 17, 17, 14 },
        ["9"] = { 14, 17, 17, 15, 1, 2, 12 }, ["!"] = { 4, 4, 4, 4, 4, 0, 4 }, ["?"] = { 14, 17, 1, 2, 4, 0, 4 }, ["."] = { 0, 0, 0, 0, 0, 12, 12 }, ["-"] = { 0, 0, 0, 31, 0, 0, 0 },
        ["♥"] = { 0, 10, 31, 31, 14, 4, 0 }, [" "] = { 0, 0, 0, 0, 0, 0, 0 },
    }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function colour(t, row)
        if s.style == 1 then local c = K.SEQ[math.floor(t * 6) % 6 + 1]; return c
        elseif s.style == 2 then return K.rgb(255, math.floor(220 - row * 28), math.floor(60 - row * 8 > 0 and 60 - row * 8 or 0))
        elseif s.style == 3 then return K.rgb(math.floor(20 + row * 10), math.floor(120 + row * 15), 230)
        elseif s.style == 4 then return (row % 2 == 0) and K.C.pink or K.C.cyan
        else return K.rgb(60, 220, 90) end
    end
    local function layout(words, maxch)
        local lines, cur = {}, ""
        for _, wd in ipairs(words) do
            if #cur == 0 then cur = wd elseif #cur + 1 + #wd <= maxch then cur = cur .. " " .. wd else lines[#lines + 1] = cur; cur = wd end
        end
        if #cur > 0 then lines[#lines + 1] = cur end
        return lines
    end
    local function paint(bb, x, y, w, h)
        local dark = s.style >= 4
        K.fill(bb, x, y, w, h, dark and K.rgb(0x10, 0x10, 0x1C) or K.WHITE)
        -- sideways: lay the banner out along the long edge, then rotate it a quarter turn clockwise
        local VW, VH = w, h
        if s.side then VW, VH = h, w end
        local function px_fill(vx, vy, vw, vh, c)
            if s.side then K.fill(bb, x + w - (vy - y) - vh, y + (vx - x), vh, vw, c)
            else K.fill(bb, vx, vy, vw, vh, c) end
        end
        local words = {}
        for wd in s.text:upper():gmatch("%S+") do words[#words + 1] = wd end
        -- try every line width and keep the one that gives the biggest pixels
        local best, lines, px = -1, {}, 1
        for maxch = 1, math.max(1, #s.text) do
            local ls = layout(words, maxch)
            local longest = 1
            for _, l in ipairs(ls) do longest = math.max(longest, #l) end
            local p = math.floor(math.min((VW - 40) / (longest * 6), (VH - 40) / (#ls * 9)))
            if p > best then best, lines, px = p, ls, p end
        end
        px = math.max(1, px)
        local total = 0
        for li, l in ipairs(lines) do
            local lw = #l * 6 * px
            local ox, oy = x + math.floor((VW - lw) / 2), y + math.floor((VH - #lines * 9 * px) / 2) + (li - 1) * 9 * px
            local i = 0
            for ch in l:gmatch(".") do
                local g = F[ch] or F["?"]
                for r = 1, 7 do for c = 0, 4 do
                    if math.floor(g[r] / 2 ^ (4 - c)) % 2 == 1 then
                        local t = (total + c / 5) / math.max(1, #s.text)
                        px_fill(ox + (i * 6 + c) * px, oy + (r - 1) * px, px - 1, px - 1, colour(t, r))
                    end
                end end
                i = i + 1; total = total + 1
            end
        end
    end
    G = K.game{ title = "Pixel Banner", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "Text…", callback = function() K.input("Banner text (A–Z, 0–9, ! ? . -)", "", function(t) if t ~= "" then s.text = t:sub(1, 40); save(); G.redraw(true) end end, s.text) end },
          { text = "Sideways", callback = function() s.side = not s.side; save(); G.set(s.side and "Sideways — turn the Kobo a quarter turn to the left" or STYLES[s.style]); G.redraw(true) end },
          { text = "Style ▶", callback = function() s.style = s.style % #STYLES + 1; save(); G.set(STYLES[s.style]); G.redraw(true) end } } } }
    G.set(STYLES[s.style]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pixelbanner", is_doc_only = false }

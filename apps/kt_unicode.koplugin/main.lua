-- Unicode Browser: Browse symbols, arrows, maths, box drawing and alphabets; see codepoints and UTF-8
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.unicode = function(on_close)
    local K = require("ktkit")
    local util = require("util")
    local BLOCKS = { { "Arrows", 0x2190, 0x21FF }, { "Maths operators", 0x2200, 0x22FF }, { "Misc symbols", 0x2600, 0x26FF }, { "Dingbats", 0x2700, 0x27BF },
        { "Geometric shapes", 0x25A0, 0x25FF }, { "Box drawing", 0x2500, 0x257F }, { "Block elements", 0x2580, 0x259F }, { "Currency", 0x20A0, 0x20C0 },
        { "Letterlike", 0x2100, 0x214F }, { "Number forms", 0x2150, 0x218F }, { "Super/subscripts", 0x2070, 0x209F }, { "Latin-1", 0x00A0, 0x00FF },
        { "Greek", 0x0391, 0x03C9 }, { "Cyrillic", 0x0410, 0x044F }, { "Hebrew", 0x05D0, 0x05EA }, { "Braille", 0x2800, 0x28FF }, { "Punctuation", 0x2010, 0x205E }, { "Enclosed", 0x2460, 0x24FF } }
    local bi, page = 1, 0
    local PER = 48
    local G
    local function cps() local b = BLOCKS[bi]; local t = {} for c = b[2], b[3] do t[#t + 1] = c end return t end
    local function paint(bb, x, y, w, h)
        local list = cps()
        local cols = 8
        local cs = math.floor(w / cols)
        local rh = math.floor(h / (PER / cols))
        for k = 1, PER do
            local cp = list[page * PER + k]
            if not cp then break end
            local cx, cy = x + ((k - 1) % cols) * cs, y + math.floor((k - 1) / cols) * rh
            K.box(bb, cx + 2, cy + 2, cs - 4, rh - 4, K.LSEQ[(bi - 1) % #K.LSEQ + 1], K.GRAY, 1)
            K.drawText(bb, util.unicodeCodepointToUtf8(cp), math.floor(rh * 0.5), cx, cy, cs, rh - 24, K.BLACK)
            K.drawText(bb, string.format("%04X", cp), 18, cx, cy + rh - 30, cs, 26, K.DARK)
        end
    end
    local function tap(tx, ty)
        local cols = 8
        local k = math.floor(ty / math.floor(G.bh / (PER / cols))) * cols + math.floor(tx / math.floor(G.bw / cols)) + 1
        local cp = cps()[page * PER + k]
        if not cp then return end
        local ch = util.unicodeCodepointToUtf8(cp)
        local bytes = ch:gsub(".", function(c) return string.format("%02X ", c:byte()) end)
        K.viewer(ch, string.format("%s\n\nU+%04X  (decimal %d)\nUTF-8: %s\nHTML: &#x%X;\nBlock: %s", ch, cp, cp, bytes, cp, BLOCKS[bi][1]), { font_size = 40 })
    end
    local function pages() return math.ceil(#cps() / PER) end
    local function status() G.set(BLOCKS[bi][1] .. "   page " .. (page + 1) .. "/" .. pages()) end
    G = K.game{ title = "Unicode Browser", color = K.C.teal, paint = paint, tap = tap, on_close = on_close,
        on_swipe = function(d) if d == "west" then page = (page + 1) % pages() elseif d == "east" then page = (page - 1) % pages() end status(); G.redraw(true) end,
        rows = { { { text = "Block…", callback = function() local n = {} for i, b in ipairs(BLOCKS) do n[i] = b[1] end K.choose("Unicode block", n, function(i) bi, page = i, 0; status(); G.redraw(true) end) end },
            { text = "◀", callback = function() page = (page - 1) % pages(); status(); G.redraw(true) end }, { text = "▶", callback = function() page = (page + 1) % pages(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_unicode", is_doc_only = false }

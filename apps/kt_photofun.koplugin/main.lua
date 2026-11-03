-- Photo Fun: Open a picture from the Kobo and apply colour effects: posterise, sepia, pop-art, invert
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.photofun = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local RenderImage = require("ui/renderimage")
    local Blitbuffer = require("ffi/blitbuffer")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local img, orig, name, pmenu
    local G
    local function free() if img then img:free(); img = nil end if orig then orig:free(); orig = nil end end
    local function findImages()
        local roots = { "/mnt/onboard", (os.getenv("HOME") or "/tmp") }
        local out = {}
        local function scan(d, depth)
            if depth > 4 or #out > 200 then return end
            local ok = pcall(function()
                for f in lfs.dir(d) do
                    if f ~= "." and f ~= ".." and not f:find("^%.") then
                        local p = d .. "/" .. f
                        local a = lfs.attributes(p)
                        if a and a.mode == "directory" then scan(p, depth + 1)
                        elseif a and f:lower():find("%.[jp][pn]e?g$") then out[#out + 1] = p end
                    end
                end
            end)
        end
        for _, r in ipairs(roots) do if lfs.attributes(r, "mode") == "directory" then scan(r, 0) end end
        -- also the kobotools drawings
        local kt = K.dataDir("x"):gsub("/x$", "")
        scan(kt, 0)
        return out
    end
    local function load(p)
        free()
        local ok, bb = pcall(function() return RenderImage:renderImageFile(p, false) end)
        if not ok or not bb then K.info("Can't open " .. p) return end
        local sc = math.min(W / bb:getWidth(), H / bb:getHeight(), 1)
        if sc < 1 then bb = RenderImage:scaleBlitBuffer(bb, math.floor(bb:getWidth() * sc), math.floor(bb:getHeight() * sc), true) end
        orig = Blitbuffer.new(bb:getWidth(), bb:getHeight(), Blitbuffer.TYPE_BBRGB32)
        orig:blitFrom(bb, 0, 0, 0, 0, bb:getWidth(), bb:getHeight())
        bb:free()
        img = orig:copy()
        name = p:match("[^/]+$")
        G.set(name); G.redraw(true)
    end
    local function effect(fn)
        if not orig then K.info("Open a picture first") return end
        K.work("Applying…", function()
            if img then img:free() end
            img = orig:copy()
            local w, h = img:getWidth(), img:getHeight()
            for y = 0, h - 1 do for x = 0, w - 1 do
                local c = img:getPixel(x, y):getColorRGB32()
                local r, g, b = fn(c.r, c.g, c.b, x, y)
                img:setPixel(x, y, Blitbuffer.ColorRGB32(r, g, b, 0xFF))
            end end
        end, function() G.redraw(true) end)
    end
    local function clamp(v) return v < 0 and 0 or (v > 255 and 255 or math.floor(v)) end
    local FX = {
        { "Posterise", function(r, g, b) return math.floor(r / 64) * 85, math.floor(g / 64) * 85, math.floor(b / 64) * 85 end },
        { "Sepia", function(r, g, b) return clamp(r * 0.393 + g * 0.769 + b * 0.189), clamp(r * 0.349 + g * 0.686 + b * 0.168), clamp(r * 0.272 + g * 0.534 + b * 0.131) end },
        { "Pop art", function(r, g, b) local l = (r + g + b) / 3; if l > 170 then return 255, 230, 0 elseif l > 110 then return 230, 40, 120 elseif l > 60 then return 30, 90, 220 else return 20, 20, 40 end end },
        { "Invert", function(r, g, b) return 255 - r, 255 - g, 255 - b end },
        { "Vivid", function(r, g, b) local l = (r + g + b) / 3; return clamp(l + (r - l) * 1.8), clamp(l + (g - l) * 1.8), clamp(l + (b - l) * 1.8) end },
        { "Black & white", function(r, g, b) local l = r * 0.3 + g * 0.59 + b * 0.11; return l, l, l end },
        { "Halftone", function(r, g, b, x, y) local l = (r + g + b) / 3; local t = ((x % 6) + (y % 6)) * 21; return l > t and 255 or 0, l > t and 255 or 0, l > t and 255 or 0 end },
    }
    local function paint(bb, x, y, w, h)
        if img then bb:blitFrom(img, x + math.floor((w - img:getWidth()) / 2), y + math.floor((h - img:getHeight()) / 2), 0, 0, img:getWidth(), img:getHeight())
        else K.drawText(bb, "Tap Open to choose a picture", 34, x, y, w, h, K.GRAY) end
    end
    G = K.game{ title = "Photo Fun", color = K.C.pink, paint = paint, on_close = on_close, on_exit = free, rows = {
        { { text = "Open…", callback = function()
            K.work("Looking for pictures…", findImages, function(list)
                if #list == 0 then K.info("No JPG/PNG pictures found on the device") return end
                local its = {} for _, p in ipairs(list) do its[#its + 1] = { text = p:match("[^/]+$"), mandatory = p:match("([^/]+)/[^/]+$"), callback = function() K.close(pmenu); load(p) end } end
                pmenu = K.menu{ title = "Pictures", items = its }
            end) end },
          { text = "Effect…", bg = K.C.lpink, callback = function() local n = {} for i, f in ipairs(FX) do n[i] = f[1] end K.choose("Effect", n, function(i) effect(FX[i][2]) end) end },
          { text = "Original", callback = function() if orig then if img then img:free() end img = orig:copy(); G.redraw(true) end end } },
        { { text = "Save PNG", callback = function()
            if not img then return end
            local p = K.dataDir("photofun") .. "/photo-" .. os.date("%Y%m%d-%H%M%S") .. ".png"
            local ok = pcall(function() img:writePNG(p) end)
            K.info(ok and ("Saved " .. p) or "Save failed") end } } } }
    G.set("Open a JPG or PNG from your Kobo"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_photofun", is_doc_only = false }

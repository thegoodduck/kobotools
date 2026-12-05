-- kobotools: Gallery (thumbnail grid, full-screen viewer, slideshow)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gallery = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local Blitbuffer = require("ffi/blitbuffer")
    local ImageWidget = require("ui/widget/imagewidget")
    local ImageViewer = require("ui/widget/imageviewer")
    local ButtonTable = require("ui/widget/buttontable")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")
    local Device = require("device")
    local Screen = Device.screen

    local function isDir(p) return lfs.attributes(p, "mode") == "directory" end
    local dirs
    if isDir("/mnt/onboard") then
        dirs = { "/mnt/onboard/Pictures", "/mnt/onboard/Sketches", "/mnt/onboard/screenshots" }
    else
        dirs = { KT.dataDir("gallery"), KT.dataDir("sketch") }
    end

    local settings = UI.settings(KT, "gallery")
    local interval = tonumber(settings:readSetting("interval")) or 10
    if interval < 10 then interval = 10 end
    local page = 1
    local files = {}
    local app

    local function scan()
        files = {}
        for _, d in ipairs(dirs) do
            if isDir(d) then
                for f in lfs.dir(d) do
                    local l = f:lower()
                    if not f:find("^%.") and (l:match("%.png$") or l:match("%.jpe?g$")) then
                        local p = d .. "/" .. f
                        local at = lfs.attributes(p)
                        if at and at.mode == "file" then
                            files[#files + 1] = { path = p, name = f, mtime = at.modification or 0 }
                        end
                    end
                end
            end
        end
        table.sort(files, function(a, b)
            if a.mtime ~= b.mtime then return a.mtime > b.mtime end
            return a.name < b.name
        end)
    end

    -- ---------- viewer ----------
    local function loadImage(path)
        local RenderImage = require("ui/renderimage")
        local ok, bb = pcall(function() return RenderImage:renderImageFile(path, false) end)
        if ok and bb then return bb end
        local blank = Blitbuffer.new(64, 64, Blitbuffer.TYPE_BBRGB32)
        blank:fill(Blitbuffer.COLOR_WHITE)
        return blank
    end

    local Viewer = ImageViewer:extend{}
    function Viewer:makeButtons()
        local n = self._images_list_nb or 1
        local cur = self._images_list_cur or 1
        local width = self.width - 2 * self.button_padding
        self.button_table = ButtonTable:new{
            width = width,
            zero_sep = true,
            show_parent = self,
            buttons = {{
                { text = "<  Prev", enabled = cur > 1, callback = function() self:onShowPrevImage() end },
                { text = string.format("%d / %d", cur, n), enabled = false, callback = function() end },
                { text = "Next  >", enabled = cur < n, callback = function() self:onShowNextImage() end },
            }, {
                { text = self.slideshow and "Stop show" or "Slideshow",
                  callback = function() self:toggleSlideshow() end },
                { id = "scale", text = "Scale", callback = function()
                    self.scale_factor = self._scale_to_fit and 1 or 0
                    self._scale_to_fit = not self._scale_to_fit
                    self._center_x_ratio, self._center_y_ratio = 0.5, 0.5
                    self:update()
                end },
                { id = "rotate", text = "Rotate", callback = function()
                    self.rotated = not self.rotated
                    self:update()
                end },
                { text = "Close", callback = function() self:onClose() end },
            }},
        }
        self.button_container = CenterContainer:new{
            dimen = Geom:new{ w = self.width, h = self.button_table:getSize().h },
            self.button_table,
        }
    end
    function Viewer:init()
        ImageViewer.init(self)
        self:makeButtons()
        self:update()
    end
    function Viewer:switchToImageNum(num)
        ImageViewer.switchToImageNum(self, num)
        self:makeButtons()
        self:update()
    end
    function Viewer:toggleSlideshow()
        if self.slideshow then
            self:stopSlideshow()
            self.buttons_visible = true
        else
            self.slideshow = true
            self.buttons_visible = false
            self:scheduleNext()
        end
        self:makeButtons()
        self:update()
    end
    function Viewer:scheduleNext()
        -- a slideshow runs untouched: keep AutoSuspend from sleeping the Kobo mid-show
        if not self.awake then self.awake = true; pcall(function() require("ktkit").keepAwake(true) end) end
        self._tick = function()
            if not self.slideshow then return end
            local n = self._images_list_nb
            if self._images_list_cur < n then
                self:switchToImageNum(self._images_list_cur + 1)
            else
                self:switchToImageNum(1)
            end
            self:scheduleNext()
        end
        UIManager:scheduleIn(interval, self._tick)
    end
    function Viewer:stopSlideshow()
        self.slideshow = false
        if self._tick then UIManager:unschedule(self._tick) end
        self._tick = nil
        if self.awake then self.awake = false; pcall(function() require("ktkit").keepAwake(false) end) end
    end
    function Viewer:onCloseWidget()
        self:stopSlideshow()
        ImageViewer.onCloseWidget(self)
    end

    local function openViewer(start, slideshow)
        local n = #files
        if n == 0 then return end
        local list = { image_disposable = true }
        for i = 1, n do
            local path = files[i].path
            list[i] = function() return loadImage(path) end
        end
        if start > 1 then
            -- the viewer renders image 1 on creation; hand it a cheap stub, then jump to the wanted one
            local stub_done = false
            list[1] = function()
                if not stub_done then
                    stub_done = true
                    local b = Blitbuffer.new(8, 8, Blitbuffer.TYPE_BBRGB32)
                    b:fill(Blitbuffer.COLOR_WHITE)
                    return b
                end
                return loadImage(files[1].path)
            end
        end
        local v = Viewer:new{
            image = list, images_list_nb = n, image_disposable = true,
            fullscreen = true, with_title_bar = false, buttons_visible = not slideshow,
            images_keep_pan_and_zoom = false,
        }
        UIManager:show(v)
        if start > 1 then v:switchToImageNum(start) end
        if slideshow then v.slideshow = true; v:scheduleNext(); v:makeButtons(); v:update() end
    end

    -- ---------- grid ----------
    local function chooseInterval()
        local rows = {}
        for _, s in ipairs({ 10, 15, 30, 60, 300 }) do
            rows[#rows + 1] = { text = (s == interval and "* " or "") .. (s < 60 and (s .. " seconds") or (math.floor(s / 60) .. " minute" .. (s > 60 and "s" or ""))),
                cb = function()
                    interval = s
                    settings:saveSetting("interval", s)
                    settings:flush()
                    app:rebuild()
                end }
        end
        UI.sheet("Slideshow interval", rows)
    end

    local function build(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local toolbar_h, foot_h, head_h = 100, 100, 50
        local cols, gap = 3, 18
        local cell = math.floor((inner - gap * (cols - 1)) / cols)
        local rows_n = 3
        cell = math.min(cell, math.floor((bh - toolbar_h - foot_h - head_h - 130 - (rows_n - 1) * gap) / rows_n))
        local per = cols * rows_n
        local pages = math.max(1, math.ceil(#files / per))
        if page > pages then page = pages end

        local grid_rows = {}
        local i = (page - 1) * per + 1
        for _ = 1, rows_n do
            local cells = {}
            for _ = 1, cols do
                local f = files[i]
                if f then
                    local idx = i
                    local img = ImageWidget:new{
                        file = f.path, width = cell - 8, height = cell - 8, scale_factor = 0,
                        file_do_cache = false, alpha = false,
                    }
                    local box = CenterContainer:new{ dimen = Geom:new{ w = cell - 4, h = cell - 4 }, img }
                    cells[#cells + 1] = UI.btn{ widget = box, w = cell, h = cell, border = 2, radius = 4,
                        cb = function() openViewer(idx, false) end }
                else
                    cells[#cells + 1] = UI.hspace(cell)
                end
                i = i + 1
            end
            grid_rows[#grid_rows + 1] = UI.hrow(cells, gap)
        end

        local half = math.floor((inner - 12) / 2)
        local toolbar = UI.hrow({
            UI.btn{ text = "Slideshow", w = half, h = toolbar_h, size = 32, dark = true, enabled = #files > 0,
                cb = function() openViewer(1, true) end },
            UI.btn{ text = "Every " .. interval .. " s", w = inner - half - 12, h = toolbar_h, size = 30, cb = chooseInterval },
        }, 12)
        local head = UI.text(#files .. " picture" .. (#files == 1 and "" or "s"), 26, { fg = UI.GRAY, max_width = inner })
        local body
        if #files == 0 then
            body = UI.vcol({
                UI.vspace(40),
                UI.para("No PNG/JPG pictures found in:\n" .. table.concat(dirs, "\n"), 26, inner, { fg = UI.GRAY }),
            }, 0)
        else
            body = UI.vcol(grid_rows, gap)
        end
        local area = UI.fixed(body, inner, rows_n * (cell + gap))
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(14), toolbar, UI.vspace(10), head, UI.vspace(8), area, UI.vspace(10), foot }, 0) }
    end

    scan()
    app = UI.app{
        title = "Gallery",
        on_exit = on_close,
        build = function(a, bw, bh) return build(bw, bh) end,
        on_swipe = function(d)
            if d == "west" then page = page + 1; app:rebuild()
            elseif d == "east" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end

return WidgetContainer:extend{ name = "kt_gallery", is_doc_only = false }

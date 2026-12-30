-- ===== shared mini UI kit (copied into each game; keep in sync) =====
local Blitbuffer = require("ffi/blitbuffer")
local Button = require("ui/widget/button")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Screen = Device.screen

local K = {}
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE

-- font sizes in real pixels (KOReader scales font sizes by DPI)
function K.fs(px)
    return px / (Screen:scaleBySize(100) / 100)
end

-- cached centered text drawing
local tcache = {}
function K.text(text, px, white, bold)
    local key = text .. "|" .. px .. "|" .. (white and 1 or 0) .. "|" .. (bold and 1 or 0)
    local tw = tcache[key]
    if not tw then
        tw = TextWidget:new{
            text = text, face = Font:getFace("cfont", K.fs(px)), bold = bold,
            fgcolor = white and WHITE or BLACK,
        }
        tcache[key] = tw
    end
    return tw
end

function K.drawText(bb, text, px, x, y, w, h, white, bold)
    local tw = K.text(text, px, white, bold)
    local s = tw:getSize()
    tw:paintTo(bb, x + math.floor((w - s.w) / 2), y + math.floor((h - s.h) / 2))
end

-- thick line made from stamped squares
function K.line(bb, x1, y1, x2, y2, t, color)
    local dx, dy = x2 - x1, y2 - y1
    local n = math.max(math.abs(dx), math.abs(dy))
    if n == 0 then n = 1 end
    local half = math.floor(t / 2)
    for i = 0, n, 2 do
        bb:paintRect(math.floor(x1 + dx * i / n) - half, math.floor(y1 + dy * i / n) - half, t, t, color)
    end
end

-- persistent settings (nil-safe)
function K.settings(app)
    local ok, res = pcall(function()
        local KT = package.loaded["kt_common"]
        local LuaSettings = require("luasettings")
        return LuaSettings:open(KT.dataDir(app) .. "/state.lua")
    end)
    if ok then return res end
    return nil
end

-- board widget: paint(self, bb, x, y); on_tap(self, x, y); on_hold(self, x, y)
function K.board(w, h, paint, on_tap, on_hold)
    local b = InputContainer:new{ dimen = Geom:new{ x = 0, y = 0, w = w, h = h } }
    b.ges_events = {
        TapBoard = { GestureRange:new{ ges = "tap", range = function() return b.dimen end } },
        HoldBoard = { GestureRange:new{ ges = "hold", range = function() return b.dimen end } },
    }
    function b:getSize() return Geom:new{ w = w, h = h } end
    function b:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        paint(self, bb, x, y)
    end
    function b:onTapBoard(_, ges)
        if on_tap then on_tap(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    function b:onHoldBoard(_, ges)
        if on_hold then on_hold(self, ges.pos.x - self.dimen.x, ges.pos.y - self.dimen.y) end
        return true
    end
    return b
end

-- status line
function K.status(w, h, px)
    local tw = TextWidget:new{ text = " ", face = Font:getFace("cfont", K.fs(px)), bold = true, max_width = w - 40 }
    local cc = CenterContainer:new{ dimen = Geom:new{ w = w, h = h }, tw }
    return {
        widget = cc,
        set = function(text) tw:setText(text) end,
    }
end

-- row of equally wide buttons. specs: { {text=, callback=, [invert=bool]}, ... }
function K.row(specs, total_w, h, gap, px)
    local n = #specs
    local bw = math.floor((total_w - gap * (n - 1)) / n)
    local hg = HorizontalGroup:new{}
    local btns = {}
    for i, sp in ipairs(specs) do
        local btn = Button:new{
            text = sp.text, width = bw, height = h - 2 * Screen:scaleBySize(2),
            bordersize = Screen:scaleBySize(2), radius = Screen:scaleBySize(6),
            text_font_size = K.fs(px or 32), text_font_bold = true,
            background = Blitbuffer.ColorRGB32(221, 245, 221, 0xFF),
            callback = sp.callback,
        }
        if sp.invert then btn.frame.invert = true end
        btns[i] = btn
        hg[#hg + 1] = btn
        if i < n then hg[#hg + 1] = HorizontalSpan:new{ width = gap } end
    end
    hg.buttons = btns
    return hg
end

function K.setBtn(btn, text, invert)
    btn:setText(text, btn.width)
    btn.frame.invert = invert and true or false
end

-- Build the full-screen app. o = { title, status, board, rows = {rowgroups}, on_close,
--   on_swipe = function(direction) }
-- layout constants are exposed via K.layout(nrows)
function K.layout(nrows)
    local W, H = Screen:getWidth(), Screen:getHeight()
    local u = W / 1072
    local L = { W = W, H = H, u = u }
    L.header = math.floor(100 * u)
    L.status = math.floor(84 * u)
    L.btn = math.floor(112 * u)
    L.gap = math.floor(16 * u)
    L.side = math.floor(36 * u)
    L.bottom = math.floor(24 * u)
    local avail = H - L.header - L.status - nrows * (L.btn + L.gap) - L.bottom - L.gap
    L.board = math.min(W - 2 * L.side, avail)
    return L
end

function K.root(L, o)
    local vg = VerticalGroup:new{ align = "center" }
    -- coloured title band (Kaleido colour screen)
    vg[#vg + 1] = FrameContainer:new{
        background = Blitbuffer.ColorRGB32(32, 144, 48, 0xFF), bordersize = 0, padding = 0, margin = 0,
        width = L.W, height = L.header,
        CenterContainer:new{
            dimen = Geom:new{ w = L.W, h = L.header },
            TextWidget:new{ text = o.title, face = Font:getFace("cfont", K.fs(62)), bold = true, fgcolor = Blitbuffer.COLOR_WHITE },
        },
    }
    vg[#vg + 1] = o.status.widget
    vg[#vg + 1] = o.board
    vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    for _, r in ipairs(o.rows) do
        vg[#vg + 1] = r
        vg[#vg + 1] = VerticalSpan:new{ width = L.gap }
    end
    local root = InputContainer:new{
        name = "kt_game", kt_header = L.header,
        covers_fullscreen = true,
        dimen = Geom:new{ x = 0, y = 0, w = L.W, h = L.H },
        FrameContainer:new{
            background = WHITE, bordersize = 0, padding = 0, margin = 0,
            width = L.W, height = L.H,
            vg,
        },
    }
    root.key_events = { KTExit = { { "Back" } } }
    function root:onKTExit() self:exit() return true end
    function root:exit()
        UIManager:close(self)
        if o.on_close then o.on_close() end
    end
    if o.on_swipe then
        root.ges_events = {
            KTSwipe = { GestureRange:new{ ges = "swipe", range = root.dimen } },
        }
        function root:onKTSwipe(_, ges)
            o.on_swipe(ges.direction)
            return true
        end
    end
    local count = 0
    -- refresh the whole app; every 12th call (or force_full) does a flashing full refresh
    function root:refresh(force_full)
        count = count + 1
        if force_full or count % 12 == 0 then
            UIManager:setDirty(self, "full")
        else
            UIManager:setDirty(self, "ui")
        end
    end
    return root
end
-- ===== end kit =====

-- ===== Battleship =====
-- ENGINE START
local N = 10
local FLEET = { { "Carrier", 5 }, { "Battleship", 4 }, { "Cruiser", 3 }, { "Submarine", 3 }, { "Destroyer", 2 } }
local function cidx(r, c) return (r - 1) * N + c end
local function rowOf(i) return math.floor((i - 1) / N) + 1 end
local function colOf(i) return (i - 1) % N + 1 end

-- random fleet placement; returns ships list and grid (cell -> ship number)
local function randomFleet()
    local ships, grid = {}, {}
    for i = 1, N * N do grid[i] = 0 end
    for s, f in ipairs(FLEET) do
        local len = f[2]
        while true do
            local horiz = math.random() < 0.5
            local r = math.random(horiz and N or (N - len + 1))
            local c = math.random(horiz and (N - len + 1) or N)
            local cells, ok = {}, true
            for k = 0, len - 1 do
                local i = horiz and cidx(r, c + k) or cidx(r + k, c)
                if grid[i] ~= 0 then ok = false; break end
                cells[#cells + 1] = i
            end
            if ok then
                for _, i in ipairs(cells) do grid[i] = s end
                ships[s] = { name = f[1], len = len, cells = cells }
                break
            end
        end
    end
    return ships, grid
end

local function sunkCount(ships, shots)
    local n = 0
    for _, sh in ipairs(ships) do
        local all = true
        for _, i in ipairs(sh.cells) do if shots[i] ~= 2 then all = false; break end end
        if all then n = n + 1 end
    end
    return n
end

local function isSunk(sh, shots)
    for _, i in ipairs(sh.cells) do if shots[i] ~= 2 then return false end end
    return true
end

-- Fire at cell i of a board; returns result "miss" | "hit" | "sunk", ship
local function fire(ships, grid, shots, i)
    if grid[i] == 0 then shots[i] = 1; return "miss" end
    shots[i] = 2
    local sh = ships[grid[i]]
    if isSunk(sh, shots) then return "sunk", sh end
    return "hit", sh
end

-- hunt/target AI with checkerboard parity. Knows only its shot grid and which ships it sank.
-- shots: 0 unshot, 1 miss, 2 hit. sunkcell: cell -> true for cells of ships already announced sunk
local function aiShot(shots, sunkcell, remaining)
    local function free(r, c) return r >= 1 and r <= N and c >= 1 and c <= N and shots[cidx(r, c)] == 0 end
    -- active hits: hit cells not belonging to a sunk ship
    local act = {}
    for i = 1, N * N do if shots[i] == 2 and not sunkcell[i] then act[#act + 1] = i end end
    if #act > 0 then
        -- find aligned pairs (neighbours) and extend the line
        local cand, best = {}, {}
        local isact = {}
        for _, i in ipairs(act) do isact[i] = true end
        for _, i in ipairs(act) do
            local r, c = rowOf(i), colOf(i)
            for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                if isact[cidx(math.min(r + d[1], N), math.min(c + d[2], N))] and (r + d[1] <= N and c + d[2] <= N) then
                    -- line through i and i+d: extend both ends
                    local a_r, a_c = r, c
                    while a_r - d[1] >= 1 and a_c - d[2] >= 1 and isact[cidx(a_r - d[1], a_c - d[2])] do a_r, a_c = a_r - d[1], a_c - d[2] end
                    local b_r, b_c = r + d[1], c + d[2]
                    while b_r + d[1] <= N and b_c + d[2] <= N and isact[cidx(b_r + d[1], b_c + d[2])] do b_r, b_c = b_r + d[1], b_c + d[2] end
                    if free(a_r - d[1], a_c - d[2]) then best[#best + 1] = cidx(a_r - d[1], a_c - d[2]) end
                    if free(b_r + d[1], b_c + d[2]) then best[#best + 1] = cidx(b_r + d[1], b_c + d[2]) end
                end
            end
        end
        if #best > 0 then return best[math.random(#best)] end
        for _, i in ipairs(act) do
            local r, c = rowOf(i), colOf(i)
            for _, d in ipairs({ { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } }) do
                if free(r + d[1], c + d[2]) then cand[#cand + 1] = cidx(r + d[1], c + d[2]) end
            end
        end
        if #cand > 0 then return cand[math.random(#cand)] end
    end
    -- hunt: parity cells where some remaining ship still fits; weight by number of placements
    local minlen = 99
    for _, l in ipairs(remaining) do if l < minlen then minlen = l end end
    local function fits(r, c)
        for _, len in ipairs(remaining) do
            for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                for off = 0, len - 1 do
                    local r0, c0 = r - d[1] * off, c - d[2] * off
                    local ok = true
                    for k = 0, len - 1 do
                        if not free(r0 + d[1] * k, c0 + d[2] * k) then ok = false; break end
                    end
                    if ok then return true end
                end
            end
        end
        return false
    end
    local par, any = {}, {}
    for r = 1, N do
        for c = 1, N do
            if shots[cidx(r, c)] == 0 then
                any[#any + 1] = cidx(r, c)
                if (r + c) % 2 == 0 and fits(r, c) then par[#par + 1] = cidx(r, c) end
            end
        end
    end
    if #par > 0 then return par[math.random(#par)] end
    local fit = {}
    for _, i in ipairs(any) do if fits(rowOf(i), colOf(i)) then fit[#fit + 1] = i end end
    if #fit > 0 then return fit[math.random(#fit)] end
    return any[math.random(#any)]
end
-- ENGINE END

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
local __kt_app = function(on_close)
    math.randomseed(os.time())
    local st = K.settings("battleship")
    local tally = { 0, 0 }
    -- me = player's fleet (AI shoots at it); en = enemy fleet (player shoots at it)
    local me_ships, me_grid, en_ships, en_grid
    local me_shots, en_shots, started, over, won, last_en, last_me, msg, sunk_me, nshots, nhits
    if st then
        local v = st:readSetting("tally"); if type(v) == "table" and #v == 2 then tally = v end
        v = st:readSetting("save")
        if type(v) == "table" and v.me_ships and v.en_ships and v.me_shots and v.en_shots then
            -- a damaged saved game must not stop the app from opening: drop it and start fresh
            local ok = pcall(function()
                me_ships, en_ships, me_shots, en_shots = v.me_ships, v.en_ships, v.me_shots, v.en_shots
                me_grid, en_grid = {}, {}
                for i = 1, N * N do me_grid[i], en_grid[i] = 0, 0 end
                for s, sh in ipairs(me_ships) do for _, i in ipairs(sh.cells) do me_grid[i] = s end end
                for s, sh in ipairs(en_ships) do for _, i in ipairs(sh.cells) do en_grid[i] = s end end
                started, over, won = v.started, v.over, v.won
                last_en, last_me, msg = v.last_en, v.last_me, v.msg
                nshots, nhits = v.nshots or 0, v.nhits or 0
            end)
            if not ok then me_ships, me_grid, en_ships, en_grid, me_shots, en_shots = nil, nil, nil, nil, nil, nil end
        end
    end
    local function save()
        if not st then return end
        pcall(function()
            st:saveSetting("tally", tally)
            st:saveSetting("save", {
                me_ships = me_ships, en_ships = en_ships, me_shots = me_shots, en_shots = en_shots,
                started = started, over = over, won = won, last_en = last_en, last_me = last_me,
                msg = msg, nshots = nshots, nhits = nhits,
            })
            st:flush()
        end)
    end

    local L = K.layout(1)
    L.board_w = L.W - 2 * L.side
    L.board_h = L.H - L.header - L.status - (L.btn + L.gap) - L.bottom - L.gap
    L.side_pad = math.floor(6 * L.u)
    local status = K.status(L.W, L.status, 36)
    local root, btn_reroll

    local function sunkCells()
        local t = {}
        for _, sh in ipairs(me_ships) do
            if isSunk(sh, me_shots) then for _, i in ipairs(sh.cells) do t[i] = true end end
        end
        return t
    end

    local function remainingLens()
        local t = {}
        for _, sh in ipairs(me_ships) do if not isSunk(sh, me_shots) then t[#t + 1] = sh.len end end
        return t
    end

    local function cellName(i) return string.char(64 + colOf(i)) .. rowOf(i) end

    local function rerollText()
        if started then return "Shots " .. nshots end
        return "Re-roll"
    end

    local function updateStatus()
        if over then
            status.set(won and "You win! Fleet destroyed." or "AI wins. Your fleet sank.")
        else
            status.set(msg or "Your fleet is placed. Fire at will!")
        end
    end

    local function newGame()
        me_ships, me_grid = randomFleet()
        en_ships, en_grid = randomFleet()
        me_shots, en_shots = {}, {}
        for i = 1, N * N do me_shots[i], en_shots[i] = 0, 0 end
        started, over, won, last_en, last_me = false, false, false, nil, nil
        nshots, nhits = 0, 0
        msg = "Fleet placed. Re-roll or fire!"
        if btn_reroll then K.setBtn(btn_reroll, rerollText()) end
        save()
        updateStatus()
    end

    if not me_ships then newGame() else updateStatus() end

    -- geometry (all relative to board widget origin)
    local lw, lh = math.floor(34 * L.u), math.floor(30 * L.u)
    local tc = math.floor(62 * L.u)             -- target cell
    local sc = math.floor(36 * L.u)             -- own-board cell
    local tw = lw + tc * N
    local tx = math.floor((L.board_w - tw) / 2)
    local function tgeom() return tx + lw, lh end                      -- grid origin of target board
    local sy = lh + tc * N + math.floor(22 * L.u)                      -- own board top (label row)
    local function sgeom() return L.side_pad + lw * 0 + math.floor(26 * L.u), sy + math.floor(26 * L.u) end

    local function paintGrid(bb, gx, gy, cell, lblpx, lblw, lblh, ox_lbl)
        bb:paintRect(gx, gy, cell * N, cell * N, WHITE)
        for k = 0, N do
            local lt = (k == 0 or k == N) and 4 or 1
            local col = (k == 0 or k == N) and BLACK or Blitbuffer.COLOR_GRAY_9
            bb:paintRect(gx + k * cell - (lt > 1 and 2 or 0), gy, lt, cell * N, col)
            bb:paintRect(gx, gy + k * cell - (lt > 1 and 2 or 0), cell * N, lt, col)
        end
        for k = 1, N do
            K.drawText(bb, string.char(64 + k), lblpx, gx + (k - 1) * cell, gy - lblh, cell, lblh, false, true)
            K.drawText(bb, tostring(k), lblpx, gx - lblw, gy + (k - 1) * cell, lblw, cell, false, true)
        end
    end

    local function drawMark(bb, cx, cy, cell, v, on_ship)
        if v == 1 then
            local KK = package.loaded["ktkit"]
            if KK then KK.circle(bb, cx, cy, math.floor(cell * 0.12), KK.C.blue) else bb:paintCircle(cx, cy, math.floor(cell * 0.12), Blitbuffer.COLOR_GRAY_5) end
        elseif v == 2 then
            local d = math.floor(cell * 0.28)
            local t = math.max(4, math.floor(cell * 0.12))
            K.line(bb, cx - d, cy - d, cx + d, cy + d, t, on_ship and WHITE or BLACK)
            K.line(bb, cx - d, cy + d, cx + d, cy - d, t, on_ship and WHITE or BLACK)
        end
    end

    local function paint(self, bb, x, y)
        -- target board
        local gx, gy = tgeom()
        gx, gy = x + gx, y + gy
        paintGrid(bb, gx, gy, tc, math.floor(26 * L.u), lw, lh)
        local sunk_en = {}
        for s, sh in ipairs(en_ships) do
            if isSunk(sh, en_shots) then
                for _, i in ipairs(sh.cells) do sunk_en[i] = true end
            elseif over then
                for _, i in ipairs(sh.cells) do
                    local KK = package.loaded["ktkit"]
                    if KK then KK.fill(bb, gx + (colOf(i) - 1) * tc + 5, gy + (rowOf(i) - 1) * tc + 5, tc - 9, tc - 9, KK.C.lorange)
                    else bb:paintRect(gx + (colOf(i) - 1) * tc + 5, gy + (rowOf(i) - 1) * tc + 5, tc - 9, tc - 9, Blitbuffer.COLOR_GRAY_D) end
                end
            end
        end
        for i = 1, N * N do
            local r, c = rowOf(i), colOf(i)
            local px, py = gx + (c - 1) * tc, gy + (r - 1) * tc
            if sunk_en[i] then
                bb:paintRect(px + 3, py + 3, tc - 5, tc - 5, BLACK)
                drawMark(bb, px + math.floor(tc / 2), py + math.floor(tc / 2), tc, 2, true)
            elseif en_shots[i] > 0 then
                drawMark(bb, px + math.floor(tc / 2), py + math.floor(tc / 2), tc, en_shots[i], false)
            end
            if last_en == i then
                bb:paintBorder(px + 2, py + 2, tc - 3, tc - 3, 4, BLACK)
            end
        end
        -- own board
        local ox, oy = sgeom()
        ox, oy = x + ox, y + oy
        paintGrid(bb, ox, oy, sc, math.floor(20 * L.u), math.floor(26 * L.u), math.floor(24 * L.u))
        for s, sh in ipairs(me_ships) do
            local sunk = isSunk(sh, me_shots)
            for _, i in ipairs(sh.cells) do
                local px, py = ox + (colOf(i) - 1) * sc, oy + (rowOf(i) - 1) * sc
                local KK = package.loaded["ktkit"]
                if KK then KK.fill(bb, px + 2, py + 2, sc - 3, sc - 3, sunk and KK.C.red or KK.C.navy)
                else bb:paintRect(px + 2, py + 2, sc - 3, sc - 3, sunk and BLACK or Blitbuffer.COLOR_GRAY_9) end
            end
        end
        for i = 1, N * N do
            if me_shots[i] > 0 then
                local px, py = ox + (colOf(i) - 1) * sc, oy + (rowOf(i) - 1) * sc
                drawMark(bb, px + math.floor(sc / 2), py + math.floor(sc / 2), sc, me_shots[i], me_grid[i] ~= 0)
                if last_me == i then bb:paintBorder(px + 1, py + 1, sc - 1, sc - 1, 3, BLACK) end
            end
        end
        K.drawText(bb, "YOUR FLEET", math.floor(24 * L.u), ox, oy + sc * N + 2, sc * N, math.floor(34 * L.u), false, true)
        -- fleet panel
        local px0 = ox + sc * N + math.floor(50 * L.u)
        local py0 = oy - math.floor(24 * L.u)
        K.drawText(bb, "ENEMY FLEET", math.floor(30 * L.u), px0, py0, math.floor(300 * L.u), math.floor(44 * L.u), false, true)
        local seg = math.floor(30 * L.u)
        local rowh = math.floor(50 * L.u)
        for s, sh in ipairs(en_ships) do
            local ry = py0 + math.floor(50 * L.u) + (s - 1) * rowh
            local sunk = isSunk(sh, en_shots)
            local nm = K.text(sh.name, math.floor(28 * L.u), false, sunk)
            nm:paintTo(bb, px0, ry + math.floor((rowh - nm:getSize().h) / 2))
            for k = 1, sh.len do
                local bx = px0 + math.floor(190 * L.u) + (k - 1) * (seg + 4)
                bb:paintRect(bx, ry + math.floor((rowh - seg) / 2), seg, seg, sunk and BLACK or WHITE)
                bb:paintBorder(bx, ry + math.floor((rowh - seg) / 2), seg, seg, 3, BLACK)
            end
        end
        local sy2 = py0 + math.floor(50 * L.u) + 5 * rowh + math.floor(8 * L.u)
        local line1 = string.format("Hits %d / %d", nhits, nshots)
        K.drawText(bb, line1, math.floor(30 * L.u), px0, sy2, math.floor(300 * L.u), math.floor(40 * L.u), false, false)
        K.drawText(bb, string.format("You %d   AI %d", tally[1], tally[2]), math.floor(30 * L.u), px0, sy2 + math.floor(40 * L.u), math.floor(300 * L.u), math.floor(40 * L.u), false, false)
    end

    local function onTap(_, bx, by)
        if over then return end
        local gx, gy = tgeom()
        local c = math.floor((bx - gx) / tc) + 1
        local r = math.floor((by - gy) / tc) + 1
        if bx < gx or by < gy or c < 1 or c > N or r < 1 or r > N then return end
        local i = cidx(r, c)
        if en_shots[i] ~= 0 then return end
        if not started then started = true; K.setBtn(btn_reroll, rerollText()) end
        local res, sh = fire(en_ships, en_grid, en_shots, i)
        nshots = nshots + 1
        last_en = i
        local m1
        if res == "miss" then m1 = "Miss"
        elseif res == "hit" then nhits = nhits + 1; m1 = "Hit!"
        else nhits = nhits + 1; m1 = "Sunk " .. sh.name .. "!" end
        if sunkCount(en_ships, en_shots) == #en_ships then
            over, won = true, true
            tally[1] = tally[1] + 1
        else
            local ai = aiShot(me_shots, sunkCells(), remainingLens())
            local r2, sh2 = fire(me_ships, me_grid, me_shots, ai)
            last_me = ai
            local m2
            if r2 == "miss" then m2 = "AI " .. cellName(ai) .. " miss"
            elseif r2 == "hit" then m2 = "AI " .. cellName(ai) .. " hit!"
            else m2 = "AI sank " .. sh2.name .. "!" end
            msg = m1 .. "   |   " .. m2
            if sunkCount(me_ships, me_shots) == #me_ships then
                over, won = true, false
                tally[2] = tally[2] + 1
            end
        end
        K.setBtn(btn_reroll, rerollText())
        save()
        updateStatus()
        root:refresh(over)
    end

    local board = K.board(L.board_w, L.board_h, paint, onTap)
    local function indent(r)
        return HorizontalGroup:new{ HorizontalSpan:new{ width = L.side }, r }
    end
    local row1 = K.row({
        { text = "New Game", callback = function() newGame(); root:refresh(true) end },
        { text = rerollText(), callback = function()
            if started or over then return end
            me_ships, me_grid = randomFleet()
            save()
            root:refresh()
        end },
        { text = "Exit", callback = function() root:exit() end },
    }, L.W - 2 * L.side, L.btn, L.gap, 34)
    btn_reroll = row1.buttons[2]
    K.setBtn(btn_reroll, rerollText())

    root = K.root(L, {
        title = "Battleship", status = status, board = board,
        rows = { indent(row1) }, on_close = on_close,
    })
    UIManager:show(root)
    root:refresh(true)
end

return __kt_app

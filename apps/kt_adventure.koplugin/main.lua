-- kobotools: Skerry Light, a choice-based text adventure (data-driven: data.lua + engine.lua)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.adventure = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local E = dofile(plugin_dir .. "/engine.lua")
    local D = dofile(plugin_dir .. "/data.lua")
    local ScrollTextWidget = require("ui/widget/scrolltextwidget")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Geom = require("ui/geometry")
    local VerticalGroup = require("ui/widget/verticalgroup")

    local settings = UI.settings(KT, "adventure")
    local g = E.new(D)
    local view = "title"
    local app
    local inv_page, choice_page, map_note = 1, 1, nil
    local slot_note
    local slots_from = "title"
    local ENDINGS_TOTAL = 0
    for _ in pairs(D.endings) do ENDINGS_TOTAL = ENDINGS_TOTAL + 1 end

    local MARGIN = UI.margin
    local GAP = 12
    local BTN_H = 96

    -- ---------- persistence ----------
    local function flush() pcall(function() settings:flush() end) end
    local function autosave()
        if g.S.ended then settings:delSetting("auto") else settings:saveSetting("auto", g:snapshot()) end
        flush()
    end
    local function summary(S)
        return string.format("%s - %d pts - %d moves", D.rooms[S.loc].name, S.score, S.moves)
    end
    local function validState(S)
        return type(S) == "table" and type(S.where) == "table" and type(S.flags) == "table"
            and type(S.visited) == "table" and type(S.order) == "table" and D.rooms[S.loc]
    end
    local function endingsSeen()
        local seen = settings:readSetting("endings") or {}
        local n = 0
        for _ in pairs(seen) do n = n + 1 end
        return n, seen
    end

    -- ---------- widget helpers ----------
    local function label(text, w, h, cb, o)
        o = o or {}
        local len = #text
        if len <= 16 and not o.small then
            return UI.btn{ text = text, w = w, h = h, size = o.size or 25, cb = cb, enabled = o.enabled, dark = o.dark }
        end
        local fg = o.dark and UI.WHITE or UI.BLACK
        local tb = TextBoxWidget:new{
            text = text, face = UI.face(len > 34 and 17 or 19), width = w - 28, alignment = "center",
            bold = true, fgcolor = fg,
        }
        return UI.btn{ widget = tb, w = w, h = h, cb = cb, enabled = o.enabled, dark = o.dark }
    end

    -- grid of buttons, 2 columns. specs: { {text=, cb=}, ... }
    local function grid(specs, cw)
        local bw = math.floor((cw - GAP) / 2)
        local vg = VerticalGroup:new{ align = "left" }
        local i = 1
        while i <= #specs do
            local a, b = specs[i], specs[i + 1]
            local row = { label(a.text, bw, BTN_H, a.cb, a) }
            if b then row[2] = label(b.text, bw, BTN_H, b.cb, b) end
            vg[#vg + 1] = UI.hrow(row, GAP)
            vg[#vg + 1] = UI.vspace(GAP)
            i = i + 2
        end
        return vg
    end

    local function rowOf(specs, cw, h)
        local n = #specs
        local bw = math.floor((cw - GAP * (n - 1)) / n)
        local w = {}
        for i, s in ipairs(specs) do w[i] = label(s.text, bw, h or BTN_H, s.cb, s) end
        return UI.hrow(w, GAP)
    end

    -- scrolling text block; returns widget, scrollable? and the scroll button column
    local function textBlock(text, w, h, size)
        size = size or 21
        local stw = ScrollTextWidget:new{
            text = text, face = UI.face(size), width = w, height = h, dialog = app,
            scroll_bar_width = 8, text_scroll_span = 10,
        }
        local tw = stw.text_widget
        if tw:getAllLineCount() <= tw:getVisLineCount() then
            return stw, false
        end
        local bw = 92
        stw = ScrollTextWidget:new{
            text = text, face = UI.face(size), width = w - bw - GAP, height = h, dialog = app,
            scroll_bar_width = 8, text_scroll_span = 10,
        }
        local bh = math.floor((h - GAP) / 2)
        local col = VerticalGroup:new{ align = "left",
            UI.btn{ text = "^", w = bw, h = bh, size = 34, cb = function()
                stw:scrollUp()
            end },
            UI.vspace(GAP),
            UI.btn{ text = "v", w = bw, h = bh, size = 30, cb = function()
                stw:scrollDown()
            end },
        }
        return UI.hrow({ stw, col }, GAP), true
    end

    local function pad(widget, cw)
        return UI.hrow({ UI.hspace(MARGIN), widget }, 0)
    end

    local function refresh(full)
        if full then app:fullRefresh() else app:rebuild() end
    end

    local function setView(v)
        view = v
        if v == "game" then app:setTitle(g:room().name) elseif v == "inv" then app:setTitle("Inventory")
        elseif v == "map" then app:setTitle("Map") elseif v == "slots" then app:setTitle("Save / Restore")
        elseif v == "end" then app:setTitle("The End") else app:setTitle(D.title) end
        refresh(true)
    end

    -- ---------- game actions ----------
    local function afterMove(prev_loc)
        autosave()
        if g.S.ended then
            local n, seen = endingsSeen()
            seen[g.S.ended] = true
            settings:saveSetting("endings", seen)
            flush()
            setView("end")
        else
            if prev_loc ~= g.S.loc then setView("game") else app:setTitle(g:room().name); refresh(false) end
        end
    end

    local function doChoice(c)
        local prev = g.S.loc
        local r, a = g:perform(c)
        if r == "ask" then
            UI.input{ title = a.label, hint = a.ask.prompt, number = true, ok = "Try", cb = function(t)
                g:perform(c, t or "")
                afterMove(prev)
            end }
            return
        end
        afterMove(prev)
    end

    local function newGame()
        g:reset()
        choice_page, inv_page = 1, 1
        view = "intro"
        app:setTitle(D.title)
        autosave()
        refresh(true)
    end

    local function loadState(S)
        if not validState(S) then UI.info("That save is not readable."); return false end
        g:load(S)
        choice_page, inv_page = 1, 1
        setView("game")
        return true
    end

    local function menu()
        UI.sheet("Menu", {
            { text = "Hint", cb = function() g:hint(); autosave(); setView("game") end },
            { text = "Save / Restore", cb = function() slot_note = nil; slots_from = "game"; setView("slots") end },
            { text = "Restart game", cb = function()
                UI.confirm("Start the story over? Your current progress stays in the autosave until you move.", "Restart", newGame)
            end },
            { text = "Title screen", cb = function() setView("title") end },
        })
    end

    -- ---------- views ----------
    local views = {}

    function views.title(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        vg[#vg + 1] = UI.vspace(40)
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 110 }, UI.text("SKERRY LIGHT", 60, { bold = true }) }
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 60 }, UI.text("an interactive story in a storm", 24) }
        vg[#vg + 1] = UI.vspace(30)
        local tb = TextBoxWidget:new{
            text = "You are Wren. The lighthouse your uncle keeps has gone dark, a ship is coming, and the tide is rising. Explore, collect, solve, and decide what kind of ending the night gets.\n\nTap the buttons to move, take things and act. Your progress is saved automatically.",
            face = UI.face(21), width = cw, alignment = "left",
        }
        vg[#vg + 1] = pad(tb)
        vg[#vg + 1] = UI.vspace(40)
        local specs = {}
        if settings:readSetting("auto") then
            specs[#specs + 1] = { text = "Continue", cb = function()
                loadState(settings:readSetting("auto"))
            end }
        end
        specs[#specs + 1] = { text = "New Game", cb = newGame }
        specs[#specs + 1] = { text = "Restore Game", cb = function() slot_note = nil; slots_from = "title"; setView("slots") end }
        for _, s in ipairs(specs) do
            vg[#vg + 1] = pad(UI.btn{ text = s.text, w = cw, h = 110, size = 30, cb = s.cb })
            vg[#vg + 1] = UI.vspace(GAP + 6)
        end
        local n = endingsSeen()
        vg[#vg + 1] = UI.vspace(20)
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 50 },
            UI.text(string.format("Endings found: %d of %d", n, ENDINGS_TOTAL), 22) }
        return vg
    end

    function views.intro(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        vg[#vg + 1] = UI.vspace(GAP)
        local th = bh - BTN_H - 3 * GAP - 20
        local tb = textBlock(D.intro, cw, th, 22)
        vg[#vg + 1] = pad(tb)
        vg[#vg + 1] = UI.vspace(GAP)
        vg[#vg + 1] = pad(UI.btn{ text = "Begin", w = cw, h = BTN_H, size = 30, cb = function()
            g:look()
            setView("game")
        end })
        return vg
    end

    function views.game(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        -- status row
        local S = g.S
        local status = UI.hrow({
            UI.fixed(UI.text(string.format("Score %d / %d", S.score, D.max_score), 24, { bold = true }), cw - 260, 50),
            UI.text(string.format("Moves %d", S.moves), 24),
        }, 0)
        vg[#vg + 1] = UI.vspace(6)
        vg[#vg + 1] = pad(status)
        -- choices
        local all = g:choices()
        local bottom_h = BTN_H - 6
        local avail = bh - 62 - bottom_h - 3 * GAP
        local min_text = 380
        local maxrows = math.max(2, math.floor((avail - min_text) / (BTN_H + GAP)))
        local slots = maxrows * 2
        local shown = all
        local pages = 1
        if #all > slots then
            local per = slots - 1
            pages = math.ceil(#all / per)
            if choice_page > pages then choice_page = 1 end
            shown = {}
            for i = (choice_page - 1) * per + 1, math.min(#all, choice_page * per) do shown[#shown + 1] = all[i] end
        else
            choice_page = 1
        end
        local specs = {}
        for _, c in ipairs(shown) do
            specs[#specs + 1] = { text = c.label, cb = function() doChoice(c) end }
        end
        if pages > 1 then
            specs[#specs + 1] = { text = string.format("More... (%d/%d)", choice_page, pages), small = true, cb = function()
                choice_page = choice_page % pages + 1
                refresh(false)
            end }
        end
        local rows = math.ceil(#specs / 2)
        local text_h = avail - rows * (BTN_H + GAP)
        local tb = textBlock(S.text, cw, text_h, 21)
        vg[#vg + 1] = pad(tb)
        vg[#vg + 1] = UI.vspace(GAP)
        vg[#vg + 1] = pad(grid(specs, cw))
        -- bottom bar
        vg[#vg + 1] = pad(rowOf({
            { text = "Look", cb = function() g:look(); refresh(false) end },
            { text = "Items", cb = function() inv_page = 1; setView("inv") end },
            { text = "Map", cb = function() setView("map") end },
            { text = "Menu", cb = menu },
        }, cw, bottom_h))
        return vg
    end

    function views.inv(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        local items = g:inventory()
        vg[#vg + 1] = UI.vspace(10)
        local head = #items == 0 and "You are carrying nothing." or "Tap an item to examine it."
        vg[#vg + 1] = pad(UI.text(head, 24, { bold = true }))
        vg[#vg + 1] = UI.vspace(GAP)
        local per = 12
        local pages = math.max(1, math.ceil(#items / per))
        if inv_page > pages then inv_page = pages end
        local specs = {}
        for i = (inv_page - 1) * per + 1, math.min(#items, inv_page * per) do
            local id = items[i]
            specs[#specs + 1] = { text = g:itemName(id), cb = function()
                g:examine(id)
                setView("game")
            end }
        end
        vg[#vg + 1] = pad(grid(specs, cw))
        if pages > 1 then
            vg[#vg + 1] = pad(UI.pager(cw, BTN_H - 10, inv_page, pages, function(p) inv_page = p; refresh(false) end))
            vg[#vg + 1] = UI.vspace(GAP)
        end
        vg[#vg + 1] = pad(UI.btn{ text = "Back to story", w = cw, h = BTN_H, size = 28, cb = function() setView("game") end })
        return vg
    end

    local function mapText()
        local S = g.S
        local lines = {}
        local total = 0
        for _ in pairs(D.rooms) do total = total + 1 end
        lines[#lines + 1] = string.format("Places visited: %d of %d\n", #S.order, total)
        local regions, order = {}, {}
        for _, id in ipairs(S.order) do
            local r = D.rooms[id]
            if not regions[r.region] then regions[r.region] = {}; order[#order + 1] = r.region end
            table.insert(regions[r.region], id)
        end
        local short = { north = "N", south = "S", east = "E", west = "W", up = "Up", down = "Down" }
        for _, reg in ipairs(order) do
            lines[#lines + 1] = "== " .. string.upper(reg) .. " =="
            for _, id in ipairs(regions[reg]) do
                local r = D.rooms[id]
                local conn = {}
                for _, dir in ipairs(E.DIRS) do
                    local ex = r.exits and r.exits[dir]
                    if ex then
                        local to = type(ex) == "table" and ex.to or ex
                        if S.visited[to] then conn[#conn + 1] = short[dir] .. ": " .. D.rooms[to].name end
                    end
                end
                local line = (id == S.loc and "> " or "- ") .. r.name .. (id == S.loc and "   (you are here)" or "")
                lines[#lines + 1] = line
                if #conn > 0 then lines[#lines + 1] = "     " .. table.concat(conn, ", ") end
            end
            lines[#lines + 1] = ""
        end
        return table.concat(lines, "\n")
    end

    function views.map(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        vg[#vg + 1] = UI.vspace(GAP)
        local tb = textBlock(mapText(), cw, bh - BTN_H - 3 * GAP - 10, 20)
        vg[#vg + 1] = pad(tb)
        vg[#vg + 1] = UI.vspace(GAP)
        vg[#vg + 1] = pad(UI.btn{ text = "Back to story", w = cw, h = BTN_H, size = 28, cb = function() setView("game") end })
        return vg
    end

    function views.slots(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        vg[#vg + 1] = UI.vspace(GAP)
        local note = slot_note or "Three save slots. Autosave is separate."
        vg[#vg + 1] = pad(UI.text(note, 22, { bold = true, max_width = cw }))
        vg[#vg + 1] = UI.vspace(GAP)
        for i = 1, 3 do
            local key = "slot" .. i
            local sv = settings:readSetting(key)
            local ok = type(sv) == "table" and validState(sv)
            local desc = ok and summary(sv) or "empty"
            vg[#vg + 1] = pad(UI.para(string.format("Slot %d: %s", i, desc), 22, cw))
            vg[#vg + 1] = UI.vspace(6)
            vg[#vg + 1] = pad(rowOf({
                { text = "Save here", cb = function()
                    settings:saveSetting(key, g:snapshot()); flush()
                    slot_note = "Saved to slot " .. i .. "."
                    refresh(false)
                end },
                { text = "Restore", enabled = ok, cb = function()
                    if ok then loadState(sv) end
                end },
            }, cw, BTN_H))
            vg[#vg + 1] = UI.vspace(GAP + 8)
        end
        vg[#vg + 1] = pad(UI.btn{ text = "Back", w = cw, h = BTN_H, size = 28, cb = function()
            setView(slots_from)
        end })
        return vg
    end

    local function rankFor(score)
        for _, r in ipairs(D.ranks) do if score >= r[1] then return r[2] end end
        return ""
    end

    views["end"] = function(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        local en = D.endings[g.S.ended] or { title = "The End", text = "" }
        vg[#vg + 1] = UI.vspace(GAP)
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 84 }, UI.text(en.title, 38, { bold = true, max_width = cw }) }
        local th = bh - 84 - 100 - BTN_H - 5 * GAP
        vg[#vg + 1] = pad(textBlock(g.S.text, cw, th, 21))
        vg[#vg + 1] = UI.vspace(GAP)
        local n = endingsSeen()
        local line = string.format("Score %d / %d", g.S.score, D.max_score)
        if en.rank then line = line .. "  -  " .. rankFor(g.S.score) end
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 52 }, UI.text(line, 24, { bold = true, max_width = cw }) }
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 44 },
            UI.text(string.format("Endings found: %d of %d", n, ENDINGS_TOTAL), 20) }
        vg[#vg + 1] = UI.vspace(GAP)
        vg[#vg + 1] = pad(rowOf({
            { text = "New Game", cb = newGame },
            { text = "Title", cb = function() setView("title") end },
        }, cw, BTN_H))
        return vg
    end

    -- ---------- app shell ----------
    app = UI.app{
        title = D.title,
        on_exit = on_close,
        before_exit = function()
            if view ~= "title" and view ~= "intro" then autosave() end
        end,
        build = function(a, bw, bh)
            return views[view](bw, bh)
        end,
    }
end

return WidgetContainer:extend{ name = "kt_adventure", is_doc_only = false }

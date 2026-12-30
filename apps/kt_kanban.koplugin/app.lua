-- kobotools: kanban boards (To do / Doing / Done, one column at a time for portrait e-ink)
-- State lives in KT.dataDir("kanban")/state.lua.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."
-- first n bytes of s, never ending inside a UTF-8 character
local function ucut(s, n)
    if #s <= n then return s end
    while n > 0 and (s:byte(n + 1) or 0) >= 0x80 and (s:byte(n + 1) or 0) < 0xC0 do n = n - 1 end
    return s:sub(1, n)
end

return function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Blitbuffer = require("ffi/blitbuffer")

    local settings = UI.settings(KT, "kanban")
    local boards = settings:readSetting("boards")
    if type(boards) ~= "table" or #boards == 0 then
        boards = { { name = "Board", cards = {} } }
    end
    local current = settings:readSetting("current") or 1
    if not boards[current] then current = 1 end
    local col = settings:readSetting("col") or 1
    if col < 1 or col > 3 then col = 1 end

    local COLS = { "To do", "Doing", "Done" }
    local view = "board" -- or "boards"
    local page = 1
    local app

    local function save()
        settings:saveSetting("boards", boards)
        settings:saveSetting("current", current)
        settings:saveSetting("col", col)
        settings:flush()
    end

    local function trim(t) return ((t or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

    local function colCards(board, c)
        local out = {}
        for _, cd in ipairs(board.cards) do
            if cd.col == c then out[#out + 1] = cd end
        end
        return out
    end
    local function counts(board)
        return #colCards(board, 1), #colCards(board, 2), #colCards(board, 3)
    end

    local function moveCard(card, to)
        -- re-append so the card lands at the bottom of its new column
        local list = boards[current].cards
        for i, c in ipairs(list) do
            if c == card then table.remove(list, i) break end
        end
        card.col = to
        table.insert(list, card)
        col = to -- follow the card
        page = 1
        save(); app:rebuild()
    end

    local function addCard()
        UI.input{ title = "New card in " .. COLS[col], hint = "What is it?", ok = "Add", multiline = false, cb = function(t)
            t = trim(t)
            if t == "" then return end
            table.insert(boards[current].cards, { text = t, col = col })
            -- jump to the last page so the new card is visible
            local n = #colCards(boards[current], col)
            page = 9999
            save(); app:rebuild()
        end }
    end

    local function cardSheet(card)
        local items = {}
        if card.col > 1 then
            items[#items + 1] = { text = "\u{2190} Move to " .. COLS[card.col - 1], cb = function() moveCard(card, card.col - 1) end }
        end
        if card.col < 3 then
            items[#items + 1] = { text = "Move to " .. COLS[card.col + 1] .. " \u{2192}", cb = function() moveCard(card, card.col + 1) end }
        end
        items[#items + 1] = { text = "Edit", cb = function()
            UI.input{ title = "Edit card", text = card.text, cb = function(t)
                t = trim(t)
                if t == "" then return end
                card.text = t; save(); app:rebuild()
            end }
        end }
        items[#items + 1] = { text = "Delete", cb = function()
            UI.confirm("Delete this card?", "Delete", function()
                local list = boards[current].cards
                for i, c in ipairs(list) do
                    if c == card then table.remove(list, i) break end
                end
                save(); app:rebuild()
            end)
        end }
        UI.sheet(ucut(card.text, 60), items)
    end

    local function newBoard()
        UI.input{ title = "New board", hint = "Board name", ok = "Create", cb = function(t)
            t = trim(t)
            if t == "" then return end
            table.insert(boards, { name = t, cards = {} })
            current = #boards; col = 1; page = 1; view = "board"
            save(); app:rebuild()
        end }
    end

    local function boardSheet(idx)
        local b = boards[idx]
        UI.sheet(b.name, {
            { text = "Rename", cb = function()
                UI.input{ title = "Rename board", text = b.name, cb = function(t)
                    t = trim(t)
                    if t == "" then return end
                    b.name = t; save(); app:rebuild()
                end }
            end },
            { text = "Clear Done column", cb = function()
                local n = #colCards(b, 3)
                if n == 0 then UI.info("No cards in Done.", 2) return end
                UI.confirm("Remove " .. n .. " card" .. (n == 1 and "" or "s") .. " from Done?", "Clear", function()
                    local keep = {}
                    for _, c in ipairs(b.cards) do if c.col ~= 3 then keep[#keep + 1] = c end end
                    b.cards = keep
                    save(); app:rebuild()
                end)
            end },
            { text = "Delete board", cb = function()
                if #boards <= 1 then UI.info("Can't delete the last board.") return end
                UI.confirm("Delete board \"" .. b.name .. "\" and all its cards?", "Delete", function()
                    table.remove(boards, idx)
                    if current > #boards then current = #boards end
                    page = 1
                    save(); app:rebuild()
                end)
            end },
        })
    end

    ---------------------------------------------------------------- views
    local function buildBoard(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local board = boards[current]
        local c1, c2, c3 = counts(board)
        local cnt = { c1, c2, c3 }

        local bwid = math.floor(inner * 0.30)
        local toolbar = UI.hrow({
            UI.btn{ text = "Boards", w = bwid, h = 96, size = 28,
                cb = function() view = "boards"; page = 1; app:rebuild() end },
            UI.btn{ text = "+ Add card", w = inner - bwid - 12, h = 96, size = 32, dark = true, cb = addCard },
        }, 12)

        local head = UI.hrow({
            UI.fixed(UI.text(board.name, 32, { bold = true, max_width = inner - 260 }), inner - 260, 64),
            UI.fixed(UI.text((c1 + c2 + c3) .. " cards", 24, { fg = UI.GRAY }), 260, 64),
        }, 0)

        local tw = math.floor((inner - 2 * 10) / 3)
        local tabs = {}
        for c = 1, 3 do
            tabs[#tabs + 1] = UI.btn{ text = COLS[c] .. "  " .. cnt[c], w = tw, h = 100, size = 28, dark = col == c,
                cb = function() col = c; page = 1; save(); app:rebuild() end }
        end

        local cards = colCards(board, col)
        local row_h = 170
        local chrome = 12 + 96 + 12 + 64 + 8 + 100 + 14 + 12 + 90 + 24
        local per = math.max(1, math.floor((bh - chrome) / row_h))
        local pages = math.max(1, math.ceil(#cards / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#cards, page * per) do
            local cd = cards[i]
            local body = UI.para(cd.text, 26, inner - 60, { height = 130 })
            rows[#rows + 1] = UI.vcol({
                UI.btn{ widget = body, w = inner, h = row_h - 14, border = 3, radius = 12, align = "left",
                    cb = function() cardSheet(cd) end, hold = function() cardSheet(cd) end },
                UI.vspace(14),
            }, 0)
        end
        if #cards == 0 then
            rows[#rows + 1] = UI.vspace(50)
            rows[#rows + 1] = UI.para("Nothing in \"" .. COLS[col] .. "\".\nTap \"+ Add card\" to add one here.", 30, inner, { fg = UI.GRAY })
        end
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h)
        local foot = UI.pager(inner, 90, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(12), toolbar, UI.vspace(12), head, UI.vspace(8), UI.hrow(tabs, 10), UI.vspace(14),
                area, UI.vspace(12), foot }, 0) }
    end

    local function buildBoards(bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local row_h, foot_h = 160, 90
        local per = math.max(1, math.floor((bh - 12 - 96 - 14 - foot_h - 40) / row_h))
        local pages = math.max(1, math.ceil(#boards / per))
        if page > pages then page = pages end
        local rows = {}
        for i = (page - 1) * per + 1, math.min(#boards, page * per) do
            local b = boards[i]
            local a, bb, c = counts(b)
            local label = UI.vcol({
                UI.text((i == current and "\u{2022} " or "") .. b.name, 32, { bold = i == current, max_width = inner - 280 }),
                UI.text(a .. " to do  \u{00B7}  " .. bb .. " doing  \u{00B7}  " .. c .. " done", 22, { fg = UI.GRAY, max_width = inner - 280 }),
            }, 0)
            rows[#rows + 1] = UI.vcol({
                UI.hrow({
                    UI.tappable(label, inner - 140, row_h - 8, function()
                        current = i; view = "board"; col = 1; page = 1; save(); app:rebuild() end,
                        function() boardSheet(i) end),
                    UI.btn{ text = "...", w = 110, h = 84, size = 30, cb = function() boardSheet(i) end },
                }, 0),
                UI.hline(inner, Blitbuffer.COLOR_LIGHT_GRAY),
            }, 0)
        end
        local area = UI.fixed(UI.vcol(rows, 0), inner, per * row_h + 10)
        local bk = math.floor(inner * 0.35)
        local top = UI.hrow({
            UI.btn{ text = "< Back", w = bk, h = 96, size = 28, cb = function() view = "board"; page = 1; app:rebuild() end },
            UI.btn{ text = "+ New board", w = inner - bk - 12, h = 96, size = 30, dark = true, cb = newBoard },
        }, 12)
        local foot = UI.pager(inner, foot_h, page, pages, function(p) page = p; app:rebuild() end)
        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({ UI.vspace(12), top, UI.vspace(14), area, UI.vspace(14), foot }, 0) }
    end

    app = UI.app{
        title = "Kanban",
        on_exit = on_close,
        before_exit = save,
        build = function(a, bw, bh)
            a.title = view == "boards" and "Boards" or "Kanban"
            return view == "boards" and buildBoards(bw, bh) or buildBoard(bw, bh)
        end,
        on_swipe = function(dir)
            if view ~= "board" then return end
            -- swipe left/right between columns; swipe up/down for pages
            if dir == "west" and col < 3 then col = col + 1; page = 1; save(); app:rebuild()
            elseif dir == "east" and col > 1 then col = col - 1; page = 1; save(); app:rebuild()
            elseif dir == "north" then page = page + 1; app:rebuild()
            elseif dir == "south" and page > 1 then page = page - 1; app:rebuild() end
        end,
    }
end

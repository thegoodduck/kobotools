-- kobotools: Trivia quiz (435 multiple-choice questions in 10 categories, rounds of 10)
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.trivia = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local ScrollTextWidget = require("ui/widget/scrolltextwidget")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local Geom = require("ui/geometry")
    local VerticalGroup = require("ui/widget/verticalgroup")

    local CATS = {
        { key = "science", name = "Science" }, { key = "history", name = "History" },
        { key = "geography", name = "Geography" }, { key = "literature", name = "Literature" },
        { key = "nature", name = "Nature" }, { key = "space", name = "Space" },
        { key = "sports", name = "Sports" }, { key = "food", name = "Food" },
        { key = "language", name = "Language" }, { key = "tech", name = "Tech" },
    }
    local LEVELS = { { name = "Any level", d = nil }, { name = "Easy", d = 1 }, { name = "Medium", d = 2 }, { name = "Hard", d = 3 } }
    local ROUND = 10
    local RECENT_MAX = 260

    -- ---------- data ----------
    local bank, total_q = {}, 0
    for _, c in ipairs(CATS) do
        local ok, list = pcall(dofile, plugin_dir .. "/q_" .. c.key .. ".lua")
        bank[c.key] = ok and list or {}
        total_q = total_q + #bank[c.key]
    end

    -- ---------- persistence ----------
    local settings = UI.settings(KT, "trivia")
    local best = settings:readSetting("best") or {}
    local stats = settings:readSetting("stats") or {}
    local recent = settings:readSetting("recent") or {}
    local level = settings:readSetting("level") or 1
    if not LEVELS[level] then level = 1 end
    local function save()
        settings:saveSetting("best", best)
        settings:saveSetting("stats", stats)
        settings:saveSetting("recent", recent)
        settings:saveSetting("level", level)
        pcall(function() settings:flush() end)
    end
    local function pushRecent(id)
        for i = #recent, 1, -1 do if recent[i] == id then table.remove(recent, i) end end
        recent[#recent + 1] = id
        while #recent > RECENT_MAX do table.remove(recent, 1) end
    end

    math.randomseed(os.time() + math.floor(os.clock() * 1000))
    local function shuffle(t)
        for i = #t, 2, -1 do
            local j = math.random(i)
            t[i], t[j] = t[j], t[i]
        end
        return t
    end

    -- ---------- round logic ----------
    local view = "menu"
    local app
    local R -- current round: { cat=key|"mixed", list={q...}, i=1, score=0, answered=nil, missed={} }

    local function buildRound(cat)
        local pool = {}
        for _, c in ipairs(CATS) do
            if cat == "mixed" or cat == c.key then
                for idx, q in ipairs(bank[c.key]) do
                    local d = LEVELS[level].d
                    if not d or q[6] == d then
                        pool[#pool + 1] = { id = c.key .. ":" .. idx, cat = c.key, q = q }
                    end
                end
            end
        end
        if #pool == 0 then -- level filter emptied the pool
            for _, c in ipairs(CATS) do
                if cat == "mixed" or cat == c.key then
                    for idx, q in ipairs(bank[c.key]) do pool[#pool + 1] = { id = c.key .. ":" .. idx, cat = c.key, q = q } end
                end
            end
        end
        local rpos = {}
        for i, id in ipairs(recent) do rpos[id] = i end
        local fresh, old = {}, {}
        for _, e in ipairs(pool) do
            if rpos[e.id] then old[#old + 1] = e else fresh[#fresh + 1] = e end
        end
        shuffle(fresh)
        table.sort(old, function(a, b) return rpos[a.id] < rpos[b.id] end) -- oldest first
        local list = {}
        for _, e in ipairs(fresh) do
            if #list >= ROUND then break end
            list[#list + 1] = e
        end
        for _, e in ipairs(old) do
            if #list >= ROUND then break end
            list[#list + 1] = e
        end
        if cat == "mixed" then
            -- a fresh pool of one category could dominate: that is fine, it is random
        end
        return list
    end

    local function prepareQuestion()
        local e = R.list[R.i]
        local q = e.q
        local answers = {}
        for k = 2, 5 do answers[#answers + 1] = { text = q[k], correct = (k == 2) } end
        shuffle(answers)
        R.answers = answers
        R.answered = nil
        pushRecent(e.id)
    end

    local function catName(key)
        if key == "mixed" then return "Mixed" end
        for _, c in ipairs(CATS) do if c.key == key then return c.name end end
        return key
    end

    local function startRound(cat)
        local list = buildRound(cat)
        if #list == 0 then UI.info("No questions available."); return end
        R = { cat = cat, list = list, i = 1, score = 0, missed = {} }
        prepareQuestion()
        view = "question"
        app:setTitle(catName(cat))
        app:fullRefresh()
    end

    local function answer(n)
        if R.answered then return end
        local e = R.list[R.i]
        local a = R.answers[n]
        R.answered = n
        local st = stats[e.cat] or { asked = 0, correct = 0 }
        st.asked = st.asked + 1
        if a.correct then
            R.score = R.score + 1
            st.correct = st.correct + 1
        else
            R.missed[#R.missed + 1] = { q = e.q[1], right = e.q[2], given = a.text }
        end
        stats[e.cat] = st
        save()
        app:rebuild()
    end

    local function finishRound()
        local prev = best[R.cat]
        R.new_best = (#R.list == ROUND) and (not prev or R.score > prev)
        if R.new_best then best[R.cat] = R.score end
        R.prev_best = prev
        save()
        view = "results"
        app:setTitle("Round complete")
        app:fullRefresh()
    end

    local function nextQuestion()
        if R.i >= #R.list then finishRound(); return end
        R.i = R.i + 1
        prepareQuestion()
        if R.i % 4 == 0 then app:fullRefresh() else app:rebuild() end
    end

    local function toMenu()
        view = "menu"
        app:setTitle("Trivia")
        app:fullRefresh()
    end

    -- ---------- widget helpers ----------
    local MARGIN = UI.margin
    local GAP = 12
    local function pad(widget) return UI.hrow({ UI.hspace(MARGIN), widget }, 0) end

    local function wrapBtn(text, w, h, cb, o)
        o = o or {}
        local fg = UI.BLACK
        if o.dark then fg = UI.WHITE elseif o.bg then fg = UI.BLACK elseif o.enabled == false then fg = UI.GRAY end
        local tb = TextBoxWidget:new{
            text = text, face = UI.face(o.size or 22), width = w - 36, alignment = o.align or "center",
            bold = o.bold ~= false, fgcolor = fg, bgcolor = o.dark and UI.BLACK or o.bg or UI.WHITE,
        }
        return UI.btn{ widget = tb, w = w, h = h, cb = cb, dark = o.dark, bg = o.bg, enabled = o.enabled }
    end

    -- ---------- views ----------
    local views = {}

    function views.menu(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        vg[#vg + 1] = UI.vspace(14)
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 90 }, UI.text("TRIVIA", 56, { bold = true }) }
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 50 },
            UI.text(string.format("%d questions - rounds of %d", total_q, ROUND), 22) }
        vg[#vg + 1] = UI.vspace(10)
        vg[#vg + 1] = pad(wrapBtn("Level: " .. LEVELS[level].name .. "   (tap to change)", cw, 84, function()
            level = level % #LEVELS + 1
            save()
            app:rebuild()
        end, { size = 20 }))
        vg[#vg + 1] = UI.vspace(GAP + 6)
        local entries = { { key = "mixed", name = "Mixed (all categories)" } }
        for _, c in ipairs(CATS) do entries[#entries + 1] = c end
        local bw2 = math.floor((cw - GAP) / 2)
        local i = 1
        while i <= #entries do
            local row = {}
            for k = 0, 1 do
                local e = entries[i + k]
                if e then
                    local b = best[e.key]
                    local sub = b and string.format("best %d/%d", b, ROUND) or "not played"
                    row[#row + 1] = wrapBtn(e.name .. "\n" .. sub, bw2, 128, function() startRound(e.key) end, { size = 20 })
                end
            end
            vg[#vg + 1] = pad(UI.hrow(row, GAP))
            vg[#vg + 1] = UI.vspace(GAP)
            i = i + 2
        end
        -- lifetime line
        local asked, correct = 0, 0
        for _, st in pairs(stats) do asked = asked + st.asked; correct = correct + st.correct end
        if asked > 0 then
            vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 56 },
                UI.text(string.format("Lifetime: %d of %d correct (%d%%)", correct, asked, math.floor(correct * 100 / asked + 0.5)), 22) }
        end
        return vg
    end

    function views.question(bw, bh)
        local cw = bw - 2 * MARGIN
        local e = R.list[R.i]
        local q = e.q
        local vg = VerticalGroup:new{ align = "left" }
        local dots = string.rep("*", q[6]) .. string.rep(".", 3 - q[6])
        vg[#vg + 1] = UI.vspace(6)
        local status = UI.hrow({
            UI.fixed(UI.text(string.format("Question %d of %d", R.i, #R.list), 24, { bold = true }), cw - 440, 50),
            UI.text(string.format("Score %d   %s", R.score, e.cat ~= R.cat and catName(e.cat) or ""), 22),
        }, 0)
        vg[#vg + 1] = pad(status)
        local qbox = TextBoxWidget:new{ text = q[1], face = UI.face(29), width = cw, bold = true, alignment = "left" }
        vg[#vg + 1] = pad(UI.fixed(qbox, cw, 290))
        local aw = cw
        local ah = 138
        local letters = { "A", "B", "C", "D" }
        for n, a in ipairs(R.answers) do
            local o = { size = 24, bold = false }
            local label = letters[n] .. ".  " .. a.text
            if R.answered then
                o.enabled = false
                if a.correct then o.dark = true; o.bold = true
                elseif n == R.answered then o.bg = UI.LGRAY; label = label .. "   (your answer)" end
            end
            vg[#vg + 1] = pad(wrapBtn(label, aw, ah, (not R.answered) and function() answer(n) end or nil, o))
            vg[#vg + 1] = UI.vspace(GAP)
        end
        if R.answered then
            local ok = R.answers[R.answered].correct
            local msg
            if ok then msg = "Correct!"
            else
                local right
                for _, a in ipairs(R.answers) do if a.correct then right = a.text end end
                msg = "Not quite. The answer is: " .. right
            end
            vg[#vg + 1] = pad(UI.para(msg, 24, cw, { bold = true }))
            vg[#vg + 1] = UI.vspace(GAP)
            local last = R.i >= #R.list
            vg[#vg + 1] = pad(wrapBtn(last and "See results" or "Next question", cw, 100, nextQuestion, { size = 26 }))
        end
        return vg
    end

    function views.results(bw, bh)
        local cw = bw - 2 * MARGIN
        local vg = VerticalGroup:new{ align = "left" }
        vg[#vg + 1] = UI.vspace(14)
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 70 }, UI.text(catName(R.cat), 32, { bold = true }) }
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 120 }, UI.text(string.format("%d / %d", R.score, #R.list), 80, { bold = true }) }
        local pct = R.score / #R.list
        local verdict = pct >= 0.9 and "Outstanding!" or pct >= 0.7 and "Well played!" or pct >= 0.5 and "Not bad at all." or pct >= 0.3 and "Room to improve." or "Better luck next round."
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 50 }, UI.text(verdict, 26) }
        local bl
        if R.new_best then bl = "New best score!"
        elseif best[R.cat] then bl = string.format("Best for %s: %d/%d", catName(R.cat), best[R.cat], ROUND)
        else bl = "" end
        vg[#vg + 1] = CenterContainer:new{ dimen = Geom:new{ w = bw, h = 56 }, UI.text(bl, 24, { bold = true }) }
        local text
        if #R.missed == 0 then text = "You answered every question correctly."
        else
            local lines = { "Missed:" }
            for _, m in ipairs(R.missed) do
                lines[#lines + 1] = ""
                lines[#lines + 1] = m.q
                lines[#lines + 1] = "   Answer: " .. m.right
            end
            text = table.concat(lines, "\n")
        end
        local th = bh - 14 - 70 - 120 - 50 - 56 - 100 - 3 * GAP - 10
        vg[#vg + 1] = pad(ScrollTextWidget:new{
            text = text, face = UI.face(19), width = cw, height = th, dialog = app,
            scroll_bar_width = 8, text_scroll_span = 10,
        })
        vg[#vg + 1] = UI.vspace(GAP)
        local bw2 = math.floor((cw - GAP) / 2)
        vg[#vg + 1] = pad(UI.hrow({
            wrapBtn("Play again", bw2, 100, function() startRound(R.cat) end, { size = 26 }),
            wrapBtn("Menu", bw2, 100, toMenu, { size = 26 }),
        }, GAP))
        return vg
    end

    app = UI.app{
        title = "Trivia",
        on_exit = on_close,
        build = function(a, bw, bh) return views[view](bw, bh) end,
    }
end

return WidgetContainer:extend{ name = "kt_trivia", is_doc_only = false }

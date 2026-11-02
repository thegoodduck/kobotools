-- Vocabulary: Build your own word list with meanings and quiz yourself
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.vocab = function(on_close)
    local K = require("ktkit")
    local st = K.settings("vocab")
    local words = st:readSetting("words") or {}
    local m
    local function save() st:saveSetting("words", words); st:flush() end
    local build
    local function quiz()
        if #words < 2 then K.info("Add at least 2 words first") return end
        -- weight words with lower scores
        local pick
        local tot = 0 for _, w in ipairs(words) do tot = tot + 1 / (1 + (w.score or 0)) end
        local r = math.random() * tot
        for _, w in ipairs(words) do r = r - 1 / (1 + (w.score or 0)); if r <= 0 then pick = w break end end
        pick = pick or words[1]
        local opts = { pick.m }
        local pool = {} for _, w in ipairs(words) do if w ~= pick then pool[#pool + 1] = w.m end end
        K.shuffle(pool)
        for i = 1, math.min(3, #pool) do opts[#opts + 1] = pool[i] end
        K.shuffle(opts)
        K.choose("What does “" .. pick.w .. "” mean?", opts, function(_, t)
            if t == pick.m then pick.score = (pick.score or 0) + 1; K.info("Correct! ✓", 1)
            else pick.score = math.max(0, (pick.score or 0) - 1); K.info("No — " .. pick.w .. " = " .. pick.m, 4) end
            save(); build()
            require("ui/uimanager"):scheduleIn(1.2, quiz)
        end)
    end
    build = function()
        table.sort(words, function(a, b) return a.w:lower() < b.w:lower() end)
        local items = {
            { text = "＋ Add word", callback = function() K.form("New word", { { "Word", "" }, { "Meaning", "" }, { "Example (optional)", "" } }, function(v)
                if v[1] ~= "" then words[#words + 1] = { w = v[1], m = v[2], ex = v[3], score = 0 }; save(); build() end end) end },
            { text = "▶ Quiz me (multiple choice)", callback = quiz },
        }
        for i, w in ipairs(words) do
            items[#items + 1] = { text = w.w .. " — " .. w.m, mandatory = string.rep("●", math.min(5, w.score or 0)), callback = function()
                K.viewer(w.w, w.m .. (w.ex ~= "" and ("\n\n“" .. w.ex .. "”") or "") .. "\n\nScore: " .. (w.score or 0), { font_size = 32 }) end,
                hold_callback = function() K.confirm("Delete " .. w.w .. "?", function() table.remove(words, i); save(); build() end) end }
        end
        if m then K.refill(m, "Vocabulary (" .. #words .. ")", items) else m = K.menu{ title = "Vocabulary (" .. #words .. ")", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_vocab", is_doc_only = false }

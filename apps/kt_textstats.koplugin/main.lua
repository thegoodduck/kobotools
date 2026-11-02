-- Text Stats: Word, sentence and character counts, reading time, top words
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.textstats = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "textstats", title = "Text Stats", on_close = on_close,
        inputs = { { key = "t", label = "Text", default = "Paste or type text here. Then read the statistics below!", multiline = true } },
        compute = function(v)
            local t = v.t or ""
            local words, freq = 0, {}
            for w in t:gmatch("[%w']+") do
                words = words + 1
                local lw = w:lower()
                if #lw > 3 then freq[lw] = (freq[lw] or 0) + 1 end
            end
            local sentences = select(2, t:gsub("[%.!?]+", "")) ; if sentences == 0 and words > 0 then sentences = 1 end
            local paras = select(2, t:gsub("\n%s*\n", "")) + 1
            local chars = select(2, t:gsub("[^\128-\191]", ""))
            local top = {}
            for w, n in pairs(freq) do top[#top + 1] = { w, n } end
            table.sort(top, function(a, b) return a[2] > b[2] end)
            local ts = {}
            for i = 1, math.min(8, #top) do ts[#ts + 1] = top[i][1] .. "×" .. top[i][2] end
            return { { "Words", words }, { "Characters", chars }, { "No spaces", select(2, t:gsub("%S", "")) }, { "Sentences", sentences },
                { "Paragraphs", paras }, { "Avg words/sentence", K.fmt(words / math.max(1, sentences), 1) },
                { "Reading time", K.fmt(words / 230, 1) .. " min" }, { "Speaking time", K.fmt(words / 140, 1) .. " min" },
                { "Top words", table.concat(ts, ", ") } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_textstats", is_doc_only = false }

-- kobotools: Open Library search, work details and a local "want to read" list
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.openlibrary = function(on_close)
    local H = dofile(plugin_dir .. "/knet.lua")
    local UIManager = require("ui/uimanager")

    local S = H.settings("openlibrary") -- lives in KT.dataDir("openlibrary")
    local want = S:readSetting("want") or {} -- { {key=, title=, author=, year=}, ... }
    local last_query = S:readSetting("last_query") or ""
    local work_cache = {} -- key -> work table
    local search_cache = {} -- query -> results
    local main

    local function save()
        S:saveSetting("want", want)
        S:saveSetting("last_query", last_query)
        S:flush()
    end

    local HDRS = { ["User-Agent"] = H.UA, ["Accept"] = "application/json", ["Accept-Encoding"] = "identity" }
    local function getJSON(url)
        local body, err = H.fetch(url, HDRS)
        if not body then return nil, err end
        local ok, data = pcall(function() return require("json").decode(body) end)
        if not ok or type(data) ~= "table" then return nil, "bad response" end
        return data
    end

    local function authorsText(a)
        if type(a) ~= "table" or #a == 0 then return "unknown author" end
        local t = {}
        for i = 1, math.min(#a, 3) do t[#t + 1] = a[i] end
        local s = table.concat(t, ", ")
        if #a > 3 then s = s .. " +" .. (#a - 3) end
        return s
    end

    local function searchBooks(q)
        local url = "https://openlibrary.org/search.json?q=" .. H.urlencode(q) ..
            "&fields=key,title,author_name,first_publish_year,edition_count,subject&limit=20"
        local d, err = getJSON(url)
        if not d then return nil, err end
        local out = {}
        for _i, r in ipairs(d.docs or {}) do
            if r.key and r.title then
                out[#out + 1] = {
                    key = r.key, title = r.title, author = authorsText(r.author_name),
                    year = r.first_publish_year, editions = r.edition_count,
                    subjects = r.subject,
                }
            end
        end
        return out, d.numFound or d.num_found
    end

    -- Blocking: fetch work JSON (follows Open Library's /type/redirect records).
    local function fetchWork(key)
        local k = key
        for _hop = 1, 3 do
            local d, err = getJSON("https://openlibrary.org" .. k .. ".json")
            if not d then return nil, err end
            if type(d.type) == "table" and d.type.key == "/type/redirect" and d.location then
                k = d.location
            else
                return d
            end
        end
        return nil, "too many redirects"
    end

    local function descText(w)
        local d = w.description
        if type(d) == "table" then d = d.value end
        if type(d) ~= "string" or d == "" then return nil end
        d = d:gsub("\r", "")
        d = d:gsub("%[([^%]]+)%]%(([^%)]+)%)", "%1") -- markdown links -> text
        d = d:gsub("\n%-%-%-%-%-+.*$", "") -- trailing "Source / Contains" blocks
        d = d:gsub("\n\n\n+", "\n\n")
        return H.trim(d)
    end

    local function isWanted(key)
        for i, b in ipairs(want) do if b.key == key then return true, i end end
        return false
    end

    local buildMain, showWork

    local function detailText(book, w)
        local L = {}
        L[#L + 1] = book.title
        L[#L + 1] = string.rep("=", 30)
        L[#L + 1] = "by " .. (book.author or "unknown author")
        local meta = {}
        if book.year then meta[#meta + 1] = "first published " .. tostring(book.year) end
        if book.editions then meta[#meta + 1] = tostring(book.editions) .. " editions" end
        if #meta > 0 then L[#L + 1] = table.concat(meta, "  -  ") end
        L[#L + 1] = ""
        local desc = w and descText(w)
        L[#L + 1] = desc or (w and "No description is available for this work." or "(details could not be loaded)")
        local subs = (w and type(w.subjects) == "table" and #w.subjects > 0) and w.subjects or book.subjects
        if type(subs) == "table" and #subs > 0 then
            local t = {}
            for i = 1, math.min(#subs, 8) do t[#t + 1] = tostring(subs[i]) end
            L[#L + 1] = ""
            L[#L + 1] = "Subjects: " .. table.concat(t, "; ")
        end
        L[#L + 1] = ""
        L[#L + 1] = "openlibrary.org" .. book.key
        return table.concat(L, "\n")
    end

    local viewer
    local function presentWork(book, w, after_change)
        if viewer then UIManager:close(viewer); viewer = nil end
        local wanted = isWanted(book.key)
        viewer = H.viewer("Book", detailText(book, w), {
            font_size = 26,
            buttons = {{
                { text = wanted and "Remove from list" or "Want to read", callback = function()
                    local f, idx = isWanted(book.key)
                    if f then
                        table.remove(want, idx)
                    else
                        want[#want + 1] = { key = book.key, title = book.title, author = book.author, year = book.year }
                    end
                    save()
                    presentWork(book, w, after_change)
                    if after_change then after_change() end
                    if main then H.refill(main, "Open Library", buildMain()) end
                end },
            }},
        })
    end

    showWork = function(book, after_change)
        if work_cache[book.key] then return presentWork(book, work_cache[book.key], after_change) end
        H.work("Loading book...", function() return fetchWork(book.key) end, function(w, err)
            if not w then
                H.info("Could not load details:\n" .. tostring(err) .. "\nShowing basic info.", 5)
                presentWork(book, nil, after_change)
                return
            end
            work_cache[book.key] = w
            presentWork(book, w, after_change)
        end)
    end

    local function showResults(q, res, total)
        local items, m = {}, nil
        for _i, b in ipairs(res) do
            local mand = b.year and tostring(b.year) or ""
            items[#items + 1] = { text = (isWanted(b.key) and "* " or "") .. b.title .. " - " .. b.author,
                mandatory = mand, callback = function() showWork(b) end }
        end
        m = H.menu{ title = "\"" .. q .. "\" (" .. tostring(total or #res) .. " found)", items = items, per_page = 8,
            font_size = 26, multiline = true, max_lines = 2 }
        if os.getenv("KT_OL_OPEN") then -- testing aid: open the first result straight away
            if os.getenv("KT_OL_WANT") and not isWanted(res[1].key) then
                want[#want + 1] = { key = res[1].key, title = res[1].title, author = res[1].author, year = res[1].year }
                save()
            end
            UIManager:nextTick(function() showWork(res[1]) end)
        end
    end

    local function search(q)
        q = H.trim(q)
        if q == "" then return end
        last_query = q
        save()
        local function show(res, total)
            if #res == 0 then H.info("No books found for \"" .. q .. "\"."); return end
            showResults(q, res, total)
        end
        if search_cache[q] then return show(search_cache[q][1], search_cache[q][2]) end
        H.work("Searching Open Library...", function() return searchBooks(q) end, function(res, total)
            if not res then H.info("Search failed:\n" .. tostring(total), 6); return end
            search_cache[q] = { res, total }
            show(res, total)
        end)
    end

    local function showWant()
        local m
        local function items()
            local it = {}
            if #want == 0 then
                it[1] = { text = "Nothing here yet. Open a book and tap \"Want to read\".", dim = true, select_enabled = false }
            end
            for i, b in ipairs(want) do
                it[#it + 1] = { text = b.title .. " - " .. tostring(b.author or ""), mandatory = b.year and tostring(b.year) or "",
                    callback = function()
                        showWork(b, function() if m then H.refill(m, "Want to read", items()) end end)
                    end,
                    hold_callback = function()
                        H.confirm("Remove \"" .. b.title .. "\" from your list?", function()
                            table.remove(want, i)
                            save()
                            H.refill(m, "Want to read", items())
                            if main then H.refill(main, "Open Library", buildMain()) end
                        end, "Remove")
                    end }
            end
            if #want > 0 then it[#it + 1] = { text = "(hold a book to remove it)", dim = true, select_enabled = false } end
            return it
        end
        m = H.menu{ title = "Want to read", items = items(), per_page = 8, font_size = 26, multiline = true, max_lines = 2 }
    end

    buildMain = function()
        local items = {}
        items[#items + 1] = { text = "Search books...", bold = true, callback = function()
            H.input("Search Open Library", "title, author or subject", search, last_query)
        end }
        items[#items + 1] = { text = "Want to read", mandatory = tostring(#want), callback = showWant }
        if #want > 0 then
            for i = 1, math.min(#want, 5) do
                local b = want[i]
                items[#items + 1] = { text = "* " .. b.title .. " - " .. tostring(b.author or ""), callback = function() showWork(b) end }
            end
        end
        items[#items + 1] = { text = "Data: openlibrary.org", dim = true, select_enabled = false }
        items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
        return items
    end

    main = H.menu{ title = "Open Library", items = buildMain(), on_close = on_close, per_page = 10, font_size = 26 }
    local tq = os.getenv("KT_OL_QUERY") -- testing aid
    if tq and tq ~= "" then UIManager:nextTick(function() search(tq) end) end
end

return WidgetContainer:extend{ name = "kt_openlibrary", is_doc_only = false }

-- kobotools: Claude Chat.
--
-- A plain chat with Claude over Wi-Fi, straight to the Claude API (POST /v1/messages) with the person's own
-- API key: no PC, no bridge. Lua has no Anthropic SDK, so this is raw HTTPS + rapidjson, non-streaming
-- (e-ink can't show a token stream usefully anyway).
--   * model: Claude Opus 5.5 by default (Sonnet 5.5 / Haiku 5.5 selectable); effort low/medium/high.
--   * assistant turns are stored and sent back exactly as the API returned them (thinking blocks included):
--     the conversation is append-only, as the API's history check expects.
--   * a safety decline comes back as HTTP 200 with stop_reason "refusal": checked before reading content.
--     Opus and Sonnet requests opt into server-side fallbacks ("default" routing), so a decline is retried
--     on another model inside the same call; Haiku has no server-side fallback.
--   * 429 / 5xx / 529 / network errors are retried twice (Retry-After honoured up to 20 s).
-- Opened from the reader's highlight menu ("Ask Claude") it starts a chat about the selected passage.
-- Chats live in .kobotools/claude/chats/*.json; the key in .kobotools/claude/settings.lua (plain text).
local UIManager = require("ui/uimanager")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")

local API = "https://api.anthropic.com/v1/messages"
local API_VERSION = "2026-10-21"
local MODELS = {
    { id = "claude-opus-5-5", name = "Claude Opus 5.5", fallbacks = true },
    { id = "claude-sonnet-5-5", name = "Claude Sonnet 5.5", fallbacks = true },
    { id = "claude-haiku-5-5", name = "Claude Haiku 5.5", fallbacks = false },
}
local EFFORTS = { "low", "medium", "high" }
local SYSTEM = "You are Claude, chatting with someone on a Kobo e-reader with a black-and-white/colour e-ink screen "
    .. "and an on-screen keyboard. Your replies are shown as plain text in a simple text viewer: write plain prose, "
    .. "no Markdown (no #, **, tables or code fences unless code is asked for), no emoji (they show as empty boxes). "
    .. "Typing is slow for them, so keep answers focused and reasonably short unless they ask for depth."

return function(on_close, opts)
    opts = opts or {}
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local json = require("rapidjson")
    local LuaSettings = require("luasettings")
    local DATA = KT.dataDir("claude")
    local CHATS = DATA .. "/chats"
    if lfs.attributes(CHATS, "mode") ~= "directory" then lfs.mkdir(CHATS) end
    local st = LuaSettings:open(DATA .. "/settings.lua")

    local function key() local k = st:readSetting("api_key"); return type(k) == "string" and k ~= "" and k or nil end
    local function model()
        local id = st:readSetting("model") or MODELS[1].id
        for _, m in ipairs(MODELS) do if m.id == id then return m end end
        return MODELS[1]
    end
    local function effort() return st:readSetting("effort") or "low" end

    -- ------------------------------------------------------------ HTTP
    -- POST body (string) -> code, response body, headers | nil, err
    local function post(url, payload, headers)
        local ok, code, body, rh = pcall(function()
            local https = require("ssl.https")
            local ltn12 = require("ltn12")
            local socketutil = require("socketutil")
            local sink = {}
            local h = { ["Content-Type"] = "application/json", ["Content-Length"] = tostring(#payload),
                ["Accept-Encoding"] = "identity", ["User-Agent"] = "kobotools-claude" }
            for k, v in pairs(headers) do h[k] = v end
            -- long total timeout: a thoughtful answer can take a few minutes
            socketutil:set_timeout(60, 600)
            local r, c, rhh = https.request{ url = url, method = "POST", headers = h,
                source = ltn12.source.string(payload), sink = ltn12.sink.table(sink) }
            socketutil:reset_timeout()
            if r == nil then error("network error: " .. tostring(c)) end
            return c, table.concat(sink), rhh
        end)
        if not ok then
            pcall(function() require("socketutil"):reset_timeout() end)
            return nil, (tostring(code):gsub("^[^\n]-%.lua:%d+: ", ""))
        end
        return code, body, rh
    end
    local function get(url, headers)
        local ok, code = pcall(function()
            local https = require("ssl.https")
            local socketutil = require("socketutil")
            socketutil:set_timeout(20, 40)
            local r, c = https.request{ url = url, method = "GET", headers = headers, sink = require("ltn12").sink.null() }
            socketutil:reset_timeout()
            if r == nil then error("network error: " .. tostring(c)) end
            return c
        end)
        if not ok then pcall(function() require("socketutil"):reset_timeout() end); return nil, tostring(code) end
        return code
    end

    local function apiHeaders(m)
        local h = { ["x-api-key"] = key(), ["anthropic-version"] = API_VERSION }
        if m.fallbacks then h["anthropic-beta"] = "server-side-fallback-2026-07-01" end
        return h
    end

    -- human-readable reason for a failed call; branches on status / error.type, never on message text
    local function explain(code, body)
        local etype, emsg
        local ok, e = pcall(json.decode, body or "")
        if ok and type(e) == "table" and type(e.error) == "table" then
            etype = type(e.error.type) == "string" and e.error.type or nil
            emsg = type(e.error.message) == "string" and e.error.message or nil
        end
        local why
        if code == 401 then why = "The API key was refused. Check it in Settings (keys start with sk-ant-)."
        elseif code == 402 then why = "Billing problem on the Anthropic account (no credit left?)."
        elseif code == 403 then why = "This key isn't allowed to use that model."
        elseif code == 404 then why = "Model not found or not available to this account. Try another model in Settings."
        elseif code == 413 then why = "This chat has grown too large. Start a new chat."
        elseif code == 429 then why = "Rate limit or spending cap reached. Wait a bit and try again."
        elseif code == 529 then why = "The API is overloaded right now. Try again in a minute."
        elseif code == 400 then why = "The API rejected the request."
        else why = "The API answered HTTP " .. tostring(code) .. "." end
        if emsg then why = why .. "\n\n(" .. (etype and (etype .. ": ") or "") .. emsg .. ")" end
        return why
    end

    -- One turn: messages (array, last is the user's) -> assistant message table, info | nil, err
    local function ask(messages)
        if not key() then return nil, "No API key yet: set one in Settings." end
        local m = model()
        local body = { model = m.id, max_tokens = 16000, system = SYSTEM, messages = messages,
            output_config = { effort = effort() } }
        if m.fallbacks then body.fallbacks = "default" end
        local payload = json.encode(body)
        local code, resp, rh
        for attempt = 1, 3 do
            code, resp, rh = post(API, payload, apiHeaders(m))
            local retry = (code == nil) or code == 429 or code == 500 or code == 504 or code == 529
            if not retry or attempt == 3 then break end
            local wait = attempt == 1 and 2 or 6
            local ra = type(rh) == "table" and tonumber(rh["retry-after"] or "")
            if ra and ra > wait then wait = math.ceil(math.min(ra, 20)) end
            require("ffi/util").sleep(wait)
        end
        if not code then return nil, "Couldn't reach the Claude API: " .. tostring(resp) end
        if code ~= 200 then return nil, explain(code, resp) end
        local ok, r = pcall(json.decode, resp)
        if not ok or type(r) ~= "table" or type(r.content) ~= "table" then return nil, "The API's answer didn't make sense." end
        local info = { stop = r.stop_reason, usage = r.usage, model = r.model }
        if r.stop_reason == "refusal" then
            local cat = type(r.stop_details) == "table" and type(r.stop_details.category) == "string" and r.stop_details.category
            return nil, "Claude declined to answer this" .. (cat and (" (" .. cat .. ")") or "") .. ". Try rephrasing."
        end
        -- what served the turn (fallback blocks name the switch)
        for _, b in ipairs(r.content) do
            if type(b) == "table" and b.type == "fallback" and type(b.to) == "table" and type(b.to.model) == "string" then
                info.fallback_to = b.to.model
            end
        end
        return { role = "assistant", content = r.content }, info
    end

    -- ------------------------------------------------------------ chats on disk
    local function textOf(content)
        if type(content) == "string" then return content end
        local parts = {}
        if type(content) == "table" then
            for _, b in ipairs(content) do
                if type(b) == "table" and b.type == "text" and type(b.text) == "string" then parts[#parts + 1] = b.text end
            end
        end
        return table.concat(parts, "\n\n")
    end
    local function saveChat(chat)
        chat.updated = os.time()
        local ok, s = pcall(json.encode, chat)
        if not ok then logger.warn("kt_claude: encode", s); return end
        local tmp = chat.path .. ".tmp"
        local f = io.open(tmp, "w")
        if f then f:write(s); f:close(); os.rename(tmp, chat.path) end
    end
    local function loadChat(path)
        local f = io.open(path, "r")
        if not f then return nil end
        local s = f:read("*a"); f:close()
        local ok, c = pcall(json.decode, s)
        if not ok or type(c) ~= "table" or type(c.messages) ~= "table" then return nil end
        c.path = path
        return c
    end
    local function newChat(title)
        local id = os.date("%Y%m%d-%H%M%S")
        local path = CHATS .. "/" .. id .. ".json"
        local n = 1
        while lfs.attributes(path) do n = n + 1; path = CHATS .. "/" .. id .. "-" .. n .. ".json" end
        return { path = path, title = title, created = os.time(), messages = {}, tokens_in = 0, tokens_out = 0 }
    end
    local function listChats()
        local out = {}
        for name in lfs.dir(CHATS) do
            if name:match("%.json$") then out[#out + 1] = CHATS .. "/" .. name end
        end
        table.sort(out, function(a, b) return a > b end)
        return out
    end
    local function shortTitle(s)
        s = tostring(s or ""):gsub("%s+", " "):gsub("^ ", "")
        if #s > 60 then s = s:sub(1, 57):gsub("[\128-\191]*$", ""):gsub("[\192-\255]$", "") .. "…" end
        return s ~= "" and s or "Chat"
    end

    -- ------------------------------------------------------------ UI
    local viewer
    local openChat
    local refreshMenu = function() end -- set once the chat list exists
    local function transcript(chat)
        local L = {}
        for _, msg in ipairs(chat.messages) do
            local who = msg.role == "user" and "You" or "Claude"
            L[#L + 1] = who .. ":\n" .. textOf(msg.content)
        end
        if #L == 0 then return "(empty chat)" end
        local foot = string.format("\n\n— %s · %d in / %d out tokens so far", tostring(chat.model or model().id),
            chat.tokens_in or 0, chat.tokens_out or 0)
        return table.concat(L, "\n\n────────\n\n") .. foot
    end

    -- send `text` as the next user turn of `chat`, then show the chat
    local function send(chat, text)
        text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if text == "" then return end
        chat.messages[#chat.messages + 1] = { role = "user", content = text }
        K.work("Claude is thinking…", function() return ask(chat.messages) end, function(reply, info)
            if not reply then
                -- the turn didn't happen: take the question back out, keep it for retyping
                table.remove(chat.messages)
                chat.draft = text
                return K.info(tostring(info), 10)
            end
            chat.draft = nil
            chat.messages[#chat.messages + 1] = reply
            local u = type(info) == "table" and type(info.usage) == "table" and info.usage or {}
            chat.tokens_in = (chat.tokens_in or 0) + (tonumber(u.input_tokens) or 0)
            chat.tokens_out = (chat.tokens_out or 0) + (tonumber(u.output_tokens) or 0)
            if type(info.model) == "string" then chat.model = info.model end
            saveChat(chat)
            openChat(chat)
            if info.stop == "max_tokens" then K.info("The answer was cut off (length limit). Ask Claude to continue.", 5) end
            if info.fallback_to then K.info("Answered by " .. info.fallback_to .. " (fallback).", 3) end
        end)
    end
    local function reply(chat)
        K.input("Reply to Claude", "Your message", function(t) send(chat, t) end, chat.draft or "", false, true)
    end

    openChat = function(chat)
        if viewer then UIManager:close(viewer); viewer = nil end
        viewer = K.viewer(shortTitle(chat.title), transcript(chat), { font_size = 22, buttons = {{
            { text = "✎ Reply", callback = function() reply(chat) end },
            { text = "Delete", callback = function()
                K.confirm("Delete this chat?", function()
                    os.remove(chat.path)
                    if viewer then UIManager:close(viewer); viewer = nil end
                    refreshMenu()
                end, "Delete")
            end },
        }} })
        -- closed by the person: the chat list may need the new chat / new date
        viewer.close_callback = function() viewer = nil; refreshMenu() end
        pcall(function()
            viewer.scroll_widget:scrollToBottom()
            UIManager:setDirty(viewer, "ui")
        end)
    end

    local function startChat(first, title)
        local chat = newChat(title or shortTitle(first))
        send(chat, first)
    end
    local function newChatDialog()
        if not key() then return K.info("Set your API key in Settings first.", 4) end
        K.input("New chat with Claude", "Ask anything", function(t) startChat(t) end, "", false, true)
    end

    -- asked from the reader's highlight menu
    local PRESETS = {
        { "Explain this passage", "Explain this passage in plain words: what is going on and what it means." },
        { "Translate to English", "Translate this passage into English, then note anything that doesn't carry over." },
        { "Define the hard words", "List the difficult or unusual words and phrases in this passage with short definitions." },
        { "Background", "Give me the historical, cultural or literary background I need to understand this passage." },
    }
    local function askPassage(passage, book)
        if not key() then return K.info("Set your API key in the Claude Chat app first.", 4) end
        local function go(question)
            question = tostring(question or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if question == "" then return end
            local msg = (book and ("From the book \"" .. book .. "\":\n\n") or "Passage:\n\n") .. "\"" .. passage .. "\"\n\n" .. question
            startChat(msg, (book and (shortTitle(book) .. ": ") or "") .. shortTitle(passage))
        end
        local labels = {}
        for i, p in ipairs(PRESETS) do labels[i] = p[1] end
        labels[#labels + 1] = "Ask my own question…"
        K.choose("Ask Claude about: " .. shortTitle(passage), labels, function(i)
            if PRESETS[i] then go(PRESETS[i][2]) else K.input("Your question about the passage", "Ask anything", go, "", false, true) end
        end)
    end

    local menu
    local function menuItems()
        local items = {
            { text = "✎ New chat", callback = newChatDialog },
        }
        for _, path in ipairs(listChats()) do
            local c = loadChat(path)
            if c then
                items[#items + 1] = { text = shortTitle(c.title), mandatory = os.date("%d %b", tonumber(c.updated) or tonumber(c.created) or 0),
                    callback = function() openChat(c) end }
            end
        end
        items[#items + 1] = { text = "Settings: " .. model().name .. ", effort " .. effort() .. ", key " .. (key() and "set" or "NOT SET"),
            callback = function()
                local function refresh() refreshMenu() end
                K.choose("Settings", { "API key…", "Model: " .. model().name, "Effort: " .. effort(), "Test the key" }, function(i)
                    if i == 1 then
                        K.input("Anthropic API key (console.anthropic.com → API keys). Empty = remove", "sk-ant-…", function(t)
                            t = tostring(t or ""):gsub("%s", "")
                            if t ~= "" then st:saveSetting("api_key", t) else st:delSetting("api_key") end
                            st:flush()
                            K.info(t ~= "" and "Key saved on this Kobo." or "Key removed.", 2)
                            refresh()
                        end)
                    elseif i == 2 then
                        local names = {}
                        for j, m in ipairs(MODELS) do names[j] = m.name end
                        K.choose("Model", names, function(j) st:saveSetting("model", MODELS[j].id); st:flush(); refresh() end)
                    elseif i == 3 then
                        K.choose("Effort (how hard Claude thinks; low is fastest)", EFFORTS, function(j)
                            st:saveSetting("effort", EFFORTS[j]); st:flush(); refresh()
                        end)
                    else
                        if not key() then return K.info("No key set.") end
                        K.work("Checking the key…", function()
                            return get("https://api.anthropic.com/v1/models/" .. model().id,
                                { ["x-api-key"] = key(), ["anthropic-version"] = API_VERSION })
                        end, function(code, err)
                            if code == 200 then K.info("The key works with " .. model().name .. ".", 4)
                            elseif not code then K.info("Couldn't reach the API: " .. tostring(err), 6)
                            else K.info(explain(code, ""), 6) end
                        end)
                    end
                end)
            end }
        items[#items + 1] = { text = "About & privacy", callback = function()
            K.viewer("Claude Chat", "Chat with Claude straight from the Kobo over Wi-Fi. You need your own Anthropic API key "
                .. "(console.anthropic.com → API keys); usage is billed to that account.\n\n"
                .. "While reading a book, select text and pick \"Ask Claude\" in the highlight menu to explain, translate or "
                .. "look up a passage (the entry appears once a key is saved; reopen the book after saving it).\n\n"
                .. "Privacy: what you type and the passages you ask about are sent to Anthropic's API. Chats are kept on this "
                .. "Kobo in .kobotools/claude/chats/. The API key is stored in plain text in .kobotools/claude/settings.lua, "
                .. "which anyone with the Kobo and a USB cable can read: use a key you can revoke, ideally with a spending limit.\n\n"
                .. "Model: " .. model().name .. " (Opus and Sonnet retry a declined answer on another model automatically). "
                .. "Effort low answers fastest.")
        end }
        return items
    end

    if opts.passage then return askPassage(opts.passage, opts.book) end
    menu = K.menu{ title = "Claude", items = menuItems(), on_close = on_close }
    refreshMenu = function() if menu then K.refill(menu, "Claude", menuItems()) end end
    if not key() then
        UIManager:scheduleIn(0.3, function() K.info("Welcome! Open Settings and enter your Anthropic API key to start.", 5) end)
    end
end

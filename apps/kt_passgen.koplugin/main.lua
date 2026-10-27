-- kobotools: password / passphrase generator
-- Randomness comes straight from /dev/urandom (never math.random); if it cannot be read,
-- nothing is generated.
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

local WORDS_TEXT = [[
acid age air alarm album alert alien alpha amber angle ankle apple april arch arrow ash atlas atom aunt axis
bacon badge bag baker ball bamboo band bank barn basil beach bean bear bell belt bench berry bike bird blade
blank bloom boat bolt bone book boot bowl brave bread brick bridge brook brush cabin cable cake camel candy
canoe cape card cargo carpet castle cedar chair chalk charm chef cherry chess chief cider cliff clock cloud
clover coast cobra coin comet coral cotton crab crane creek crown crumb daisy dance dawn delta denim desk
diner dock dolphin dove dragon dream drum eagle earth echo elbow elm ember emerald engine fable falcon farm
feather fern ferry field finch flame flute fog forest fox frost garden garlic gate ghost giant ginger glove
goat gold grape grass gravel grove guitar hammer harbor hawk hazel heart hedge helmet heron hill honey horse
hotel house igloo inch iris iron island ivory jacket jade jelly jewel jungle kayak kettle kite kiwi knight
lace ladder lake lamp lantern lemon lens lily linen lion lizard lotus lunar magnet maple marble meadow melon
mint mirror moon moss motor mouse nest night noble north novel nutmeg oak oasis ocean olive onion opal orbit
orchid otter owl oyster paddle panda paper peach pearl pebble pepper piano pilot pine planet plum polar pond
poppy puzzle quartz quill rabbit radar rain raven reef ribbon river robin rocket rose ruby saddle sage sail
salmon sand scarf shadow shell silver sky slate snow solar spark spice spoon spring star stone storm sugar
sunny swan table tango tent thistle thunder tiger timber toast tulip tunnel turtle valley velvet violin
walnut water wave willow window winter wolf yacht yarn zebra zinc
]]

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.passgen = function(on_close)
    local KT = package.loaded["kt_common"]
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local Blitbuffer = require("ffi/blitbuffer")
    local CenterContainer = require("ui/widget/container/centercontainer")
    local FrameContainer = require("ui/widget/container/framecontainer")
    local Geom = require("ui/geometry")

    -- word list (deduplicated) ------------------------------------------------
    local WORDS, seen = {}, {}
    for w in WORDS_TEXT:gmatch("%S+") do
        if not seen[w] then seen[w] = true; WORDS[#WORDS + 1] = w end
    end

    -- randomness ----------------------------------------------------------------
    local urandom_ok = true
    local function readBytes(n)
        local f = io.open("/dev/urandom", "rb")
        if not f then return nil end
        local s = f:read(n)
        f:close()
        if not s or #s < n then return nil end
        return s
    end
    -- uniform integer in [0, n) using rejection sampling over 32 random bits
    local pool, pool_pos = nil, 1
    local function rnd(n)
        local limit = 4294967296 - (4294967296 % n)
        for _ = 1, 100 do
            if not pool or pool_pos + 3 > #pool then
                pool = readBytes(256)
                pool_pos = 1
                if not pool then error("cannot read /dev/urandom") end
            end
            local a, b, c, d = pool:byte(pool_pos, pool_pos + 3)
            pool_pos = pool_pos + 4
            local v = ((a * 256 + b) * 256 + c) * 256 + d
            if v < limit then return v % n end
        end
        error("random rejection loop exhausted")
    end

    -- settings ------------------------------------------------------------------
    local settings = UI.settings(KT, "passgen")
    local cfg = settings:readSetting("cfg")
    if type(cfg) ~= "table" then cfg = {} end
    local function def(k, v) if cfg[k] == nil then cfg[k] = v end end
    def("mode", "password"); def("len", 16); def("digits", true); def("symbols", true)
    def("upper", true); def("nolook", false); def("words", 5); def("sep", "-")
    def("cap", false); def("num", false)
    local function save() settings:saveSetting("cfg", cfg); settings:flush() end

    -- generation ------------------------------------------------------------------
    local LOWER, UPPER, DIGITS, SYMBOLS = "abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", "0123456789", "!@#$%^&*-_+=?"
    local function classes()
        local cl = { LOWER }
        if cfg.upper then cl[#cl + 1] = UPPER end
        if cfg.digits then cl[#cl + 1] = DIGITS end
        if cfg.symbols then cl[#cl + 1] = SYMBOLS end
        if cfg.nolook then
            for i, c in ipairs(cl) do cl[i] = c:gsub("[O0oIl1]", "") end
        end
        return cl
    end

    local function log2(x) return math.log(x) / math.log(2) end

    local function genPassword()
        local cl = classes()
        local all = table.concat(cl)
        local n = #all
        local out
        for _ = 1, 500 do
            local t = {}
            for i = 1, cfg.len do
                local k = rnd(n) + 1
                t[i] = all:sub(k, k)
            end
            out = table.concat(t)
            local ok = true
            for _, c in ipairs(cl) do
                local hit = false
                for i = 1, #out do
                    if c:find(out:sub(i, i), 1, true) then hit = true break end
                end
                if not hit then ok = false break end
            end
            if ok then break end
        end
        return out, cfg.len * log2(n)
    end

    local function genPassphrase()
        local t = {}
        for i = 1, cfg.words do
            local w = WORDS[rnd(#WORDS) + 1]
            if cfg.cap then w = w:sub(1, 1):upper() .. w:sub(2) end
            t[i] = w
        end
        local bits = cfg.words * log2(#WORDS)
        local s = table.concat(t, cfg.sep)
        if cfg.num then
            s = s .. cfg.sep .. rnd(10)
            bits = bits + log2(10)
        end
        return s, bits
    end

    local result, bits, err = "", 0, nil
    local gen_count = 0
    local function generate()
        local ok, a, b = pcall(function()
            if cfg.mode == "password" then return genPassword() else return genPassphrase() end
        end)
        if ok then result, bits, err = a, b, nil
        else result, bits, err = "", 0, "Cannot read /dev/urandom - nothing generated." end
        gen_count = gen_count + 1
    end

    local function strength(b)
        if b < 40 then return "Weak" elseif b < 60 then return "Fair"
        elseif b < 80 then return "Good" elseif b < 100 then return "Strong" end
        return "Excellent"
    end

    -- UI ----------------------------------------------------------------------------
    local app
    local gap = 12

    local function chunk(s, n)
        local lines = {}
        for i = 1, #s, n do lines[#lines + 1] = s:sub(i, i + n - 1) end
        return lines
    end

    local function resultBox(inner, h)
        local content
        if err then
            content = UI.para(err, 34, inner - 60, { align = "center" })
        elseif cfg.mode == "password" then
            local per = cfg.len > 24 and 16 or 12
            local size = per == 16 and 50 or 64
            local rows = {}
            for _, ln in ipairs(chunk(result, per)) do rows[#rows + 1] = UI.text(ln, size, { bold = true }) end
            content = UI.vcol(rows, 6, "center")
        else
            -- passphrase: wrap on separators/spaces
            content = UI.para(result, 54, inner - 60, { align = "center", bold = true })
        end
        return FrameContainer:new{ bordersize = 3, padding = 0, margin = 0, radius = 10,
            CenterContainer:new{ dimen = Geom:new{ w = inner - 6, h = h - 6 }, content } }
    end

    local function toggle(label, key, w)
        return UI.btn{ text = label, w = w, h = 100, size = 28, dark = cfg[key],
            cb = function() cfg[key] = not cfg[key]; save(); generate(); app:rebuild() end }
    end

    local function stepRow(inner, label, key, lo, hi, steps)
        local bw = 120
        local lw = inner - 2 * bw * #steps - 2 * gap * #steps
        local function adj(d)
            return function()
                cfg[key] = math.max(lo, math.min(hi, cfg[key] + d))
                save(); generate(); app:rebuild()
            end
        end
        local cells = {}
        for i = #steps, 1, -1 do
            cells[#cells + 1] = UI.btn{ text = "\u{2212}" .. steps[i], w = bw, h = 100, size = 30, cb = adj(-steps[i]) }
        end
        cells[#cells + 1] = UI.fixed(CenterContainer:new{ dimen = Geom:new{ w = lw, h = 100 },
            UI.text(label .. ": " .. cfg[key], 36, { bold = true, max_width = lw }) }, lw, 100)
        for i = 1, #steps do
            cells[#cells + 1] = UI.btn{ text = "+" .. steps[i], w = bw, h = 100, size = 30, cb = adj(steps[i]) }
        end
        return UI.hrow(cells, gap)
    end

    local SEPS = { { "-", "-" }, { ".", "." }, { "_", "_" }, { " ", "space" }, { "", "none" } }
    local function nextSep()
        for i, s in ipairs(SEPS) do
            if s[1] == cfg.sep then return SEPS[i % #SEPS + 1][1] end
        end
        return "-"
    end
    local function sepName()
        for _, s in ipairs(SEPS) do if s[1] == cfg.sep then return s[2] end end
        return cfg.sep
    end

    local function build(a, bw, bh)
        local m = UI.margin
        local inner = bw - 2 * m
        local half = math.floor((inner - gap) / 2)
        local tabs = UI.hrow({
            UI.btn{ text = "Password", w = half, h = 96, size = 32, dark = cfg.mode == "password",
                cb = function() cfg.mode = "password"; save(); generate(); app:rebuild() end },
            UI.btn{ text = "Passphrase", w = half, h = 96, size = 32, dark = cfg.mode == "passphrase",
                cb = function() cfg.mode = "passphrase"; save(); generate(); app:rebuild() end },
        }, gap)

        local controls
        if cfg.mode == "password" then
            local q = math.floor((inner - 3 * gap) / 4)
            controls = UI.vcol({
                stepRow(inner, "Length", "len", 8, 64, { 1, 4 }),
                UI.vspace(gap),
                UI.hrow({
                    toggle("Digits", "digits", q), toggle("Symbols", "symbols", q),
                    toggle("A-Z", "upper", q), toggle("No O0l1", "nolook", q),
                }, gap),
            }, 0)
        else
            local q = math.floor((inner - 2 * gap) / 3)
            controls = UI.vcol({
                stepRow(inner, "Words", "words", 3, 10, { 1 }),
                UI.vspace(gap),
                UI.hrow({
                    UI.btn{ text = "Sep: " .. sepName(), w = q, h = 100, size = 28,
                        cb = function() cfg.sep = nextSep(); save(); generate(); app:rebuild() end },
                    toggle("Capitalize", "cap", q), toggle("Add digit", "num", q),
                }, gap),
            }, 0)
        end

        local info
        if err then info = "" else
            info = string.format("Entropy: %.0f bits  -  %s", bits, strength(bits))
        end
        local sub
        if cfg.mode == "passphrase" then
            sub = string.format("%d-word list, %.1f bits per word", #WORDS, log2(#WORDS))
        else
            local n = 0
            for _, c in ipairs(classes()) do n = n + #c end
            sub = string.format("Pool of %d characters, %.1f bits each", n, log2(n))
        end

        return FrameContainer:new{ bordersize = 0, padding = 0, margin = 0, padding_left = m,
            UI.vcol({
                UI.vspace(14), tabs, UI.vspace(20),
                resultBox(inner, 420), UI.vspace(14),
                UI.text(info, 34, { bold = true, max_width = inner }), UI.vspace(4),
                UI.text(sub, 28, { fg = UI.GRAY, max_width = inner }), UI.vspace(30),
                controls, UI.vspace(34),
                UI.btn{ text = "Generate new", w = inner, h = 140, size = 44, dark = true,
                    cb = function()
                        generate()
                        if gen_count % 10 == 0 then app:fullRefresh() else app:rebuild() end
                    end },
                UI.vspace(16),
                UI.text("Randomness: /dev/urandom. Not saved.", 26, { fg = UI.GRAY, max_width = inner }),
            }, 0) }
    end

    generate()
    app = UI.app{
        title = "Password Generator",
        on_exit = on_close,
        before_exit = function() result = ""; pool = nil end,
        build = build,
    }
end

return WidgetContainer:extend{ name = "kt_passgen", is_doc_only = false }

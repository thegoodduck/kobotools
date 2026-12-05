-- Password Strength: Estimate password strength, entropy and crack time (offline, nothing is sent)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pwstrength = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "pwstrength", title = "Password Strength", on_close = on_close,
        inputs = { { key = "p", label = "Password to test (not saved)", default = "correct horse battery staple" } },
        compute = function(v)
            local p = v.p or ""
            local pool = 0
            if p:find("%l") then pool = pool + 26 end
            if p:find("%u") then pool = pool + 26 end
            if p:find("%d") then pool = pool + 10 end
            if p:find("[^%w]") then pool = pool + 33 end
            local len = select(2, p:gsub("[^\128-\191]", ""))
            local log2 = function(n) return math.log(n) / math.log(2) end
            local charBits = len * log2(math.max(pool, 1))
            -- a pattern-aware estimate (in the spirit of zxcvbn): letter runs are split into dictionary
            -- words (each costs log2(dictionary size), not its letters), digits, symbols and separators
            -- are counted on their own; the lower of the two estimates is the honest one
            local W = K.words()
            local wordBits = log2(math.max(#W.list, 2))
            local found = {}
            -- characters that aren't part of a word or year cost as much as brute force: log2(pool) each
            local charCost = log2(math.max(pool, 2))
            local function letters(run)
                local low = run:lower()
                local n = #low
                local best, from = { [0] = 0 }, {}
                for i = 1, n do
                    best[i], from[i] = best[i - 1] + charCost, i -- one unmatched letter
                    for j = math.max(1, i - 7), i - 2 do -- dictionary words are 3–8 letters
                        if W.set[low:sub(j, i)] and best[j - 1] + wordBits < best[i] then best[i], from[i] = best[j - 1] + wordBits, j end
                    end
                end
                -- the words used, in order; a capital inside a word adds a bit (Blue vs blue)
                local words, extra, i = {}, 0, n
                while i > 0 do
                    local j = from[i]
                    if i - j >= 2 then
                        table.insert(words, 1, low:sub(j, i))
                        extra = extra + select(2, run:sub(j, i):gsub("%u", ""))
                    end
                    i = j - 1
                end
                for _, w in ipairs(words) do found[#found + 1] = w end
                return best[n] + extra
            end
            local structBits, seps = 0, {}
            local i = 1
            while i <= #p do
                local a, b = p:find("^%a+", i)
                if a then structBits = structBits + letters(p:sub(a, b)); i = b + 1
                else
                    a, b = p:find("^%d+", i)
                    if a then
                        local d = p:sub(a, b)
                        -- a year (1900–2039) is about 7 bits
                        local y = tonumber(d)
                        structBits = structBits + ((#d == 4 and y >= 1900 and y <= 2039) and 7 or #d * charCost)
                        i = b + 1
                    else
                        local c = p:sub(i, i)
                        -- a separator between words (space - _ .): cheap, and free when it repeats
                        if c:match("[ %-_%.]") and p:sub(i - 1, i - 1):match("%w") and p:sub(i + 1, i + 1):match("%w") then
                            if not seps[c] then structBits = structBits + 2; seps[c] = true end
                        else structBits = structBits + charCost end
                        i = i + 1
                    end
                end
            end
            local bits = math.min(charBits, structBits)
            local common = { "password", "123456", "qwerty", "letmein", "admin", "welcome", "monkey", "dragon", "iloveyou", "abc123" }
            local weak = false
            for _, c in ipairs(common) do if p:lower():find(c, 1, true) then weak = true end end
            -- one character repeated (a pattern can't repeat a back-reference, so compare directly)
            if #p > 0 and p == p:sub(1, 1):rep(#p) then weak = true end
            if weak then bits = math.min(bits, 20) end
            local secs = 2 ^ bits / 1e10
            local function human(s)
                if s < 1 then return "instantly" elseif s < 3600 then return K.fmt(s / 60, 1) .. " minutes" elseif s < 86400 * 365 then return K.fmt(s / 86400, 1) .. " days"
                elseif s < 86400 * 365 * 1e6 then return K.fmt(s / 86400 / 365, 0) .. " years" else return "millions of years" end
            end
            local rating = bits < 28 and "Very weak" or (bits < 36 and "Weak" or (bits < 60 and "Reasonable" or (bits < 80 and "Strong" or "Very strong")))
            return { { "Rating", rating }, { "Entropy (estimate)", K.fmt(bits, 1) .. " bits" }, { "Length", len }, { "Character pool", pool },
                { "Offline crack (10¹⁰/s)", human(secs) }, { "Known weak password", weak and "yes — avoid!" or "no" },
                { "Dictionary words", #found > 0 and table.concat(found, " · ") or "none found" },
                { "Tip", "Long passphrases of random words beat short complex ones." } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pwstrength", is_doc_only = false }

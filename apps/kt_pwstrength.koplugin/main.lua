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
            local bits = len * math.log(math.max(pool, 1)) / math.log(2)
            local common = { "password", "123456", "qwerty", "letmein", "admin", "welcome", "monkey", "dragon", "iloveyou", "abc123" }
            local weak = false
            for _, c in ipairs(common) do if p:lower():find(c, 1, true) then weak = true end end
            if p:match("^(.)%1+$") then weak = true end
            if weak then bits = math.min(bits, 20) end
            local secs = 2 ^ bits / 1e10
            local function human(s)
                if s < 1 then return "instantly" elseif s < 3600 then return K.fmt(s / 60, 1) .. " minutes" elseif s < 86400 * 365 then return K.fmt(s / 86400, 1) .. " days"
                elseif s < 86400 * 365 * 1e6 then return K.fmt(s / 86400 / 365, 0) .. " years" else return "millions of years" end
            end
            local rating = bits < 28 and "Very weak" or (bits < 36 and "Weak" or (bits < 60 and "Reasonable" or (bits < 80 and "Strong" or "Very strong")))
            return { { "Rating", rating }, { "Entropy", K.fmt(bits, 1) .. " bits" }, { "Length", len }, { "Character pool", pool },
                { "Offline crack (10¹⁰/s)", human(secs) }, { "Common word inside", weak and "yes — avoid!" or "no" },
                { "Tip", "Long passphrases of random words beat short complex ones." } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pwstrength", is_doc_only = false }

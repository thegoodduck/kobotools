-- Emergency Card: Your ICE (in case of emergency) info on one clear screen: contacts, blood type, allergies, medicines
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.emergencycard = function(on_close)
    local K = require("ktkit")
    local st = K.settings("emergencycard")
    local s = st:readSetting("s") or { name = "", blood = "", allergies = "", meds = "", conditions = "", c1 = "", c2 = "", doctor = "", notes = "" }
    local G
    local FIELDS = { { "name", "Name" }, { "blood", "Blood type" }, { "allergies", "Allergies" }, { "meds", "Medications" }, { "conditions", "Conditions" }, { "c1", "Emergency contact 1" }, { "c2", "Emergency contact 2" }, { "doctor", "Doctor" }, { "notes", "Other notes" } }
    local function paint(bb, x, y, w, h)
        K.rrect(bb, x + 20, y + 10, w - 40, 90, K.C.red, 20)
        K.drawText(bb, "✚  IN CASE OF EMERGENCY", 34, x + 20, y + 10, w - 40, 90, K.WHITE, true)
        local yy = y + 120
        for _, f in ipairs(FIELDS) do
            local v = s[f[1]]
            K.drawTextL(bb, f[2], 20, x + 30, yy, K.C.red, true)
            yy = yy + 28
            yy = yy + K.drawWrapped(bb, v ~= "" and v or "—", 28, x + 30, yy, w - 60, v ~= "" and K.BLACK or K.LIGHT, true) + 14
            if yy > y + h - 40 then break end
        end
    end
    G = K.game{ title = "Emergency Card", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Edit…", callback = function() local o = {} for i, f in ipairs(FIELDS) do o[i] = f[2] end K.choose("Edit which?", o, function(i) local f = FIELDS[i]; K.input(f[2], "", function(t) s[f[1]] = t; st:saveSetting("s", s); st:flush(); G.redraw() end, s[f[1]], false, true) end) end } } } }
    G.set("Keep this up to date — stored only on this device"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_emergencycard", is_doc_only = false }

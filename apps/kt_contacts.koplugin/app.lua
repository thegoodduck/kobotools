-- Contacts: Simple address book: phone, email, address, notes
return function(on_close)
    local K = require("ktkit")
    K.records{ app = "contacts", title = "Contacts", noun = "contact", on_close = on_close,
        fields = { { key = "name", label = "Name" }, { key = "phone", label = "Phone" }, { key = "email", label = "Email" }, { key = "addr", label = "Address" }, { key = "notes", label = "Notes" } },
        text = function(r) return r.name ~= "" and r.name or "(no name)" end,
        mandatory = function(r) return r.phone end,
        sort = function(a, b) return (a.name or ""):lower() < (b.name or ""):lower() end,
        actions = { { text = "View card", fn = function(r) K.viewer(r.name, string.format("Phone: %s\nEmail: %s\nAddress: %s\n\n%s", r.phone or "", r.email or "", r.addr or "", r.notes or ""), { font_size = 30 }) end } },
    }
end

-- Pet Age: Your dog's or cat's age in human years, by size for dogs, plus life stage
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.petage = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "petage", title = "Pet Age", on_close = on_close, inputs = {
        { key = "kind", label = "Pet", default = "Dog (medium)", choices = { "Cat", "Dog (small)", "Dog (medium)", "Dog (large)", "Rabbit" } },
        { key = "age", label = "Age in years", default = 5, num = true },
    }, compute = function(v)
        local a = v.age
        local human
        if v.kind == "Cat" then human = a <= 1 and a * 15 or (a <= 2 and 15 + (a - 1) * 9 or 24 + (a - 2) * 4)
        elseif v.kind == "Rabbit" then human = a <= 1 and a * 21 or 21 + (a - 1) * 6
        else
            local per = ({ ["Dog (small)"] = 4, ["Dog (medium)"] = 5, ["Dog (large)"] = 7 })[v.kind]
            human = a <= 1 and a * 15 or (a <= 2 and 15 + (a - 1) * 9 or 24 + (a - 2) * per)
        end
        local stage = human < 18 and "young" or (human < 40 and "adult" or (human < 60 and "mature" or "senior"))
        return { { "Human years", K.fmt(human, 0) }, { "Life stage", stage }, { "Note", "Modern vet rule of thumb: the first two years count most; big dogs age faster after that." } }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_petage", is_doc_only = false }

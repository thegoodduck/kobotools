-- Planet Generator: Invent alien worlds: procedural planets with oceans, clouds, rings and moons, each with a name
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.planetgen = function(on_close)
    local K = require("ktkit")
    local st = K.settings("planetgen")
    local seed = st:readSetting("seed") or os.time()
    local G
    local SYL = { "ka", "ro", "ze", "tan", "vi", "lu", "mor", "qua", "xi", "dar", "el", "on", "thu", "sa", "pe", "rix", "no", "ul", "bor", "ya" }
    local TYPES = { "Ocean world", "Desert world", "Ice giant", "Gas giant", "Lava world", "Jungle world" }
    local function hash(ix, iy, s) local n = math.sin(ix * 127.1 + iy * 311.7 + s * 74.7) * 43758.5453; return n - math.floor(n) end
    local function noise(px, py, s)
        local ix, iy = math.floor(px), math.floor(py)
        local fx, fy = px - ix, py - iy
        local ux, uy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        local a, b, c, d = hash(ix, iy, s), hash(ix + 1, iy, s), hash(ix, iy + 1, s), hash(ix + 1, iy + 1, s)
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy
    end
    local function fbm(px, py, s) return noise(px, py, s) * 0.5 + noise(px * 2, py * 2, s + 1) * 0.25 + noise(px * 4, py * 4, s + 2) * 0.125 + noise(px * 8, py * 8, s + 3) * 0.0625 end
    local planet
    local function make()
        math.randomseed(seed)
        local name = ""
        for _ = 1, math.random(2, 3) do name = name .. SYL[math.random(#SYL)] end
        name = name:sub(1, 1):upper() .. name:sub(2) .. (math.random() < 0.4 and (" " .. ({ "Prime", "II", "IV", "b", "Major", "VII" })[math.random(6)]) or "")
        local t = math.random(#TYPES)
        planet = { name = name, type = t, rings = (t == 4 or t == 3) and math.random() < 0.7 or math.random() < 0.15, moons = math.random(0, 4), s = math.random() * 100,
            tilt = (math.random() - 0.5) * 0.6, day = math.random(6, 90), temp = ({ 15, 45, -200, -140, 900, 30 })[t] + math.random(-20, 20), radius = 0.3 + math.random() * (t >= 3 and t <= 4 and 10 or 2) }
        K.seed()
    end
    local function surface(t, v, u)
        if t == 1 then return v < 0.52 and { 20 + v * 40, 70 + v * 120, 170 + v * 60 } or (v < 0.56 and { 230, 210, 150 } or { 60, 150, 70 }) end
        if t == 2 then return { 200 + v * 50, 140 + v * 60, 70 + v * 40 } end
        if t == 3 then return { 120 + v * 80, 190 + v * 50, 230 } end
        if t == 4 then local b = math.sin(u * 18 + v * 4) * 0.5 + 0.5; return { 200 + b * 50, 150 + b * 60, 90 + b * 40 } end
        if t == 5 then return v > 0.6 and { 255, 160 + v * 80, 40 } or { 50 + v * 40, 30, 30 } end
        return v < 0.45 and { 30, 90, 160 } or { 40 + v * 40, 120 + v * 90, 40 }
    end
    local function paint(bb, x, y, w, h)
        if not planet then make() end
        K.fill(bb, x, y, w, h, K.rgb(0x05, 0x06, 0x14))
        math.randomseed(seed + 7)
        for _ = 1, 150 do local c = math.random(150, 255); K.fill(bb, x + math.random(0, w), y + math.random(0, h), 2, 2, K.rgb(c, c, c)) end
        K.seed()
        local cx, cy = x + w / 2, y + h * 0.42
        local R = math.floor(math.min(w, h) * 0.3)
        local p = planet
        if p.rings then for k = 0, 2 do K.circle(bb, cx, cy, R * (1.7 - k * 0.15), K.rgb(180 - k * 30, 160 - k * 30, 130 - k * 20), 8) end end
        local B = 4
        for py = -R, R, B do
            for px = -R, R, B do
                local d2 = px * px + py * py
                if d2 <= R * R then
                    local zz = math.sqrt(R * R - d2) / R
                    local u, vv = px / R, py / R
                    local n = fbm(u * 2.2 + p.s, vv * 2.2 + p.s, p.s)
                    local c = surface(p.type, n, vv + p.tilt * u)
                    -- clouds
                    local cl = fbm(u * 3 + p.s * 2, vv * 6, p.s + 9)
                    if p.type ~= 5 and cl > 0.62 then c = { 245, 245, 250 } end
                    local light = 0.25 + 0.75 * math.max(0, zz * 0.6 - u * 0.5 - vv * 0.3 + 0.4)
                    K.fill(bb, cx + px, cy + py, B, B, K.rgb(K.clamp(math.floor(c[1] * light), 0, 255), K.clamp(math.floor(c[2] * light), 0, 255), K.clamp(math.floor(c[3] * light), 0, 255)))
                end
            end
        end
        if p.rings then K.fill(bb, cx - R * 1.7, cy - 3, R * 3.4, 6, K.rgb(200, 180, 150)) end
        math.randomseed(seed + 3)
        for k = 1, p.moons do
            local a = math.random() * 6.28
            local mr = R * (1.25 + k * 0.18)
            K.circle(bb, cx + math.cos(a) * mr, cy + math.sin(a) * mr * 0.5, 10 + math.random(0, 12), K.rgb(math.random(150, 220), math.random(150, 210), math.random(150, 200)))
        end
        K.seed()
        local ty = cy + R * 1.2 + 30
        K.drawText(bb, p.name, 48, x, ty, w, 60, K.C.yellow, true)
        K.drawText(bb, TYPES[p.type], 30, x, ty + 64, w, 40, K.C.lblue, true)
        K.drawText(bb, string.format("%s× Earth's size · day %d hours · %d °C · %d moon%s%s", K.fmt(p.radius, 1), p.day, p.temp, p.moons, p.moons == 1 and "" or "s", p.rings and " · rings" or ""), 24, x, ty + 110, w, 36, K.WHITE)
    end
    G = K.game{ title = "Planet Generator", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "New planet", callback = function() seed = os.time() + math.random(1, 999999); st:saveSetting("seed", seed); st:flush(); planet = nil; G.redraw(true) end },
          { text = "Rename…", callback = function() K.input("Name this world", "", function(t) if t ~= "" then planet.name = t; G.redraw() end end, planet and planet.name or "") end } } } }
    G.set("Every planet is generated from noise"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_planetgen", is_doc_only = false }

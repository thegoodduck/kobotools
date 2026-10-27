-- Pure game logic for the text adventure (no UI), data driven by data.lua.
-- State S = { loc, where = {item=room|"inv"}, flags = {}, visited = {room=n}, order = {room...},
--             score, moves, hints, text, ended }
local E = {}
E.__index = E

E.DIRS = { "north", "south", "east", "west", "up", "down" }

local function copy(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copy(v) end
    return c
end

function E.new(data)
    local g = setmetatable({ data = data }, E)
    g:reset()
    return g
end

function E:reset()
    local d = self.data
    local where = {}
    for id, it in pairs(d.items) do where[id] = it.loc end
    self.S = {
        loc = d.start, where = where, flags = {}, visited = {}, order = {},
        score = 0, moves = 0, hints = 0, text = "", ended = nil,
    }
    self:enter(d.start, true)
    self.S.text = d.intro_room or self:describe()
end

function E:load(S)
    self.S = copy(S)
end

function E:snapshot()
    return copy(self.S)
end

-- ---------- conditions ----------
function E:inInv(id) return self.S.where[id] == "inv" end
function E:here(id) return self.S.where[id] == self.S.loc end

function E:cond(c)
    if not c then return true end
    local S = self.S
    if c.has then for _, id in ipairs(c.has) do if S.where[id] ~= "inv" then return false end end end
    if c.hasnot then for _, id in ipairs(c.hasnot) do if S.where[id] == "inv" then return false end end end
    if c.here then for _, id in ipairs(c.here) do if S.where[id] ~= S.loc then return false end end end
    if c.near then
        for _, id in ipairs(c.near) do
            if S.where[id] ~= S.loc and S.where[id] ~= "inv" then return false end
        end
    end
    if c.flags then
        for k, v in pairs(c.flags) do if (S.flags[k] or false) ~= v then return false end end
    end
    return true
end

-- ---------- text helpers ----------
function E:itemDef(id)
    local it = self.data.items[id]
    if it.alt and self.S.flags[it.alt.flag] then return it.alt end
    return it
end
function E:itemName(id)
    local it = self.data.items[id]
    local alt = it.alt and self.S.flags[it.alt.flag] and it.alt
    return (alt and alt.name) or it.name
end
function E:itemDesc(id)
    local it = self.data.items[id]
    local alt = it.alt and self.S.flags[it.alt.flag] and it.alt
    return (alt and alt.desc) or it.desc
end

function E:room() return self.data.rooms[self.S.loc] end

function E:itemsHere()
    local out = {}
    for id, loc in pairs(self.S.where) do
        if loc == self.S.loc and not self.data.items[id].hidden then out[#out + 1] = id end
    end
    table.sort(out, function(a, b) return self.data.items[a].name < self.data.items[b].name end)
    return out
end

function E:inventory()
    local out = {}
    for id, loc in pairs(self.S.where) do if loc == "inv" then out[#out + 1] = id end end
    table.sort(out, function(a, b) return self:itemName(a) < self:itemName(b) end)
    return out
end

function E:describe()
    local r = self:room()
    local parts = { r.desc }
    if r.extra then
        for _, ex in ipairs(r.extra) do
            if self:cond(ex) then parts[#parts + 1] = ex.text end
        end
    end
    local text = table.concat(parts, "\n\n")
    local here = self:itemsHere()
    if #here > 0 then
        local names = {}
        for i, id in ipairs(here) do names[i] = self.data.items[id].name end
        text = text .. "\n\nYou can see: " .. table.concat(names, ", ") .. "."
    end
    return text
end

-- ---------- movement ----------
function E:enter(id, silent)
    local S = self.S
    S.loc = id
    if not S.visited[id] then
        S.visited[id] = #S.order + 1
        S.order[#S.order + 1] = id
        local pts = self.data.rooms[id].points
        if pts and not silent then S.score = S.score + pts end
    end
end

-- exits available: list of {dir=, to=, ok=bool, blocked=text}
function E:exits()
    local out = {}
    local r = self:room()
    for _, dir in ipairs(E.DIRS) do
        local ex = r.exits and r.exits[dir]
        if ex then
            if type(ex) == "string" then ex = { to = ex } end
            out[#out + 1] = { dir = dir, to = ex.to, ok = self:cond(ex), blocked = ex.blocked or "You can't go that way." }
        end
    end
    return out
end

-- ---------- choices ----------
-- Each choice: { kind = "go"|"take"|"act", label =, id/dir = }
function E:choices()
    local out = {}
    if self.S.ended then return out end
    for _, ex in ipairs(self:exits()) do
        local label = "Go " .. ex.dir
        if self.S.visited[ex.to] then label = label .. " (" .. self.data.rooms[ex.to].name .. ")" end
        out[#out + 1] = { kind = "go", dir = ex.dir, label = label }
    end
    local acts = self.data.actions
    for _, a in ipairs(acts) do
        if (not a.at or a.at == self.S.loc) and self:cond(a)
            and not (a.once ~= false and self.S.flags["done_" .. a.id]) then
            out[#out + 1] = { kind = "act", id = a.id, label = a.label }
        end
    end
    for _, id in ipairs(self:itemsHere()) do
        if self.data.items[id].take ~= false then
            out[#out + 1] = { kind = "take", id = id, label = "Take " .. self.data.items[id].name }
        end
    end
    return out
end

local function finish(self, text)
    self.S.text = text
end

function E:award(n)
    if n then self.S.score = self.S.score + n end
end

function E:look()
    self.S.text = self:describe()
end

function E:examine(id)
    self.S.text = self:itemDesc(id)
end

function E:hint()
    self.S.hints = self.S.hints + 1
    for _, h in ipairs(self.data.hints) do
        if self:cond(h) then self.S.text = "Hint: " .. h.text; return end
    end
    self.S.text = "Hint: you have done most of what the island asks. Trust your instincts."
end

function E:getAction(id)
    for _, a in ipairs(self.data.actions) do if a.id == id then return a end end
end

-- returns nil, or "ask", action when input is needed
function E:perform(choice, input)
    local S = self.S
    if S.ended then return end
    if choice.kind == "go" then
        for _, ex in ipairs(self:exits()) do
            if ex.dir == choice.dir then
                S.moves = S.moves + 1
                if not ex.ok then
                    S.text = ex.blocked
                else
                    self:enter(ex.to)
                    S.text = self:describe()
                end
                return
            end
        end
    elseif choice.kind == "take" then
        local it = self.data.items[choice.id]
        if S.where[choice.id] ~= S.loc then return end
        S.moves = S.moves + 1
        S.where[choice.id] = "inv"
        local flag = "took_" .. choice.id
        if not S.flags[flag] then
            S.flags[flag] = true
            self:award(it.points)
        end
        S.text = it.take_text or ("Taken: " .. it.name .. ".")
        return
    elseif choice.kind == "act" then
        local a = self:getAction(choice.id)
        if not a then return end
        if a.ask and input == nil then return "ask", a end
        S.moves = S.moves + 1
        if a.ask then
            local given = tostring(input):gsub("%s+", "")
            if given ~= a.ask.answer then
                S.text = a.ask.wrong
                return
            end
        end
        local first = not S.flags["done_" .. a.id]
        S.flags["done_" .. a.id] = true
        if a.set then for k, v in pairs(a.set) do S.flags[k] = v end end
        if a.take then for _, id in ipairs(a.take) do S.where[id] = nil end end
        if a.give then
            for _, id in ipairs(a.give) do
                S.where[id] = "inv"
                S.flags["took_" .. id] = true
            end
        end
        if a.place then for id, room in pairs(a.place) do S.where[id] = room end end
        if first then self:award(a.score) end
        local text = a.text or ""
        if a.go then
            self:enter(a.go)
            text = text .. "\n\n" .. self:describe()
        end
        if a.ending then
            S.ended = a.ending
            local en = self.data.endings[a.ending]
            text = (text ~= "" and (text .. "\n\n") or "") .. en.text
            S.score = S.score + (en.points or 0)
        end
        S.text = text
    end
end

return E

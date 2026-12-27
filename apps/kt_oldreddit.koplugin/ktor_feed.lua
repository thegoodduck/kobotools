-- kt_oldreddit: the "For You" feed. Mixes several Reddit listings, ranks them by how fast a post is
-- rising and by what this reader opens, and never shows a post twice. All of it stays on the Kobo.
-- Pure Lua (state in, state out): no KOReader deps -> unit-testable.
local F = {}
F.__index = F

local SEEN_MAX, POOL_MAX = 2500, 220

-- state: { taste = {sub = score}, seen = {id, ...} } (saved by the caller)
function F.new(state, now)
    local self = setmetatable({}, F)
    self.taste = state.taste or {}
    self.seen_list = state.seen or {}
    self.seen, self.pool, self.inpool, self.recent = {}, {}, {}, {}
    for _, id in ipairs(self.seen_list) do self.seen[id] = true end
    for sub, v in pairs(self.taste) do -- old interests fade
        v = v * 0.97
        self.taste[sub] = math.abs(v) > 0.05 and v or nil
    end
    self.streams, self.turn, self.picks, self.dry = {}, 0, 0, 0
    self.now = now or os.time
    return self
end
function F:state() return { taste = self.taste, seen = self.seen_list } end

-- subreddits this reader likes most (at most n)
function F:favourites(n)
    local l = {}
    for sub, v in pairs(self.taste) do if v >= 1 then l[#l + 1] = sub end end
    table.sort(l, function(a, b)
        if self.taste[a] ~= self.taste[b] then return self.taste[a] > self.taste[b] end
        return a < b
    end)
    for i = #l, n + 1, -1 do l[i] = nil end
    return l
end

-- the next listing to load: returns path, stream (hand the stream back to add())
local ORDER_IN = { "home", "popular", "fav", "rising", "home", "favtop", "homenew", "popular", "top" }
local ORDER_OUT = { "popular", "rising", "fav", "top", "popular", "favtop" }
function F:nextPath(signed_in)
    local order = signed_in and ORDER_IN or ORDER_OUT
    for _ = 1, #order do
        self.turn = self.turn % #order + 1
        local kind = order[self.turn]
        local base, q
        if kind == "home" then base = "/"
        elseif kind == "homenew" then base = "/rising/"
        elseif kind == "popular" then base = "/r/popular/"
        elseif kind == "rising" then base = "/r/popular/rising/"
        elseif kind == "top" then base, q = "/r/popular/top/", "t=day"
        else
            local fav = self:favourites(12)
            if #fav >= 2 then
                table.sort(fav)
                base = "/r/" .. table.concat(fav, "+") .. "/"
                if kind == "favtop" then base, q = base .. "top/", "t=week" end
            end
        end
        if base then
            local s = self.streams[base]
            if not s then s = { kind = kind, count = 0 }; self.streams[base] = s end
            local qs = {}
            if q then qs[1] = q end
            if s.after then qs[#qs + 1] = "count=" .. s.count .. "&after=" .. s.after end
            return base .. (#qs > 0 and ("?" .. table.concat(qs, "&")) or ""), s
        end
    end
end

-- posts from a listing go into the pool; returns how many were new
function F:add(posts, after, stream)
    local n = 0
    for _, p in ipairs(posts) do
        if p.name and p.permalink and not self.seen[p.name] and not self.inpool[p.name]
                and not p.nsfw and not p.stickied and not p.promoted and p.likes ~= -1
                and (self.taste[p.sub or ""] or 0) > -6 then
            p.src = stream and stream.kind or p.src
            p.jitter = math.random() * 0.6
            self.pool[#self.pool + 1] = p
            self.inpool[p.name] = true
            n = n + 1
        end
    end
    if stream then
        stream.count = stream.count + #posts
        stream.after = after -- nil at the end of a listing: it starts again from the top, for new posts
    end
    self.dry = n > 0 and 0 or self.dry + 1
    if #self.pool > POOL_MAX then -- drop the weakest
        table.sort(self.pool, function(a, b) return self:score(a) > self:score(b) end)
        for i = #self.pool, POOL_MAX + 1, -1 do
            self.inpool[self.pool[i].name] = nil
            self.pool[i] = nil
        end
    end
    return n
end

local function log10(x) return math.log(x) / math.log(10) end
function F:score(p)
    local age = math.max(0.3, (self.now() - (p.time or self.now())) / 3600)
    local up, com = math.max(p.score or 1, 1), p.comments or 0
    local s = log10(up / (age + 1) + 1) * 0.9 + log10(up) * 0.25 + log10(com + 1) * 0.35 - math.min(age, 96) / 30
    local t = self.taste[p.sub or ""] or 0
    s = s + 2.2 * t / (3 + math.abs(t)) -- saturates: a favourite helps, but never takes over
    if p.src == "home" or p.src == "homenew" then s = s + 0.5 end
    if p.big or p.media then s = s + 0.35 end
    if not p.big and not p.excerpt then s = s - 0.3 end
    return s + (p.jitter or 0)
end

-- the best next post, with variety: a subreddit shown just now waits, and every 6th pick is
-- something from a subreddit this reader has no history with
function F:pick()
    if #self.pool == 0 then return nil end
    self.picks = self.picks + 1
    local explore = self.picks % 6 == 0
    local best, bi
    for i, p in ipairs(self.pool) do
        local s = self:score(p)
        for d, sub in ipairs(self.recent) do
            if sub == p.sub then s = s - 2.4 / d ^ 0.5 end
        end
        if explore and not self.taste[p.sub or ""] then s = s + 1.5 end
        if not best or s > best then best, bi = s, i end
    end
    local p = table.remove(self.pool, bi)
    self.inpool[p.name] = nil
    self.seen[p.name] = true -- (never picked twice; it counts as seen for good once shown)
    table.insert(self.recent, 1, p.sub)
    self.recent[9] = nil
    return p
end

function F:shown(p)
    if p.was_shown then return end
    p.was_shown = true
    self.seen_list[#self.seen_list + 1] = p.name
    if #self.seen_list > SEEN_MAX then
        local keep = {}
        for i = #self.seen_list - math.floor(SEEN_MAX * 0.8) + 1, #self.seen_list do keep[#keep + 1] = self.seen_list[i] end
        self.seen_list = keep
    end
end

-- what the reader did with a post
local WEIGHT = { open = 1, media = 0.7, up = 2, more = 3, down = -2.5, less = -4, skip = -0.12 }
function F:signal(p, what)
    local w = WEIGHT[what]
    if not p or not p.sub or not w then return end
    if what == "skip" then
        if p.touched then return end
    elseif p.touched == what then return end
    p.touched = p.touched and what ~= "more" and what ~= "less" and p.touched or what
    self.taste[p.sub] = math.max(-8, math.min(12, (self.taste[p.sub] or 0) + w))
end

return F

-- Deterministic test of kt_youtube's screencast flow control (P.newFlow in ktyt_player.lua) on a
-- virtual clock: a model of Chromium 150's screencast (a new picture every 1/30 s, captured only while
-- fewer than 3 frames are un-acked, encode time with jitter and spikes, optionally slowed down while
-- the Kobo side is busy = 2 cores shared) against a copy of PlayerView:frameTick's screencast path and
-- App.tick's wake-up rule. Run from the repo root: luajit apps/kt_youtube.koplugin/sctest/flow_test.lua
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/../?.lua;" .. here .. "/?.lua;" .. package.path
local K = dofile(here .. "/kostubs.lua")
local P = require("ktyt_player")

local checks, failed = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then failed = failed + 1; print("FAIL: " .. what) end
end

-- one run; returns stats. o: mode, iv (s), enc (ms), dec (ms), pres (ms), contention (0 = none,
-- 1 = Chromium's encode runs at half speed while we decode/present), secs, pause_at (s: video pauses)
local function run(o)
    local T = 0 -- ms
    K.clock = function() return T / 1000 end
    local seed = o.seed or 7
    local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
    -- Chromium: o.model "latency" = each frame's capture + encode just takes o.enc ms (frames overlap,
    -- like threads with CPU to spare); "cpu" = the encodes share one core, one after the other, then
    -- 8 ms to reach us (a CPU-bound Chromium: frames in flight queue up)
    local cr = { in_flight = 0, enc = {}, out = {}, max_if = 0, bad_ack = 0, captured = 0, acks = 0, gen = 1 }
    local S = { held = nil, frame = nil, sc_gen = 1, sc_rx = 0, sc_acks = 0 }
    function S:ackFrame(f)
        cr.acks = cr.acks + 1
        if f.gen == self.sc_gen then self.sc_acks = self.sc_acks + 1 end
        if f.gen ~= cr.gen and not o.keep_count then return end -- an older screencast's frame: Chromium ignores it
        if cr.in_flight > 0 then cr.in_flight = cr.in_flight - 1 else cr.bad_ack = cr.bad_ack + 1 end
    end
    -- player
    local flow = P.newFlow(o.mode)
    local eng = { last_present = 0, frames = 0 }
    local iv = o.iv
    local function now() return T / 1000 end
    local function readyIn() return iv - (now() - eng.last_present) end
    local pending
    local busy_until = 0
    local st = { shown = 0, waste = 0, age = 0, maxgap = 0, ticks = 0, rx = 0 }
    local last_show
    local warm = 2000
    local co
    local function busy(ms) busy_until = T + ms; while T < busy_until do coroutine.yield() end end
    local function maybeAck()
        -- (also with nothing held: the flow control has a starvation check)
        local ri = readyIn()
        flow:maybeAck(S, now(), ri, iv, S.frame ~= nil or pending ~= nil, eng.frames, true)
    end
    local function frameTick()
        local f = S.frame
        flow:observe(S, f, readyIn(), pending ~= nil)
        maybeAck()
        if f then
            S.frame = nil
            busy(o.dec)
            if pending and T > warm then st.waste = st.waste + 1 end
            pending = { cap = f.cap }
        end
        if pending and readyIn() <= 0 then
            busy(o.pres)
            eng.last_present = now()
            eng.frames = eng.frames + 1
            if T > warm then
                st.shown = st.shown + 1
                st.age = st.age + (T - pending.cap)
                if last_show and T - last_show > st.maxgap then st.maxgap = T - last_show end
            end
            last_show = T
            pending = nil
            if flow.depth then maybeAck() end
        end
    end
    local function wakeIn()
        if not flow.depth then return nil end
        local ri = readyIn()
        local a = flow:ackIn(S, now(), ri, iv, S.frame ~= nil or pending ~= nil, eng.frames)
        local b = flow:arrivalIn(now())
        if b then b = math.max(b, 0.008) end
        if a and b then return math.min(a, b) end
        return a or b
    end
    co = coroutine.wrap(function()
        local next_tick = 0
        while true do
            while T < next_tick do coroutine.yield() end
            -- S:poll(): the newest frame that arrived wins (older ones are overwritten, never acked)
            for _, fr in ipairs(cr.out) do
                S.sc_rx = S.sc_rx + 1
                S.frame = { sid = 1, cap = fr.cap, rt = now(), gen = S.sc_gen }
                st.rx = st.rx + 1
            end
            cr.out = {}
            frameTick()
            st.ticks = st.ticks + 1
            local delay = 0.02
            if S.frame or pending then
                local r = readyIn()
                if r < delay then delay = math.max(0.001, r) end
            end
            local w = wakeIn()
            if w and w < delay then delay = math.max(0.001, w) end
            next_tick = T + math.max(1, math.floor(delay * 1000 + 0.5))
            coroutine.yield()
        end
    end)
    local vs = -1
    local secs = o.secs or 30
    local n_cap = 0
    while T < secs * 1000 + warm do
        local playing = not (o.pause_at and T >= o.pause_at * 1000)
        local v = math.floor(T * 30 / 1000)
        if v ~= vs then
            vs = v
            if o.restart_at and T == o.restart_at * 1000 then
                -- startScreencast again; o.keep_count: a Chromium that keeps counting the old frames
                -- as S:startScreencast: give back the slot of the frame the player still holds, then start again
                if S.held then S:ackFrame(S.held); S.held = nil end
                if not o.keep_count then cr.gen = cr.gen + 1; cr.in_flight = 0 end
                S.sc_gen, S.sc_rx, S.sc_acks, S.sc_t = S.sc_gen + 1, 0, 0, T / 1000
                cr.enc = {}
            end
            if playing and cr.in_flight < 3 then
                cr.in_flight = cr.in_flight + 1
                cr.max_if = math.max(cr.max_if, cr.in_flight)
                cr.captured = cr.captured + 1
                n_cap = n_cap + 1
                local e = o.enc * (0.85 + 0.3 * rnd())
                if n_cap % 23 == 0 then e = e * 1.8 end -- now and then a slow frame
                cr.enc[#cr.enc + 1] = { cap = T, left = e, lat = 8 }
            end
        end
        local speed = (T < busy_until) and 1 / (1 + (o.contention or 0)) or 1
        local keep = {}
        local first = true
        for _, e in ipairs(cr.enc) do
            if o.model == "cpu" then
                if e.left > 0 then
                    if first then e.left = e.left - speed; first = false end
                else
                    e.lat = e.lat - 1
                end
                if e.left <= 0 and e.lat <= 0 then cr.out[#cr.out + 1] = e else keep[#keep + 1] = e end
            else
                e.left = e.left - speed
                if e.left <= 0 then cr.out[#cr.out + 1] = e else keep[#keep + 1] = e end
            end
        end
        cr.enc = keep
        co()
        T = T + 1
    end
    if last_show and T - last_show > st.maxgap then st.maxgap = T - last_show end -- a stall at the end
    st.fps = st.shown / secs
    st.age = st.shown > 0 and st.age / st.shown or 0
    st.ticks = st.ticks / ((secs * 1000 + warm) / 1000)
    st.cr, st.flow, st.S = cr, flow, S
    -- frames Chromium works on ahead of us at the end: slots minus the frames that are never acked
    local unacked = S.sc_rx - S.sc_acks
    local owed = flow.depth and math.max(0, flow:owed(S)) or (S.held and 1 or 0)
    st.depth = 3 - (unacked - owed)
    return st
end

local function show(tag, s)
    print(string.format("%-44s fps %5.2f  age %4.0f ms  wasted %3d  maxgap %4d ms  ticks/s %3.0f  depth %d",
        tag, s.fps, s.age, s.waste, s.maxgap, s.ticks, s.depth))
end

-- 1. the classic timing is exactly the old formula (lead from the capture-latency estimates)
do
    local f = P.newFlow("classic")
    local S = { held = { rt = 10 } }
    f.cap_lat, f.cap_hi = 0.12, 0.2
    local old_lead = math.min(0.35, math.max(f.cap_lat * 1.25, f.cap_hi * 1.1) + 0.03)
    check(math.abs(f:lead() - old_lead) < 1e-12, "lead() = old formula")
    check(math.abs(f:ackIn(S, 10.1, 0.2, 0.27, true, 5) - (0.2 - old_lead)) < 1e-12, "classic ackIn = readyIn - lead, waiting frame or not")
    f.acked_at = 5
    check(f:ackIn(S, 10.1, 0, 0.27, false, 5) == nil, "one ack per shown frame")
    check(f:ackIn(S, 11.2, 0, 0.27, false, 5) ~= nil, "a frame held over 1 s is acked anyway")
    check(f:arrivalIn(11) == nil, "classic: no extra wake-ups")
end

-- 2. the modes against each other
local cases = {
    { name = "A2 whole 120 ms", iv = 0.12, enc = 95, dec = 18, pres = 4, bound = true },
    { name = "Flow 40 ms", iv = 0.04, enc = 95, dec = 18, pres = 6, bound = true },
    { name = "DU whole 250 ms", iv = 0.25, enc = 60, dec = 18, pres = 4 },
    { name = "Hybrid tiles 270 ms", iv = 0.27, enc = 95, dec = 18, pres = 8 },
    { name = "GLRC16 420 ms", iv = 0.42, enc = 95, dec = 18, pres = 4 },
}
local summary = {}
for _, c in ipairs(cases) do
    for _, model in ipairs({ "latency", "cpu" }) do
        for _, cont in ipairs({ 0, 1 }) do
            local r = {}
            for _, m in ipairs({ "classic", "early", "early2", "auto" }) do
                local runs = {}
                for seed = 1, 3 do
                    runs[seed] = run({ mode = m, iv = c.iv, enc = c.enc, dec = c.dec, pres = c.pres, contention = cont, model = model, secs = 30, seed = seed * 17 })
                end
                table.sort(runs, function(x, y) return x.fps < y.fps end)
                r[m] = runs
                local tag = string.format("%s %s c%d %s", c.name, model, cont, m)
                for _, x in ipairs(runs) do
                    check(x.cr.max_if <= 3 and x.cr.bad_ack == 0, tag .. ": slots and acks consistent")
                    check(x.maxgap < 600, tag .. ": no stall")
                    if m == "early" or m == "early2" then
                        check(x.depth == (m == "early" and 1 or 2), tag .. ": depth fixed (" .. x.depth .. ")")
                    end
                    if m ~= "classic" then
                        -- 2 ahead decodes some frames that a newer one replaces before it is shown (up to ~12%)
                        local lim = m == "early2" and 0.15 or 0.03
                        check(x.waste <= math.max(2, x.shown * lim), tag .. ": few wasted decodes (" .. x.waste .. ")")
                    end
                end
                show(tag .. " (median of 3)", runs[2])
            end
            -- the default (auto) against classic, whatever depth classic happened to get; 1 ahead faster
            -- than classic when Chromium is the bottleneck and classic ended up 1 ahead too
            for _, k in ipairs(r.classic) do
                check(r.auto[2].fps >= k.fps * 0.97, string.format("%s %s c%d: auto not slower than classic (depth %d): %.2f vs %.2f", c.name, model, cont, k.depth, r.auto[2].fps, k.fps))
            end
            if c.bound and c.iv >= 0.1 and cont == 0 then
                check(r.early[2].fps >= r.classic[2].fps * 1.03, string.format("%s %s: 1 ahead faster than classic: %.2f vs %.2f", c.name, model, r.early[2].fps, r.classic[2].fps))
            end
            local function ages(x) return string.format("%5.2f fps %3.0f ms", x[2].fps, x[2].age) end
            summary[#summary + 1] = string.format("%-20s %-7s c%d | classic %s (depth %s) | early %s | early2 %s | auto %s (depth %d)", c.name, model, cont,
                ages(r.classic), r.classic[1].depth .. "/" .. r.classic[2].depth .. "/" .. r.classic[3].depth, ages(r.early), ages(r.early2), ages(r.auto), r.auto[2].depth)
        end
    end
end
print("\nmedian of 3 seeds: fps, frame age when shown (classic: depth per seed):")
for _, l in ipairs(summary) do print(l) end

-- a restart in the middle; and a Chromium that would keep counting the old screencast's frames
for _, keep in ipairs({ false, true }) do
    for _, m in ipairs({ "classic", "early", "early2", "auto" }) do
        local s2 = run({ mode = m, iv = 0.12, enc = 95, dec = 18, pres = 4, model = "cpu", secs = 20, restart_at = 10, keep_count = keep })
        check(s2.maxgap < (keep and 3500 or 600) and s2.fps > 4, string.format("restart (%s) %s: plays on (fps %.2f, longest gap %d ms)",
            keep and "Chromium keeps its count" or "count reset", m, s2.fps, s2.maxgap))
    end
end

-- 3. paused video: Chromium stops sending, the extra wake-ups stop too
do
    local s = run({ mode = "early", iv = 0.12, enc = 95, dec = 18, pres = 4, secs = 10, pause_at = 5 })
    local f = s.flow
    check(f.ack_t ~= nil and f:arrivalIn(10 + 2) == nil, "paused: back to the normal tick")
end

print(string.format("%d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)

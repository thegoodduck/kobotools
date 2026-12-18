-- kobotools: E-ink Bench.
--
-- Times the Clara Colour's e-ink driver (MediaTek "hwtcon", Kaleido 3 panel) on the real panel.
-- Every figure in reports/ and in kt_youtube's engine so far is a generic FBInk estimate from other
-- devices; this app measures the real thing and saves it as JSON (USB: .kobotools/einkbench/).
--
-- What is measured (all with CLOCK_MONOTONIC, from just before HWTCON_SEND_UPDATE):
--   latency   one region, one waveform: ioctl return, WAIT_FOR_UPDATE_SUBMISSION, WAIT_FOR_UPDATE_COMPLETE.
--             Every repetition flips every pixel (pattern <-> its inverse), from a GC16-flashed start.
--   bands     the whole test area cut into N disjoint 16-px aligned bands, all sent at once: does the EPDC
--             really run disjoint regions in parallel (total ~ one band) or one after another (~ N x)?
--   queue     two updates on the same (or a half-overlapping) region, the second sent as soon as the
--             first was taken: is the second queued behind the first, merged, or does it cancel it?
--   pipeline  10 frames on one region, each sent as soon as the driver took the previous one: the best
--             sustained frame rate when nobody waits for completion.
-- Updates are sent straight to the driver (same ioctl path as kt_youtube's ktyt_eink), bypassing
-- KOReader's refresh queue, so nothing else is on the panel while a case runs.
-- Off the Kobo (desktop emulator) it runs as a dry run through KOReader's refresh calls: the
-- numbers are meaningless there, it only exercises the UI.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local C = ffi.C
local Screen = Device.screen

-- hwtcon constants (mxcfb_kobo_h.lua)
local W = { DU = 1, GC16 = 2, GL16 = 3, GLR16 = 4, A2 = 6, GCC16 = 10, GLRC16 = 11, AUTO = 257 }
local F_DITHER = 0x1
local CFA_G2 = 0x600
local D_Y1_ORDERED, D_Y1_DIFFUSION, D_Y4_DIFFUSION = 0x301, 0x302, 0x102
local DITHER_NAME = { [D_Y1_ORDERED] = "Y1 ordered", [D_Y1_DIFFUSION] = "Y1 diffusion", [D_Y4_DIFFUSION] = "Y4 diffusion" }

local HEADER = 128 -- px band at the top for status text (multiple of 16)

local function ms(t0, t1) return time.to_s(t1 - t0) * 1000 end
local function round1(v) return v and math.floor(v * 10 + 0.5) / 10 end

local function stats(list)
    if not list or #list == 0 then return nil end
    local s = {}
    for i, v in ipairs(list) do s[i] = v end
    table.sort(s)
    local function pct(p) return s[math.max(1, math.min(#s, math.ceil(p * #s)))] end
    local sum = 0
    for _, v in ipairs(s) do sum = sum + v end
    return { n = #s, min = round1(s[1]), median = round1(pct(0.5)), p90 = round1(pct(0.9)), max = round1(s[#s]),
        mean = round1(sum / #s) }
end

return function(on_close)
    local KT = package.loaded["kt_common"]
    local K = require("ktkit")
    local json = require("rapidjson")
    local DATA = KT.dataDir("einkbench")

    local mtk = (Device.isMTK and Device:isMTK() and Screen.fd and Screen.mech_wait_update_complete ~= nil) and true or false
    local udata
    if mtk then
        local ok, d = pcall(ffi.new, "struct hwtcon_update_data")
        if ok then udata = d else mtk = false end
    end
    local colour = Screen.isColorEnabled and Screen:isColorEnabled() or false
    local CFA = (Screen.CFA_PROCESSING_FLAG and Screen.CFA_PROCESSING_FLAG ~= 0) and Screen.CFA_PROCESSING_FLAG or CFA_G2

    -- ------------------------------------------------------------ driver access
    -- One update of (x, y, w, h) in screen coordinates. Returns the marker, or nil + errno.
    local function submit(x, y, w, h, wfm, full, cfa, dither)
        if not mtk then
            -- dry run (emulator / other devices): KOReader's own refresh, no real timing
            if wfm == W.A2 then Screen:refreshA2(x, y, w, h)
            elseif wfm == W.DU then Screen:refreshFast(x, y, w, h)
            elseif full then Screen:refreshFull(x, y, w, h)
            else Screen:refreshPartial(x, y, w, h) end
            return 0
        end
        if Screen.mech_poweron then pcall(Screen.mech_poweron, Screen) end
        local bb = Screen.full_bb or Screen.bb
        local px, py, pw, ph = bb:getBoundedRect(x, y, w, h, 16)
        px, py, pw, ph = bb:getPhysicalRect(px, py, pw, ph)
        local d = udata
        d.update_region.left, d.update_region.top = px, py
        d.update_region.width, d.update_region.height = pw, ph
        d.waveform_mode = wfm
        d.update_mode = full and 1 or 0
        local marker = Screen:_get_next_marker()
        d.update_marker = marker
        local flags = 0
        if dither then flags = F_DITHER end
        if cfa and colour then flags = bit.bor(flags, CFA) end
        d.flags = flags
        d.dither_mode = dither or 0
        if C.ioctl(Screen.fd, C.HWTCON_SEND_UPDATE, d) == -1 then return nil, ffi.errno() end
        return marker
    end
    local function waitSub(m)
        if mtk and m and Screen.mech_wait_update_submission then
            local ok, rc = pcall(Screen.mech_wait_update_submission, Screen, m)
            return ok and rc ~= -1
        end
        return true
    end
    local function waitDone(m)
        if mtk and m then
            local ok, rc = pcall(Screen.mech_wait_update_complete, Screen, m)
            return ok and rc ~= -1
        end
        return true
    end
    local function send(x, y, w, h, wfm, full, cfa, dither)
        local m, errno = submit(x, y, w, h, wfm, full, cfa, dither)
        if not m then error("HWTCON_SEND_UPDATE failed (errno " .. tostring(errno) .. ")") end
        return m
    end
    -- send and wait for it to finish (used for resets and the header, not timed)
    local function settle(x, y, w, h, wfm, full)
        local m = send(x, y, w, h, wfm, full)
        waitSub(m); waitDone(m)
    end

    -- ------------------------------------------------------------ geometry & test patterns
    local SW, SH = Screen:getWidth(), Screen:getHeight()
    local AX, AY = 0, HEADER
    local AW = math.floor(SW / 16) * 16
    local AH = math.floor((SH - HEADER) / 16) * 16
    local HALF = math.floor(AH / 32) * 16

    local WHITE, BLACK = Blitbuffer.COLOR_WHITE, Blitbuffer.COLOR_BLACK
    local GREYS = {}
    for i = 0, 15 do GREYS[i + 1] = Blitbuffer.Color8(i * 17) end
    local RGB = {}
    for i, c in ipairs({ { 0xFF, 0, 0 }, { 0, 0xC0, 0 }, { 0, 0, 0xFF }, { 0, 0xC0, 0xC0 }, { 0xC0, 0, 0xC0 },
        { 0xFF, 0xD0, 0 }, { 0, 0, 0 }, { 0xFF, 0xFF, 0xFF } }) do
        RGB[i] = Blitbuffer.ColorRGB32(c[1], c[2], c[3], 0xFF)
    end
    -- phase 0 and 1 differ in every pixel, so each repetition drives the whole region
    local function paint(kind, phase, x, y, w, h)
        local bb = Screen.bb
        if kind == "bw" then -- 64-px checkerboard and its inverse
            local s = 64
            bb:paintRect(x, y, w, h, phase == 0 and WHITE or BLACK)
            local fg = phase == 0 and BLACK or WHITE
            for yy = 0, h - 1, s do
                for xx = 0, w - 1, s do
                    if (xx / s + yy / s) % 2 == 0 then bb:paintRect(x + xx, y + yy, math.min(s, w - xx), math.min(s, h - yy), fg) end
                end
            end
        elseif kind == "grey" then -- 16 grey bars, ascending / descending
            for i = 0, 15 do
                local x0, x1 = x + math.floor(w * i / 16), x + math.floor(w * (i + 1) / 16)
                bb:paintRect(x0, y, x1 - x0, h, GREYS[(phase == 0 and i or 15 - i) + 1])
            end
        else -- 8 colour bars, forward / reversed
            for i = 0, 7 do
                local x0, x1 = x + math.floor(w * i / 8), x + math.floor(w * (i + 1) / 8)
                bb:paintRectRGB32(x0, y, x1 - x0, h, RGB[(phase == 0 and i or 7 - i) + 1])
            end
        end
    end

    -- status band at the top (drawn and refreshed by us, outside the measured cases)
    local function header(line1, line2)
        local bb = Screen.bb
        bb:paintRect(0, 0, SW, HEADER, WHITE)
        bb:paintRect(0, HEADER - 4, SW, 4, BLACK)
        K.drawTextL(bb, line1, 34, 20, 14, BLACK, true)
        if line2 then K.drawTextL(bb, line2, 26, 20, 70, BLACK) end
        K.rrect(bb, SW - 190, 20, 170, 84, BLACK, 12)
        K.drawText(bb, "✕ Stop", 32, SW - 190, 20, 170, 84, WHITE, true)
        settle(0, 0, SW, HEADER, W.GL16, false)
    end

    -- ------------------------------------------------------------ the cases
    local function latencyCase(c)
        local x, y = AX, AY
        paint(c.kind, 0, x, y, c.w, c.h)
        settle(x, y, c.w, c.h, W.GC16, true) -- known start state
        local ret, sub, done, fails = {}, {}, {}, 0
        for r = 1, c.reps do
            paint(c.kind, r % 2, x, y, c.w, c.h)
            local t0 = time.monotonic()
            local m = send(x, y, c.w, c.h, c.wfm, c.full, c.cfa, c.dither)
            local t1 = time.monotonic()
            local ok1 = waitSub(m)
            local t2 = time.monotonic()
            local ok2 = waitDone(m)
            local t3 = time.monotonic()
            if not (ok1 and ok2) then fails = fails + 1 end
            ret[r], sub[r], done[r] = round1(ms(t0, t1)), round1(ms(t0, t2)), round1(ms(t0, t3))
        end
        c.result = { ioctl_ms = ret, submitted_ms = sub, complete_ms = done, wait_failures = fails,
            complete = stats(done), submitted = stats(sub) }
    end

    -- N disjoint bands over the whole test area, all sent at once
    local function bandsCase(c)
        paint(c.kind, 0, AX, AY, AW, AH)
        settle(AX, AY, AW, AH, W.GC16, true)
        local bh = math.floor(AH / c.bands / 16) * 16
        local totals, firsts = {}, {}
        for r = 1, c.reps do
            paint(c.kind, r % 2, AX, AY, AW, AH)
            local marks = {}
            local t0 = time.monotonic()
            for b = 1, c.bands do
                local y = AY + (b - 1) * bh
                local h = (b == c.bands) and (AY + AH - y) or bh
                marks[b] = send(AX, y, AW, h, c.wfm, c.full, c.cfa, c.dither)
            end
            for b = 1, c.bands do waitSub(marks[b]) end
            local first
            for b = 1, c.bands do
                waitDone(marks[b])
                if b == 1 then first = time.monotonic() end
            end
            local t1 = time.monotonic()
            totals[r], firsts[r] = round1(ms(t0, t1)), round1(ms(t0, first))
        end
        c.result = { all_done_ms = totals, first_band_done_ms = firsts, all_done = stats(totals) }
    end

    -- two updates on the same region (or shifted by half its width), the second as soon as the first is taken
    local function queueCase(c)
        local w, h = c.w, c.h
        local x2 = AX + (c.shift and math.floor(w / 32) * 16 or 0)
        local w2 = w - (x2 - AX) -- the second region ends where the first does (stays on screen)
        local first, second = {}, {}
        for r = 1, c.reps do
            -- same start state every time, so both updates drive every pixel of their region
            paint(c.kind, 0, AX, AY, w, h)
            settle(AX, AY, w, h, W.GC16, true)
            paint(c.kind, 1, AX, AY, w, h)
            local t0 = time.monotonic()
            local m1 = send(AX, AY, w, h, c.wfm, c.full, c.cfa, c.dither)
            waitSub(m1)
            paint(c.kind, 0, x2, AY, w2, h)
            local m2 = send(x2, AY, w2, h, c.wfm, c.full, c.cfa, c.dither)
            waitSub(m2)
            waitDone(m1); local t1 = time.monotonic()
            waitDone(m2); local t2 = time.monotonic()
            first[r], second[r] = round1(ms(t0, t1)), round1(ms(t0, t2))
        end
        c.result = { first_done_ms = first, second_done_ms = second, first = stats(first), second = stats(second) }
    end

    -- `frames` frames on one region, each sent once the previous one is taken (never waiting for completion)
    local function pipelineCase(c)
        paint(c.kind, 0, AX, AY, c.w, c.h)
        settle(AX, AY, c.w, c.h, W.GC16, true)
        local totals = {}
        for r = 1, c.reps do
            local marks = {}
            local t0 = time.monotonic()
            for f = 1, c.frames do
                paint(c.kind, f % 2, AX, AY, c.w, c.h)
                marks[f] = send(AX, AY, c.w, c.h, c.wfm, c.full, c.cfa, c.dither)
                waitSub(marks[f])
            end
            for f = 1, c.frames do waitDone(marks[f]) end
            totals[r] = round1(ms(t0, time.monotonic()))
        end
        local st = stats(totals)
        c.result = { total_ms = totals, total = st, fps = st and st.median > 0 and round1(c.frames * 1000 / st.median) or nil }
    end

    -- ------------------------------------------------------------ plans
    local WFS = {
        { name = "A2", wfm = W.A2, full = false, kind = "bw" },
        { name = "DU", wfm = W.DU, full = false, kind = "bw" },
        { name = "GL16", wfm = W.GL16, full = false, kind = "grey" },
        { name = "GLR16", wfm = W.GLR16, full = true, kind = "grey" },
        { name = "GC16", wfm = W.GC16, full = true, kind = "grey" },
        { name = "GLRC16", wfm = W.GLRC16, full = true, cfa = true, kind = "color" },
        { name = "GCC16", wfm = W.GCC16, full = true, cfa = true, kind = "color" },
        { name = "AUTO", wfm = W.AUTO, full = false, kind = "grey", full_only = true },
    }
    -- the combinations kt_youtube actually uses (hardware dithering)
    local DITHERED = {
        { name = "A2", wfm = W.A2, full = false, kind = "grey", dither = D_Y1_ORDERED },
        { name = "DU", wfm = W.DU, full = false, kind = "color", cfa = true, dither = D_Y1_ORDERED },
        { name = "A2", wfm = W.A2, full = false, kind = "grey", dither = D_Y1_DIFFUSION, full_only = true },
        { name = "GLR16", wfm = W.GLR16, full = true, kind = "grey", dither = D_Y4_DIFFUSION, full_only = true },
        { name = "DU", wfm = W.DU, full = false, kind = "color", cfa = true, dither = D_Y1_DIFFUSION, full_only = true },
    }
    local function sizes(fullrun)
        local s = {}
        if fullrun then s[#s + 1] = { 64, 64 } end
        s[#s + 1] = { 256, 256 }
        if fullrun then s[#s + 1] = { 512, 512 } end
        s[#s + 1] = { AW, HALF }
        s[#s + 1] = { AW, AH }
        return s
    end
    local function wfLabel(wf)
        local t = wf.name
        if wf.cfa then t = t .. "+CFA" end
        if wf.dither then t = t .. " " .. DITHER_NAME[wf.dither] end
        return t
    end
    local function newCase(kind, wf, extra)
        local c = { type = kind, waveform = wf.name, wfm = wf.wfm, full = wf.full, cfa = wf.cfa or false,
            dither = wf.dither, dither_name = wf.dither and DITHER_NAME[wf.dither] or "none", kind = wf.kind, label = wfLabel(wf) }
        for k, v in pairs(extra) do c[k] = v end
        return c
    end
    local function buildPlan(fullrun)
        local reps = fullrun and 8 or 4
        local plan = {}
        local function add(list)
            for _, wf in ipairs(list) do
                if fullrun or not wf.full_only then
                    for _, sz in ipairs(sizes(fullrun)) do
                        plan[#plan + 1] = newCase("latency", wf, { w = sz[1], h = sz[2], reps = reps, run = latencyCase })
                    end
                end
            end
        end
        add(WFS); add(DITHERED)
        local bandsets = fullrun and { { WFS[1], { 1, 2, 4, 8, 16 } }, { WFS[2], { 1, 2, 4, 8 } }, { WFS[3], { 1, 4 } },
            { WFS[6], { 1, 2, 4, 8 } } } or { { WFS[1], { 1, 2, 4, 8 } }, { WFS[6], { 1, 4 } } }
        for _, bs in ipairs(bandsets) do
            for _, n in ipairs(bs[2]) do
                plan[#plan + 1] = newCase("bands", bs[1], { bands = n, w = AW, h = AH, reps = reps, run = bandsCase })
            end
        end
        for _, wf in ipairs({ WFS[1], WFS[6] }) do
            plan[#plan + 1] = newCase("queue", wf, { w = AW, h = HALF, reps = reps, run = queueCase })
            plan[#plan + 1] = newCase("queue", wf, { w = AW, h = HALF, shift = true, reps = reps, run = queueCase })
        end
        for _, wf in ipairs(fullrun and { WFS[1], WFS[2], DITHERED[1] } or { WFS[1], DITHERED[1] }) do
            plan[#plan + 1] = newCase("pipeline", wf, { w = AW, h = HALF, frames = 10, reps = fullrun and 3 or 2, run = pipelineCase })
        end
        return plan
    end

    -- ------------------------------------------------------------ device facts (no serial number)
    local function readLine(path)
        local f = io.open(path, "r")
        if not f then return nil end
        local l = f:read("*l"); f:close()
        return l
    end
    local function temperatures()
        local t = {}
        for _, base in ipairs({ "/sys/class/power_supply", "/sys/class/thermal" }) do
            if lfs.attributes(base, "mode") == "directory" then
                for name in lfs.dir(base) do
                    if name ~= "." and name ~= ".." then
                        local v = tonumber(readLine(base .. "/" .. name .. "/temp") or "")
                        if v then
                            local ty = readLine(base .. "/" .. name .. "/type")
                            t[#t + 1] = { source = base .. "/" .. name, type = ty, raw = v }
                        end
                    end
                end
            end
        end
        return t
    end
    local function deviceInfo()
        local info = { model = Device.model, mtk = mtk, colour_enabled = colour, cfa_flag = CFA,
            screen = SW .. "x" .. SH, test_area = AW .. "x" .. AH .. "+0+" .. AY, dry_run = not mtk }
        local v = readLine("/mnt/onboard/.kobo/version")
        if v then -- field 1 is the serial number: never stored
            local p = {}
            for s in v:gmatch("[^,]+") do p[#p + 1] = s end
            info.firmware = p[3]
        end
        local kv = readLine("/proc/version")
        info.kernel = kv and kv:match("Linux version (%S+)")
        local okv, Version = pcall(require, "version")
        if okv then info.koreader = Version:getCurrentRevision() end
        local mi = io.open("/proc/meminfo", "r")
        if mi then
            local s = mi:read("*a"); mi:close()
            info.mem_available_kb = tonumber(s:match("MemAvailable:%s+(%d+)"))
        end
        return info
    end

    -- ------------------------------------------------------------ report
    local function pad(s, n) s = tostring(s); return #s >= n and s or (s .. string.rep(" ", n - #s)) end
    local function lpad(s, n) s = tostring(s == nil and "-" or s); return #s >= n and s or (string.rep(" ", n - #s) .. s) end
    local function summary(res)
        local L = {}
        local d = res.device
        L[#L + 1] = "E-ink Bench, " .. res.date .. " (" .. res.plan .. (res.aborted and ", stopped early" or "") .. ")"
        L[#L + 1] = string.format("%s, fw %s, kernel %s, colour %s", tostring(d.model), tostring(d.firmware or "?"),
            tostring(d.kernel or "?"), d.colour_enabled and "on" or "off")
        if d.dry_run then L[#L + 1] = "DRY RUN (not a Kobo with MTK hwtcon): the times mean nothing." end
        for _, t in ipairs(res.temperatures or {}) do
            L[#L + 1] = string.format("temp %s %s = %s", t.source:match("[^/]+$"), t.type or "", t.raw)
        end
        L[#L + 1] = ""
        L[#L + 1] = "ms from SEND_UPDATE to complete (median / p90),"
        L[#L + 1] = "sub = until the driver took it; fps = 1000/median"
        L[#L + 1] = pad("waveform", 22) .. pad("size", 10) .. lpad("med", 7) .. lpad("p90", 7) .. lpad("sub", 6) .. lpad("fps", 6)
        for _, c in ipairs(res.cases) do
            if c.type == "latency" then
                local r = c.result
                if r and r.complete then
                    L[#L + 1] = pad(c.label, 22) .. pad(c.w .. "x" .. c.h, 10) .. lpad(r.complete.median, 7) .. lpad(r.complete.p90, 7)
                        .. lpad(r.submitted and r.submitted.median, 6)
                        .. lpad(r.complete.median > 0 and round1(1000 / r.complete.median) or "-", 6)
                        .. ((r.wait_failures or 0) > 0 and "  !" .. r.wait_failures .. " wait errors" or "")
                elseif c.error then L[#L + 1] = pad(c.label, 22) .. pad(c.w .. "x" .. c.h, 10) .. " error: " .. c.error end
            end
        end
        L[#L + 1] = ""
        L[#L + 1] = "Disjoint bands over " .. AW .. "x" .. AH .. ", all sent at once (ms until all done):"
        for _, c in ipairs(res.cases) do
            if c.type == "bands" then
                local r = c.result
                L[#L + 1] = "  " .. pad(c.label, 16) .. lpad(c.bands, 3) .. " band" .. (c.bands == 1 and " " or "s")
                    .. lpad(r and r.all_done and r.all_done.median or (c.error and "error" or "-"), 9)
            end
        end
        L[#L + 1] = ""
        L[#L + 1] = "Second update right behind the first (ms, 1st / 2nd done):"
        for _, c in ipairs(res.cases) do
            if c.type == "queue" then
                local r = c.result
                L[#L + 1] = "  " .. pad(c.label, 10) .. pad(c.shift and "half-overlap" or "same region", 14)
                    .. lpad(r and r.first and r.first.median, 8) .. " /" .. lpad(r and r.second and r.second.median, 8)
            end
        end
        L[#L + 1] = ""
        L[#L + 1] = "Pipelined (next frame once the last is taken):"
        for _, c in ipairs(res.cases) do
            if c.type == "pipeline" then
                local r = c.result
                L[#L + 1] = "  " .. pad(c.label, 20) .. pad(c.frames .. " frames", 11) .. lpad(r and r.total and r.total.median, 8)
                    .. " ms" .. lpad(r and r.fps, 7) .. " fps"
            end
        end
        return table.concat(L, "\n")
    end

    local function save(res)
        local stamp = os.date("%Y%m%d-%H%M%S")
        local clean = { app = "kt_einkbench", format = 1, date = res.date, plan = res.plan, aborted = res.aborted,
            device = res.device, temperatures = res.temperatures, temperatures_after = res.temperatures_after,
            duration_s = res.duration_s, cases = {} }
        for _, c in ipairs(res.cases) do
            local o = {}
            for k, v in pairs(c) do if type(v) ~= "function" then o[k] = v end end
            clean.cases[#clean.cases + 1] = o
        end
        local ok, body = pcall(json.encode, clean, { pretty = true, sort_keys = true })
        if not ok then logger.warn("einkbench: json", body); return nil end
        local path = DATA .. "/bench-" .. stamp .. ".json"
        for _, p in ipairs({ path, DATA .. "/latest.json" }) do
            local f = io.open(p, "w")
            if f then f:write(body); f:close() end
        end
        local f = io.open(DATA .. "/bench-" .. stamp .. ".txt", "w")
        if f then f:write(summary(res), "\n"); f:close() end
        return path
    end

    -- ------------------------------------------------------------ running
    -- covers_fullscreen: UIManager then never paints the widgets underneath (the menu) into the framebuffer
    local Shield = InputContainer:extend{ covers_fullscreen = true }
    function Shield:init() self.dimen = Geom:new{ x = 0, y = 0, w = SW, h = SH } end
    function Shield:paintTo() end -- the benchmark owns the framebuffer while it runs
    function Shield:onGesture(ev)
        if ev.ges == "tap" and ev.pos and ev.pos.y < HEADER and ev.pos.x > SW - 220 then self.stop() end
        return true -- swallow everything, so nothing underneath repaints over the test area
    end
    function Shield:onCloseWidget() end

    local menu
    local function run(fullrun)
        local plan = buildPlan(fullrun)
        local res = { date = os.date("%Y-%m-%d %H:%M"), plan = fullrun and "full" or "quick", device = deviceInfo(),
            temperatures = temperatures(), cases = plan }
        local abort = false
        local shield = Shield:new{}
        shield.stop = function() abort = true end
        UIManager:show(shield)
        local started = time.monotonic()
        local i = 0
        local function finish()
            res.aborted = abort or nil
            res.duration_s = round1(time.to_s(time.monotonic() - started))
            res.temperatures_after = temperatures()
            -- drop the cases that never ran
            local ran = {}
            for _, c in ipairs(plan) do if c.result or c.error then ran[#ran + 1] = c end end
            res.cases = ran
            local path = save(res)
            UIManager:close(shield)
            Screen.bb:paintRect(0, 0, SW, SH, WHITE)
            UIManager:setDirty("all", "full")
            local text = summary(res) .. "\n\nSaved: " .. tostring(path) .. "\n(Kobo USB: .kobotools/einkbench/)"
            UIManager:nextTick(function() K.viewer("E-ink Bench results", text, { mono = true, font_size = 16 }) end)
        end
        local function step()
            if abort then return finish() end
            i = i + 1
            local c = plan[i]
            if not c then return finish() end
            local ok, err = pcall(function()
                local what = c.type == "latency" and (c.w .. "x" .. c.h)
                    or c.type == "bands" and (c.bands .. " band" .. (c.bands == 1 and "" or "s"))
                    or c.type == "queue" and (c.shift and "queue, half-overlap" or "queue, same region")
                    or (c.frames .. " frames pipelined")
                header(string.format("%d / %d   %s", i, #plan, c.label), what .. (mtk and "" or "   (dry run)"))
                c.run(c)
            end)
            if not ok then
                c.error = tostring(err):gsub("^[^\n]-%.lua:%d+: ", "")
                logger.warn("einkbench case", i, c.label, err)
            end
            UIManager:scheduleIn(0.05, step) -- let a Stop tap through between cases
        end
        -- clean slate: whole screen white, flashed
        Screen.bb:paintRect(0, 0, SW, SH, WHITE)
        local ok, err = pcall(settle, 0, 0, SW, SH, W.GC16, true)
        if not ok then
            UIManager:close(shield)
            UIManager:setDirty("all", "full")
            return K.info("Can't drive the screen: " .. tostring(err), 6)
        end
        -- give KOReader's own refresh (the confirm dialog closing) time to finish before the first case
        UIManager:scheduleIn(1.0, step)
    end

    local function pastResults()
        local files = {}
        for name in lfs.dir(DATA) do
            if name:match("^bench%-.*%.txt$") then files[#files + 1] = name end
        end
        table.sort(files, function(a, b) return a > b end)
        if #files == 0 then return K.info("No results yet: run the benchmark first.") end
        local items = {}
        for _, name in ipairs(files) do
            items[#items + 1] = { text = name:gsub("^bench%-", ""):gsub("%.txt$", ""), callback = function()
                local f = io.open(DATA .. "/" .. name, "r")
                local t = f and f:read("*a") or "(unreadable)"
                if f then f:close() end
                K.viewer(name, t, { mono = true, font_size = 16 })
            end }
        end
        K.menu{ title = "Past results", items = items }
    end

    local ABOUT = [[Measures how long the e-ink driver really takes for each waveform on this panel, so video, Doom and every other app can be tuned with real numbers instead of estimates from other e-readers.

During a run the screen flashes and shows test patterns: black/white checkerboards, grey bars and colour bars. Don't touch it, except "✕ Stop" at the top right. A quick run takes about 2 minutes, a full run about 8.

Tests:
• Latency: one region, one waveform, every pixel changes. Time until the driver took it ("sub") and until the panel finished.
• Bands: the screen cut into 1, 2, 4… strips sent at once. If the total stays near one strip's time, the controller really runs them in parallel.
• Queue: a second update right behind the first, on the same region or half-overlapping.
• Pipelined: 10 frames back to back without waiting for completion.

Results are saved as JSON + text in .kobotools/einkbench/ (visible over USB). Nothing is uploaded. The serial number is never recorded.

Panel speed depends on temperature: the run records whatever temperature sensors the Kobo exposes.]]

    local items = {
        { text = "▶ Quick run (about 2 minutes)", callback = function()
            K.confirm("Run the quick benchmark?\n\nThe screen will flash and show test patterns for about 2 minutes. Tap ✕ Stop (top right) to end early.", function() run(false) end, "Start")
        end },
        { text = "▶ Full run (about 8 minutes)", callback = function()
            K.confirm("Run the full benchmark?\n\nMore sizes, dithering variants and repetitions: about 8 minutes of flashing test patterns. Tap ✕ Stop (top right) to end early.", function() run(true) end, "Start")
        end },
        { text = "Past results", callback = pastResults },
        { text = "About these tests", callback = function() K.viewer("E-ink Bench", ABOUT) end },
    }
    if not mtk then
        table.insert(items, 1, { text = "Not a Clara Colour (MTK): runs are dry runs, times mean nothing" })
    end
    menu = K.menu{ title = "E-ink Bench", items = items, on_close = on_close }
end

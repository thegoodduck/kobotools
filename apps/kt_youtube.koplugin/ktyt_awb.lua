-- kt_youtube automatic colour balance ("auto white balance", per video, continuously).
--
-- Some videos are graded warm/orange (or cold/blue); the Kaleido panel plus the fast modes' saturation
-- boost exaggerates that cast. Every ~1.2 s we sample the decoded frame (every 8th pixel of every 8th
-- row: ~10k pixels, well under a millisecond in LuaJIT), take the mean of the mid-tone pixels (grey-world
-- estimate; clipped blacks/whites and letterbox bars are skipped) and move per-channel gains toward
-- neutral. The gains are applied by Chromium (SVG filter #ktcal amplitudes), before the mode's boost,
-- so the Kobo pays nothing for the correction itself.
--
-- Partial correction on purpose ("strength"): a full grey-world fix would also wash out real sunsets
-- and forests. Measured frames already carry the current gains, so the raw cast is estimated as
-- measured / gains, and the gains move only part of the way each step (smooth, no flicker).
local ffi = require("ffi")

local AWB = {}
AWB.__index = AWB

AWB.LEVELS = { off = 0, gentle = 0.6, strong = 0.85 }
local LUMA = { 0.30, 0.59, 0.11 }
local MIN_G, MAX_G = 0.8, 1.22

function AWB.new(strength)
    return setmetatable({ strength = strength or 0.55, g = { 1, 1, 1 }, n = 0, next_t = 0 }, AWB)
end

-- mean R, G, B (0..255) of mid-tone pixels; bgr = byte order of the 32-bit buffer
function AWB.measure(bb, bgr)
    local w, h = bb:getWidth(), bb:getHeight()
    local stride = tonumber(bb.stride)
    local p = ffi.cast("uint8_t*", bb.data)
    local ri, bi = bgr and 2 or 0, bgr and 0 or 2
    local sr, sg, sb, n = 0, 0, 0, 0
    for y = 4, h - 1, 8 do
        local row = p + y * stride
        for x = 4, w - 1, 8 do
            local px = row + x * 4
            local r, g, b = px[ri], px[1], px[bi]
            local mx = r > g and (r > b and r or b) or (g > b and g or b)
            local mn = r < g and (r < b and r or b) or (g < b and g or b)
            -- mid-tones that are roughly neutral: a colour cast tints those, while big saturated
            -- objects (green court, red shirt, blue sky) are left out and can't drag the balance
            if mx > 40 and mn < 236 and (mx - mn) * 2 < mx then sr, sg, sb, n = sr + r, sg + g, sb + b, n + 1 end
        end
    end
    if n < 300 then return nil end -- black screen, title card, all-saturated scene: keep the gains
    return sr / n, sg / n, sb / n
end

-- feed a frame; returns true when the gains changed enough to be worth re-applying
function AWB:update(bb, bgr, now)
    if self.strength <= 0 or now < self.next_t then return false end
    self.next_t = now + (self.n < 3 and 0.6 or 1.2) -- settle fast on a new video, then slowly
    local mr, mg, mb = AWB.measure(bb, bgr)
    if not mr then return false end
    self.last = { mr, mg, mb }
    local g = self.g
    local raw = { mr / g[1], mg / g[2], mb / g[3] }
    local avg = raw[1] * LUMA[1] + raw[2] * LUMA[2] + raw[3] * LUMA[3]
    local want, lum = {}, 0
    for i = 1, 3 do
        want[i] = (avg / math.max(raw[i], 1)) ^ self.strength
        lum = lum + want[i] * LUMA[i]
    end
    local rate = self.n < 3 and 0.7 or 0.35
    self.n = self.n + 1
    local moved = 0
    for i = 1, 3 do
        local t = math.min(MAX_G, math.max(MIN_G, want[i] / lum)) -- keep brightness
        local v = g[i] + (t - g[i]) * rate
        moved = math.max(moved, math.abs(v - (self.sent and self.sent[i] or 1)))
        g[i] = v
    end
    if moved < 0.012 then return false end
    self.sent = { g[1], g[2], g[3] }
    return true
end

function AWB:gains() return self.sent or { 1, 1, 1 } end

return AWB

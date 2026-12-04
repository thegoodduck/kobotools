-- E-ink panel simulator: scores refresh modes against an ideal per-pixel (Modos Caster) panel.
local ffi = require("ffi")
BBm = { TYPE_BB8 = 1, TYPE_BBRGB32 = 5 }
local mt = {}; mt.__index = mt
function BBm.new(w, h, t)
  local bpp = t == 5 and 4 or 1
  local b = setmetatable({ w = w, h = h, t = t, bpp = bpp, stride = w * bpp }, mt)
  b.mem = ffi.new("uint8_t[?]", w * h * bpp); b.data = b.mem; return b
end
function mt:getWidth() return self.w end
function mt:getHeight() return self.h end
function mt:getType() return self.t end
function mt:free() end
function mt:blitFrom(src, dx, dy, sx, sy, w, h)
  for y = 0, h - 1 do ffi.copy(self.mem + (dy + y) * self.stride + dx * self.bpp, src.mem + (sy + y) * src.stride + sx * src.bpp, w * self.bpp) end
end
local W, H, CS = 1072, 608, 8
local NCX, NCY = W / CS, H / CS
T = 0
local Screen = { bb = BBm.new(W, H, 5) }
-- panel cells: shown value + pending updates
local panel = ffi.new("uint8_t[?]", NCX * NCY)
local inflight = {}       -- {x0,y0,x1,y1, t_end, values}
local COST = { submit = 0.004 } -- CPU per ioctl + wait-for-submission on the Kobo (estimate)
local function cellv(bb, cx, cy)
  local o = (cy * CS + 4) * bb.stride + (cx * CS + 4) * bb.bpp
  return bb.mem[o] >= 128 and 1 or 0
end
local function refresh(dur) return function(_, x, y, w, h)
  SUBT = SUBT + (SUBCOST or COST.submit)
  local x0, y0 = math.floor(x / CS), math.floor(y / CS)
  local x1, y1 = math.ceil((x + w) / CS) - 1, math.ceil((y + h) / CS) - 1
  local start = T
  for _, u in ipairs(inflight) do   -- MTK collision: an overlapping update waits for the running one
    if u.t_end > start and not (u.x1 < x0 or u.x0 > x1 or u.y1 < y0 or u.y0 > y1) then start = u.t_end end
  end
  local vals = {}
  for cy = y0, y1 do for cx = x0, x1 do vals[#vals + 1] = cellv(Screen.bb, cx, cy) end end
  inflight[#inflight + 1] = { x0 = x0, y0 = y0, x1 = x1, y1 = y1, t_end = start + dur, vals = vals }
end end
Screen.refreshA2 = refresh(0.13); Screen.refreshFast = refresh(0.27)
Screen.refreshFull = refresh(0.47); Screen.refreshPartial = refresh(0.47)
package.loaded["device"] = { screen = Screen, isMTK = function() return false end }
package.loaded["ffi/util"] = { getTimestamp = function() return T end }
package.loaded["logger"] = { info = function() end, warn = function() end, err = function() end }
package.loaded["ffi/blitbuffer"] = BBm
package.path = (arg and arg[0]:match("^(.*)/[^/]*$") or ".") .. "/../../apps/kt_youtube.koplugin/?.lua;" .. package.path
package.loaded["ktyt_eink"] = nil
local E = require("ktyt_eink")

local function commit()
  local keep = {}
  for _, u in ipairs(inflight) do
    if u.t_end <= T then
      local k = 1
      for cy = u.y0, u.y1 do for cx = u.x0, u.x1 do panel[cy * NCX + cx] = u.vals[k]; k = k + 1 end end
    else keep[#keep + 1] = u end
  end
  inflight = keep
end

-- scenes: a function(t, bb) drawing a white-on-black picture
local function rect(b, x, y, w, h)
  x, y = math.max(0, math.floor(x)), math.max(0, math.floor(y))
  w, h = math.min(W - x, math.floor(w)), math.min(H - y, math.floor(h))
  if w <= 0 or h <= 0 then return end
  for yy = y, y + h - 1 do ffi.fill(b.mem + yy * b.stride + x * 4, w * 4, 255) end
end
SCENES = {
  talk = function(t, b) rect(b, 0, 400, W, 208); rect(b, 480 + 30 * math.sin(t * 6), 150 + 10 * math.sin(t * 9), 120, 140) end,
  pan = function(t, b) local off = t * 60; for i = 0, 12 do local x = i * 230 + (i * 71) % 90 - off; rect(b, x, 0, 90 + (i * 53) % 110, H) end end,
  cut = function(t, b) local k = math.floor(t / 1.5); math.randomseed(k); for i = 1, 25 do rect(b, math.random(0, W), math.random(0, H), math.random(30, 200), math.random(30, 200)) end
    rect(b, 300 + 40 * math.sin(t * 5), 300, 80, 80) end,
  balls = function(t, b) for i = 1, 6 do rect(b, (i * 157 + t * (80 + i * 30)) % (W - 60), (i * 91 + t * (50 + i * 20)) % (H - 60), 50, 50) end end,
}
function run(modekey, scene, over, dur, fps)
  dur, fps = dur or 8, fps or 12
  T = 0; inflight = {}; ffi.fill(panel, NCX * NCY, 0); ffi.fill(Screen.bb.mem, W * H * 4, 0)
  local mode = setmetatable(over or {}, { __index = E.BY_KEY[modekey] })
  local e = E.new()
  local frames, pending, prev = {}, nil, nil
  local next_frame, err, n, ideal_err = 0, 0, 0, 0
  local src = BBm.new(W, H, 5)
  local srcv = ffi.new("uint8_t[?]", NCX * NCY)
  local changed_at = ffi.new("double[?]", NCX * NCY)
  local first = true
  local DT = 0.01
  cpu_free, SUBT = 0, 0
  while T < dur do
    if T >= next_frame then
      next_frame = next_frame + 1 / fps
      local img = BBm.new(W, H, 5); SCENES[scene](T, img); pending = img
      local fv = ffi.new("uint8_t[?]", NCX * NCY)
      for cy = 0, NCY - 1 do for cx = 0, NCX - 1 do fv[cy * NCX + cx] = cellv(img, cx, cy) end end
      frames[#frames + 1] = { t = T, v = fv }
    end
    -- source truth
    ffi.fill(src.mem, W * H * 4, 0); SCENES[scene](T, src)
    for cy = 0, NCY - 1 do for cx = 0, NCX - 1 do
      local i = cy * NCX + cx; local v = cellv(src, cx, cy)
      if v ~= srcv[i] then srcv[i] = v; changed_at[i] = T end
    end end
    if pending and e:ready(mode) and T >= cpu_free then
      local img = pending; pending = nil
      local c0 = os.clock(); SUBT = 0
      e:present(img, prev, 0, 0, 0, 0, W, H, mode, { hq = first }); first = false
      cpu_free = T + (os.clock() - c0) * (CPUX or 8) + (DECODE or 0.035) + SUBT -- Kobo A53 ~8x slower; JPEG decode ~35 ms
      prev = img
    end
    if DUE and not pending and prev and mode.strat == "flow" and e:flowDue() then
      local c0 = os.clock()
      e:present(prev, prev, 0, 0, 0, 0, W, H, mode, {})
      T = T + (os.clock() - c0) * (CPUX or 8)
    end
    commit()
    if T > 1 then
      local bad, ib = 0, 0
      local idealf -- ideal per-pixel Modos panel: every pixel shows the newest frame, one A2 waveform late
      for k = #frames, 1, -1 do if frames[k].t <= T - 0.13 then idealf = frames[k]; break end end
      for i = 0, NCX * NCY - 1 do
        if panel[i] ~= srcv[i] then bad = bad + 1 end
        if idealf and idealf.v[i] ~= srcv[i] then ib = ib + 1 end
      end
      err = err + bad; ideal_err = ideal_err + ib; n = n + 1
    end
    T = T + DT
  end
  return err / n / (NCX * NCY) * 100, ideal_err / n / (NCX * NCY) * 100
end

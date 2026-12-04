dofile((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/sim.lua")
local scenes = { "talk", "balls", "pan", "cut" }
CPUX, DECODE, SUBCOST = 0, 0, 0
local it, ip = 0, {} for _, sc in ipairs(scenes) do local _, i = run("flow", sc); it = it + i; ip[#ip+1] = string.format("%5.2f", i) end
print(string.format("%-22s %s  sum %.2f", "ideal per-pixel Modos", table.concat(ip, " "), it))
CPUX, DECODE, SUBCOST = 8, 0.035, 0.004
for _, m in ipairs({ "bw", "bwstream", "hybridturbo", "hybrid", "flow", "flowgrey", "flowcolor" }) do
  local t, p = 0, {} for _, sc in ipairs(scenes) do local e = run(m, sc); t = t + e; p[#p+1] = string.format("%5.2f", e) end
  print(string.format("%-22s %s  sum %.2f", m, table.concat(p, " "), t)) end

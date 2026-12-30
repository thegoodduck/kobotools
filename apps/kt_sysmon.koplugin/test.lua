-- Unit tests for ktsysmon.lua (plain LuaJIT): luajit apps/kt_sysmon.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local M = require("ktsysmon")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

local stat1 = "cpu  100 0 100 800 0 0 0 0 0 0\ncpu0 50 0 50 400 0 0 0 0\ncpu1 50 0 50 400 0 0 0 0\nintr 1 2 3\n"
local stat2 = "cpu  150 0 150 900 0 0 0 0 0 0\ncpu0 100 0 100 400 0 0 0 0\ncpu1 50 0 50 500 0 0 0 0\n"
local a, b = M.parseStat(stat1), M.parseStat(stat2)
check(a.all and a.all.total == 1000 and a.all.busy == 200, "parseStat totals")
check(#a.cores == 2, "two cores")
check(math.abs(M.pct(a.all, b.all) - 50) < 0.01, "cpu 50% (got " .. tostring(M.pct(a.all, b.all)) .. ")")
check(M.pct(a.cores[1], b.cores[1]) == 100 and M.pct(a.cores[2], b.cores[2]) == 0, "per-core %")
check(M.pct(b.all, a.all) == nil and M.pct(nil, a.all) == nil, "pct guards")

local mi = M.parseMeminfo("MemTotal:  515000 kB\nMemFree:  100000 kB\nMemAvailable:  300000 kB\nBuffers: 10000 kB\nCached: 150000 kB\nSReclaimable: 5000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
check(mi.total == 515000 and mi.avail == 300000 and mi.used == 215000 and mi.cached == 155000, "meminfo")
local mi2 = M.parseMeminfo("MemTotal: 1000 kB\nMemFree: 100 kB\nBuffers: 50 kB\nCached: 250 kB\n")
check(mi2.avail == 400 and mi2.used == 600, "meminfo without MemAvailable (old kernels)")

local nd = M.parseNetdev([[Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo:    1234      10    0    0    0     0          0         0     1234      10    0    0    0     0       0          0
 wlan0: 9876543    7000    0    0    0     0          0         0   123456     900    0    0    0     0       0          0
]])
check(nd.wlan0 and nd.wlan0.rx == 9876543 and nd.wlan0.tx == 123456, "netdev wlan0")
check(nd.lo and nd.lo.rx == 1234, "netdev lo")

local df = M.parseDf([[Filesystem           1K-blocks      Used Available Use% Mounted on
/dev/root               253920    190000     50000  79% /
/dev/mmcblk0p3
                       6987776   2900000   4087776  42% /mnt/onboard
tmpfs                    16384        12     16372   0% /tmp
]])
check(#df == 3, "df rows: " .. #df)
check(df[2] and df[2].mount == "/mnt/onboard" and df[2].size == 6987776 and df[2].avail == 4087776, "df wrapped line")

local name, ticks, rss = M.parsePidStat("1234 (KOReader (main)) S 1 1234 1234 0 -1 4194560 100 0 0 0 250 50 0 0 20 0 3 0 400 123456789 20480 4294967295")
check(name == "KOReader (main)" and ticks == 300 and rss == 20480, "pid stat with parentheses: " .. tostring(name) .. " " .. tostring(ticks) .. " " .. tostring(rss))
check(M.parsePidStat("garbage") == nil and M.parsePidStat(nil) == nil, "pid stat guards")

check(M.parseWireless("Inter-| sta-|   Quality        |\n face | tus | link level noise |\n wlan0: 0000   56.  -54.  -256        0      0      0      0      0        0\n") == 80, "wireless quality")
check(M.parseWireless("") == nil, "no wireless")

check(M.fmtBytes(0) == "0 B" and M.fmtBytes(1536) == "1.50 KB" and M.fmtBytes(5 * 1024 ^ 3) == "5.00 GB" and M.fmtBytes(200 * 1024 ^ 2) == "200 MB", "fmtBytes: " .. M.fmtBytes(200 * 1024 ^ 2))
check(M.fmtDuration(59) == "0m" and M.fmtDuration(3700) == "1h 01m" and M.fmtDuration(90000) == "1d 1h", "fmtDuration")

local h = M.history(3)
for i = 1, 5 do h:push(i) end
check(#h == 3 and h[1] == 3 and h[3] == 5, "history ring")

check(M.batteryEta({ { t = 0, p = 80 }, { t = 3600, p = 70 } }, false) and math.abs(M.batteryEta({ { t = 0, p = 80 }, { t = 3600, p = 70 } }, false) - 420) < 0.01, "eta discharging 10%/h from 70% = 7h")
check(math.abs(M.batteryEta({ { t = 0, p = 50 }, { t = 1800, p = 60 } }, true) - 120) < 0.01, "eta charging 20%/h to full = 2h")
check(M.batteryEta({ { t = 0, p = 50 }, { t = 60, p = 49 } }, false) == nil, "eta needs 5 minutes")
check(M.batteryEta({ { t = 0, p = 50 } }, false) == nil, "eta needs 2 samples")

local procs = { { pid = 1, name = "a", ticks = 100, rss = 10 }, { pid = 2, name = "b", ticks = 500, rss = 5 }, { pid = 3, name = "c", ticks = 50, rss = 99 } }
local top = M.topProcs(procs, { [1] = 90, [2] = 300, [3] = 50 }, 1000, 2)
check(#top == 2 and top[1].name == "b" and math.abs(top[1].cpu - 20) < 0.01 and top[2].name == "a", "topProcs by cpu")
local top2 = M.topProcs({ { pid = 1, name = "a", ticks = 1, rss = 10 }, { pid = 2, name = "b", ticks = 1, rss = 50 } }, nil, nil, 5)
check(top2[1].name == "b", "topProcs falls back to memory")

-- live reads on this machine (Linux): must not crash, and give sane values
local lfs_ok, lfs = pcall(require, "lfs")
if lfs_ok then
    local procs2 = M.readProcs(lfs)
    check(#procs2 > 0, "readProcs found processes")
    M.readThermal(lfs)
    M.readBattery(M.batteryDir(lfs))
end
check(M.parseMeminfo(M.slurp("/proc/meminfo")).total > 0, "live meminfo")
check(M.parseStat(M.slurp("/proc/stat")).all ~= nil, "live stat")
-- du
local du = M.parseDu("12\tbooks\n345678\t.kobotools/\n9\tnotes\nnot a line\n345678\t.adds\n")
check(#du == 4 and du[1].kb == 345678 and du[1].name == ".adds" and du[2].name == ".kobotools" and du[4].name == "notes", "parseDu: biggest first, then by name")
check(M.duCommand("/mnt/on'board"):find("'/mnt/on'\\''board'", 1, true) ~= nil, "du command quotes the path")
check(#M.parseDu("") == 0 and #M.parseDu(nil) == 0, "empty du")

-- ---- more parsers, with realistic Kobo / Linux samples and broken input ----
-- /proc/stat from a 2-core ARM kernel (10 fields), and junk
local kstat = "cpu  4705 356 584 3699 23 23 0 0 0 0\ncpu0 1393 280 284 1985 13 0 0 0 0 0\ncpu1 3312 76 300 1714 10 23 0 0 0 0\nintr 114930548 113199788 3 0\nctxt 1990473\nbtime 1062191376\nprocesses 2915\nprocs_running 1\nprocs_blocked 0\n"
local ks = M.parseStat(kstat)
check(ks.all and ks.all.total == 4705 + 356 + 584 + 3699 + 23 + 23 and #ks.cores == 2, "kobo /proc/stat")
check(M.parseStat("").all == nil and #M.parseStat(nil).cores == 0 and M.parseStat("cpu 1 2\n").all == nil, "stat junk")

local la = M.parseLoadavg("0.52 0.41 0.30 2/97 1234\n")
check(la and la[1] == 0.52 and la[3] == 0.30 and la.running == 2 and la.total == 97, "loadavg")
check(M.parseLoadavg("1 2 3") and M.parseLoadavg("1 2 3")[2] == 2 and M.parseLoadavg("1 2 3").total == nil, "loadavg without counts")
check(M.parseLoadavg("") == nil and M.parseLoadavg(nil) == nil and M.parseLoadavg("abc") == nil, "loadavg junk")

local up, idle = M.parseUptime("35124.56 61234.12\n")
check(up == 35124.56 and idle == 61234.12, "uptime")
check(M.parseUptime(nil) == nil and M.parseUptime("x") == nil and M.parseUptime("12") == 12, "uptime junk")

check(M.parseFreq("792000\n") == 792 and M.parseFreq("1200000") == 1200, "cpufreq kHz -> MHz")
check(M.parseFreq("") == nil and M.parseFreq(nil) == nil and M.parseFreq("0") == nil and M.parseFreq("<unknown>") == nil, "cpufreq junk")

check(M.parseIp("3: wlan0    inet 192.168.1.42/24 brd 192.168.1.255 scope global wlan0\\       valid_lft forever\n") == "192.168.1.42", "ip -o addr")
check(M.parseIp("wlan0 Link encap:Ethernet\n inet addr:10.0.0.7  Bcast:10.0.0.255\n") == "10.0.0.7", "busybox ifconfig")
check(M.parseIp("1: lo inet 127.0.0.1/8 scope host lo\n") == nil and M.parseIp("") == nil and M.parseIp(nil) == nil, "ip: no address")

-- Kobo battery folder (bd71827-style driver: µV, µA, tenths of a degree)
local kb = M.parseBattery({ capacity = "87\n", status = "Discharging\n", health = "Good\n", voltage_now = "4012000\n",
    current_now = "-123000\n", temp = "268\n", charge_full = "1400000\n", charge_full_design = "1500000\n" })
check(kb.pct == 87 and kb.status == "Discharging" and not kb.charging and kb.health == "Good", "battery basics")
check(math.abs(kb.volts - 4.012) < 1e-9 and kb.ma == -123 and math.abs(kb.watts - 0.493476) < 1e-6, "battery V, mA, W")
check(math.abs(kb.temp - 26.8) < 1e-9 and kb.wear == 93 and kb.cycles == nil, "battery temp and wear")
local kc = M.parseBattery({ capacity = "100", status = "Full", voltage_now = "4200", current_now = "15", temp = "31" })
check(kc.full and not kc.charging and kc.volts == 4.2 and kc.ma == 15 and kc.temp == 31, "battery in mV, mA, whole degrees")
local kn = M.parseBattery({ charge_now = "700", charge_full = "1400", capacity = "garbage" })
check(kn.pct == 50, "battery % from charge_now when capacity is unreadable")
check(M.parseBattery({ capacity = "140" }).pct == 100 and M.parseBattery({ capacity = "-3" }).pct == 0, "battery % clamped")
local ke = M.parseBattery({})
check(ke.pct == nil and ke.status == nil and ke.volts == nil and not ke.charging, "battery with no files")
check(M.parseBattery(nil).pct == nil and M.parseBattery({ status = "\n", cycle_count = "-1" }).status == nil, "battery junk")
check(M.readBattery(nil) == nil and M.readBattery("/nonexistent/battery").pct == nil, "readBattery of a missing folder")

local z = M.parseThermalZone("cpu-thermal\n", "45230\n")
check(z and z.name == "cpu-thermal" and math.abs(z.c - 45.23) < 1e-9, "thermal zone millidegrees")
check(M.parseThermalZone(nil, "38", "thermal_zone3").name == "thermal_zone3" and M.parseThermalZone(nil, "38").c == 38, "thermal whole degrees, fallback name")
check(M.parseThermalZone("x", "") == nil and M.parseThermalZone("x", nil) == nil and M.parseThermalZone("x", "-274000") == nil
    and M.parseThermalZone("x", "999999") == nil and M.parseThermalZone("x", "abc") == nil, "thermal junk")

-- pid stat: state, threads, start; kernel threads have rss 0
local pn, pt, pr, pst, pth, pstart = M.parsePidStat("812 (luajit) R 1 812 812 0 -1 4194560 52310 0 3 0 1890 310 0 0 20 0 4 0 1500 145678336 30500 4294967295 65536")
check(pn == "luajit" and pt == 2200 and pr == 30500 and pst == "R" and pth == 4 and pstart == 1500, "pid stat extra fields")
check(select(3, M.parsePidStat("2 (kthreadd) S 0 0 0 0 -1 2129984 0 0 0 0 0 0 0 0 20 0 1 0 2 0 0 18446744073709551615")) == 0, "kernel thread rss 0")
check(M.parsePidStat("") == nil and M.parsePidStat("12 (x) S 1") == nil and M.parsePidStat(42) == nil, "pid stat truncated")

check(M.parseCmdline("/usr/bin/luajit\0reader.lua\0-d\0/mnt/onboard\0") == "/usr/bin/luajit reader.lua -d /mnt/onboard", "cmdline NULs")
check(M.parseCmdline("") == nil and M.parseCmdline(nil) == nil and M.parseCmdline("\0\0") == nil, "cmdline empty (kernel thread)")
check(M.stateName("S") == "sleeping" and M.stateName("D") == "waiting for the disk" and M.stateName(nil) == "unknown" and M.stateName("?") == "?", "state names")

-- sort by memory
local pm = { { pid = 1, name = "a", ticks = 100, rss = 10 }, { pid = 2, name = "b", ticks = 500, rss = 5 }, { pid = 3, name = "c", ticks = 50, rss = 99 } }
local tm = M.topProcs(pm, { [1] = 90, [2] = 300, [3] = 50 }, 1000, 3, "mem")
check(tm[1].name == "c" and tm[2].name == "a" and tm[3].name == "b" and math.abs(tm[3].cpu - 20) < 0.01, "topProcs by memory")
local tc = M.topProcs({ { pid = 5, ticks = 10, rss = 1 }, { pid = 4, ticks = 10, rss = 1 } }, {}, 100, 5)
check(tc[1].pid == 4, "topProcs ties by pid")
check(M.topProcs({ { pid = 1, ticks = 5000, rss = 1 } }, { [1] = 0 }, 100, 1)[1].cpu == 100, "cpu share capped at 100%")
check(#M.topProcs({}, nil, nil, 5) == 0, "no processes")
local resort = M.sortProcs(tm, "cpu", 2)
check(#resort == 2 and resort[1].name == "b" and math.abs(resort[1].cpu - 20) < 0.01, "re-sort keeps the CPU shares")
check(M.sortProcs({ { pid = 1 }, { pid = 2, rss = 3 } }, "mem", 5)[1].pid == 2, "sort with missing fields")

-- drain rate (least squares): 1 % steps every 6 minutes = -10 %/h
local steps = {}
for i = 0, 10 do steps[#steps + 1] = { t = i * 360, p = 90 - i } end
check(math.abs(M.drainRate(steps) + 10) < 1e-6, "drain -10 %/h (got " .. tostring(M.drainRate(steps)) .. ")")
check(math.abs(M.batteryEta(steps, false) - 480) < 1e-6, "80% at 10 %/h = 8 h")
local flat = { { t = 0, p = 70 }, { t = 600, p = 70 }, { t = 1200, p = 70 } }
check(M.drainRate(flat) == 0 and M.batteryEta(flat, false) == nil, "no change yet: rate 0, no estimate")
check(M.drainRate(nil) == nil and M.drainRate({}) == nil and M.drainRate({ { t = 5, p = 1 }, { t = 5, p = 2 } }) == nil, "drain guards")
check(M.batteryEta({ { t = 0, p = 50 }, { t = 600, p = 52 } }, false) == nil, "rising while discharging: no estimate")

-- the segment to estimate from
local log = { { t = 0, p = 40, c = true }, { t = 600, p = 60, c = true }, { t = 700, p = 99 }, { t = 4000, p = 95 }, { t = 4060, p = 95 }, { t = 4600, p = 94 } }
local seg = M.batterySegment(log, 4600, 7200)
check(#seg == 3 and seg[1].t == 4000, "segment cut at the 30-minute gap: " .. #seg)
local log2 = { { t = 0, p = 50 }, { t = 60, p = 49 }, { t = 120, p = 80 }, { t = 180, p = 79 } }
check(#M.batterySegment(log2, 180, 7200) == 2, "segment cut where the level jumped up (charged while closed)")
local log3 = { { t = 0, p = 50 }, { t = 60, p = 49, c = true }, { t = 120, p = 50, c = true } }
check(#M.batterySegment(log3, 120, 7200) == 2, "segment cut at the charging change")
check(#M.batterySegment(steps, 3600, 1800) == 6, "segment window")
check(#M.batterySegment({}, 0, 10) == 0 and #M.batterySegment(nil) == 0 and #M.batterySegment({ "junk" }, 0, 10) == 0, "segment guards")

-- session series
local se = M.series(3, 10)
for t = 0, 49 do se:add(t % 10, t) end -- 5 buckets of 0..9 -> avg 4.5
local sv = se:values()
check(#sv == 3 and sv[1] == 4.5 and sv[3] == 4.5, "series keeps the last 3 buckets: " .. #sv)
local se2 = M.series(10, 10)
se2:add(10, 100); se2:add(20, 101); se2:add(0 / 0, 102); se2:add(nil, 103); se2:add(30, 110)
local sv2 = se2:values()
check(#sv2 == 2 and sv2[1] == 15 and sv2[2] == 30, "series averages and skips NaN/nil")
check(#M.series(5, 5):values() == 0, "empty series")
local mn, avg, mx = M.stats({ 3, 1, 2 })
check(mn == 1 and avg == 2 and mx == 3 and M.stats({}) == nil and M.stats(nil) == nil, "stats")

-- meminfo / netdev / df / wireless with empty and broken input
check(M.parseMeminfo("").total == 0 and M.parseMeminfo(nil).used == 0, "meminfo empty")
check(next(M.parseNetdev("")) == nil and next(M.parseNetdev("wlan0: 1 2 3\n")) == nil, "netdev short line")
check(#M.parseDf("") == 0 and #M.parseDf("Filesystem 1K-blocks\nnone x y z w /\n") == 0, "df junk")
check(M.parseWireless(nil) == nil and M.parseWireless(" eth0: 0000 50. -60. -256\n", "wlan0") == nil, "wireless other iface")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)

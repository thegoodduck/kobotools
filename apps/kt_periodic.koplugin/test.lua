-- Periodic Table: element data spot checks and table positions. Run from the repo root:
-- luajit apps/kt_periodic.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_periodic.koplugin/app.lua", { "EL", "NEL", "place" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
eq(E.NEL, 118, "118 elements")
local seen, cells = {}, {}
for z = 1, E.NEL do
    local e = E.EL[z]
    eq(e and e.sym ~= nil, true, "element " .. z .. " parsed")
    eq(seen[e.sym], nil, "symbol " .. e.sym .. " unique"); seen[e.sym] = true
    local key = e.row .. "," .. e.col
    eq(cells[key], nil, "cell " .. key .. " free for " .. e.sym); cells[key] = e.sym
    eq(e.col >= 1 and e.col <= 18, true, e.sym .. " column in range")
end
-- well-known facts: symbol, name, standard atomic weight / most stable mass number, period, group
local facts = {
    { 1, "H", "Hydrogen", "1.008", 1, 1 }, { 2, "He", "Helium", "4.0026", 1, 18 },
    { 6, "C", "Carbon", "12.011", 2, 14 }, { 8, "O", "Oxygen", "15.999", 2, 16 },
    { 11, "Na", "Sodium", "22.990", 3, 1 }, { 17, "Cl", "Chlorine", "35.45", 3, 17 },
    { 26, "Fe", "Iron", "55.845", 4, 8 }, { 29, "Cu", "Copper", "63.546", 4, 11 },
    { 47, "Ag", "Silver", "107.87", 5, 11 }, { 50, "Sn", "Tin", "118.71", 5, 14 },
    { 53, "I", "Iodine", "126.90", 5, 17 }, { 57, "La", "Lanthanum", "138.91", 6, 3 },
    { 72, "Hf", "Hafnium", "178.49", 6, 4 }, { 79, "Au", "Gold", "196.97", 6, 11 },
    { 80, "Hg", "Mercury", "200.59", 6, 12 }, { 82, "Pb", "Lead", "207.2", 6, 14 },
    { 86, "Rn", "Radon", "222", 6, 18 }, { 89, "Ac", "Actinium", "227", 7, 3 },
    { 92, "U", "Uranium", "238.03", 7, nil }, { 94, "Pu", "Plutonium", "244", 7, nil },
    { 104, "Rf", "Rutherfordium", "267", 7, 4 }, { 112, "Cn", "Copernicium", "285", 7, 12 },
    { 118, "Og", "Oganesson", "294", 7, 18 }, { 43, "Tc", "Technetium", "98", 5, 7 },
    { 61, "Pm", "Promethium", "145", 6, nil }, { 74, "W", "Tungsten", "183.84", 6, 6 },
}
for _, f in ipairs(facts) do
    local e = E.EL[f[1]]
    eq(e.sym, f[2], f[1] .. " symbol"); eq(e.name, f[3], f[2] .. " name"); eq(e.mass, f[4], f[2] .. " mass")
    eq(e.period, f[5], f[2] .. " period")
    if f[6] then eq(e.row <= 7 and e.col, f[6], f[2] .. " group") else eq(e.row >= 8, true, f[2] .. " in the f-block rows") end
end
-- f-block rows hold exactly Ce..Lu and Th..Lr, starting in column 4 (column 3 holds the "58-71" label)
for z = 58, 71 do eq(E.EL[z].row, 8, E.EL[z].sym .. " lanthanide row") end
for z = 90, 103 do eq(E.EL[z].row, 9, E.EL[z].sym .. " actinide row") end
eq(E.EL[58].col, 4, "Ce first in its row"); eq(E.EL[103].col, 17, "Lr last")
-- categories and a few configurations / discovery years
eq(E.EL[9].cat, "hl", "F halogen"); eq(E.EL[10].cat, "ng", "Ne noble gas"); eq(E.EL[14].cat, "mm", "Si metalloid")
eq(E.EL[3].cat, "al", "Li alkali"); eq(E.EL[20].cat, "ae", "Ca alkaline earth"); eq(E.EL[13].cat, "pm", "Al post-transition")
eq(E.EL[24].conf, "[Ar] 3d5 4s1", "Cr configuration (half-filled d)")
eq(E.EL[29].conf, "[Ar] 3d10 4s1", "Cu configuration")
eq(E.EL[46].conf, "[Kr] 4d10", "Pd configuration")
eq(E.EL[2].year, "1868", "He 1868 (solar spectrum)")
eq(E.EL[107].year, "1981", "Bh 1981 (GSI; 1976 was an unconfirmed claim)")
eq(E.EL[117].year, "2010", "Ts 2010")
-- masses increase with Z except the four known inversions (Ar/K, Co/Ni, Te/I, Th/Pa) and among
-- the man-made elements past uranium, where the listed value is a mass number
local inv = { [19] = true, [28] = true, [53] = true, [91] = true }
for z = 2, 92 do
    local a, b = tonumber(E.EL[z - 1].mass), tonumber(E.EL[z].mass)
    if not inv[z] then eq(b > a, true, "mass rises at " .. E.EL[z].sym) end
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)

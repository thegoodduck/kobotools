-- Mastermind rules: black/white peg scoring checked by hand-worked cases and against Knuth's
-- published partition sizes for first guesses over all 1296 codes.
-- Run: luajit apps/kt_mastermind.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_mastermind.koplugin/app.lua", { "NPEG", "NSYM", "MAXG", "score" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function c(s) local t = {} for i = 1, #s do t[i] = tonumber(s:sub(i, i)) end return t end
local function sc(a, b) local x, y = E.score(c(a), c(b)) return x .. "/" .. y end

check(E.NPEG == 4 and E.NSYM == 6 and E.MAXG == 10, "4 pegs, 6 colours, 10 guesses")
local CASES = {
    { "1234", "1234", "4/0" }, { "1234", "4321", "0/4" }, { "1234", "5656", "0/0" },
    { "1122", "1212", "2/2" }, { "1122", "2211", "0/4" }, { "1111", "1222", "1/0" },
    { "1222", "1111", "1/0" }, { "1123", "3111", "1/2" }, { "6543", "3456", "0/4" },
    { "1234", "1111", "1/0" }, { "1123", "1111", "2/0" }, { "2211", "1122", "0/4" },
    { "1126", "6211", "0/4" }, { "1126", "1261", "1/3" }, { "3333", "3313", "3/0" },
}
for _, t in ipairs(CASES) do
    check(sc(t[1], t[2]) == t[3], "secret " .. t[1] .. " guess " .. t[2] .. " = " .. t[3] .. " (got " .. sc(t[1], t[2]) .. ")")
end

-- all codes; scoring is symmetric and never gives more than 4 pegs or 3 black + 1 white
local codes = {}
for a = 1, 6 do for b = 1, 6 do for d = 1, 6 do for e = 1, 6 do codes[#codes + 1] = { a, b, d, e } end end end end
check(#codes == 1296, "1296 codes")
local sym, sane = true, true
for i = 1, #codes, 7 do
    for j = 1, #codes, 3 do
        local b1, w1 = E.score(codes[i], codes[j])
        local b2, w2 = E.score(codes[j], codes[i])
        if b1 ~= b2 or w1 ~= w2 then sym = false end
        if b1 + w1 > 4 or (b1 == 3 and w1 == 1) then sane = false end
    end
end
check(sym, "score(secret, guess) = score(guess, secret)")
check(sane, "never more than 4 pegs, never 3 black + 1 white")
-- Knuth (1977): the largest group of codes left after the first guess
local function worst(g)
    local part, m = {}, 0
    for _, s in ipairs(codes) do
        local b, w = E.score(s, c(g))
        local k = b * 10 + w
        part[k] = (part[k] or 0) + 1
        if part[k] > m then m = part[k] end
    end
    local classes = 0
    for _ in pairs(part) do classes = classes + 1 end
    return m, classes
end
for _, t in ipairs({ { "1122", 256 }, { "1123", 276 }, { "1234", 312 }, { "1112", 317 }, { "1111", 625 } }) do
    local m = worst(t[1])
    check(m == t[2], "first guess " .. t[1] .. ": largest group " .. m .. " (Knuth: " .. t[2] .. ")")
end
local _, cl = worst("1234")
check(cl == 14, "14 possible answers to 1234 (got " .. cl .. ")")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)

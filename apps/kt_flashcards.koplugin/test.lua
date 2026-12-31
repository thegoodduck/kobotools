-- Flashcards: deck data and the Leitner schedule. Run from the repo root: luajit apps/kt_flashcards.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_flashcards.koplugin/app.lua", { "DECKS", "NBOX", "freshProgress", "validProgress", "buildQueue" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
-- decks: no duplicate fronts, no empty sides
for _, d in ipairs(E.DECKS) do
    local seen = {}
    for i, c in ipairs(d.cards) do
        eq(#c == 2 and c[1] ~= "" and c[2] ~= "", true, d.key .. " card " .. i .. " has two sides")
        eq(seen[c[1]], nil, d.key .. ": " .. c[1] .. " once"); seen[c[1]] = true
    end
end
local byFront = {}
for _, d in ipairs(E.DECKS) do byFront[d.key] = {} for _, c in ipairs(d.cards) do byFront[d.key][c[1]] = c[2] end end
eq(byFront.capitals["Australia"], "Canberra", "Australia"); eq(byFront.capitals["Canada"], "Ottawa", "Canada")
eq(byFront.capitals["Switzerland"], "Bern", "Switzerland"); eq(byFront.capitals["Nigeria"], "Abuja", "Nigeria")
eq(byFront.capitals["Tanzania"], "Dodoma", "Tanzania"); eq(byFront.capitals["Turkey"], "Ankara", "Turkey")
eq(byFront.capitals["Morocco"], "Rabat", "Morocco"); eq(byFront.capitals["Brazil"], "Brasilia", "Brazil")
eq(byFront.french["fenêtre"], "window", "fenêtre"); eq(byFront.french["mercredi"], "Wednesday", "mercredi")
eq(byFront.russian["Среда"], "Wednesday", "Среда"); eq(byFront.russian["Четверг"], "Thursday", "Четверг")
eq(byFront.elements["W"], "Tungsten (74)", "W"); eq(byFront.elements["Sb"], "Antimony (51)", "Sb")
eq(byFront.elements["K"], "Potassium (19)", "K"); eq(byFront.elements["Hg"], "Mercury (80)", "Hg")

-- Leitner: a card in box b comes up every 2^(b-1) rounds; a fresh deck shows every card in round 0
local d = { cards = { { "a", "1" }, { "b", "2" }, { "c", "3" }, { "d", "4" }, { "e", "5" } } }
local p = E.freshProgress(d)
eq(E.validProgress(d, p), true, "fresh progress valid")
eq(#E.buildQueue(d, p), 5, "all cards in the first round")
p.box = { 1, 2, 3, 4, 5 }
local seenIn = { 0, 0, 0, 0, 0 }
for r = 0, 63 do
    p.round = r
    local q = E.buildQueue(d, p)
    eq(p.round, r, "round " .. r .. " has a card due (box 1 always is)")
    for _, i in ipairs(q) do seenIn[i] = seenIn[i] + 1 end
end
eq(seenIn[1], 64, "box 1 every round"); eq(seenIn[2], 32, "box 2 every 2nd"); eq(seenIn[3], 16, "box 3 every 4th")
eq(seenIn[4], 8, "box 4 every 8th"); eq(seenIn[5], 4, "box 5 every 16th")
-- a mastered deck skips ahead to the next review round instead of showing nothing
p.box = { 5, 5, 5, 5, 5 }; p.round = 1
local q = E.buildQueue(d, p)
eq(#q, 5, "mastered deck: all cards at the next 16th round"); eq(p.round, 16, "skipped to round 16")
-- saved progress from a deck of another size is rejected (reset), damaged boxes too
eq(E.validProgress(d, { round = 0, box = { 1, 1, 1 } }), false, "wrong card count")
eq(E.validProgress(d, { round = 0, box = { 1, 1, 9, 1, 1 } }), false, "box out of range")
eq(E.validProgress(d, { box = { 1, 1, 1, 1, 1 } }), false, "no round")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)

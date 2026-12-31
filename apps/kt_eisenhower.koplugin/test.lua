-- Priority Matrix: UTF-8 safe clipping. Run from the repo root: luajit apps/kt_eisenhower.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_eisenhower.koplugin/app.lua", { "clip" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function validUtf8(s)
    local i = 1
    while i <= #s do
        local c = s:byte(i)
        local len = c < 0x80 and 1 or (c >= 0xC2 and c < 0xE0) and 2 or (c >= 0xE0 and c < 0xF0) and 3 or (c >= 0xF0 and c < 0xF5) and 4 or nil
        if not len then return false end
        for k = 1, len - 1 do local b = s:byte(i + k); if not b or b < 0x80 or b > 0xBF then return false end end
        i = i + len
    end
    return true
end
eq(E.clip("Buy milk", 25), "Buy milk", "short stays")
eq(E.clip("abcdefghijklmnopqrstuvwxyz", 25), "abcdefghijklmnopqrstuvwxy…", "cut with ellipsis")
eq(E.clip("abcdefghijklmnopqrstuvwxy", 25), "abcdefghijklmnopqrstuvwxy", "exactly 25 not cut")
local fr = "Réviser l'économie générale avant jeudi"
eq(validUtf8(fr:sub(1, 26)), false, "the old byte cut broke this French task")
eq(validUtf8(E.clip(fr, 25)), true, "clip keeps whole letters")
eq(E.clip(fr, 25), "Réviser l'économie généra…", "French")
local ru = "Позвонить маме насчёт поездки на дачу"
eq(validUtf8(E.clip(ru, 25)), true, "Cyrillic")
eq(E.clip(ru, 9), "Позвонить…", "Cyrillic count by letters")
eq(E.clip("", 25), "", "empty")
eq(E.clip(nil, 25), "", "nil")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)

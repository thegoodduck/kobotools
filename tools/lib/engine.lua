-- Load the rules part of an app (between "-- ENGINE START" and "-- ENGINE END" in its app.lua)
-- into plain LuaJIT for tests, and return the named locals from it.
--   local E = dofile("tools/lib/engine.lua")("apps/kt_sudoku.koplugin/app.lua", { "generate", "countSolutions" })
return function(path, names)
    local src = assert(io.open(path)):read("*a")
    local a = src:find("-- ENGINE START", 1, true)
    local b = src:find("-- ENGINE END", a or 1, true)
    assert(a and b, "no ENGINE START / END markers in " .. path)
    local ret = {}
    for _, n in ipairs(names) do ret[#ret + 1] = n .. " = " .. n end
    -- helpers some apps define above the engine section
    local pre = "local unpack52 = table.unpack or unpack\n"
    local chunk = pre .. src:sub(a, b - 1) .. "\nreturn { " .. table.concat(ret, ", ") .. " }\n"
    return assert(loadstring(chunk, "=" .. path .. " (engine)"))()
end

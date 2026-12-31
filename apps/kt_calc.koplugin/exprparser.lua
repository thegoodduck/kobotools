-- Safe arithmetic expression evaluator (recursive descent). No load()/loadstring on input.
-- Supports + - * / ^ %(postfix percent) parentheses, implicit multiplication,
-- functions sin cos tan asin acos atan ln log sqrt abs exp, constants pi e, and "ans".
-- Display symbols x \u{d7}, \u{f7}, \u{2212}, \u{221a}, \u{3c0} are accepted as well.
local P = {}

local FUNCS = { sin = true, cos = true, tan = true, asin = true, acos = true, atan = true,
    ln = true, log = true, sqrt = true, abs = true, exp = true }

local function normalize(s)
    s = s:gsub("\u{d7}", "*"):gsub("\u{f7}", "/"):gsub("\u{2212}", "-")
    s = s:gsub("\u{221a}", "sqrt"):gsub("\u{3c0}", "pi")
    return s:lower()
end

local function tokenize(s)
    local toks, i, n = {}, 1, #s
    while i <= n do
        local c = s:sub(i, i)
        if c:match("%s") then
            i = i + 1
        elseif c:match("[%d%.]") then
            local num = s:match("^%d*%.?%d*", i)
            local j = i + #num
            local ex = s:match("^[eE][%+%-]?%d+", j)
            -- only treat e as exponent if directly followed by digits (e.g. 1e5), not constant e
            if ex then num = num .. ex; j = j + #ex end
            local v = tonumber(num)
            if not v or s:sub(j, j) == "." then return nil, "Bad number" end
            table.insert(toks, { t = "num", v = v })
            i = j
        elseif c:match("%a") then
            local w = s:match("^%a+", i)
            i = i + #w
            -- keys typed side by side run together ("πe", "π√(", "esin("): split the word into
            -- known names, longest first
            local k = 1
            while k <= #w do
                local hit
                for len = math.min(4, #w - k + 1), 1, -1 do
                    local part = w:sub(k, k + len - 1)
                    if part == "pi" or part == "e" or part == "ans" or FUNCS[part] then hit = part break end
                end
                if not hit then return nil, "Unknown: " .. w end
                table.insert(toks, { t = "id", v = hit })
                k = k + #hit
            end
        elseif c:match("[%+%-%*/%^%%%(%)]") then
            table.insert(toks, { t = c })
            i = i + 1
        else
            return nil, "Bad character"
        end
    end
    return toks
end

-- opts: { deg = bool, ans = number }
function P.eval(str, opts)
    opts = opts or {}
    local s = normalize(str or "")
    -- auto-close open parentheses
    local open = 0
    for ch in s:gmatch("[%(%)]") do open = open + (ch == "(" and 1 or -1) end
    if open > 0 then s = s .. string.rep(")", open) end
    local toks, err = tokenize(s)
    if not toks then return nil, err end
    if #toks == 0 then return nil, "Empty" end
    local pos = 1
    local function peek() return toks[pos] end
    local function nxt() pos = pos + 1; return toks[pos - 1] end
    local expr

    local function fail(m) error({ msg = m }, 0) end

    local function apply(f, x)
        local d = opts.deg
        if f == "sin" or f == "cos" or f == "tan" then
            local r = d and math.rad(x) or x
            local v = math[f](r)
            if f == "tan" then
                local c = math.cos(r)
                if math.abs(c) < 1e-14 then fail("Undefined") end
            end
            if math.abs(v) < 1e-14 then v = 0 end
            return v
        elseif f == "asin" or f == "acos" then
            if x < -1 or x > 1 then fail("Domain error") end
            local v = math[f](x)
            return d and math.deg(v) or v
        elseif f == "atan" then
            local v = math.atan(x)
            return d and math.deg(v) or v
        elseif f == "ln" then
            if x <= 0 then fail("Domain error") end
            return math.log(x)
        elseif f == "log" then
            if x <= 0 then fail("Domain error") end
            local v = math.log10(x)
            local r = math.floor(v + 0.5)
            if math.abs(v - r) < 1e-12 then v = r end
            return v
        elseif f == "sqrt" then
            if x < 0 then fail("Domain error") end
            return math.sqrt(x)
        elseif f == "abs" then return math.abs(x)
        elseif f == "exp" then return math.exp(x)
        end
        fail("Unknown function")
    end

    local function starts_operand(t)
        return t and (t.t == "num" or t.t == "id" or t.t == "(")
    end

    local function primary()
        local t = nxt()
        if not t then fail("Incomplete") end
        if t.t == "num" then return t.v end
        if t.t == "(" then
            local v = expr()
            if not peek() or peek().t ~= ")" then fail("Missing )") end
            nxt()
            return v
        end
        if t.t == "id" then
            if t.v == "pi" then return math.pi end
            if t.v == "e" then return math.exp(1) end
            if t.v == "ans" then return opts.ans or 0 end
            -- function: needs argument
            local nt = peek()
            if not nt or not starts_operand(nt) and nt.t ~= "-" and nt.t ~= "+" then fail("Incomplete") end
            local arg
            if nt.t == "(" then
                nxt()
                arg = expr()
                if not peek() or peek().t ~= ")" then fail("Missing )") end
                nxt()
            else
                arg = P._unary and P._unary() or fail("Incomplete")
            end
            return apply(t.v, arg)
        end
        fail("Unexpected " .. tostring(t.t))
    end

    local unary
    local function postfix()
        local v = primary()
        while peek() and peek().t == "%" do nxt(); v = v / 100 end
        return v
    end
    local function power()
        local base = postfix()
        if peek() and peek().t == "^" then
            nxt()
            local ex = unary() -- right associative, allows 2^-3
            local r = base ^ ex
            if r ~= r then fail("Domain error") end
            if r == math.huge or r == -math.huge then fail("Overflow") end
            return r
        end
        return base
    end
    unary = function()
        local t = peek()
        if t and t.t == "-" then nxt(); return -unary() end
        if t and t.t == "+" then nxt(); return unary() end
        return power()
    end
    P._unary = unary
    local function term()
        local v = unary()
        while true do
            local t = peek()
            if t and (t.t == "*" or t.t == "/") then
                nxt()
                local r = unary()
                if t.t == "*" then v = v * r
                else
                    if r == 0 then fail("Divide by zero") end
                    v = v / r
                end
            elseif starts_operand(t) then -- implicit multiplication: 2pi, 3(4+1)
                v = v * unary()
            else
                break
            end
        end
        return v
    end
    expr = function()
        local v = term()
        while true do
            local t = peek()
            if t and (t.t == "+" or t.t == "-") then
                nxt()
                local r = term()
                v = (t.t == "+") and (v + r) or (v - r)
            else
                break
            end
        end
        return v
    end

    local ok, res = pcall(function()
        local v = expr()
        if pos <= #toks then fail("Unexpected " .. tostring(toks[pos].t)) end
        return v
    end)
    if not ok then
        if type(res) == "table" then return nil, res.msg end
        return nil, "Error"
    end
    if res ~= res or res == math.huge or res == -math.huge then return nil, "Overflow" end
    return res
end

-- Format a number for display (12 significant digits, no trailing zeros).
function P.format(v)
    if v == math.floor(v) and math.abs(v) < 1e15 then
        return string.format("%d", v)
    end
    local s = string.format("%.12g", v)
    if s:find("e") then
        local m, e = s:match("^(.-)e([%+%-]%d+)$")
        e = tonumber(e)
        s = m .. "e" .. e
    end
    return s
end

return P

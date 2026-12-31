-- Minimal KOReader stand-ins so ktyt_player.lua loads under plain LuaJIT (sctest only).
-- Returns { now = wall clock in s, sleep = fn(s), json = rapidjson stand-in }.
local ffi = require("ffi")
local bit = require("bit")
local C = ffi.C
pcall(ffi.cdef, [[
typedef long time_t; typedef long suseconds_t;
struct timeval { time_t tv_sec; suseconds_t tv_usec; };
int gettimeofday(struct timeval *tv, void *tz);
int pipe(int fds[2]); int fork(void); int dup2(int, int); int close(int); int setpgid(int, int);
int execvp(const char *, char *const argv[]); void _exit(int);
long read(int, void *, unsigned long); long write(int, const void *, unsigned long);
int fcntl(int, int, ...); int waitpid(int, int *, int); int kill(int, int); int poll(void *, unsigned long, int);
int setpriority(int, int, int); struct sched_param { int sched_priority; }; int sched_setscheduler(int, int, const struct sched_param *);
static const int F_GETFL = 3; static const int F_SETFL = 4; static const int O_NONBLOCK = 04000; static const int WNOHANG = 1;
]])
local tv = ffi.new("struct timeval")
local M = {}
function M.now() C.gettimeofday(tv, nil); return tonumber(tv.tv_sec) + tonumber(tv.tv_usec) / 1e6 end
function M.sleep(s) if s > 0 then C.poll(nil, 0, math.floor(s * 1000 + 0.5)) end end

local json = { null = setmetatable({}, { __tostring = function() return "null" end }) }
local OBJ = setmetatable({}, { __mode = "k" })
function json.object(t) OBJ[t] = true; return t end
local esc = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function enc(v)
    local t = type(v)
    if t == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return esc[c] or string.format("\\u%04x", c:byte()) end) .. '"' end
    if t == "number" then return (v == math.floor(v) and math.abs(v) < 2^53) and string.format("%d", v) or string.format("%.17g", v) end
    if t == "boolean" then return tostring(v) end
    if v == nil or v == json.null then return "null" end
    if #v > 0 or (next(v) == nil and not OBJ[v]) then
        local o = {}
        for i = 1, #v do o[i] = enc(v[i]) end
        return "[" .. table.concat(o, ",") .. "]"
    end
    local o = {}
    for k, x in pairs(v) do o[#o + 1] = enc(tostring(k)) .. ":" .. enc(x) end
    return "{" .. table.concat(o, ",") .. "}"
end
json.encode = enc
function json.decode(s)
    local pos = 1
    local val
    local function ws() pos = s:find("[^ \t\r\n]", pos) or #s + 1 end
    local function str()
        local out, i = {}, pos + 1
        while true do
            local j = s:find('["\\]', i)
            if not j then error("bad string") end
            out[#out + 1] = s:sub(i, j - 1)
            if s:sub(j, j) == '"' then pos = j + 1; return table.concat(out) end
            local c = s:sub(j + 1, j + 1)
            if c == "u" then
                local cp = tonumber(s:sub(j + 2, j + 5), 16)
                out[#out + 1] = cp < 128 and string.char(cp) or "?"
                i = j + 6
            else
                out[#out + 1] = ({ b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" })[c] or c
                i = j + 2
            end
        end
    end
    function val()
        ws()
        local c = s:sub(pos, pos)
        if c == "{" then
            local o = {}
            pos = pos + 1; ws()
            if s:sub(pos, pos) == "}" then pos = pos + 1; return o end
            while true do
                ws(); local k = str(); ws(); pos = pos + 1
                o[k] = val(); ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == "}" then return o end
            end
        elseif c == "[" then
            local a = {}
            pos = pos + 1; ws()
            if s:sub(pos, pos) == "]" then pos = pos + 1; return a end
            while true do
                a[#a + 1] = val(); ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == "]" then return a end
            end
        elseif c == '"' then return str()
        elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return json.null
        else
            local num = s:match("^-?[%d.eE+-]+", pos)
            pos = pos + #num
            return tonumber(num)
        end
    end
    return val()
end
M.json = json

-- like KOReader's ffiutil.runInSubProcess(fn, "bidi"): fn(pid, child_write_fd, child_read_fd) in the child
local function child_exec(fn)
    local up, down = ffi.new("int[2]"), ffi.new("int[2]")
    C.pipe(up); C.pipe(down)
    local pid = C.fork()
    if pid == 0 then
        C.setpgid(0, 0)
        C.close(up[0]); C.close(down[1])
        pcall(fn, 0, up[1], down[0])
        C._exit(127)
    end
    C.close(up[1]); C.close(down[0])
    return pid, up[0], down[1]
end
M.clock = M.now -- replaceable (flow_test runs on a virtual clock)
package.loaded["ui/uimanager"] = { scheduleIn = function() end, unschedule = function() end }
package.loaded["ffi/util"] = { getTimestamp = function() return M.clock() end, usleep = function(us) M.sleep(us / 1e6) end, runInSubProcess = child_exec }
package.loaded["libs/libkoreader-lfs"] = { attributes = function() return "file" end, symlinkattributes = function() return nil end,
    dir = function() return function() return nil end end }
local quiet = function() end
package.loaded["logger"] = { info = quiet, dbg = quiet,
    warn = function(...) io.stderr:write("WARN ", table.concat({ ... }, " "), "\n") end,
    err = function(...) io.stderr:write("ERR ", table.concat({ ... }, " "), "\n") end }
package.loaded["rapidjson"] = json
package.loaded["ffi/posix_h"] = true
local _ = bit
return M

-- ktyt_cache: download-ahead for the Native engine (ktvdec), and the PC bridge's transcoded streams.
--
-- Download-ahead. A small worker process (this same file, run by KOReader's luajit:
-- `luajit ktyt_cache.lua worker JOB`) downloads the stream (and its sound) into
-- /mnt/onboard/.kobotools/youtube/cache/ in Range chunks (YouTube throttles a single long request to about
-- playback speed; chunks of a few MB come at the link's full speed) and serves what it has to ktvdec over
-- http://127.0.0.1:PORT/<token>/v (and /a). So ktvdec starts as soon as the first bytes are in (the server
-- holds a request for bytes that aren't there yet instead of failing it), plays from the disk afterwards
-- (no network stalls once the window ahead is filled), and a finished download is played straight from the
-- file next time (instant start, instant seeking, no network at all).
--   * The file grows from its start only, never with holes (the Kobo's storage is FAT: a write far past the
--     end makes it write zeros up to there). A seek beyond what's downloaded is relayed straight from YouTube
--     to the player (not saved), while the download from the front keeps going towards it.
--   * The download stays at most `ahead` seconds in front of the player (default 180 s; 0 = the whole video),
--     then waits: the Wi-Fi radio works in bursts, the CPU isn't busy with TLS for minutes for nothing.
--   * Resume: a .part file restarts from its size (Range), while the stream address is still valid.
--   * Size cap with least-recently-played eviction (default 2 GB); a finished file is touched when played.
--   * The worker ends 20 s after its last player connection closed (the .part stays for next time).
-- Why not hand ktvdec the growing file itself: FFmpeg's file reader takes the current end of the file as the
-- end of the video (its `follow` option needs a ktvdec change, and then never sees a real end), so a file is
-- given to ktvdec only once complete; until then it gets the local server.
--
-- PC bridge (cc-bridge.py /api/yt/*): the PC's yt-dlp + ffmpeg turn the video into exactly the player's
-- size, H.264 Baseline, 10 fps, AAC: about 2.7x less CPU on the Kobo than YouTube's 480p H.264 (qemu figures,
-- see the report); ktvdec plays the bridge's URLs while the PC is still writing them.
--
-- KOReader side: C.forNative(N, o) (the hook in ktyt_player.lua's S:natStart) returns a copy of the stream
-- description N with u / a replaced, or nil to play YouTube's own addresses as before.
-- C.startBridge / C.stopBridge / C.bridgeCaptions: the PC bridge's session (start, replace on a seek, stop,
-- captions as cues) for a player that talks to the bridge itself.
-- Settings (the player's LuaSettings): yt_pc_transcode (bool), yt_cache ("off" | "ahead"; default "off"),
-- yt_cache_mb (2048), yt_cache_ahead_s (180).

local C = {}

C.CHUNK = 4 * 1024 * 1024       -- bytes per Range request
C.JUMP = 3 * 1024 * 1024        -- a request this far past the downloaded end is relayed, not waited for
C.LINGER = 20                   -- seconds the worker stays up with no player connected
C.DEBUG = os.getenv("KTYT_DEBUG") ~= nil
C.WAIT_MAX = 25                 -- seconds a player request may wait for bytes (ktvdec gives up at 20)

---------------------------------------------------------------------------------------------------
-- pure helpers (tests: ktyt_cache_test.lua)
---------------------------------------------------------------------------------------------------
function C.urlArg(u, k)
    local v = (u or ""):match("[?&]" .. k .. "=([^&#]*)")
    return v
end

-- what a googlevideo address says about itself: content length, duration (s), itag
function C.urlInfo(u)
    return tonumber(C.urlArg(u, "clen")), tonumber(C.urlArg(u, "dur")), tonumber(C.urlArg(u, "itag"))
end

function C.key(id, itag)
    local k = tostring(id or ""):gsub("[^%w_-]", "")
    return k .. "_" .. (tostring(itag or "x"):gsub("[^%w]", ""))
end

-- "http(s)://host[:port]/path" -> scheme, host, port, path
function C.parseUrl(u)
    local scheme, rest = (u or ""):match("^(https?)://(.+)$")
    if not scheme then return nil end
    local hostport, path = rest:match("^([^/?#]+)(.*)$")
    if not hostport then return nil end
    if path == "" then path = "/" end
    if path:sub(1, 1) ~= "/" then path = "/" .. path end
    path = path:gsub("#.*$", "")
    local host, port = hostport:match("^(.-):(%d+)$")
    host = host or hostport
    if host:match("[%s@]") then return nil end
    return scheme, host, tonumber(port) or (scheme == "https" and 443 or 80), path
end

-- a response or request head "....\r\n\r\n" -> first line, headers (lower-case names)
function C.parseHead(s)
    local first, rest = s:match("^([^\r\n]*)\r?\n(.*)$")
    if not first then return nil end
    local h = {}
    for line in rest:gmatch("([^\r\n]*)\r?\n") do
        local k, v = line:match("^([^:]+):%s*(.-)%s*$")
        if k then h[k:lower()] = v end
    end
    return first, h
end

function C.status(first) return tonumber((first or ""):match("^HTTP/%d%.%d (%d%d%d)")) end

-- "bytes 100-199/1000" -> 100, 199, 1000 (total nil for "*")
function C.contentRange(v)
    local s, e, t = (v or ""):match("bytes%s+(%d+)%-(%d+)/(%S+)")
    if not s then return nil end
    return tonumber(s), tonumber(e), tonumber(t)
end

-- a player's request: "GET /tok/v HTTP/1.1" + Range -> path, first byte, last byte (or nil)
function C.parseRequest(s)
    local first, h = C.parseHead(s)
    if not first then return nil end
    local method, path = first:match("^(%u+) (%S+) HTTP/%d%.%d$")
    if not method then return nil end
    local rs, re = (h.range or ""):match("^bytes=(%d*)%-(%d*)$")
    return method, path, tonumber(rs), tonumber(re), h
end

-- the next chunk the front download fetches: from `have` (all bytes below it are in), at most `chunk`
-- bytes, not past `limit` (the window ahead of the player) nor `total`. nil: nothing to do now.
function C.nextChunk(have, total, limit, chunk)
    if total and have >= total then return nil end
    local e = have + chunk
    if limit and limit < e then e = limit end
    if total and total < e then e = total end
    if e <= have then return nil end
    return have, e - 1
end

-- the window ahead: the player at byte `pos` of `total` bytes lasting `dur` s, `ahead` s in front
-- (0 = everything). Returns the byte not to download past (nil: no limit).
function C.aheadLimit(pos, total, dur, ahead, chunk)
    if not ahead or ahead <= 0 or not total or not dur or dur <= 0 then return nil end
    local bps = total / dur
    return math.floor(pos + math.max(ahead * bps, 2 * (chunk or C.CHUNK)))
end

-- will a request at byte `off` be served from the file (or wait for it), or relayed from YouTube?
function C.relay(off, have, total, jump)
    if total and off >= total then return false end
    return off > have + (jump or C.JUMP)
end

-- seconds of the stream that are on disk in front of position t (contiguous from 0)
function C.bufferedAhead(have, total, dur, t)
    if not total or total <= 0 or not dur or dur <= 0 then return 0 end
    if have >= total then return math.huge end
    return math.max(0, have / total * dur - (t or 0))
end

-- start rule. Playing through the local server never needs a buffer first (its requests wait for bytes);
-- the rule is for "ready to play offline" badges and for choosing the file over the server: true once the
-- file is complete, or once `need` s are in front of t and the download runs at least 1.3x faster than
-- playback (so it never runs dry).
function C.ready(st, t, need)
    if not st or not st.total then return false end
    if st.have >= st.total then return true end
    local ahead = C.bufferedAhead(st.have, st.total, st.dur, t)
    local bps = st.total / math.max(1, st.dur or 1)
    return ahead >= (need or 8) and (st.rate or 0) >= 1.3 * bps
end

-- least recently played first: entries {name, size, used(time), busy}; frees room until total + need <= cap.
-- Returns the names to delete.
function C.evictList(entries, cap, need)
    local total = 0
    for _, e in ipairs(entries) do total = total + (e.size or 0) end
    local order = {}
    for _, e in ipairs(entries) do if not e.busy then order[#order + 1] = e end end
    table.sort(order, function(a, b) if a.used ~= b.used then return a.used < b.used end return a.name < b.name end)
    local out = {}
    for _, e in ipairs(order) do
        if total + (need or 0) <= cap then break end
        out[#out + 1] = e.name
        total = total - (e.size or 0)
    end
    return out
end

-- a Lua table as a loadable chunk (numbers, strings, booleans, nested tables)
local function ser(v)
    local t = type(v)
    if t == "table" then
        local parts = {}
        for k, x in pairs(v) do parts[#parts + 1] = "[" .. ser(k) .. "]=" .. ser(x) end
        return "{" .. table.concat(parts, ",") .. "}"
    elseif t == "string" then return string.format("%q", v)
    elseif t == "number" then return string.format("%.17g", v)
    else return tostring(v) end
end
C.ser = ser
function C.writeTable(path, t)
    local tmp = path .. ".tmp"
    local f = io.open(tmp, "wb")
    if not f then return false end
    f:write("return ", ser(t), "\n")
    f:close()
    return os.rename(tmp, path)
end
function C.readTable(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    local fn = loadstring(s)
    if not fn then return nil end
    setfenv(fn, {})
    local ok, t = pcall(fn)
    return ok and type(t) == "table" and t or nil
end

---------------------------------------------------------------------------------------------------
-- sockets and TLS through LuaJIT's FFI (no LuaSocket / LuaSec needed: the worker runs in a bare luajit)
---------------------------------------------------------------------------------------------------
local ffi_ok, ffi = pcall(require, "ffi")
local Net = {}
C.Net = Net
if ffi_ok then
    pcall(ffi.cdef, [[
typedef unsigned int kc_socklen_t;
struct kc_pollfd { int fd; short events; short revents; };
struct kc_sockaddr_in { uint16_t family; uint16_t port; uint32_t addr; uint8_t zero[8]; };
struct kc_addrinfo { int flags; int family; int socktype; int protocol; kc_socklen_t addrlen;
                     struct kc_sockaddr_in *addr; char *canonname; struct kc_addrinfo *next; };
int socket(int, int, int);
int connect(int, const void *, kc_socklen_t);
int bind(int, const void *, kc_socklen_t);
int listen(int, int);
int accept(int, void *, kc_socklen_t *);
int close(int);
long recv(int, void *, size_t, int);
long send(int, const void *, size_t, int);
int setsockopt(int, int, int, const void *, kc_socklen_t);
int getsockopt(int, int, int, void *, kc_socklen_t *);
int getsockname(int, void *, kc_socklen_t *);
int fcntl(int, int, ...);
int poll(struct kc_pollfd *, unsigned long, int);
int getaddrinfo(const char *, const char *, const struct kc_addrinfo *, struct kc_addrinfo **);
void freeaddrinfo(struct kc_addrinfo *);
int getpid(void);
int kill(int, int);
uint16_t htons(uint16_t);
uint16_t ntohs(uint16_t);
]])
end
local AF_INET, SOCK_STREAM, SOL_SOCKET, SO_REUSEADDR, SO_ERROR = 2, 1, 1, 2, 4
local F_GETFL, F_SETFL, O_NONBLOCK = 3, 4, 2048
local EAGAIN, EINPROGRESS, EINTR = 11, 115, 4
local POLLIN, POLLOUT = 1, 4
local MSG_NOSIGNAL = 0x4000
C.POLLIN, C.POLLOUT = POLLIN, POLLOUT

local function nonblock(fd)
    local fl = ffi.C.fcntl(fd, F_GETFL, 0)
    ffi.C.fcntl(fd, F_SETFL, ffi.new("int", bit.bor(fl, O_NONBLOCK)))
end

function Net.listen(port)
    local fd = ffi.C.socket(AF_INET, SOCK_STREAM, 0)
    if fd < 0 then return nil, "socket" end
    ffi.C.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, ffi.new("int[1]", 1), 4)
    local sa = ffi.new("struct kc_sockaddr_in")
    sa.family, sa.port, sa.addr = AF_INET, ffi.C.htons(port or 0), 0x0100007f -- 127.0.0.1 (network order)
    if ffi.C.bind(fd, sa, ffi.sizeof(sa)) ~= 0 or ffi.C.listen(fd, 8) ~= 0 then
        ffi.C.close(fd)
        return nil, "bind"
    end
    local len = ffi.new("kc_socklen_t[1]", ffi.sizeof(sa))
    ffi.C.getsockname(fd, sa, len)
    nonblock(fd)
    return fd, ffi.C.ntohs(sa.port)
end

function Net.accept(lfd)
    local fd = ffi.C.accept(lfd, nil, nil)
    if fd < 0 then return nil end
    nonblock(fd)
    return fd
end

-- non-blocking connect; returns fd (connection in progress: wait for POLLOUT, then Net.connected)
function Net.connect(host, port)
    local hints = ffi.new("struct kc_addrinfo")
    hints.family, hints.socktype = AF_INET, SOCK_STREAM
    local res = ffi.new("struct kc_addrinfo *[1]")
    if ffi.C.getaddrinfo(host, tostring(port), hints, res) ~= 0 or res[0] == nil then return nil, "dns: " .. host end
    local sa = ffi.new("struct kc_sockaddr_in")
    ffi.copy(sa, res[0].addr, ffi.sizeof(sa))
    ffi.C.freeaddrinfo(res[0])
    sa.port = ffi.C.htons(port)
    local fd = ffi.C.socket(AF_INET, SOCK_STREAM, 0)
    if fd < 0 then return nil, "socket" end
    nonblock(fd)
    if ffi.C.connect(fd, sa, ffi.sizeof(sa)) ~= 0 and ffi.errno() ~= EINPROGRESS then
        ffi.C.close(fd)
        return nil, "connect"
    end
    return fd
end

function Net.connected(fd)
    local e, len = ffi.new("int[1]"), ffi.new("kc_socklen_t[1]", 4)
    ffi.C.getsockopt(fd, SOL_SOCKET, SO_ERROR, e, len)
    return e[0] == 0
end

local rbuf
-- returns data, "again" (nothing now), or nil (closed / error)
function Net.recv(fd, n)
    rbuf = rbuf or ffi.new("uint8_t[?]", 65536)
    local r = ffi.C.recv(fd, rbuf, math.min(n or 65536, 65536), 0)
    if r > 0 then return ffi.string(rbuf, r) end
    if r < 0 then
        local e = ffi.errno()
        if e == EAGAIN or e == EINTR then return "again" end
    end
    return nil
end
-- bytes sent (0 if it would block), or nil on error
function Net.send(fd, s, i)
    i = i or 1
    local r = ffi.C.send(fd, ffi.cast("const char *", s) + (i - 1), #s - i + 1, MSG_NOSIGNAL)
    if r >= 0 then return tonumber(r) end
    local e = ffi.errno()
    if e == EAGAIN or e == EINTR then return 0 end
    return nil
end
function Net.close(fd) if fd then ffi.C.close(fd) end end

-- poll: list of {fd, events} -> revents per entry (array), ms timeout
local pfds, npfds = nil, 0
function Net.poll(list, ms)
    if #list > npfds then npfds = #list + 8; pfds = ffi.new("struct kc_pollfd[?]", npfds) end
    for i, e in ipairs(list) do pfds[i - 1].fd, pfds[i - 1].events, pfds[i - 1].revents = e[1], e[2], 0 end
    ffi.C.poll(pfds, #list, ms)
    local out = {}
    for i = 1, #list do out[i] = pfds[i - 1].revents end
    return out
end

-- OpenSSL (KOReader ships libssl / libcrypto in libs/; the PC has its own). KTYT_LIBSSL / KTYT_LIBCRYPTO
-- name other files.
local SSL
local function loadSSL()
    if SSL ~= nil then return SSL end
    SSL = false
    pcall(ffi.cdef, [[
typedef struct ssl_ctx_st SSL_CTX; typedef struct ssl_st SSL; typedef struct ssl_method_st SSL_METHOD;
const SSL_METHOD *TLS_client_method(void);
SSL_CTX *SSL_CTX_new(const SSL_METHOD *);
int SSL_CTX_load_verify_locations(SSL_CTX *, const char *, const char *);
int SSL_CTX_set_default_verify_paths(SSL_CTX *);
void SSL_CTX_set_verify(SSL_CTX *, int, void *);
SSL *SSL_new(SSL_CTX *);
int SSL_set_fd(SSL *, int);
long SSL_ctrl(SSL *, int, long, void *);
int SSL_set1_host(SSL *, const char *);
int SSL_connect(SSL *);
int SSL_read(SSL *, void *, int);
int SSL_write(SSL *, const void *, int);
int SSL_get_error(const SSL *, int);
void SSL_free(SSL *);
]])
    local function try(names, global)
        for _, n in ipairs(names) do
            local ok, lib = pcall(ffi.load, n, global)
            if ok then return lib end
        end
    end
    try({ os.getenv("KTYT_LIBCRYPTO") or "libs/libcrypto.so.3", "libs/libcrypto.so.1.1", "libcrypto.so.3",
        "libcrypto.so.1.1", "crypto" }, true)
    local lib = try({ os.getenv("KTYT_LIBSSL") or "libs/libssl.so.3", "libs/libssl.so.1.1", "libssl.so.3",
        "libssl.so.1.1", "ssl" })
    if lib and pcall(function() return lib.TLS_client_method end) then SSL = { lib = lib } end
    return SSL
end
C.loadSSL = loadSSL

-- a TLS connection over a connected fd: :step() -> "ok" | "read" | "write" | nil,err (handshake),
-- :read(n) / :write(s,i) like Net.recv / Net.send
local Tls = {}
Tls.__index = Tls
function Net.tls(fd, host, ca)
    local S = loadSSL()
    if not S then return nil, "no TLS library" end
    local L = S.lib
    if not S.ctx then
        S.ctx = L.SSL_CTX_new(L.TLS_client_method())
        if S.ctx == nil then return nil, "SSL_CTX_new" end
        local ok = ca and L.SSL_CTX_load_verify_locations(S.ctx, ca, nil) == 1
        if not ok then L.SSL_CTX_set_default_verify_paths(S.ctx) end
        L.SSL_CTX_set_verify(S.ctx, 1, nil) -- SSL_VERIFY_PEER
    end
    local ssl = L.SSL_new(S.ctx)
    L.SSL_set_fd(ssl, fd)
    L.SSL_ctrl(ssl, 55, 0, ffi.cast("void *", host)) -- SNI (SSL_set_tlsext_host_name)
    L.SSL_set1_host(ssl, host)                       -- the certificate must be this host's
    return setmetatable({ ssl = ssl, L = L, host = host }, Tls)
end
local function sslWant(self, r)
    local e = self.L.SSL_get_error(self.ssl, r)
    if e == 2 then return "read" elseif e == 3 then return "write" end
    return nil, e
end
function Tls:step()
    local r = self.L.SSL_connect(self.ssl)
    if r == 1 then return "ok" end
    local w, e = sslWant(self, r)
    if w then return w end
    return nil, "TLS handshake failed (" .. tostring(e) .. ")"
end
function Tls:read(n)
    rbuf = rbuf or ffi.new("uint8_t[?]", 65536)
    local r = self.L.SSL_read(self.ssl, rbuf, math.min(n or 65536, 65536))
    if r > 0 then return ffi.string(rbuf, r) end
    local w = sslWant(self, r)
    if w then return "again" end
    return nil
end
function Tls:write(s, i)
    i = i or 1
    local r = self.L.SSL_write(self.ssl, ffi.cast("const char *", s) + (i - 1), #s - i + 1)
    if r > 0 then return r end
    if sslWant(self, r) then return 0 end
    return nil
end
function Tls:free() if self.ssl then self.L.SSL_free(self.ssl); self.ssl = nil end end

---------------------------------------------------------------------------------------------------
-- an upstream GET with a Range, as a state machine driven by the worker's poll loop
-- x = Xfer.new{url, s, e, ua, ca, on_head(x, status, h), on_data(x, data), on_done(x, err)}
---------------------------------------------------------------------------------------------------
local Xfer = {}
Xfer.__index = Xfer
C.Xfer = Xfer
function Xfer.new(o)
    local x = setmetatable(o, Xfer)
    x.redirects = 0
    x:open(o.url)
    return x
end
function Xfer:open(url)
    local scheme, host, port, path = C.parseUrl(url)
    if not scheme then return self:finish("bad address") end
    self.url, self.host, self.path, self.tls_on = url, host, path, scheme == "https"
    local fd, err = Net.connect(host, port)
    if not fd then return self:finish(err) end
    self.fd, self.state, self.head, self.got = fd, "connect", "", 0
    self.t_last = os.time()
end
function Xfer:events()
    if self.state == "connect" or self.state == "send" then return POLLOUT end
    if self.state == "tls" then return self.want == "write" and POLLOUT or POLLIN end
    if self.paused then return 0 end
    return POLLIN
end
function Xfer:finish(err)
    if self.done then return end
    self.done = true
    if self.tls then self.tls:free() end
    Net.close(self.fd)
    self.fd = nil
    if self.on_done then self.on_done(self, err) end
end
function Xfer:abort() self.on_done = nil; self:finish("aborted") end
function Xfer:rd(n) if self.tls then return self.tls:read(n) end return Net.recv(self.fd, n) end
function Xfer:wr(s, i) if self.tls then return self.tls:write(s, i) end return Net.send(self.fd, s, i) end
-- advance as far as possible without blocking
function Xfer:pump(rev)
    if self.done then return end
    if self.state == "connect" then
        if bit.band(rev or 0, POLLOUT + 8 + 16) == 0 then return end
        if not Net.connected(self.fd) then return self:finish("can't connect to " .. self.host) end
        if self.tls_on then
            local t, err = Net.tls(self.fd, self.host, self.ca)
            if not t then return self:finish(err) end
            self.tls, self.state = t, "tls"
        else self.state = "send" end
    end
    if self.state == "tls" then
        local w, err = self.tls:step()
        if not w then return self:finish(err) end
        if w ~= "ok" then self.want = w; return end
        self.state = "send"
    end
    if self.state == "send" then
        if not self.req then
            self.req = table.concat({ "GET ", self.path, " HTTP/1.1\r\nHost: ", self.host,
                "\r\nUser-Agent: ", self.ua or "Mozilla/5.0", "\r\nAccept: */*\r\nAccept-Encoding: identity\r\n",
                self.e and string.format("Range: bytes=%d-%d\r\n", self.s, self.e) or string.format("Range: bytes=%d-\r\n", self.s),
                "Connection: close\r\n\r\n" })
            self.ri = 1
        end
        local n = self:wr(self.req, self.ri)
        if not n then return self:finish("send failed") end
        self.ri = self.ri + n
        if self.ri <= #self.req then return end
        self.state = "head"
    end
    for _ = 1, 64 do -- up to 4 MB per turn, so other connections get their turn
        if self.done or self.paused then return end
        local d = self:rd(65536)
        if d == "again" then return end
        if not d then
            if self.state == "body" and (not self.len or self.got >= self.len) then return self:finish(nil) end
            return self:finish(self.state == "body" and "connection lost" or "no answer")
        end
        self.t_last = os.time()
        if self.state == "head" then
            self.head = self.head .. d
            local i = self.head:find("\r\n\r\n", 1, true)
            if i then
                local first, h = C.parseHead(self.head:sub(1, i + 3))
                local st = C.status(first)
                local rest = self.head:sub(i + 4)
                self.head = nil
                if st and st >= 300 and st < 400 and h.location and self.redirects < 5 then
                    self.redirects = self.redirects + 1
                    if self.tls then self.tls:free(); self.tls = nil end
                    Net.close(self.fd)
                    self.req = nil
                    return self:open(h.location:match("^https?://") and h.location
                        or (self.url:match("^(https?://[^/]+)") .. h.location))
                end
                if st ~= 200 and st ~= 206 then return self:finish("HTTP " .. tostring(st)) end
                if (h["transfer-encoding"] or ""):lower():find("chunked") then return self:finish("chunked answer") end
                local cs, _, total = C.contentRange(h["content-range"])
                if st == 200 then
                    if self.s > 0 then return self:finish("the server ignored the Range") end
                    total = tonumber(h["content-length"])
                elseif cs ~= self.s then return self:finish("wrong range") end
                self.len = tonumber(h["content-length"])
                self.state = "body"
                if self.on_head then self.on_head(self, st, h, total) end
                if self.done then return end
                if #rest > 0 then self.got = self.got + #rest; self.on_data(self, rest) end
            elseif #self.head > 65536 then return self:finish("bad answer") end
        else
            self.got = self.got + #d
            self.on_data(self, d)
        end
        if self.len and self.got >= self.len then return self:finish(nil) end
    end
end

---------------------------------------------------------------------------------------------------
-- the worker: downloads job.streams and serves them on 127.0.0.1
-- job = { dir, key, tok, ua, ca, ahead (s), dur, whole (bool), streams = { v = {url, total}, a = {...} } }
---------------------------------------------------------------------------------------------------
local W = {}
W.__index = W
C.W = W

local function now()
    if ffi_ok and not C._clock then
        pcall(ffi.cdef, "struct kc_timespec { long sec; long nsec; }; int clock_gettime(int, struct kc_timespec *);")
        C._clock = ffi.new("struct kc_timespec")
    end
    if C._clock then ffi.C.clock_gettime(1, C._clock); return tonumber(C._clock.sec) + tonumber(C._clock.nsec) / 1e9 end
    return os.time()
end
C.now = now

function C.paths(dir, key, name)
    local ext = name == "a" and ".m4a" or ".mp4"
    local base = dir .. "/" .. key .. (name == "a" and "_a" or "")
    return base .. ext, base .. ext .. ".part"
end

function W.new(job)
    local w = setmetatable({ job = job, streams = {}, clients = {}, last_client = now(), t_status = 0 }, W)
    for name, s in pairs(job.streams or {}) do
        local final, part = C.paths(job.dir, job.key, name)
        local st = { name = name, url = s.url, total = (s.total or 0) > 0 and s.total or nil, final = final, part = part, have = 0,
                     rate = 0, t0 = nil, b0 = 0 }
        local f = io.open(final, "rb")
        if f then -- already complete
            st.fh, st.have = f, f:seek("end")
            st.total, st.complete = st.have, true
        else
            f = io.open(part, "r+b") or io.open(part, "w+b")
            if not f then return nil, "can't write " .. part end
            st.fh = f
            st.have = f:seek("end")
            if st.total and st.have > st.total then st.have = 0; f:close(); st.fh = io.open(part, "w+b") end
        end
        w.streams[name] = st
    end
    local lfd, port = Net.listen(job.port or 0)
    if not lfd then return nil, "can't listen" end
    w.lfd, w.port = lfd, port
    return w
end

-- the furthest any player is in a stream (its window ahead counts from there)
function W:playerPos(st)
    local p = st.last_pos or 0
    for _, c in ipairs(self.clients) do
        if c.st == st and c.pos then p = math.max(p, c.pos) end
    end
    st.last_pos = p
    return p
end

function W:frontDownload(st)
    if st.complete or st.xfer or st.err then return end
    local limit = C.aheadLimit(self:playerPos(st), st.total, self.job.dur, self.job.ahead or 0, self.job.chunk)
    if not self.job.whole and #self.clients == 0 and now() - self.last_client > (self.job.linger or C.LINGER) then return end
    local s, e = C.nextChunk(st.have, st.total, limit, self.job.chunk or C.CHUNK)
    if not s then return end
    if not st.t0 then st.t0, st.b0 = now(), st.have end
    st.xfer = Xfer.new{ url = st.url, s = s, e = e, ua = self.job.ua, ca = self.job.ca,
        on_head = function(x, code, h, total)
            if total and not st.total then st.total = total end
            if x.url ~= st.url then st.url = x.url end -- redirected: ask there next time
        end,
        on_data = function(x, d)
            st.fh:seek("set", st.have)
            st.fh:write(d)
            st.have = st.have + #d
        end,
        on_done = function(x, err)
            st.xfer = nil
            st.fh:flush()
            if err then
                st.fails = (st.fails or 0) + 1
                st.last_err = err
                if st.fails >= 4 then st.err = err end
            else st.fails = 0 end
            if st.total and st.have >= st.total then self:complete(st) end
        end }
    if st.xfer.done then st.xfer = nil end -- failed at once (no address / DNS); tried again next turn
end

function W:complete(st)
    if st.complete then return end
    st.fh:flush()
    st.complete = true
    os.rename(st.part, st.final) -- the open handle stays valid
end

-- a player connection
function W:serveHead(c)
    local st = c.st
    if not st.total then
        if st.err then return self:reply(c, 502, st.err) end
        return -- wait for the first answer from YouTube
    end
    local s = c.rs or 0
    local e = math.min(c.re or (st.total - 1), st.total - 1)
    if s >= st.total or e < s then
        c.out = string.format("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */%d\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", st.total)
        c.close_after = true
        return
    end
    c.pos, c.last = s, e
    c.out = table.concat({ c.rs and "HTTP/1.1 206 Partial Content\r\n" or "HTTP/1.1 200 OK\r\n",
        "Content-Type: ", st.name == "a" and "audio/mp4" or "video/mp4", "\r\nAccept-Ranges: bytes\r\n",
        "Content-Length: ", tostring(e - s + 1), "\r\n",
        c.rs and string.format("Content-Range: bytes %d-%d/%d\r\n", s, e, st.total) or "",
        "Connection: close\r\n\r\n" })
    c.oi = 1
    c.state = "body"
    if not st.complete and C.relay(s, st.have, st.total, self.job.jump) then -- far past the download: straight from YouTube
        c.relay = { buf = {}, n = 0 }
        c.relay.x = Xfer.new{ url = st.url, s = s, e = e, ua = self.job.ua, ca = self.job.ca,
            on_data = function(x, d) c.relay.buf[#c.relay.buf + 1] = d; c.relay.n = c.relay.n + #d end,
            on_done = function(x, err) c.relay.done, c.relay.err = true, err end }
    end
end

function W:reply(c, code, msg)
    c.out = string.format("HTTP/1.1 %d Error\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s", code, #msg, msg)
    c.oi, c.close_after, c.state = 1, true, "body"
end

-- fill c.out with the next bytes for the player, from the file or the relay
function W:feed(c)
    if c.out and c.oi <= #c.out then return end
    c.out, c.oi = nil, 1
    if c.close_after then return self:drop(c) end
    if c.pos > c.last then return self:drop(c) end
    local st = c.st
    if c.relay then
        local r = c.relay
        if #r.buf > 0 then
            local d = table.concat(r.buf)
            r.buf, r.n = {}, 0
            c.out, c.pos, c.t_wait = d, c.pos + #d, nil
        elseif r.done then return self:drop(c) end
        r.x.paused = r.n > 1024 * 1024 -- the player reads slower than YouTube sends: hold back
        return
    end
    local avail = st.have - c.pos
    if avail <= 0 then
        if st.err or (st.complete and c.pos >= st.have) then return self:drop(c) end
        c.t_wait = c.t_wait or now()
        if now() - c.t_wait > C.WAIT_MAX then return self:drop(c) end
        if C.relay(c.pos, st.have, st.total, self.job.jump) then -- the player went ahead of us after all
            c.out = ""
            self:serveRelayFrom(c)
        end
        return
    end
    c.t_wait = nil
    local n = math.min(avail, c.last - c.pos + 1, 256 * 1024)
    st.fh:seek("set", c.pos)
    local d = st.fh:read(n)
    if not d or #d == 0 then return end
    c.out, c.pos = d, c.pos + #d
end

function W:serveRelayFrom(c)
    local st = c.st
    c.relay = { buf = {}, n = 0 }
    c.relay.x = Xfer.new{ url = st.url, s = c.pos, e = c.last, ua = self.job.ua, ca = self.job.ca,
        on_data = function(x, d) c.relay.buf[#c.relay.buf + 1] = d; c.relay.n = c.relay.n + #d end,
        on_done = function(x, err) c.relay.done, c.relay.err = true, err end }
end

function W:drop(c)
    if C.DEBUG then io.stderr:write(string.format("ktyt_cache: drop %s at %s\n", c.st and c.st.name or "?", tostring(c.pos))) end
    for i, x in ipairs(self.clients) do
        if x == c then table.remove(self.clients, i); break end
    end
    if c.relay and c.relay.x and not c.relay.x.done then c.relay.x:abort() end
    if c.st and c.pos then c.st.last_pos = math.max(c.st.last_pos or 0, c.pos) end
    Net.close(c.fd)
    c.fd = nil
    self.last_client = now()
end

function W:clientRead(c)
    for _ = 1, 4 do
        local d = Net.recv(c.fd, 8192)
        if d == "again" then return end
        if not d then return self:drop(c) end
        if c.state == "head" then
            c.inb = c.inb .. d
            if c.inb:find("\r\n\r\n", 1, true) then
                local method, path, rs, re = C.parseRequest(c.inb)
                local tok, name = (path or ""):match("^/([%w]+)/([va])$")
                if method ~= "GET" or tok ~= self.job.tok or not self.streams[name] then
                    return self:reply(c, 404, "not found")
                end
                c.st, c.rs, c.re, c.state = self.streams[name], rs, re, "wait"
                if C.DEBUG then io.stderr:write(string.format("ktyt_cache: GET %s %s-%s (have %d)\n", name,
                    tostring(rs), tostring(re), c.st.have)) end
                return
            elseif #c.inb > 16384 then return self:drop(c) end
        end
    end
end

function W:writeStatus(force)
    local t = now()
    if not force and t - self.t_status < 1 then return end
    self.t_status = t
    local s = { pid = ffi.C.getpid(), port = self.port, tok = self.job.tok, key = self.job.key, t = os.time(),
                clients = #self.clients, streams = {} }
    for name, st in pairs(self.streams) do
        if (st.busy or 0) > 0.5 then st.rate = (st.have - st.b0) / st.busy end -- while downloading
        s.streams[name] = { have = st.have, total = st.total, complete = st.complete or false, rate = st.rate,
                            err = st.err or st.last_err, dur = self.job.dur }
    end
    C.writeTable(self.job.dir .. "/" .. self.job.key .. ".st", s)
end

function W:done()
    if #self.clients > 0 then return false end
    local all = true
    for _, st in pairs(self.streams) do
        if st.xfer then return false end
        if not st.complete and not st.err then all = false end
    end
    if all then return now() - self.last_client > 2 end -- nothing left to fetch
    if self.job.whole then return false end
    return now() - self.last_client > (self.job.linger or C.LINGER)
end

-- one turn of the loop: poll (up to ms), then advance everything
function W:step(ms)
    for _, st in pairs(self.streams) do self:frontDownload(st) end
    local list, who = { { self.lfd, POLLIN } }, { false }
    for _, st in pairs(self.streams) do
        if st.xfer and st.xfer.fd then list[#list + 1] = { st.xfer.fd, st.xfer:events() }; who[#who + 1] = st.xfer end
    end
    for _, c in ipairs(self.clients) do
        list[#list + 1] = { c.fd, POLLIN + ((c.out and c.oi <= #c.out) and POLLOUT or 0) }
        who[#who + 1] = c
        if c.relay and c.relay.x and c.relay.x.fd then
            list[#list + 1] = { c.relay.x.fd, c.relay.x:events() }; who[#who + 1] = c.relay.x
        end
    end
    local t_poll = now()
    local rev = Net.poll(list, ms or 100)
    local dt = now() - t_poll
    for _, st in pairs(self.streams) do if st.xfer then st.busy = (st.busy or 0) + dt end end
    if bit.band(rev[1], POLLIN) ~= 0 then
        for _ = 1, 8 do
            local fd = Net.accept(self.lfd)
            if not fd then break end
            self.clients[#self.clients + 1] = { fd = fd, inb = "", state = "head" }
            self.last_client = now()
        end
    end
    for i = 2, #list do
        local o = who[i]
        if getmetatable(o) == Xfer then o:pump(rev[i])
        elseif o.fd then
            if bit.band(rev[i], POLLIN + 8 + 16) ~= 0 then
                if o.state == "head" then self:clientRead(o)
                else -- a player that went away (ktvdec seeks by closing and asking again)
                    local d = Net.recv(o.fd, 4096)
                    if not d then self:drop(o) end
                end
            end
        end
    end
    -- TLS may hold decrypted bytes that poll can't see: give every transfer a turn
    for _, st in pairs(self.streams) do if st.xfer then st.xfer:pump(0) end end
    for _, c in ipairs({ unpack(self.clients) }) do
        if c.relay and c.relay.x then c.relay.x:pump(0) end
        if c.fd and c.state == "wait" then self:serveHead(c) end
        if c.fd and c.state == "body" then
            for _ = 1, 16 do
                self:feed(c)
                if not c.fd or not c.out or c.oi > #c.out then break end
                local n = Net.send(c.fd, c.out, c.oi)
                if not n then self:drop(c); break end
                c.oi = c.oi + n
                if c.oi <= #c.out then break end -- the socket is full
            end
        end
    end
    self:writeStatus()
end

function W:run()
    self:writeStatus(true)
    while not self:done() do self:step(100) end
    for _, st in pairs(self.streams) do
        if st.xfer then st.xfer:abort() end
        st.fh:close()
    end
    Net.close(self.lfd)
    self:writeStatus(true)
end

function C.runWorker(jobfile)
    local job = C.readTable(jobfile)
    if not job then io.stderr:write("ktyt_cache: bad job file ", tostring(jobfile), "\n"); return 1 end
    local w, err = W.new(job)
    if not w then
        C.writeTable(job.dir .. "/" .. job.key .. ".st", { err = err, t = os.time() })
        io.stderr:write("ktyt_cache: ", err, "\n")
        return 1
    end
    w:run()
    return 0
end

---------------------------------------------------------------------------------------------------
-- KOReader side
---------------------------------------------------------------------------------------------------
function C.dir()
    local base = "/mnt/onboard/.kobotools"
    local okl, lfs = pcall(require, "libs/libkoreader-lfs")
    if not okl then return nil end
    if lfs.attributes("/mnt/onboard", "mode") ~= "directory" then
        local okd, DataStorage = pcall(require, "datastorage")
        base = (okd and DataStorage:getDataDir() or ".") .. "/kobotools"
    end
    local d = base
    for _, p in ipairs({ "/youtube", "/cache" }) do
        d = d .. p
        if lfs.attributes(d, "mode") ~= "directory" then lfs.mkdir(d) end
    end
    return d, lfs
end

-- is the worker of `key` running (status file fresh, process alive)?
function C.workerStatus(dir, key)
    local st = C.readTable(dir .. "/" .. key .. ".st")
    if not st or not st.pid or not st.port then return nil, st end
    if ffi_ok and ffi.C.kill(st.pid, 0) ~= 0 then return nil, st end
    if os.time() - (st.t or 0) > 5 then return nil, st end
    return st
end

-- delete least recently played files until `need` more bytes fit under cap_mb (not the files of `keep`)
function C.evict(dir, lfs, cap_mb, need, keep)
    local entries, by = {}, {}
    for name in lfs.dir(dir) do
        local key = name:match("^(.-)_a%.m4a") or name:match("^(.-)%.mp4") or name:match("^(.-)%.st")
        local a = key and lfs.attributes(dir .. "/" .. name)
        if a and a.mode == "file" then
            local e = by[key]
            if not e then e = { name = key, size = 0, used = 0, busy = keep[key] or false }; by[key] = e; entries[#entries + 1] = e end
            e.size = e.size + a.size
            e.used = math.max(e.used, a.modification or 0)
        end
    end
    for _, key in ipairs(C.evictList(entries, cap_mb * 1024 * 1024, need or 0)) do
        if not C.workerStatus(dir, key) then
            for _, suf in ipairs({ ".mp4", ".mp4.part", "_a.m4a", "_a.m4a.part", ".st", ".job" }) do os.remove(dir .. "/" .. key .. suf) end
        end
    end
end

local function here()
    local src = debug.getinfo(1, "S").source
    return src:sub(1, 1) == "@" and src:sub(2) or "ktyt_cache.lua"
end

local function randomToken()
    local f = io.open("/dev/urandom", "rb")
    local s = f and f:read(12) or tostring(os.time()) .. tostring(math.random())
    if f then f:close() end
    return (s:gsub(".", function(ch) return string.format("%02x", ch:byte()) end))
end

local function sleep(s)
    if ffi_ok then Net.poll({}, math.floor(s * 1000)) else os.execute("sleep " .. s) end
end

-- start (or find) the worker for N; returns the local addresses {u, a} or nil
function C.startAhead(N, o)
    local dir, lfs = o.dir, o.lfs
    if not dir then dir, lfs = C.dir() end
    if not dir then return nil end
    local key = C.key(N.id, N.itag)
    local vfin = C.paths(dir, key, "v")
    local afin = C.paths(dir, key, "a")
    local want_a = N.a and N.a ~= ""
    local function f_ok(p) local f = io.open(p, "rb"); if f then f:close(); return true end end
    -- complete: play the files themselves
    if f_ok(vfin) and (not want_a or f_ok(afin)) then
        if lfs and lfs.touch then pcall(lfs.touch, vfin); if want_a then pcall(lfs.touch, afin) end end
        return { u = vfin, a = want_a and afin or "", local_file = true }
    end
    local st = C.workerStatus(dir, key)
    if not st then
        local clen, dur = C.urlInfo(N.u)
        local aclen = want_a and C.urlInfo(N.a) or nil
        if lfs then pcall(C.evict, dir, lfs, o.cap_mb or 2048, (clen or 0) + (aclen or 0), { [key] = true }) end
        local job = { dir = dir, key = key, tok = randomToken(), ua = o.ua, ca = o.ca, ahead = o.ahead or 180,
                      dur = dur or N.dur, whole = o.whole or false, linger = o.linger,
                      streams = { v = { url = N.u, total = clen } } }
        if want_a then job.streams.a = { url = N.a, total = aclen } end
        local jf = dir .. "/" .. key .. ".job"
        os.remove(dir .. "/" .. key .. ".st")
        if not C.writeTable(jf, job) then return nil end
        local bin = o.luajit or "./luajit"
        local cmd = string.format("%s %q worker %q >>%q 2>&1 &", bin, here(), jf, dir .. "/worker.log")
        os.execute(cmd)
        for _ = 1, 30 do -- ~1.5 s for the worker to listen
            sleep(0.05)
            st = C.workerStatus(dir, key)
            if st then break end
        end
        if not st then return nil end
    end
    local base = string.format("http://127.0.0.1:%d/%s/", st.port, st.tok)
    return { u = base .. "v", a = want_a and (base .. "a") or "" }
end

-- the PC bridge: its address (ccremote's settings, or the bridge.txt that `cc-bridge.py --kobo` wrote)
function C.bridgeConfig(dir)
    dir = dir or "/mnt/onboard/.kobotools/ccremote"
    local s = C.readTable(dir .. "/settings.lua")
    local b = s and s.bridge
    if b and b.host and b.host ~= "" and b.token and b.token ~= "" then return b end
    local f = io.open(dir .. "/bridge.txt", "r")
    if not f then return nil end
    local got = {}
    for line in f:lines() do
        local k, v = line:match("^%s*([%w_]+)%s*[=:]%s*(.-)%s*$")
        if k then got[k:lower()] = v end
    end
    f:close()
    if got.host and got.token then return { host = got.host, port = tonumber(got.port) or 8765, token = got.token } end
end

-- HTTP for the bridge: -> code, body (o.http with the same arguments replaces it in tests)
function C.http(url, method, headers, body, timeout)
    local okh, http = pcall(require, "socket.http")
    local okl, ltn12 = pcall(require, "ltn12")
    if not (okh and okl) then return nil, "no socket.http" end
    local h = {}
    for k, v in pairs(headers or {}) do h[k] = v end
    if body then h["Content-Length"] = tostring(#body) end
    local out = {}
    local old = http.TIMEOUT
    http.TIMEOUT = timeout or 2
    local ok, r, code = pcall(http.request, { url = url, method = method or "GET", headers = h,
        sink = ltn12.sink.table(out), source = body and ltn12.source.string(body) or nil })
    http.TIMEOUT = old
    if not ok or not r then return nil, tostring(code or r) end
    return code, table.concat(out)
end

local function bridgeOf(o)
    local b = o.bridge
    if b == nil then b = C.bridgeConfig() end
    if type(b) ~= "table" or type(b.host) ~= "string" or not b.host:match("^[%w%.%-:%[%]]+$") or type(b.token) ~= "string"
        or b.token == "" then return nil end
    return b
end
local function jsonOf(o)
    if o.json then return o.json end
    local ok, j = pcall(require, "rapidjson")
    if ok then return j end
    ok, j = pcall(require, "json")
    return ok and j or nil
end
local SID = "[%w_%-]+"
local function sidOk(s) return type(s) == "string" and #s >= 16 and #s <= 64 and s:match("^" .. SID .. "$") ~= nil end
local LANG = function(l) return type(l) == "string" and (l:match("^%a%a%a?$") or l:match("^%a%a%a?%-%w+$")) and #l <= 12 end
C.langOk = LANG

C.bridge_down_until = 0
-- Ask the PC bridge (cc-bridge.py /api/yt/start) to prepare video N.id at the player's size.
--  N: { id, a } (a ~= "": with sound)
--  o: w, h, fps (default 10; 8 for ktvr-bw), at (start, s), bridge (else bridgeConfig(); false = none),
--     replaces (sid of the session this one takes over, e.g. before a seek: the PC stops its ffmpeg at once),
--     cc (caption language wanted, "en"; the PC fetches the track while it transcodes), format ("mp4" | "ktvr-bw"),
--     timeout (s, default 2), http / json (tests)
-- -> { u, a, bridge = true, via = "bridge", start (s where the picture starts), dur (s, or nil until yt-dlp has
--      answered), growing (still being written: no seeking in it), sid, base, token, format, cc (path of the
--      caption track, or nil), cc_lang, cc_auto } or nil, why. A PC that doesn't answer is not asked again for 60 s.
function C.startBridge(N, o)
    o = o or {}
    local b = bridgeOf(o)
    if not b then return nil, "not set up (run cc-bridge.py --kobo)" end
    if not N or type(N.id) ~= "string" then return nil, "no video id" end
    if os.time() < C.bridge_down_until then return nil, "the PC did not answer a moment ago" end
    local json = jsonOf(o)
    if not json then return nil, "no JSON" end
    local sound = N.a ~= nil and N.a ~= ""
    local fmt = o.format or "mp4"
    local req = { id = N.id, w = o.w, h = o.h, fps = o.fps or (fmt == "ktvr-bw" and 8 or 10),
                  t = math.floor((o.at or 0) * 10) / 10, sound = sound and 1 or 0, wait = 0 }
    if fmt ~= "mp4" then req.format = fmt end
    if sidOk(o.replaces) then req.replaces = o.replaces end
    if LANG(o.cc) then req.cc = o.cc end
    local base = string.format("http://%s:%d", b.host, tonumber(b.port) or 8765)
    local code, text = (o.http or C.http)(base .. "/api/yt/start", "POST",
        { ["Content-Type"] = "application/json", ["Authorization"] = "Bearer " .. b.token }, json.encode(req), o.timeout or 2)
    if type(code) ~= "number" then C.bridge_down_until = os.time() + 60; return nil, "the PC does not answer" end
    local ok, r = pcall(json.decode, text or "")
    if not ok or type(r) ~= "table" then return nil, "HTTP " .. code end
    if code ~= 200 or r.state == "error" then return nil, (type(r.error) == "string" and r.error or ("HTTP " .. code)) end
    local vname = fmt == "ktvr-bw" and "v%.ktvr$" or "v%.mp4$"
    local pre = "^/api/yt/s/" .. SID .. "/"
    if type(r.video) ~= "string" or not r.video:match(pre .. vname) then return nil, "bad answer" end
    local a = sound and type(r.audio) == "string" and r.audio:match(pre .. "a%.m4a$") and (base .. r.audio) or ""
    local cc = type(r.cc) == "string" and r.cc:match(pre .. "cc%.vtt$") and r.cc or nil
    return { u = base .. r.video, a = a, bridge = true, via = "bridge", start = tonumber(r.start) or 0,
             growing = r.state ~= "done", dur = tonumber(r.duration), sid = sidOk(r.sid) and r.sid or nil,
             base = base, token = b.token, format = fmt, cc = cc,
             cc_lang = type(r.cc_lang) == "string" and r.cc_lang or nil, cc_auto = r.cc_auto == true }
end

-- The video is closed (or replaced without `replaces`): the PC stops working on it. -> true when the PC said so
function C.stopBridge(src, o)
    o = o or {}
    if type(src) ~= "table" or not sidOk(src.sid) or type(src.base) ~= "string" then return false end
    local json = jsonOf(o)
    if not json then return false end
    local code, text = (o.http or C.http)(src.base .. "/api/yt/stop", "POST",
        { ["Content-Type"] = "application/json", ["Authorization"] = "Bearer " .. tostring(src.token) },
        json.encode({ sid = src.sid }), o.timeout or 1)
    if code ~= 200 then return false end
    local ok, r = pcall(json.decode, text or "")
    return ok and type(r) == "table" and r.stopped == true
end

-- WebVTT -> { {start, end, text}, ... } (the player's cue format): tags removed, entities decoded, cues of 50 ms
-- or less dropped (YouTube's automatic captions repeat each line in a 10 ms cue). The same rules as the
-- page's kt.parseVTT and cc-bridge.py's yt_vtt_cues.
local ENT = { ["&lt;"] = "<", ["&gt;"] = ">", ["&#39;"] = "'", ["&quot;"] = '"', ["&nbsp;"] = " ", ["&amp;"] = "&" }
local function vttTime(s)
    local t = 0
    for part in s:gmatch("[^:]+") do
        local n = tonumber(part)
        if not n then return nil end
        t = t * 60 + n
    end
    return t
end
function C.parseVtt(s)
    local out = {}
    if type(s) ~= "string" then return out end
    s = s:gsub("\r\n", "\n"):gsub("\r", "\n") .. "\n\n"
    for block in s:gmatch("(.-)\n\n+") do
        local lines = {}
        for ln in (block .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = ln end
        local i = 1
        while i <= #lines and not lines[i]:find("-->", 1, true) do i = i + 1 end
        local a, e = (lines[i] or ""):match("^%s*([%d:.]+)%s*%-%->%s*([%d:.]+)")
        a, e = a and vttTime(a), e and vttTime(e)
        if a and e then
            local body = table.concat(lines, "\n", i + 1):gsub("<[^>]*>", "")
            body = body:gsub("&%#?%w+;", function(x) return ENT[x] end)
            local kept = {}
            for ln in (body .. "\n"):gmatch("(.-)\n") do
                ln = ln:match("^%s*(.-)%s*$")
                if ln ~= "" then kept[#kept + 1] = ln end
            end
            local txt = table.concat(kept, "\n")
            if txt ~= "" and e - a > 0.05 then
                local last = out[#out]
                if last and last[3] == txt and a - last[2] < 0.5 then last[2] = math.max(last[2], e)
                else out[#out + 1] = { a, e, txt } end
            end
        end
    end
    return out
end

-- The caption track of a bridge session (src from startBridge): cues for the player, or nil, why.
-- lang: another language than the one asked at start (nil: that one). The PC waits up to 20 s for the
-- track itself; o.timeout (default 4 s) is how long the Kobo waits (ask once the video plays: it is ready then).
function C.bridgeCaptions(src, lang, o)
    o = o or {}
    if type(src) ~= "table" or not sidOk(src.sid) or type(src.base) ~= "string" then return nil, "no session" end
    local path = "/api/yt/s/" .. src.sid .. "/cc.vtt"
    if lang ~= nil then
        if not LANG(lang) then return nil, "bad language" end
        path = path .. "?lang=" .. lang
    end
    local code, text = (o.http or C.http)(src.base .. path, "GET", {}, nil, o.timeout or 4)
    if code ~= 200 then return nil, type(code) == "number" and ("HTTP " .. code) or "the PC does not answer" end
    local cues = C.parseVtt(text)
    if #cues == 0 then return nil, "no cues" end
    return cues
end

-- the hook: N (the page's stream description) -> a copy with local / bridge addresses, or nil
function C.forNative(N, o)
    if type(N) ~= "table" or not N.u then return nil end
    local store = o.store
    local function get(k, d) if store then local v = store:get(k, d); if v ~= nil then return v end end return d end
    local src
    if get("yt_pc_transcode", false) then src = C.startBridge(N, o) end
    if not src and get("yt_cache", "off") == "ahead" then
        local ok, r = pcall(C.startAhead, N, { ua = o.ua, ca = o.ca, cap_mb = get("yt_cache_mb", 2048),
                                               ahead = get("yt_cache_ahead_s", 180),
                                               dir = o.dir, lfs = o.lfs, luajit = o.luajit, linger = o.linger })
        src = ok and r or nil
    end
    if not src then return nil end
    local M = {}
    for k, v in pairs(N) do M[k] = v end
    M.u, M.a, M.via = src.u, src.a, src.bridge and "bridge" or (src.local_file and "file" or "ahead")
    return M
end

-- run as a script: `luajit ktyt_cache.lua worker JOBFILE`
local a1, a2 = ...
if a1 == "worker" then os.exit(C.runWorker(a2)) end

return C

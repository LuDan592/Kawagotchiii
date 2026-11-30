-- 局域网联机通用模块（2026-10-26 feat-mp）。大胃王比赛是第一个用它的玩法；煮饭、讨伐以后直接接同一套接口。
--
-- ■ 分层
--   1. 编码  Net.encode(v) / Net.decode(s)      只含数字、字符串、布尔、表的文本格式；解码是纯解析（不用 load），坏包返回 nil。
--   2. 发现  Net.browser()                      同一 Wi-Fi 下收房间广播（UDP）。房主 Net.host 时自动每秒广播一次。
--   3. 会话  Net.host(opts) / Net.join(opts)    enet（可靠通道 0 + 不可靠通道 1）。房主权威：状态只从房主往外发。
--   Net.available()  可用吗（网页版、缺 enet/socket 都返回 false，调用方据此隐藏联机入口）。
--
-- ■ 一个玩法怎么接（以后煮饭/讨伐照抄）
--   房间（大厅）
--     local S = Net.host{game="buns", name="吉伊的房间", choices=6, max=3}   -- 房主；失败返回 nil, 原因
--     local S = Net.join{ip="192.168.1.5", port=47801, game="buns", hold=false}   -- 加入方；port 缺省用 Net.GAME_PORT
--     每帧调用 S:update()。读：S.members[slot] = {pick=选的编号, lock=是否锁定, name=, hold=}，S.me（自己的槽位，房主=1，其他按加入顺序 2、3），
--     S.max，S.state（"connecting"|"lobby"|"playing"|"lost"|"closed"），S.count（在场人数）。
--     S:pick(i)  选 1..choices 里的一个编号；别人已占用的编号会被房主拒绝（互斥由房主裁定，结果回到 S.members）。
--     S:lock(on) 锁定/取消。规则：房主先锁，其他人才能锁；房主取消 → 所有人一起取消。
--     S:all_locked() 房主用：至少一位加入者，且所有在场的人都已锁定。
--     S:start(cfg) 房主开赛：cfg 是任意表（由玩法决定座位、角色、难度等），所有人收到 on_start(cfg)；开赛后不再接受新人，停止广播。
--   对局（房主权威）
--     加入方 → 房主：S:send_input(tbl [, fast])          玩家按键等；默认可靠；fast=true 走不可靠通道（只传最新状态的场合）
--     房主 → 全员：  S:broadcast(tbl [, reliable])       状态快照；默认不可靠（每 1/20 秒发一次），阶段切换等关键帧传 reliable=true
--     回调（赋值在会话对象上，都在 S:update() 里被调用）：
--       S.on_lobby()            大厅成员/锁定有变化（含自己刚加入）
--       S.on_start(cfg)         房主开赛（加入方收到；房主自己调 S:start 时不回调）
--       S.on_input(slot, tbl)   房主收到某位加入方的输入
--       S.on_state(tbl)         加入方收到房主快照
--       S.on_leave(slot)        房主：某位加入方掉线/离开（对局中交给玩法让 AI 接管；大厅中成员已被移除）
--       S.on_host_lost()        加入方：房主断开或超时
--       S.on_reject(why)        加入方：被拒绝，why = "full"|"started"|"version"|"game"；连不上 why="timeout"
--     S:close()  主动离开/结束（会通知对方）。love.quit 时调用 Net.close_all()。
--   断线判断：enet 自己的超时 + 每 0.5 秒心跳，超过 Net.TIMEOUT（5 秒）没收到任何包就当对方掉线。
--
-- ■ 发现
--   local B = Net.browser(); 每帧 B:update(); B:rooms() → 列表 { {name=,ip=,port=,n=在场人数,max=,game=,age=} ... }（按名字排序，3.5 秒没再收到就消失）；B:close()。
--   房主广播目标：255.255.255.255、本机 /24 的 x.y.z.255，外加环境变量 CHII_NET_TARGETS="127.0.0.1:47811,..."（测试用）。
--   监听端口：Net.DISCOVERY_PORT（环境变量 CHII_NET_DISC 可改，三个进程跑在同一台电脑上时各用各的）。
--
-- ■ 环境变量（只给测试和排错用）
--   CHII_NET_PORT 房主的 enet 起始端口（默认 47801，被占用会往后试 10 个）；CHII_NET_DISC 发现监听端口（默认 47800）。
--
-- 注意（LuaSocket 3.0-rc1 的坑）：socket.udp() 要先 setsockname 才能 setoption/发送；必须绑 "0.0.0.0"（用 "*" 会得到 IPv6 套接字，发不出 IPv4 包）。
local Net = {}
Net.VERSION = 1
Net.DISCOVERY_PORT = tonumber(os.getenv("CHII_NET_DISC") or "") or 47800
Net.GAME_PORT = tonumber(os.getenv("CHII_NET_PORT") or "") or 47801
Net.TIMEOUT = 5
Net.MAGIC = "CHIIMP"

local function clock()
    if love and love.timer then return love.timer.getTime() end
    return os.clock()
end

-- ---------------- 编码 ----------------
local function enc(v, out, depth)
    local t = type(v)
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then v = 0 end
        if v == math.floor(v) and math.abs(v) < 1e15 then out[#out + 1] = "i" .. string.format("%d", v) .. ";"
        else out[#out + 1] = "n" .. string.format("%.17g", v) .. ";" end
    elseif t == "boolean" then out[#out + 1] = v and "T" or "F"
    elseif t == "string" then out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "table" then
        assert(depth < 8, "Net.encode: table too deep")
        out[#out + 1] = "{"
        for k, val in pairs(v) do
            if type(val) ~= "function" and type(val) ~= "userdata" and type(val) ~= "thread" then
                enc(k, out, depth + 1); enc(val, out, depth + 1)
            end
        end
        out[#out + 1] = "}"
    else out[#out + 1] = "z" end
end
function Net.encode(v)
    local out = {}
    enc(v, out, 0)
    return table.concat(out)
end
local function dec(s, pos, depth, budget)
    if depth > 8 or budget.n > 20000 then error("limit") end
    budget.n = budget.n + 1
    local c = s:sub(pos, pos)
    if c == "i" or c == "n" then
        local e = s:find(";", pos, true)
        if not e or e - pos > 40 then error("number") end
        local num = tonumber(s:sub(pos + 1, e - 1))
        if not num then error("number") end
        return num, e + 1
    elseif c == "T" then return true, pos + 1
    elseif c == "F" then return false, pos + 1
    elseif c == "z" then return nil, pos + 1
    elseif c == "s" then
        local e = s:find(":", pos, true)
        if not e or e - pos > 8 then error("string") end
        local len = tonumber(s:sub(pos + 1, e - 1))
        if not len or len < 0 or e + len > #s then error("string") end
        return s:sub(e + 1, e + len), e + len + 1
    elseif c == "{" then
        local t, p = {}, pos + 1
        while true do
            if s:sub(p, p) == "}" then return t, p + 1 end
            if p > #s then error("table") end
            local k, v
            k, p = dec(s, p, depth + 1, budget)
            v, p = dec(s, p, depth + 1, budget)
            if k == nil then error("key") end
            t[k] = v
        end
    end
    error("tag")
end
function Net.decode(s)
    if type(s) ~= "string" or #s > 65000 then return nil end
    local ok, v, pos = pcall(dec, s, 1, 0, { n = 0 })
    if ok and pos == #s + 1 then return v end
    return nil
end

local okU, utf8 = pcall(require, "utf8")
local function safe_text(s, max)
    if type(s) ~= "string" then return "" end
    s = s:gsub("%c", "")
    max = max or 48
    if #s > max then s = s:sub(1, max) end
    -- 截断可能落在汉字中间：一直去掉末尾字节直到是合法 UTF-8；对方发来的非法字节退回 ASCII
    if okU then
        while #s > 0 and not utf8.len(s) do s = s:sub(1, -2) end
    else s = s:gsub("[\128-\255]", "?") end
    return s
end

-- ---------------- 可用性 / 本机地址 ----------------
local libs
local function load_libs()
    if libs ~= nil then return libs end
    libs = false
    if love and love.system and love.system.getOS() == "Web" then return libs end
    local ok1, enet = pcall(require, "enet")
    local ok2, socket = pcall(require, "socket")
    if ok1 and ok2 and enet and socket then libs = { enet = enet, socket = socket } end
    return libs
end
function Net.available() return load_libs() and true or false end
local my_ip
function Net.local_ip()
    if my_ip ~= nil then return my_ip or nil end
    my_ip = false
    local l = load_libs()
    if l then
        pcall(function()
            local u = l.socket.udp()
            u:setpeername("8.8.8.8", 80)   -- UDP connect 不发包，只是让系统选出口网卡
            local ip = u:getsockname()
            u:close()
            if ip and ip ~= "0.0.0.0" then my_ip = ip end
        end)
    end
    return my_ip or nil
end
function Net.reset_ip_cache() my_ip = nil end

-- ---------------- 发现 ----------------
local function new_udp(port)
    local l = load_libs()
    if not l then return nil, "unavailable" end
    local u = l.socket.udp()
    local ok, err = u:setsockname("0.0.0.0", port or 0)
    if not ok then u:close(); return nil, err end
    u:settimeout(0)
    return u
end

local Browser = {}
Browser.__index = Browser
function Net.browser()
    local u, err = new_udp(Net.DISCOVERY_PORT)
    local b = setmetatable({ sock = u, err = err, found = {} }, Browser)
    if u then pcall(function() u:setoption("reuseaddr", true) end) end
    return b
end
function Browser:update()
    if not self.sock then return end
    for _ = 1, 32 do
        local data, ip, port = self.sock:receivefrom()
        if not data then break end
        local m = Net.decode(data)
        if type(m) == "table" and m.magic == Net.MAGIC and m.v == Net.VERSION and type(m.port) == "number" then
            local key = tostring(ip) .. ":" .. m.port
            self.found[key] = { name = safe_text(m.name, 40), ip = ip, port = m.port, n = tonumber(m.n) or 1,
                max = tonumber(m.max) or 3, game = safe_text(m.game, 16), seen = clock() }
        end
    end
    local t = clock()
    for key, r in pairs(self.found) do if t - r.seen > 3.5 then self.found[key] = nil end end
end
function Browser:rooms()
    local list, t = {}, clock()
    for _, r in pairs(self.found) do
        list[#list + 1] = { name = r.name, ip = r.ip, port = r.port, n = r.n, max = r.max, game = r.game, age = t - r.seen }
    end
    table.sort(list, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.ip .. a.port < b.ip .. b.port end)
    return list
end
function Browser:close() if self.sock then self.sock:close(); self.sock = nil end end

local function broadcast_targets()
    local list = { { "255.255.255.255", Net.DISCOVERY_PORT } }
    local ip = Net.local_ip()
    local prefix = ip and ip:match("^(%d+%.%d+%.%d+)%.%d+$")
    if prefix and not ip:match("^127%.") then list[#list + 1] = { prefix .. ".255", Net.DISCOVERY_PORT } end
    for host, port in (os.getenv("CHII_NET_TARGETS") or ""):gmatch("([%d%.]+):(%d+)") do
        list[#list + 1] = { host, tonumber(port) }
    end
    return list
end

-- ---------------- 会话 ----------------
local Session = {}
Session.__index = Session
local sessions = setmetatable({}, { __mode = "k" })
function Net.close_all()
    for s in pairs(sessions) do pcall(s.close, s) end
end

local function new_session(role, opts)
    local s = setmetatable({ role = role, game = opts.game or "game", max = opts.max or 3, choices = opts.choices or 1,
        members = {}, state = "connecting", me = nil, count = 0, rx = clock(), ping_t = 0, seq = 0 }, Session)
    sessions[s] = true
    return s
end

local function first_free(s, slot)
    local used = {}
    for sl, m in pairs(s.members) do if sl ~= slot and m.pick then used[m.pick] = true end end
    for i = 1, s.choices do if not used[i] then return i end end
    return 1
end
local function count_members(s)
    local n = 0
    for _ in pairs(s.members) do n = n + 1 end
    s.count = n
end

function Net.host(opts)
    local l = load_libs()
    if not l then return nil, "unavailable" end
    local s = new_session("host", opts)
    local port = opts.port or Net.GAME_PORT
    local host, err
    for p = port, port + 9 do
        local ok, h = pcall(l.enet.host_create, "0.0.0.0:" .. p, s.max + 2, 2)
        if ok and h then host, s.port = h, p; break end
        err = h
    end
    if not host then sessions[s] = nil; return nil, tostring(err) end
    s.enet, s.room_name, s.me, s.state = host, safe_text(opts.name or "Room", 40), 1, "lobby"
    s.peers, s.slot_of, s.last_rx = {}, {}, {}
    s.members[1] = { pick = 1, lock = false, name = safe_text(opts.player or "", 24), hold = opts.hold and true or false }
    count_members(s)
    s.announce = new_udp(0)
    if s.announce then pcall(function() s.announce:setoption("broadcast", true) end) end
    s.announce_t = 0
    return s
end

function Net.join(opts)
    local l = load_libs()
    if not l then return nil, "unavailable" end
    local s = new_session("client", opts)
    local ok, host = pcall(l.enet.host_create, nil, 1, 2)
    if not ok or not host then sessions[s] = nil; return nil, tostring(host) end
    local ok2, peer = pcall(host.connect, host, tostring(opts.ip) .. ":" .. tostring(opts.port or Net.GAME_PORT), 2)
    if not ok2 or not peer then sessions[s] = nil; return nil, tostring(peer) end
    pcall(peer.timeout, peer, 8, 1500, 6000)
    s.enet, s.peer, s.player, s.hold = host, peer, safe_text(opts.player or "", 24), opts.hold and true or false
    s.version = opts.version   -- 只给测试用：假装是别的协议版本
    s.connect_t = clock()
    return s
end

function Session:lobby_msg()
    local m = {}
    for slot, mem in pairs(self.members) do
        m[slot] = { p = mem.pick, l = mem.lock and 1 or 0, n = mem.name, h = mem.hold and 1 or 0 }
    end
    return { k = "lobby", m = m, s = self.state, max = self.max, ch = self.choices }
end
function Session:raw_send(peer, msg, reliable)
    if not peer then return end
    peer:send(Net.encode(msg), reliable and 0 or 1, reliable and "reliable" or "unreliable")
end
function Session:raw_broadcast(msg, reliable)
    if self.role ~= "host" then return end
    self.enet:broadcast(Net.encode(msg), reliable and 0 or 1, reliable and "reliable" or "unreliable")
end
function Session:send_lobby()
    count_members(self)
    self:raw_broadcast(self:lobby_msg(), true)
    if self.on_lobby then self.on_lobby() end
end

-- 房主端：对成员的修改都走这里（自己的操作和加入方的请求同一套规则）
function Session:apply_pick(slot, i)
    local m = self.members[slot]
    i = tonumber(i)
    if not m or not i or i < 1 or i > self.choices or i ~= math.floor(i) or m.lock then return end
    for sl, o in pairs(self.members) do if sl ~= slot and o.pick == i then return end end
    m.pick = i
    self:send_lobby()
end
function Session:apply_lock(slot, on)
    local m = self.members[slot]
    if not m then return end
    if on then
        if slot ~= 1 and not (self.members[1] and self.members[1].lock) then return end
        if m.lock then return end
        m.lock = true
    else
        if slot == 1 then for _, o in pairs(self.members) do o.lock = false end
        else m.lock = false end
    end
    self:send_lobby()
end
function Session:pick(i)
    if self.role == "host" then self:apply_pick(1, i)
    elseif self.peer and self.state == "lobby" then
        self:raw_send(self.peer, { k = "pick", i = i }, true)
    end
end
function Session:lock(on)
    if self.role == "host" then self:apply_lock(1, on)
    elseif self.peer and self.state == "lobby" then self:raw_send(self.peer, { k = "lock", on = on and true or false }, true) end
end
function Session:all_locked()
    if self.role ~= "host" or self.count < 2 then return false end
    for _, m in pairs(self.members) do if not m.lock then return false end end
    return true
end
function Session:start(cfg)
    assert(self.role == "host" and self.state == "lobby", "Only the host can start from the lobby")
    self.state = "playing"
    self:raw_broadcast({ k = "start", cfg = cfg, s = "playing" }, true)
    self.enet:flush()
end

function Session:send_input(tbl, fast)
    if self.role == "client" and self.peer then self:raw_send(self.peer, { k = "in", d = tbl }, not fast) end
end
function Session:broadcast(tbl, reliable)
    self.seq = self.seq + 1
    self:raw_broadcast({ k = "st", q = self.seq, d = tbl }, reliable)
end

function Session:remove_peer(peer)
    local slot = self.slot_of[peer:index()]
    self.slot_of[peer:index()] = nil
    if not slot then return end
    self.peers[slot], self.last_rx[slot] = nil, nil
    if self.members[slot] then
        self.members[slot] = nil
        count_members(self)
        if self.state == "lobby" then self:send_lobby() end
        if self.on_leave then self.on_leave(slot) end
    end
end

function Session:handle_host(peer, msg)
    local slot = self.slot_of[peer:index()]
    if msg.k == "hello" then
        if slot then return end
        local why
        if msg.v ~= Net.VERSION then why = "version"
        elseif msg.game ~= self.game then why = "game"
        elseif self.state ~= "lobby" then why = "started"
        else
            slot = nil
            for sl = 2, self.max do if not self.members[sl] then slot = sl; break end end
            if not slot then why = "full" end
        end
        if why then
            self:raw_send(peer, { k = "reject", why = why }, true)
            peer:disconnect_later()
            return
        end
        self.slot_of[peer:index()], self.peers[slot], self.last_rx[slot] = slot, peer, clock()
        self.members[slot] = { pick = first_free(self, slot), lock = false, name = safe_text(msg.name, 24), hold = msg.hold and true or false }
        self:raw_send(peer, { k = "welcome", slot = slot, max = self.max, ch = self.choices }, true)
        self:send_lobby()
        return
    end
    if not slot then return end
    self.last_rx[slot] = clock()
    if msg.k == "pick" then self:apply_pick(slot, msg.i)
    elseif msg.k == "lock" then self:apply_lock(slot, msg.on)
    elseif msg.k == "in" then
        if self.on_input and type(msg.d) == "table" and not msg.d.ping then self.on_input(slot, msg.d) end
    elseif msg.k == "bye" then self:remove_peer(peer); peer:disconnect_later() end
end

function Session:handle_client(msg)
    self.rx = clock()
    if msg.k == "welcome" then
        self.me, self.max, self.choices, self.state = msg.slot, msg.max or 3, msg.ch or self.choices, "lobby"
    elseif msg.k == "reject" then
        self.state = "closed"
        if self.on_reject then self.on_reject(msg.why or "full") end
    elseif msg.k == "lobby" and type(msg.m) == "table" then
        self.members = {}
        for slot, m in pairs(msg.m) do
            if type(slot) == "number" and type(m) == "table" then
                self.members[slot] = { pick = tonumber(m.p), lock = m.l == 1, name = safe_text(m.n, 24), hold = m.h == 1 }
            end
        end
        self.max, self.choices = msg.max or self.max, msg.ch or self.choices
        count_members(self)
        if self.on_lobby then self.on_lobby() end
    elseif msg.k == "start" then
        self.state = "playing"
        if self.on_start then self.on_start(msg.cfg) end
    elseif msg.k == "st" then
        if (msg.q or 0) > (self.last_q or 0) or (msg.q or 0) < (self.last_q or 0) - 1000 then
            self.last_q = msg.q
            if self.on_state and type(msg.d) == "table" then self.on_state(msg.d) end
        end
    end
end

function Session:host_lost()
    if self.state == "lost" or self.state == "closed" then return end
    self.state = "lost"
    if self.on_host_lost then self.on_host_lost() end
end

function Session:update()
    if not self.enet or self.state == "closed" then return end
    local t = clock()
    for _ = 1, 128 do
        local ok, ev = pcall(self.enet.service, self.enet, 0)
        if not ok or not ev then break end
        if ev.type == "connect" then
            if self.role == "client" then
                self.rx = t
                self:raw_send(ev.peer, { k = "hello", v = self.version or Net.VERSION, game = self.game, name = self.player, hold = self.hold }, true)
            end
        elseif ev.type == "disconnect" then
            if self.role == "host" then self:remove_peer(ev.peer)
            elseif self.state == "connecting" then
                self.state = "closed"
                if self.on_reject then self.on_reject("timeout") end
            else self:host_lost() end
        elseif ev.type == "receive" then
            local msg = Net.decode(ev.data)
            if type(msg) == "table" then
                if self.role == "host" then self:handle_host(ev.peer, msg) else self:handle_client(msg) end
            end
        end
    end
    -- 心跳与超时
    if t - self.ping_t >= 0.5 then
        self.ping_t = t
        if self.role == "host" then
            self:raw_broadcast({ k = "ping" }, false)
        elseif self.peer and self.state ~= "connecting" then self:raw_send(self.peer, { k = "in", d = { ping = true } }, false) end
    end
    if self.role == "host" then
        for slot, peer in pairs(self.peers) do
            if t - (self.last_rx[slot] or t) > Net.TIMEOUT then
                pcall(peer.disconnect_now, peer)
                self:remove_peer(peer)
            end
        end
        if self.state == "lobby" and self.announce and t - self.announce_t >= 1 then
            self.announce_t = t
            local data = Net.encode({ magic = Net.MAGIC, v = Net.VERSION, game = self.game, name = self.room_name,
                n = self.count, max = self.max, port = self.port })
            for _, target in ipairs(broadcast_targets()) do pcall(self.announce.sendto, self.announce, data, target[1], target[2]) end
        end
    elseif self.state == "connecting" and t - self.connect_t > 6 then
        self.state = "closed"
        if self.on_reject then self.on_reject("timeout") end
    elseif (self.state == "lobby" or self.state == "playing") and t - self.rx > Net.TIMEOUT then
        self:host_lost()
    end
    if self.role == "host" and self.enet then pcall(self.enet.flush, self.enet) end
end

function Session:close()
    if self.state == "closed" then return end
    local was = self.state
    self.state = "closed"
    pcall(function()
        if self.role == "client" and self.peer then
            if was ~= "lost" then self:raw_send(self.peer, { k = "bye" }, true) end
            self.enet:flush()
            self.peer:disconnect_now()
        elseif self.role == "host" then
            for _, peer in pairs(self.peers) do peer:disconnect_now() end
        end
        self.enet:flush()
        self.enet:service(0)
    end)
    if self.announce then self.announce:close(); self.announce = nil end
    self.enet = nil
    sessions[self] = nil
end

return Net

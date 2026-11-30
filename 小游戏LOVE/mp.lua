-- 联机大厅界面（拉面店「郎」→ 联机比赛）。网络层在 net.lua，比赛本身在 buns.lua（Buns.new_net）。
--
-- 流程：menu（开房间 / 加入房间）→ browse（房间列表 + 手动输入 IP）→ connecting → room（选角、锁定）→ 开赛。
-- 选角规则（房主裁定，见 net.lua）：每个人从 6 个角色里选一个不重复的；房主先锁定，其他人才能锁定；
-- 全员锁定后房主按 A 开赛；空位由电脑配角补上。
--
-- ctx：G、hold()（是否按住 A 自动吃）、difficulty()/set_difficulty(n)、
--   open(scene)（切换场景）、exit(key)（回拉面店，key 是提示文字的 lang 键，可为 nil）、
--   eligible(pick)（本机选角能否参赛）、settle(result)、finish(result, reason)、name()（房间名）
local Net, Buns, UI, Sfx, L = require("net"), require("buns"), require("ui"), require("sfx"), require("lang")
local Backdrop = require("backdrop")
local MP = {}

local IP_FILE = "mp_last_ip.txt"
local function load_ip()
    local ok, data = pcall(love.filesystem.read, IP_FILE)
    local a, b, c, d = tostring(ok and data or ""):match("^(%d+)%.(%d+)%.(%d+)%.(%d+)")
    if a then return { tonumber(a), tonumber(b), tonumber(c), tonumber(d) } end
    local ip = Net.local_ip()
    local p1, p2, p3 = (ip or ""):match("^(%d+)%.(%d+)%.(%d+)%.")
    if p1 then return { tonumber(p1), tonumber(p2), tonumber(p3), 1 } end
    return { 192, 168, 1, 1 }
end
local function save_ip(t)
    pcall(love.filesystem.write, IP_FILE, table.concat(t, "."))
end

-- 角色选择：dir 方向上找下一个别人没占的编号
function MP.next_free(S, dir)
    local mine = S.members[S.me] and S.members[S.me].pick or 1
    for step = 1, S.choices do
        local i = (mine - 1 + dir * step) % S.choices + 1
        local taken = false
        for slot, m in pairs(S.members) do if slot ~= S.me and m.pick == i then taken = true end end
        if not taken then return i end
    end
    return mine
end

-- 把大厅里的成员排成三个座位：房主坐中间（座位 2），加入方依次坐左（座位 1）、右（座位 3）
function MP.build_cfg(S, difficulty)
    local chars, humans, used = {}, {}, {}
    for slot, m in pairs(S.members) do
        local seat = Buns.SEAT_OF_SLOT[slot]
        chars[seat], humans[seat] = m.pick, slot
        used[m.pick] = true
    end
    local pool = {}
    for i = 1, 5 do if not used[i] then pool[#pool + 1] = i end end   -- 电脑配角不用海獭（甜点回才登场）
    for seat = 1, 3 do
        if not chars[seat] then
            local n = love.math.random(#pool)
            chars[seat] = table.remove(pool, n)
        end
    end
    return { chars = chars, humans = humans, difficulty = difficulty }
end

function MP.new(ctx)
    local G = ctx.G
    local s = { id = "mp", kind = nil, mode = "menu", sel = 1, osel = 1, ip = load_ip(), ipf = 1, t = 0, err = nil }
    local function ui_close()
        if s.browser then s.browser:close(); s.browser = nil end
    end
    local function leave_all(key)
        ui_close()
        if s.S then s.S:close(); s.S = nil end
        ctx.exit(key)
    end
    local function begin_match(S, cfg, me)
        if not ctx.eligible(cfg.chars[me]) then leave_all("rpg.need_sleep"); return end
        ui_close()
        S.on_lobby, S.on_reject = nil, nil
        local game = Buns.new_net(G, { session = S, chars = cfg.chars, humans = cfg.humans, me = me, difficulty = cfg.difficulty },
            ctx.finish, { hold_to_eat = ctx.hold(), on_result = ctx.settle })
        ctx.open(game)
    end
    local function to_room(S)
        s.S, s.mode = S, "room"
        S.on_lobby = function() end
        S.on_start = function(cfg) begin_match(S, cfg, Buns.SEAT_OF_SLOT[S.me]) end
        S.on_host_lost = function() leave_all("mp.host_lost") end
        S.on_reject = function(why) s.mode, s.err = "error", why; S:close(); s.S = nil end
    end
    local function open_host()
        local S, why = Net.host({ game = "buns", name = ctx.name(), choices = 6, max = 3, hold = ctx.hold() })
        if not S then s.mode, s.err = "error", "unavailable"; return end
        to_room(S)
        s.hosting = true
    end
    local function connect(ip, port)
        local S, why = Net.join({ game = "buns", ip = ip, port = port, hold = ctx.hold() })
        if not S then s.mode, s.err = "error", "timeout"; return end
        s.S, s.mode, s.pending = S, "connecting", S
        S.on_reject = function(reason) s.mode, s.err = "error", reason; S:close(); s.S = nil end
        S.on_lobby = function()
            if s.mode == "connecting" then to_room(S) end
        end
        S.on_host_lost = function() s.mode, s.err = "error", "timeout"; S:close(); s.S = nil end
    end
    local function open_browse()
        s.mode, s.sel = "browse", 1
        s.browser = Net.browser()
    end

    function s:update(inp)
        self.t = self.t + 1
        if self.mode=="room" and self.S and self.S.state=="lobby" then
            local me = self.S.members[self.S.me]
            if me and me.lock and not ctx.eligible(me.pick) then
                self.S:lock(false)
                self.ineligible = true
            end
        end
        if self.S then self.S:update() end
        if self.mode=="room" and not self.S then return end   -- 开赛回调可能因本机角色状态离开房间
        if self.mode == "menu" then
            if inp.up or inp.down then self.sel = 3 - self.sel; Sfx.play("move") end
            if inp.b then Sfx.play("back"); leave_all(nil); return end
            if inp.a then
                Sfx.play("ok")
                if self.sel == 1 then open_host() else open_browse() end
            end
        elseif self.mode == "browse" then
            self.browser:update()
            local rooms = self.browser:rooms()
            local n = #rooms + 1   -- 最后一行：手动输入 IP
            if self.sel > n then self.sel = n end
            if inp.up then self.sel = (self.sel - 2) % n + 1; Sfx.play("move") end
            if inp.down then self.sel = self.sel % n + 1; Sfx.play("move") end
            if inp.b then Sfx.play("back"); ui_close(); self.mode, self.sel = "menu", 2; return end
            if inp.a then
                Sfx.play("ok")
                if self.sel <= #rooms then
                    local r = rooms[self.sel]
                    ui_close(); connect(r.ip, r.port)
                else self.mode = "ip" end
            end
        elseif self.mode == "ip" then
            if inp.left then self.ipf = (self.ipf - 2) % 4 + 1; Sfx.play("move") end
            if inp.right then self.ipf = self.ipf % 4 + 1; Sfx.play("move") end
            local step = (inp.up and 1 or 0) - (inp.down and 1 or 0) + (inp.r1 and 10 or 0) - (inp.l1 and 10 or 0)
            if step ~= 0 then self.ip[self.ipf] = (self.ip[self.ipf] + step) % 256; Sfx.play("move") end
            if inp.b then Sfx.play("back"); self.mode = "browse"; return end
            if inp.a then
                Sfx.play("ok"); save_ip(self.ip)
                ui_close(); connect(table.concat(self.ip, "."), Net.GAME_PORT)
            end
        elseif self.mode == "connecting" then
            if inp.b then Sfx.play("back"); self.S:close(); self.S = nil; open_browse() end
        elseif self.mode == "error" then
            if inp.a or inp.b then Sfx.play("back"); self.err = nil; self.mode, self.sel = "menu", 1 end
        elseif self.mode == "room" then
            local S = self.S
            if S.state == "closed" or S.state == "lost" then return end
            local me = S.members[S.me]
            if not me then return end
            if inp.b then
                Sfx.play("back")
                if me.lock then S:lock(false)
                else leave_all(nil) end
                return
            end
            if not me.lock and (inp.left or inp.right) then
                self.ineligible = nil
                local i = MP.next_free(S, inp.left and -1 or 1)
                if i ~= me.pick then S:pick(i); Sfx.play("move") end
            end
            if S.role == "host" and (inp.up or inp.down) then
                local d = (ctx.difficulty() - 1 + (inp.down and 1 or -1)) % 3 + 1
                ctx.set_difficulty(d); Sfx.play("move")
            end
            if inp.a then
                if not ctx.eligible(me.pick) then
                    self.ineligible = true; Sfx.play("wrong"); return
                end
                self.ineligible = nil
                if me.lock then
                    if S.role == "host" and S:all_locked() then
                        Sfx.play("ok")
                        local cfg = MP.build_cfg(S, ctx.difficulty())
                        S:start(cfg)
                        begin_match(S, cfg, Buns.SEAT_OF_SLOT[1])
                    else S:lock(false); Sfx.play("back") end
                else
                    local host = S.members[1]
                    if S.role == "host" or (host and host.lock) then S:lock(true); Sfx.play("ok")
                    else Sfx.play("no_money") end
                end
            end
        end
    end

    -- ---------------- 绘制 ----------------
    local function bg()
        local img = G.contest and G.contest.bg or G.img.bg_ramen
        if img then Backdrop.draw_image(img) else love.graphics.clear(0.78, 0.63, 0.43) end
    end
    local function header(title, subtitle)
        UI.panel(130, 14, 460, 92, 0.96)
        UI.fit(title, 146, 20, 3, nil, 428, "center")
        UI.fit(subtitle, 146, 70, 1, UI.C.red, 428, "center")
    end
    local function list_panel(title, rows, sel, hint, subtitle)
        header(title, subtitle)
        local h = 20 + #rows * 48
        UI.panel(130, 120, 460, h, 0.96)
        for i, row in ipairs(rows) do
            local y = 132 + (i - 1) * 48
            if i == sel then
                love.graphics.setColor(UI.C.yellow)
                love.graphics.rectangle("fill", 142, y - 4, 436, 40, 8, 8)
            end
            UI.fit(row, 156, y + 4, 2, nil, 408, "left")
        end
        UI.panel(60, 420, 600, 44, 0.97)
        UI.fit(hint, 76, 430, 1, nil, 568, "center")
    end
    local function message_panel(text, hint)
        UI.panel(90, 150, 540, 130, 0.97)
        UI.textbox(text, 120, 164, 480, 100, 2, nil, "center")
        UI.panel(60, 420, 600, 44, 0.97)
        UI.fit(hint, 76, 430, 1, nil, 568, "center")
    end
    function s:draw()
        bg()
        if self.mode == "menu" then
            list_panel(L("mp.title"), { L("mp.host"), L("mp.join") }, self.sel, L("mp.menu_hint"), L("mp.wifi_note"))
        elseif self.mode == "browse" then
            local rows = {}
            for _, r in ipairs(self.browser:rooms()) do rows[#rows + 1] = L("mp.room_row", r.name, r.n, r.max) end
            rows[#rows + 1] = L("mp.manual")
            list_panel(L("mp.browse_title"), rows, self.sel, L("mp.browse_hint"), L(#rows == 1 and "mp.searching" or "mp.wifi_note"))
        elseif self.mode == "ip" then
            header(L("mp.ip_title"), L("mp.wifi_note"))
            UI.panel(110, 130, 500, 130, 0.96)
            for i = 1, 4 do
                local x = 130 + (i - 1) * 118
                if i == self.ipf then
                    love.graphics.setColor(UI.C.yellow)
                    love.graphics.rectangle("fill", x - 4, 160, 94, 62, 8, 8)
                end
                UI.fit(tostring(self.ip[i]), x, 172, 4, nil, 86, "center")
                if i < 4 then UI.fit(".", x + 88, 172, 4, nil, 26, "center") end
            end
            UI.panel(60, 420, 600, 44, 0.97)
            UI.fit(L("mp.ip_hint"), 76, 430, 1, nil, 568, "center")
        elseif self.mode == "connecting" then
            message_panel(L("mp.connecting"), L("mp.connecting_hint"))
        elseif self.mode == "error" then
            message_panel(L("mp.err." .. tostring(self.err)), L("mp.err_hint"))
        elseif self.mode == "room" then self:draw_room() end
    end
    function s:draw_room()
        local S = self.S
        local diff = ctx.difficulty()
        UI.panel(20, 12, 680, 66, 0.96)
        UI.fit(S.role == "host" and ctx.name() or L("mp.room_of_host"), 36, 16, 2, nil, 648, "center")
        local ip = Net.local_ip()
        UI.fit(S.role == "host" and L("mp.ip_line", ip or "?") .. "   " .. L("mp.wifi_note") or L("mp.wifi_note"), 36, 50, 1, UI.C.red, 648, "center")
        local order = { 2, 1, 3 }   -- 左、中、右：和比赛里的座位一致
        for pos, slot in ipairs(order) do
            local x = 20 + (pos - 1) * 232
            local m = S.members[slot]
            UI.panel(x, 90, 216, 270, m and 0.96 or 0.8)
            if slot == S.me then
                love.graphics.setColor(UI.C.yellow)
                love.graphics.setLineWidth(5)
                love.graphics.rectangle("line", x + 3, 93, 210, 264, 10, 10)
            end
            local role = slot == 1 and L("mp.you_host") or m and L("mp.player") or L("mp.empty")
            if m then role = role .. (slot == S.me and " · " .. L("mp.you") or "") end
            UI.fit(role, x + 10, 98, 2, nil, 196, "center")
            if m and m.pick then
                local c = G.contest and G.contest.chars[m.pick]
                local img = c and c.still or (G.chars[m.pick] or {}).img
                if img then
                    love.graphics.setColor(1, 1, 1, 1)
                    UI.char(img, x + 108, 274, 0.8)
                end
                UI.fit(L.line(m.pick, "name"), x + 10, 280, 2, UI.C.ink, 196, "center")
                UI.fit(L(m.lock and "mp.status_locked" or "mp.status_picking"), x + 10, 314, 2,
                    m.lock and UI.C.green or { 0.5, 0.5, 0.5 }, 196, "center")
            else
                UI.fit(L("mp.cpu"), x + 10, 210, 2, { 0.5, 0.5, 0.5 }, 196, "center")
                UI.fit(L("mp.cpu_note"), x + 10, 244, 1, { 0.5, 0.5, 0.5 }, 196, "center")
            end
        end
        local me = S.members[S.me]
        local hint
        if S.role == "host" then
            if me and me.lock then hint = S:all_locked() and "mp.hint.host_start" or "mp.hint.host_wait"
            else hint = "mp.hint.host_pick" end
        else
            if me and me.lock then hint = "mp.hint.locked"
            elseif S.members[1] and S.members[1].lock then hint = "mp.hint.pick"
            else hint = "mp.hint.client_wait_host" end
        end
        UI.panel(20, 370, 680, 48, 0.96)
        UI.fit(S.role == "host" and L("mp.diff_line", L("buns.difficulty." .. Buns.DIFFICULTIES[diff].id)) or L("mp.fill_note"),
            36, 380, 2, nil, 648, "center")
        UI.panel(20, 424, 680, 44, 0.97)
        UI.fit(L(self.ineligible and "rpg.need_sleep" or hint), 36, 434, 1, nil, 648, "center")
    end
    return s
end
return MP

-- CHII_TEST=mp：局域网联机专项。tests/run.py 的 mp 模式会按场景启动一个或三个 LÖVE 进程（127.0.0.1），
-- 每个进程各自一份存档，用 CHII_MP_ROLE / CHII_MP_SCENARIO 区分：
--   unit      单进程：net.lua 的协议规则（编码、发现、满员、选角互斥、锁定顺序、开赛、输入/快照、掉线、超时、版本）
--   full      host + c1 + c2：走真实界面开房、发现、加入、选角、锁定、开赛，完整三回合，结算/颁奖/奖励
--   drop      host + c1 + c2：c2 在第 1 回合用暂停菜单离开，c1 在第 2 回合被强杀（无告别包）→ 房主让 AI 接管并打完
--   hostdrop  host + c1 + c2：房主在第 1 回合被强杀 → 两个客户端回拉面店并提示「房主断开」，金币不变
-- 每个进程把关键数字写进 result.txt（INTER/FINAL/DONE 行），跨进程一致性由 run.py 里的 check_mp_results 核对。
local Net, Buns, Family, Economy = require("net"), require("buns"), require("family"), require("economy")
local M = {}

local function env(k, d) return os.getenv(k) or d end
local function seats_line(s, field)
    local t = {}
    for seat = 1, 3 do
        local v = s.racers[seat][field]
        t[#t + 1] = type(v) == "table" and table.concat(v, "/") or tostring(v)
    end
    return table.concat(t, ",")
end

-- ---------------- 单进程协议测试 ----------------
local function unit(ctx)
    -- 六个选角 × 三个照顾角色，结算通过 share，主角本人/配角回当前照顾角色。
    for carer=1,3 do for pick=1,6 do
        local f=Family.new(0);f.current=carer
        local recipient=Economy.net_recipient(f,pick)
        assert(recipient==(pick<=3 and pick or carer))
        local calls,share=0,Economy.share
        Economy.share=function(...) calls=calls+1;return share(...) end
        local n=require('pet').after_buns(f.pets[recipient],{score=20000,won=true},f,{recipient})
        Economy.share=share
        assert(calls==1 and n==Economy.contest(20000,true) and Economy.total(f)==n)
        for i,p in ipairs(f.pets) do assert(p.coins==(i==recipient and n or 0),'selected wallet mapping') end
    end end
    ctx.log('mp wallet mapping: 6 picks × 3 carers, shared payout once into selected local wallet=OK')
    do
        local G,f=ctx.G,ctx.family
        local ctx_mp = G.mp_context()
        local MP = require('mp')
        local lobby=MP.new(ctx_mp)
        local me = {pick=2,lock=false}
        local S = {role='host',state='lobby',me=1,choices=6,members={me,{pick=3,lock=true}},starts=0}
        function S:update() end
        function S:lock(on) me.lock=on end
        function S:all_locked() return me.lock end
        function S:start() self.starts=self.starts+1 end
        lobby.mode,lobby.S='room',S
        local p=f.pets[2]
        p.sleeping=true; lobby:update({a=true}); assert(not me.lock and lobby.ineligible)
        p.sleeping,p.needs_rest=false,true; lobby:update({a=true}); assert(not me.lock)
        p.needs_rest,p.energy=nil,9; lobby:update({a=true}); assert(not me.lock)
        p.energy=10; lobby:update({a=true}); assert(me.lock and not lobby.ineligible)
        p.needs_rest=true; lobby:update({a=true}); assert(not me.lock and S.starts==0)
        assert(ctx_mp.eligible(6), 'Supporting character uses the carer eligibility')
        p.needs_rest,p.energy=nil,90
    end
    local socket = require("socket")
    local function pump(list, seconds, until_fn)
        local t0 = love.timer.getTime()
        repeat
            for _, x in ipairs(list) do if x.update then x:update() end end
            if until_fn and until_fn() then return true end
            socket.sleep(0.004)
        until love.timer.getTime() - t0 > seconds
        return until_fn == nil or until_fn()
    end
    -- 1. 编码
    local sample = { a = 1, b = -2.5, c = "x:y;{}", d = { 1, 2, { z = true, w = false } }, [7] = "seven", e = 1e12, f = 0.1 }
    local back = Net.decode(Net.encode(sample))
    assert(back and back.a == 1 and back.b == -2.5 and back.c == "x:y;{}" and back.d[3].z == true and back.d[3].w == false
        and back[7] == "seven" and back.e == 1e12 and back.f == 0.1, "encode/decode roundtrip")
    for _, bad in ipairs({ "", "{", "i;", "s5:ab", "{i1;}", "Q", "i1;x", string.rep("{", 20) .. string.rep("}", 20) }) do
        assert(Net.decode(bad) == nil, "malformed packet rejected: " .. bad)
    end
    ctx.log("encode/decode roundtrip + malformed packets rejected=OK")

    -- 2. 发现
    local H = assert(Net.host({ game = "buns", name = "吉伊的房间", choices = 6, max = 3 }))
    local B = Net.browser()
    assert(pump({ H, B }, 4, function() B:update(); return #B:rooms() >= 1 end), "browser finds the room by UDP broadcast")
    local room = B:rooms()[1]
    assert(room.name == "吉伊的房间" and room.n == 1 and room.max == 3 and room.port == H.port and room.game == "buns")
    ctx.log("discovery: room '" .. room.name .. "' " .. room.n .. "/" .. room.max .. " port " .. room.port .. "=OK")

    -- 3. 加入、满员
    local clients = {}
    local rejected
    for n = 1, 3 do
        local C = assert(Net.join({ game = "buns", ip = "127.0.0.1", port = H.port, hold = n == 2 }))
        C.on_reject = function(why) rejected = why end
        clients[n] = C
        pump({ H, B, unpack(clients) }, 2, function() return n == 3 or C.me ~= nil end)
    end
    pump({ H, unpack(clients) }, 1)
    assert(clients[1].me == 2 and clients[2].me == 3 and H.count == 3, "slots 2 and 3 assigned, host sees 3 members")
    assert(rejected == "full" and clients[3].state == "closed", "4th player rejected: room is full")
    assert(H.members[3].hold == true and H.members[2].hold == false, "hold flag travels with the member")
    local picks = {}
    for slot = 1, 3 do assert(not picks[H.members[slot].pick], "unique default picks"); picks[H.members[slot].pick] = true end
    assert(clients[1].members[3].pick == H.members[3].pick, "clients see the same lobby")
    B:update(); assert(B:rooms()[1].n == 3 or pump({ H, B }, 2.5, function() B:update(); return B:rooms()[1] and B:rooms()[1].n == 3 end))

    -- 4. 选角互斥、锁定顺序
    local c1, c2 = clients[1], clients[2]
    local host_pick = H.members[1].pick
    c1:pick(host_pick); pump({ H, c1, c2 }, 0.6)
    assert(H.members[2].pick ~= host_pick, "taking an occupied character is refused by the host")
    c1:pick(5); pump({ H, c1, c2 }, 1, function() return H.members[2].pick == 5 and c2.members[2] and c2.members[2].pick == 5 end)
    assert(H.members[2].pick == 5 and c2.members[2].pick == 5, "free character accepted and broadcast")
    c2:pick(5); pump({ H, c1, c2 }, 0.6)
    assert(H.members[3].pick ~= 5, "second player cannot take the same character")
    c1:lock(true); pump({ H, c1, c2 }, 0.6)
    assert(not H.members[2].lock, "clients cannot lock before the host")
    H:lock(true); c1:lock(true); c2:lock(true)
    pump({ H, c1, c2 }, 1, function() return H:all_locked() and c2.members[2] and c2.members[2].lock end)
    assert(H:all_locked() and c2.members[2].lock, "everyone locked")
    c1:pick(1); pump({ H, c1, c2 }, 0.6)
    assert(H.members[2].pick == 5, "locked members cannot change character")
    H:lock(false); pump({ H, c1, c2 }, 0.8)
    assert(not H.members[1].lock and not H.members[2].lock and not H.members[3].lock and not c1.members[2].lock,
        "host unlock clears every lock")
    H:lock(true); c1:lock(true); c2:lock(true)
    pump({ H, c1, c2 }, 1, function() return H:all_locked() end)
    ctx.log("pick exclusion + lock order + host-unlock reset=OK")

    -- 5. 开赛、拒绝迟到者
    local got = {}
    c1.on_start = function(cfg) got[1] = cfg end
    c2.on_start = function(cfg) got[2] = cfg end
    local cfg = { chars = { [1] = 2, [2] = 1, [3] = 6 }, humans = { [1] = 2, [2] = 1, [3] = 3 }, difficulty = 2 }
    H:start(cfg)
    pump({ H, c1, c2 }, 1, function() return got[1] and got[2] end)
    assert(got[1] and got[1].chars[3] == 6 and got[2].humans[2] == 1 and got[2].difficulty == 2, "start config delivered to both clients")
    assert(c1.state == "playing" and H.state == "playing")
    local late; local L1 = assert(Net.join({ game = "buns", ip = "127.0.0.1", port = H.port }))
    L1.on_reject = function(why) late = why end
    pump({ H, c1, c2, L1 }, 2, function() return late end)
    assert(late == "started", "players cannot join a running match")

    -- 6. 输入上行、快照下行
    local inputs = {}
    H.on_input = function(slot, d) inputs[#inputs + 1] = { slot, d.t } end
    c1:send_input({ t = "p" }); c2:send_input({ t = "d", on = true, hold = true }, true)
    pump({ H, c1, c2 }, 1, function() return #inputs >= 2 end)
    assert(#inputs == 2, "inputs reach the host with the sender's slot")
    local snaps = { {}, {} }
    c1.on_state = function(d) snaps[1][#snaps[1] + 1] = d.n end
    c2.on_state = function(d) snaps[2][#snaps[2] + 1] = d.n end
    for n = 1, 20 do H:broadcast({ n = n }, n % 5 == 0); pump({ H, c1, c2 }, 0.01) end
    pump({ H, c1, c2 }, 0.5, function() return #snaps[1] >= 20 and #snaps[2] >= 20 end)
    for k = 1, 2 do
        assert(#snaps[k] >= 16, "most unreliable snapshots arrive on loopback")
        for i = 2, #snaps[k] do assert(snaps[k][i] > snaps[k][i - 1], "snapshots never go backwards") end
    end
    ctx.log("lobby start + late join refused + input up / snapshot down=OK (" .. #snaps[1] .. "/20 and " .. #snaps[2] .. "/20 snapshots)")

    -- 7. 掉线：c1 正常离开；c2 静默消失（超时）
    local left = {}
    H.on_leave = function(slot) left[#left + 1] = slot end
    c1:close()
    pump({ H, c2 }, 1.5, function() return #left >= 1 end)
    assert(left[1] == 2 and H.count == 2, "graceful leave reported to the host")
    local old_timeout = Net.TIMEOUT
    Net.TIMEOUT = 1.5
    local t0 = love.timer.getTime()
    pump({ H }, 5, function() return #left >= 2 end)   -- c2 不再 update：房主收不到它的心跳
    assert(left[2] == 3 and love.timer.getTime() - t0 < 4.5, "silent client detected by heartbeat timeout")
    Net.TIMEOUT = old_timeout
    ctx.log("client graceful leave + silent timeout detection=OK")
    c2:close(); H:close()

    -- 8. 房主掉线（正常关闭 / 静默消失）
    local H2 = assert(Net.host({ game = "buns", name = "r2", choices = 6, max = 3 }))
    local C = assert(Net.join({ game = "buns", ip = "127.0.0.1", port = H2.port }))
    pump({ H2, C }, 2, function() return C.me ~= nil end)
    local lost = 0
    C.on_host_lost = function() lost = lost + 1 end
    H2:close()
    pump({ C }, 3, function() return lost > 0 end)
    assert(lost == 1 and C.state == "lost", "client notices a closing host")
    C:close()
    local H3 = assert(Net.host({ game = "buns", name = "r3", choices = 6, max = 3 }))
    local C3 = assert(Net.join({ game = "buns", ip = "127.0.0.1", port = H3.port }))
    pump({ H3, C3 }, 2, function() return C3.me ~= nil end)
    lost = 0
    C3.on_host_lost = function() lost = lost + 1 end
    Net.TIMEOUT = 1.5
    pump({ C3 }, 4, function() return lost > 0 end)    -- H3 不再 update
    Net.TIMEOUT = old_timeout
    assert(lost == 1, "client notices a silent host")
    C3:close(); H3:close()
    ctx.log("host loss (graceful + silent)=OK")

    -- 9. 版本不一致
    local H4 = assert(Net.host({ game = "buns", name = "r4", choices = 6, max = 3 }))
    local C4 = assert(Net.join({ game = "buns", ip = "127.0.0.1", port = H4.port, version = Net.VERSION + 98 }))
    local why
    C4.on_reject = function(w) why = w end
    pump({ H4, C4 }, 2, function() return why end)
    assert(why == "version", "different protocol versions are refused")
    local C5 = assert(Net.join({ game = "other", ip = "127.0.0.1", port = H4.port }))
    C5.on_reject = function(w) why = w end
    pump({ H4, C5 }, 2, function() return why == "game" end)
    assert(why == "game", "different games are refused")
    C4:close(); C5:close(); H4:close(); B:close()
    -- 连不上：端口没人听
    local C6 = assert(Net.join({ game = "buns", ip = "127.0.0.1", port = 49999 }))
    local timeout
    C6.on_reject = function(w) timeout = w end
    pump({ C6 }, 9, function() return timeout end)
    assert(timeout == "timeout", "joining a dead address reports timeout")
    ctx.log("version/game mismatch + dead address refused=OK")
    -- 真实联机结果在 22 点前结算一次，收尾关闭会话，未完成不发奖。
    local G,f=ctx.G,ctx.family
    local old_now,old_offset=G.test_now,G.time_offset
    local last={};for i,p in ipairs(f.pets) do last[i]=p.last;p.sleeping=true end
    G.test_now=os.time({year=2026,month=3,day=15,hour=22});G.time_offset=0
    for _,p in ipairs(f.pets) do p.last=G.test_now end
    f.goals={day='2026-03-15',list={{id='cook',base=0},{id='meal',base=0},{id='bath',base=0}}}
    local before=Economy.total(f);local wallets={};for i,p in ipairs(f.pets) do wallets[i]=p.coins end
    local closed=0
    local session={role='host',members={{pick=2}},close=function() closed=closed+1 end}
    local mp=G.mp_context()
    local match=Buns.new_net(G,{session=session,chars={1,2,3},humans={[2]=1},me=2},mp.finish,{on_result=mp.settle})
    match:start_playing()
    match.racers[2].score=40000
    match:finish(); match:finish()
    local reward=Economy.contest(match.result.score,true)
    assert(f.pets[2].coins==wallets[2]+reward and Economy.total(f)==before+reward,'Completed match pays selected wallet immediately')
    G.mp_context().open(match)
    assert(G.enforce_bedtime() and closed==1)
    assert(not G.enforce_bedtime() and Economy.total(f)==before+reward,'Bedtime reward paid once')
    local unfinished=setmetatable({net={close=function() closed=closed+1 end},on_done=function() error('Unfinished match cannot pay') end},Buns)
    G.mp_context().open(unfinished);assert(G.enforce_bedtime() and closed==2 and Economy.total(f)==before+reward)
    G.test_now,G.time_offset=old_now,old_offset
    for i,p in ipairs(f.pets) do p.sleeping=false;p.last=last[i] end
    ctx.log('mp bedtime: completed selected-wallet reward exactly once / unfinished no reward / original session closed=OK')

end

-- ---------------- 多进程场景 ----------------
local function enter_mp(ctx)
    local sc = ctx.ramen()
    assert(sc.place and sc.place.name == "place.ramen", "ramen shop opened")
    for i, o in ipairs(sc.place.opts) do if o[1] == "option.mp" then sc.osel = i end end
    assert(sc.place.opts[sc.osel][1] == "option.mp", "ramen shop lists the linked contest")
end

function M.new(ctx)
    local role, scenario = env("CHII_MP_ROLE", "unit"), env("CHII_MP_SCENARIO", "full")
    local self = { f = 0 }
    local G, family = ctx.G, ctx.family
    local before, wallets = Economy.total(family), {}
    for i,p in ipairs(family.pets) do wallets[i]=p.coins end
    local function wait(n) for _ = 1, n or 1 do coroutine.yield() end end
    local function wait_until(fn, frames, what)
        for _ = 1, frames do if fn() then return end coroutine.yield() end
        error("timeout waiting for " .. what)
    end
    local function press(k) ctx.press(k); wait(2) end
    local function S() return ctx.scene().S or ctx.scene().net end
    local record_dir, t0, last_rec = os.getenv("CHII_MP_RECORD"), tonumber(env("CHII_MP_T0", "0")), -1
    local fps = tonumber(env("CHII_MP_FPS", "20"))

    local function play(period, hold)
        -- 一直打到颁奖台；返回颁奖台上的 scene
        local last_round, last_phase = 0, nil
        while true do
            local s = ctx.scene()
            if s.done or s.phase == "closed" then return s end
            if s.phase == "playing" then
                if hold then ctx.hold(true) end
                if not hold and period and s.round_elapsed % period == 0 then ctx.press("a") end
            end
            if s.phase == "intermission" and s.phase_f >= 45 and not self["inter" .. s.round] then
                self["inter" .. s.round] = true
                ctx.log(string.format("INTER %d scores=%s bites=%s", s.round, seats_line(s, "score"), seats_line(s, "total_bites")))
                ctx.shot("inter_" .. s.round)
            end
            if s.phase == "playing" and s.round == 1 and s.round_elapsed == 700 then ctx.shot("playing_r1") end
            -- 打开 START 系统菜单时比赛不能停表（别人还在吃）：菜单开着 60 帧，回合时间必须照常走
            if role == "c1" and scenario == "full" and s.phase == "playing" and s.round == 1 and s.round_elapsed >= 200 and not self.menu_done then
                self.menu_done = true
                local before = s.round_elapsed
                ctx.press("start"); wait(3)
                assert(ctx.ui().menu == "pause", "START opens the system menu")
                wait(60)
                assert(ctx.scene().round_elapsed >= before + 50, "linked contest keeps running behind the START menu")
                ctx.press("start"); wait(3)
                assert(ctx.ui().menu == nil)
                ctx.log("START menu does not pause the linked contest=OK")
            end
            if s.phase == "podium" and s.phase_f >= 5 then return s end
            if scenario == "drop" or scenario == "hostdrop" then
                local hook = self.hook
                if hook and hook(s) then return s end
            end
            coroutine.yield()
        end
    end
    local function finish_podium(s)
        local r = s.result
        assert(r, "result exists on the podium")
        -- 分数 = 各份数 × 点数；名次来自分数
        local total = 0
        for kind, f in ipairs(Buns.FOODS) do total = total + r.counts[kind] * f.points end
        assert(total == r.score and r.score == s.racers[s.me].score, "result score matches counts")
        local chars = {}
        for seat = 1, 3 do assert(not chars[s.racers[seat].char], "characters are unique at the table"); chars[s.racers[seat].char] = true end
        assert(r.char==s.racers[s.me].char,'result preserves selected character')
        local recipient=require('economy').net_recipient(family,r.char)
        assert(Economy.total(family)==before+r.coins,'Reward is paid before leaving the podium')
        ctx.log(string.format("FINAL role=%s me=%d chars=%s scores=%s ranks=%s rank=%d won=%s coins=%d snaps=%d frames=%d",
            role, s.me, seats_line(s, "char"), seats_line(s, "score"), table.concat({ s.result.ranks[1], s.result.ranks[2], s.result.ranks[3] }, ","),
            r.rank, tostring(r.won), r.coins, s.snap_count or 0, s.f))
        ctx.shot("podium_" .. role)
        wait_until(function() return ctx.scene().phase_f >= Buns.PODIUM_WAIT end, 400, "podium A")
        for _ = 1, 20 do
            press("a")
            if ctx.scene().place then break end
        end
        wait_until(function() return ctx.scene().place and ctx.scene().place.name == "place.ramen" end, 200, "back to the ramen shop")
        assert(require("economy").total(family) == before + r.coins, "reward paid once into this save: " .. require("economy").total(family) .. " vs " .. before .. "+" .. r.coins)
        assert(require("economy").total(ctx.reload()) == require("economy").total(family), "reward saved")
        for i,p in ipairs(family.pets) do assert(p.coins==wallets[i]+(i==recipient and r.coins or 0),'reward goes to selected character wallet') end
        ctx.log(string.format("DONE role=%s coins=%d", role, require("economy").total(family)))
    end

    local function host_open()
        enter_mp(ctx); press("a")
        assert(ctx.scene().id == "mp" and ctx.scene().mode == "menu")
        press("a")
        assert(ctx.scene().mode == "room" and S().role == "host", "host opens the room")
    end
    local function client_join()
        enter_mp(ctx); press("a")
        press("down"); press("a")
        assert(ctx.scene().mode == "browse")
        wait_until(function() return #ctx.scene().browser:rooms() >= 1 end, 60 * 40, "room discovery")
        ctx.log("DISCOVERED " .. ctx.scene().browser:rooms()[1].name .. " ip=" .. ctx.scene().browser:rooms()[1].ip)
        ctx.shot("browse")
        ctx.scene().sel = 1; press("a")
        wait_until(function() return ctx.scene().mode == "room" end, 60 * 15, "joining the room")
        assert(S().me == 2 or S().me == 3)
    end

    local body
    if scenario == "full" or scenario == "drop" or scenario == "hostdrop" then
        function body()
            wait(5)
            if role == "host" then
                host_open()
                wait_until(function() return S().count == 3 end, 60 * 60, "both players")
                ctx.shot("room_waiting")
                -- 房主先挑一个别人没有的角色（按键走真实 UI）
                local before_pick = S().members[1].pick
                press("right")
                assert(S().members[1].pick ~= before_pick, "host changes character with the d-pad")
                local seen = {}
                for slot = 1, 3 do local p = S().members[slot].pick; assert(not seen[p], "unique picks in the lobby"); seen[p] = true end
                wait(40)
                press("a")   -- 锁定
                assert(S().members[1].lock)
                wait_until(function() return S():all_locked() end, 60 * 30, "clients to lock")
                ctx.shot("room_all_locked")
                do local t = {}; for slot = 1, 3 do local m = S().members[slot]; t[#t + 1] = slot .. ":" .. tostring(m and m.pick) .. (m and m.lock and "L" or "") end
                   ctx.log("LOBBY " .. table.concat(t, " ")) end
                press("a")   -- 开赛
                wait_until(function() return ctx.scene().net ~= nil end, 60, "match scene")
                ctx.log("MATCH host chars=" .. seats_line(ctx.scene(), "char") .. " picks=" .. S().members[1].pick .. "," .. S().members[2].pick .. "," .. S().members[3].pick)
                if scenario == "drop" then
                    self.hook = function(s)
                        if s.taken_over == 1 and not self.t1 then
                            self.t1 = true; self.score_at = {}
                            for seat = 1, 3 do self.score_at[seat] = s.racers[seat].score end
                            ctx.log("TAKEOVER1 round=" .. s.round .. " re=" .. s.round_elapsed)
                        end
                        if s.taken_over == 2 and not self.t2 then
                            self.t2 = true; ctx.log("TAKEOVER2 round=" .. s.round .. " re=" .. s.round_elapsed); ctx.shot("takeover")
                        end
                    end
                elseif scenario == "hostdrop" then
                    self.hook = function(s)
                        if s.phase == "playing" and s.round == 1 and s.round_elapsed >= 400 then
                            ctx.log("HOST HARD EXIT"); ctx.finish(0); os.exit(0)
                        end
                    end
                end
                local s = play(8, false)
                if scenario == "drop" then
                    assert(s.taken_over == 2, "both missing players were taken over by AI")
                    local ai = 0
                    for seat = 1, 3 do if not s.humans[seat] then ai = ai + 1 end end
                    assert(ai == 2)
                    for seat = 1, 3 do if not s.humans[seat] then assert(s.racers[seat].score > 0, "AI seat scores") end end
                end
                finish_podium(s)
            else
                if role == "c2" then family.contest_hold = true end   -- 比赛按住 A 自动吃（进房前设置，开赛时读取）
                client_join()
                ctx.shot("room_" .. role)
                local sc = ctx.scene()
                local me = S().members[S().me]
                -- 房主没锁定前，加入方锁不上
                press("a"); wait(40)
                assert(not S().members[S().me].lock, "client cannot lock before the host")
                if role == "c2" then
                    -- 绕过界面直接向房主要一个已被占用的角色：房主拒绝
                    local host_pick = S().members[1].pick
                    S():pick(host_pick); wait(40)
                    assert(S().members[S().me].pick ~= host_pick, "host refuses an occupied character")
                    -- 用方向键一直选到海獭（第 6 个角色），联机里不限甜点回
                    for _ = 1, 8 do
                        if S().members[S().me].pick == 6 then break end
                        press("right"); wait(20)   -- 等房主确认后再按下一次（界面按「最新确认的选择」算下一个空位）
                    end
                    ctx.log("C2 pick=" .. S().members[S().me].pick)
                end
                wait_until(function() return S().members[1] and S().members[1].lock end, 60 * 60, "host to lock")
                press("a")
                wait_until(function() return S().members[S().me].lock end, 60, "my lock")
                ctx.shot("room_locked_" .. role)
                wait_until(function() return ctx.scene().net ~= nil end, 60 * 60, "match start")
                local s0 = ctx.scene()
                ctx.log("MATCH " .. role .. " me=" .. s0.me .. " chars=" .. seats_line(s0, "char"))
                if scenario == "drop" then
                    self.hook = function(s)
                        if role == "c2" and s.phase == "playing" and s.round == 1 and s.round_elapsed >= 300 and not self.left then
                            self.left = true
                            ctx.press("b"); wait(3); ctx.press("down"); wait(3); ctx.press("a"); wait(3)
                            return true
                        end
                        if role == "c1" and s.phase == "playing" and s.round == 2 and s.round_elapsed >= 300 then
                            ctx.log("C1 HARD EXIT"); ctx.finish(0); os.exit(0)
                        end
                    end
                elseif scenario == "hostdrop" then
                    self.hook = function(s)
                        if s.done then return true end
                    end
                end
                if scenario == "hostdrop" then
                    -- 房主被强杀：5 秒内回到拉面店，提示「房主断开」，金币不变
                    local coins = require("economy").total(family)
                    wait_until(function() return ctx.scene().place and ctx.scene().place.name == "place.ramen" end, 60 * 40, "host-lost return")
                    local m = ctx.message()
                    assert(m and m.key == "mp.host_lost", "toast says the host disconnected")
                    assert(require("economy").total(family) == coins, "no coins lost")
                    ctx.shot("host_lost_" .. role)
                    ctx.log("HOSTLOST role=" .. role .. " coins=" .. require("economy").total(family))
                    return
                end
                local s = play(role == "c1" and 7 or 9, role == "c2")
                if scenario == "drop" and role == "c2" then
                    wait_until(function() return ctx.scene().place and ctx.scene().place.name == "place.ramen" end, 200, "leave")
                    assert(require("economy").total(family) == 100, "leaving a match costs nothing")
                    ctx.log("LEFT role=c2 coins=" .. require("economy").total(family))
                    return
                end
                finish_podium(s)
            end
        end
    end

    local co
    local started = false
    function self:before()
        self.f = self.f + 1
        if role == "unit" then
            unit(ctx); ctx.log("mp unit=OK"); ctx.finish(0); return
        end
        if not co then co = coroutine.create(body) end
        if coroutine.status(co) == "dead" then
            if not self.finished then self.finished = true; ctx.finish(0) end
            return
        end
        local ok, err = coroutine.resume(co)
        if not ok then error(debug.traceback(co, tostring(err)), 0) end
        if coroutine.status(co) == "dead" and not self.finished then
            self.finished = true; ctx.log("mp " .. role .. "/" .. scenario .. "=OK"); ctx.finish(0)
        end
    end
    function self:after_draw()
        if record_dir and t0 > 0 then
            local idx = math.floor((require("socket").gettime() - t0) * fps)
            if idx >= 0 and idx ~= last_rec then
                last_rec = idx
                ctx.shot(string.format("rec_%05d", idx))
            end
        end
    end
    return self
end
return M

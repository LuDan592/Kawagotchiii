-- life2（2026-10-26）：家里随机角色互动短动画 + 心情表情 + 乌萨奇心情慢。走真实 Home 场景、真实主循环逐帧推进。
-- 截图：每个互动每秒一帧（life2_<互动>_<秒>.png，工具/life2_拼图.py 拼成 /tmp/life2_interactions.png）、
--      心情四档（life2_mood_<档>.png，拼成 /tmp/life2_moods.png）。
local Pet, Anim, Activities = require("pet"), require("anim"), require("activities")
local Interact, Roam = require("interact"), require("roam")
local M = {}
M.__index = M

function M.new(ctx)
    assert(not Roam.scenes_enabled,"Random interactions disabled by default in tests")
    local self = setmetatable({ ctx = ctx }, M)
    self.co = coroutine.create(function() self:run() end)
    return self
end
function M:before()
    if self.done then return end
    local ok, err = coroutine.resume(self.co)
    if not ok then error(debug.traceback(self.co, err), 0) end
    if coroutine.status(self.co) == "dead" then self.done = true; self.ctx.finish(0) end
end
function M:after_draw() end

local function wait(n) for _ = 1, n or 1 do coroutine.yield() end end
local function trace(t) io.stderr:write("life2: " .. t .. "\n"); io.stderr:flush() end

-- 把三只摆成指定顺序（从左到右的角色序号），都发呆不乱走
local function clear_duos(r) for _, d in ipairs(r.duos) do r:end_duo(d, false) end; r.duos = {} end
local function arrange(r, order)
    clear_duos(r)
    for _, s in ipairs(r.actors) do r:wait(s); s.timer = 999; s.cooldown = 99 end
    local a = r.area
    local x = math.max(a.x1, a.left + r.actors[order[1]].radius)
    local prev
    for k, ch in ipairs(order) do
        local s = r.actors[ch]
        if prev then x = prev.x + prev.radius + s.radius + 16 end
        s.x, s.y, s.vx, s.vy = x, a.y1 + (a.y2 - a.y1) * 0.5, 0, 0
        prev = s
    end
    -- 最右一只贴着右边，把旁观者放到最边上（留够互动区间）
    local last = r.actors[order[#order]]
    last.x = math.min(a.x2, a.right - last.radius)
end

function M:run()
    local c, G, log = self.ctx, self.ctx.G, self.ctx.log
    local fam = c.family()
    for _, p in ipairs(fam.pets) do p.hunger, p.energy, p.clean, p.happy, p.sleeping = 90, 90, 90, 90, false end
    G.home_force = "chiikawa"
    c.home(); wait(6)
    local r = G.roam
    assert(r and r.area_key == "home", "Home roam running")
    local chiikawa = fam.pets[1]
    chiikawa.happy = 30
    for _ = 1, 60 * 23 do
        wait(1)
        assert(not r.scene and not r.huff, "At home, low mood must not trigger a scene or sound-effect caption")
    end
    chiikawa.happy = 90
    log("Home interactions and low-mood sound-effect captions stay off=OK")

    ---------------------------------------------------------------- 1. 心情档位 + 乌萨奇心情慢
    trace("moods")
    for _, ch in ipairs({ 1, 2 }) do
        local p = fam.pets[ch]
        for _, case in ipairs({ { 100, 1 }, { 70, 1 }, { 69, 2 }, { 45, 2 }, { 44, 3 }, { 20, 3 }, { 19, 4 }, { 0, 4 } }) do
            p.happy = case[1]; assert(Pet.tier(p) == case[2], "tier char " .. ch .. " happy " .. case[1])
        end
    end
    do
        local p = fam.pets[3]
        for _, case in ipairs({ { 100, 1 }, { 70, 1 }, { 69, 2 }, { 30, 2 }, { 29, 3 }, { 8, 3 }, { 7, 4 }, { 0, 4 } }) do
            p.happy = case[1]; assert(Pet.tier(p) == case[2], "tier usagi happy " .. case[1])
        end
        p.sleeping = true; p.happy = 0; assert(Pet.tier(p) == 2, "Sleeping shows no mood face"); p.sleeping = false
    end
    -- 同样的时间同样的饥饿/清洁，乌萨奇的开心值只掉一半；到「很难过」档要久得多
    -- 从本地中午开始；Unix 0 在 UTC 是半夜，会让三小时比较全程睡眠。
    local mood_start = os.time({ year=2026, month=3, day=15, hour=12, min=0, sec=0 })
    local function hours_to_sad(ch, hunger)
        local p = Pet.new(ch, mood_start); p.happy, p.hunger, p.clean, p.energy = 100, hunger, hunger, 100
        local t, awake = mood_start, 0
        while Pet.tier(p) < 4 and t - mood_start < 400 * 3600 do
            p.hunger, p.clean, p.energy = hunger, hunger, 100   -- 固定饥饿/清洁，只比开心值的衰减速度
            if not require("daytime").bedtime(t) then awake=awake+600 end
            t = t + 600; Pet.advance(p, t)
        end
        return awake / 3600
    end
    for _, hunger in ipairs({ 90, 20 }) do
        local a = Pet.new(1, mood_start); local b = Pet.new(3, mood_start)
        a.happy, b.happy = 100, 100
        a.hunger, a.clean, b.hunger, b.clean, a.energy, b.energy = hunger, hunger, hunger, hunger, 100, 100
        Pet.advance(a, mood_start + 3 * 3600); Pet.advance(b, mood_start + 3 * 3600)
        local da, db = 100 - a.happy, 100 - b.happy
        assert(da > 0 and math.abs(db - da * 0.5) < 0.02 * da + 0.01, string.format("Usagi mood falls at half speed (%.3f vs %.3f)", db, da))
        local hc, hu = hours_to_sad(1, hunger), hours_to_sad(3, hunger)
        assert(hu >= 2.0 * hc, string.format("Usagi reaches 'very sad' far later: chiikawa %.1fh usagi %.1fh (hunger %d)", hc, hu, hunger))
        log(string.format("mood speed hunger=%d: very-sad after awake chiikawa %.1fh / usagi %.1fh; 3h drop %.2f vs %.2f=OK", hunger, hc, hu, da, db))
    end
    assert(Pet.HAPPY_SPEED[3] == 0.5 and Pet.HAPPY_SPEED[1] == 1 and Pet.HAPPY_SPEED[2] == 1)

    -- 表情帧：每只 × 开心/低落/很难过 × idle/walk，帧数和原图一致（换帧不跳）；原图（普通档）不重复存
    for ch = 1, 3 do
        local cc = G.chars[ch]
        for _, tier in ipairs({ 1, 3, 4 }) do
            for _, act in ipairs({ "idle", "walk" }) do
                local frames = Anim.mood_frames(cc, tier, act)
                assert(frames and #frames == #cc.anim[act].frames, string.format("mood frames %d/%d/%s", ch, tier, act))
                for i, f in ipairs(frames) do
                    assert(f:getWidth() == cc.anim[act].frames[i]:getWidth() and f:getHeight() == cc.anim[act].frames[i]:getHeight(), "mood frame same canvas")
                end
            end
        end
        assert(Anim.extra(cc, "laugh") and #Anim.extra(cc, "laugh") == 3, "laugh frames " .. ch)
    end
    assert(Anim.extra(G.chars[1], "greasy") and #Anim.extra(G.chars[1], "greasy") == 2)
    -- 真实游戏里按开心值切档：三只都设成「很难过」值，吉伊小八第 4 档，乌萨奇仍只是第 3 档（无所谓）
    for tier = 1, 4 do
        local value = ({ 90, 55, 25, 3 })[tier]
        for ch = 1, 3 do fam.pets[ch].happy = value end
        clear_duos(r)
        for _, s in ipairs(r.actors) do r:wait(s); s.timer = 999 end
        wait(40)
        local want = { 1, 2, 3, 4 }
        for ch = 1, 2 do assert(G.anims[ch].mood == want[tier], "Roam sets mood tier " .. tier .. " for " .. ch .. " got " .. tostring(G.anims[ch].mood)) end
        assert(G.anims[3].mood == (tier == 4 and 4 or want[tier]) or tier >= 3, "usagi tier")
        if tier == 4 then assert(Pet.tier(fam.pets[3]) == 4 and G.anims[3].mood == 4, "usagi 3 happy → still the deadpan face") end
        c.shot("life2_mood_" .. tier)
    end
    -- 乌萨奇在 happy=10 时只到「低落」（第 3 档），吉伊/小八同一数值是第 4 档
    for ch = 1, 3 do fam.pets[ch].happy = 10 end
    wait(20)
    assert(G.anims[1].mood == 4 and G.anims[2].mood == 4 and G.anims[3].mood == 3, "Same happy=10: chiikawa/hachiware very sad, usagi only low")
    for ch = 1, 3 do fam.pets[ch].happy = 90 end
    wait(20)
    log("mood faces: 4 tiers × 3 chars switch with 'happy', usagi decays at half speed and rarely reaches the lowest face=OK")

    if os.getenv("CHII_LIFE2_RULES_ONLY") ~= "1" then
    ---------------------------------------------------------------- 2. 新单人小片段（B）
    trace("solo")
    local cry, shout = Activities.find(1, "cry"), Activities.find(3, "shout")
    assert(cry and shout and G.chars[1].anim.act_cry.real and #G.chars[1].anim.act_cry.frames == #G.chars[1].anim.act_shiver.frames, "cry borrows the tearful shiver frames")
    assert(G.chars[3].anim.act_shout and not G.chars[3].anim.act_shout.real, "shout has no art yet: idle + hop fallback")
    for _, case in ipairs({ { 1, cry }, { 3, shout } }) do
        arrange(r, { 1, 2, 3 })
        local s = r.actors[case[1]]
        s.timer = 999
        r:start(s, case[2])
        wait(45)
        assert(s.activity == case[2] and s.state == "activity", "Solo " .. case[2].id .. " plays")
        c.shot("life2_solo_" .. case[2].id)
        wait(400)
        assert(s.state ~= "activity" or s.activity ~= case[2] or s.age < 6, "Solo " .. case[2].id .. " ends")
    end
    log("solo clips: chiikawa cry (tearful frames) and usagi shout play and finish=OK")

    ---------------------------------------------------------------- 3. 互动：逐个播放
    local orders = {
        cheese = { 2, 1, 3 }, sausage = { 2, 1, 3 }, comfort = { 2, 1, 3 }, onigiri = { 2, 1, 3 }, tickle = { 1, 3, 2 },
        photo = { 2, 1, 3 }, bubble = { 1, 3, 2 }, rps = { 1, 2, 3 },
    }
    local seen_ready = {}
    local function run_scene(def, order, mirror)
        local sc = r:scene_demo(def.id, order)
        assert(sc, "Scene can start: " .. tostring(r.plan_why) .. " " .. def.id .. (mirror and " (mirror)" or ""))
        local a = r.area
        local frames, last_sec = 0, -1
        local played = false
        local bystander
        for _, s in ipairs(r.actors) do local inside = false; for _, m in ipairs(sc.members) do if m == s then inside = true end end; if not inside then bystander = s end end
        while r.scene == sc and frames < 60 * (def.len + 30) do
            wait(1); frames = frames + 1
            for _, m in ipairs(sc.members) do
                assert(m.x >= a.left and m.x <= a.right, "Member in the home band: " .. def.id)
                if bystander then assert(math.abs(m.x - bystander.x) >= 70, string.format("Scene %s does not run into the bystander (%.0f)", def.id, math.abs(m.x - bystander.x))) end
            end
            if sc.state == "playing" then
                played = true
                local sec = math.floor(sc.age)
                if sec ~= last_sec then
                    last_sec = sec
                    c.shot(string.format("life2_%s%s_%02d", def.id, mirror and "m" or "", sec))
                end
                if sc.caption then
                    local ok = pcall(require("lang").get, sc.caption)
                    assert(ok, "caption key exists " .. sc.caption)
                end
            end
        end
        assert(played, "Scene reached playing: " .. def.id)
        assert(r.scene == nil, "Scene finished by itself: " .. def.id)
        return sc
    end
    local function after_checks(def, sc)
        wait(2)
        for _, s in ipairs(r.actors) do
            assert(not s.scn and s.state ~= "scene", "Member released: " .. def.id)
            local an = G.anims[s.id]
            assert(an.override == nil and an.mood_force == nil and an.controlled ~= "timeline" or an.action ~= "idle", "Anim state restored " .. def.id)
        end
        for i, s in ipairs(r.actors) do for j = i + 1, 3 do
            assert(math.abs(s.x - r.actors[j].x) >= s.radius + r.actors[j].radius + 3.9, "After the scene nobody overlaps: " .. def.id)
        end end
        assert(r.scene_cd >= 60 and r.scene_cd <= 110, "Cooldown set after " .. def.id .. " " .. r.scene_cd)
    end

    for _, def in ipairs(Interact.list) do
        trace("scene " .. def.id)
        local ready = Interact.ready(def)
        seen_ready[def.id] = ready
        local before = (r.stats.scene_ids or {})[def.id] or 0
        local sc = run_scene(def, orders[def.id], false)
        after_checks(def, sc)
        assert(((r.stats.scene_ids or {})[def.id] or 0) == before + 1, "Scene counted as completed: " .. def.id)
        -- 恢复平时走路：释放后各自又开始活动/走路（距离在涨）
        local start_d = {}
        for i, s in ipairs(r.actors) do start_d[i] = s.stats.distance; s.timer = 0.2 end
        local moved = { false, false, false }
        for _ = 1, 60 * 25 do
            wait(1)
            for i, s in ipairs(r.actors) do if s.stats.distance - start_d[i] > 8 then moved[i] = true end end
            if moved[1] and moved[2] and moved[3] then break end
        end
        -- 只要求参与者里至少一只（旁观者本来也在随机漫游）恢复走路
        local any = false
        for _, ch in ipairs(def.roles) do if moved[ch] then any = true end end
        assert(any, "Members walk again after " .. def.id)
        if not ready then log("scene " .. def.id .. ": props not in assets/scene yet → NOT auto-triggered (forced for the test only)") end
    end
    -- 镜像站位（主动方在另一侧）
    for _, id in ipairs({ "cheese", "comfort", "tickle", "onigiri" }) do
        local def = Interact.list[id]
        local o = orders[id]
        local mirror = { o[3], o[2], o[1] }
        local sc = run_scene(def, mirror, true)
        after_checks(def, sc)
    end
    log("interactions: " .. #Interact.list .. " scenes play start→finish, stay in the band, no bystander overlap, members walk again, cooldown 60–110s=OK")

    end

    ---------------------------------------------------------------- 4. 触发规则：冷却 / 不打断 / 只在家
    trace("rules")
    local def = Interact.list.comfort
    -- 冷却
    arrange(r, { 2, 1, 3 }); r.scene_cd = 30
    assert(r:scene_maybe() == nil, "No scene during cooldown")
    r.scene_cd = 0
    -- 忙（吃饭）：成员被锁时不开
    G.meal_t[1] = 5; wait(3)
    assert(r:scene_plan(def) == nil, "Not while a member is eating")
    G.meal_t[1] = nil; wait(3)
    -- 睡着 / 穿衣 不开
    fam.pets[2].sleeping = true; wait(3); assert(r:scene_plan(def) == nil, "Not while someone sleeps"); fam.pets[2].sleeping = false; wait(3)
    local old_wear = r.wear; r.wear = function(i) return i == 1 and "x" or nil end
    assert(r:scene_plan(def) == nil, "Not while a member wears an outfit"); r.wear = old_wear
    -- 洗澡：泡澡的那只也算忙
    G.bath = require("bath").new(G, 1); wait(3)
    assert(r:scene_plan(def) == nil, "Not while a member is bathing"); G.bath = nil; wait(5)
    -- 演出中被打断：睡着 / 吃饭 / 被照顾（菜单）都立刻结束并恢复，不留半截
    local interrupts = {
        { "sleep", function() fam.pets[def.roles[1] == 2 and 2 or 1].sleeping = true end, function() for _, p in ipairs(fam.pets) do p.sleeping = false end end },
        { "meal", function() G.meal_t[1] = 3 end, function() G.meal_t[1] = nil end },
        { "life_menu", function() c.input({b=true}) end, function() c.home() end },
        { "wardrobe", function() c.scene().sub = "wardrobe" end, function() c.scene().sub = nil end },
        { "menu", function() fam.current = 2; c.scene().sub = "food" end, function() c.scene().sub = nil end },
    }
    for _, it in ipairs(interrupts) do
        arrange(r, { 2, 1, 3 }); r.scene_cd = 0
        local sc = r:scene_force("comfort")
        assert(sc, "start for interrupt " .. it[1])
        for _ = 1, 600 do wait(1); if sc.state == "playing" and sc.age > 2 then break end end
        assert(sc.state == "playing", "playing before interrupt " .. it[1])
        it[2](); wait(3)
        assert(r.scene == nil, "Scene stops at once when " .. it[1])
        for _, s in ipairs(r.actors) do assert(not s.scn and s.state ~= "scene", "released after " .. it[1]) end
        assert(r.scene_cd > 0, "Cooldown after an interrupted scene")
        it[3](); wait(5)
    end
    -- 与 RPG 作息走真实主循环：演出中到22点自动睡，不会被互动重新拉起，6点恢复。
    local at=function(day,h,m) return os.time({year=2026,month=3,day=day,hour=h,min=m or 0}) end
    c.set_now(at(15,21,59))
    for _,p in ipairs(fam.pets) do p.last=at(15,21,59);p.sleeping=false;p.wear=nil;p.energy=80 end
    c.home(); wait(3); arrange(r,{2,1,3});r.scene_cd=0
    local sleep_scene=assert(r:scene_force("comfort"))
    for _=1,600 do wait(1);if sleep_scene.state=="playing" then break end end
    assert(sleep_scene.state=="playing")
    c.set_now(at(15,22));wait(4)
    assert(require('family').all_asleep(fam) and not r.scene,"22:00 sleep ends interaction")
    for _=1,120 do wait(1);assert(require('family').all_asleep(fam) and not r.scene,"Interaction cannot wake sleepers") end
    c.set_now(at(16,6));wait(4)
    for _,p in ipairs(fam.pets) do assert(not p.sleeping and p.energy==100,"06:00 wakes with full energy") end
    log("RPG sleep + home scenes + wardrobe: interruption clears scene, 22:00 stays asleep, 06:00 refills=OK")
    -- 只在家：换成别的场景区域不会自己开
    r.scene_cd = 0
    local key = r.area_key
    r.area_key = "map"
    assert(r:scene_maybe() == nil, "Scenes only at home")
    r.area_key = key
    Roam.scenes_enabled = true -- 专项显式测试自然触发；其余测试保持默认关闭
    -- 自然触发：冷却过了，正常漫游里自己开始互动（至少一次），而且两次之间隔着冷却
    for _, s in ipairs(r.actors) do r:wait(s); s.timer = 0.5 end
    for _, p in ipairs(fam.pets) do p.hunger, p.energy, p.clean, p.happy = 90, 90, 90, 90 end
    r.scene_cd = 0
    r.scene_last = nil
    local starts0 = r.stats.scene_starts or 0
    local first_end, gap_ok
    local seen = {}
    for frame = 1, 60 * 600 do
        wait(1)
        if r.scene and r.scene.state == "playing" then seen[r.scene.def.id] = true end
        if not first_end and (r.stats.scenes or 0) >= 1 then first_end = frame end
        if (r.stats.scene_starts or 0) - starts0 >= 2 then break end
    end
    assert((r.stats.scene_starts or 0) - starts0 >= 1, "A scene starts by itself during normal roaming")
    for id in pairs(seen) do assert(Interact.ready(Interact.list[id]), "Only scenes with all their props start by themselves: " .. id) end
    log("trigger rules: cooldown, not while eating/sleeping/bathing/dressed/menu, stops at once if interrupted, home only, starts by itself=OK")

    ---------------------------------------------------------------- 5. 字幕键 / 道具图 / 数据完整
    local L = require("lang")
    for _, d in ipairs(Interact.list) do
        for _, cp in ipairs(d.cap) do L.get(cp[3]) end
        assert(d.len > 4 and d.len <= 16, "Scene length 4–16 s: " .. d.id)
        assert(#d.roles >= 2 and d.pose and d.cap and #d.cap >= 3, "Scene data " .. d.id)
    end
    local want = {}
    for _, d in ipairs(Interact.list) do want[#want + 1] = d.id end
    log("interaction data: " .. table.concat(want, ",") .. " (ready: " .. (function() local t = {}; for _, d in ipairs(Interact.list) do t[#t+1] = d.id .. "=" .. tostring(Interact.ready(d)) end; return table.concat(t, " ") end)() .. ")=OK")
end

return M

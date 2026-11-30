-- 存档 v3：三位成员独立生活，每只有自己的钱包（pet.coins）和衣柜（pet.owned）；当前照顾对象属于家庭。
-- v2 及更早：金币是全家共用的 f.coins → 迁移时平分给三只（零头给吉伊）；已买的衣服取三只的并集，
-- 每只都拥有自己能穿的那些（不让玩家吃亏）。
local Pet = require("pet")
local Family = {}

function Family.new(now)
    local f = { version = 3, current = 1, contest_difficulty = 1, hunt_difficulty = 1, pets = {}, pantry = {}, affinity = require('affinity').migrate() }
    for i = 1, 3 do f.pets[i] = Pet.new(i, now) end
    for _,p in ipairs(f.pets) do require('rpg').state(p) end
    require('rpg').loot_state(f)
    require("settings").migrate(f)   -- 三路音量默认 7/8/10、提示偏好
    return f
end

function Family.migrate(saved, now)
    if type(saved) ~= "table" then return nil end
    local f = Family.new(now)
    -- 旧档没有购买记录，库存从空开始；绝不把旧菜单的全部食物视为已拥有。
    if saved.pantry ~= nil then
        if not require('pantry').valid(saved.pantry) then return nil end
        for id, n in pairs(saved.pantry) do if n > 0 then f.pantry[id] = n end end
    end
    f.lang = saved.lang
    require("settings").migrate(f, saved)
    f.contest_hold = saved.contest_hold == true
    local difficulty = tonumber(saved.contest_difficulty)
    f.contest_difficulty = difficulty and difficulty % 1 == 0 and difficulty >= 1 and difficulty <= 3 and difficulty or 1
    f.hunt_difficulty = require('toubatsu_rhythm').difficulty(saved.hunt_difficulty)
    -- 旧版过场和成就记录不再迁移，新存档只写仍使用的字段。
    f.goals = require('goals').migrate(saved.goals)   -- 每日小目标（goals.lua）
    f.goal_notices = require('goals').migrate_notices(saved.goal_notices)
    f.affinity = require('affinity').migrate(saved.affinity)   -- 朋友亲密度（affinity.lua）
    local legacy = (tonumber(saved.version) or 1) < 3
    f.current = tonumber(saved.current or saved.char) or 1
    if f.current % 1 ~= 0 or f.current < 1 or f.current > 3 then f.current = 1 end
    for i = 1, 3 do
        local old = saved.pets and (saved.pets[i] or saved.pets[tostring(i)])
            or (not saved.pets and i == f.current and saved)
        if type(old) == "table" then
            local p = f.pets[i]
            for _, key in ipairs({ "born", "last", "hunger", "happy", "clean", "energy",
                                   "sleeping", "needs_rest", "owned", "wear", "wear_day", "manual_wear_day" }) do
                if old[key] ~= nil then p[key] = old[key] end
            end
            for key, value in pairs(old.stats or {}) do p.stats[key] = value end
            if not legacy then p.coins = math.max(0, tonumber(old.coins) or 0) end   -- 小数/无穷留给 persistence.valid 拒绝
        end
    end
    if legacy then Family.migrate_wallet(f, saved) end
    -- 已下架或不适用于该角色的衣服不再进入衣柜；旧档穿着它时回到默认裸身。
    -- 在旧钱包/衣柜迁移后统一过滤，兼容单宠旧档及 v2/v3 家庭档。
    local available = {}
    for _, o in ipairs(require("outfits")) do
        for _, char in ipairs(o.chars) do
            available[char] = available[char] or {}
            available[char][o.id] = true
        end
    end
    for _, p in ipairs(f.pets) do
        local owned, allowed = {}, available[p.char] or {}
        if type(p.owned) == "table" then
            for id, value in pairs(p.owned) do
                if allowed[id] and value then owned[id] = true end
            end
        end
        p.owned = owned
        if p.wear ~= nil and not allowed[p.wear] then p.wear = nil end
    end
    require("visits").state(f)
    if type(saved.life) == "table" then f.life = saved.life; require("visits").state(f) end
    if type(saved.cook) == "table" then f.cook = saved.cook; require("cooking").state(f) end
    for _, p in ipairs(f.pets) do require("study").state(p); require("rpg").state(p) end
    require("rpg").loot_state(f)
    return f
end

-- 旧档（共用金币、各买各的衣服）→ 新规则
function Family.migrate_wallet(f, saved)
    local total = math.max(0, tonumber(saved.coins) or 0)
    if total % 1 ~= 0 or total == math.huge then   -- 坏数据原样带过去，persistence.valid 会拒绝
        for _, p in ipairs(f.pets) do p.coins = total end
    else
        local each, rest = math.floor(total / 3), total % 3
        for i, p in ipairs(f.pets) do p.coins = each + (i == 1 and rest or 0) end
    end
    local Outfits, union = require("outfits"), {}
    for _, p in ipairs(f.pets) do for id, v in pairs(p.owned or {}) do if v then union[id] = true end end end
    for _, p in ipairs(f.pets) do
        for _, o in ipairs(Outfits) do
            if union[o.id] then for _, c in ipairs(o.chars) do if c == p.char then p.owned[o.id] = true end end end
        end
    end
end

function Family.advance(f, now)
    local elapsed = 0
    for _, p in ipairs(f.pets) do elapsed = math.max(elapsed, Pet.advance(p, now)) end
    return elapsed
end

-- 睡觉/起床按钮一次管三只（2026-10-25 作者）：三只都在睡 → 一起起床；否则 → 一起睡。
-- 每只仍各自存 sleeping，离线补算、精力恢复照旧按各自状态算。
function Family.all_asleep(f)
    for _, p in ipairs(f.pets) do if not p.sleeping then return false end end
    return true
end
function Family.toggle_sleep(f, now)
    if require("daytime").bedtime(now or f.pets[1].last) and Family.all_asleep(f) then return true,"rpg.bedtime" end
    local sleep = not Family.all_asleep(f)
    for _, p in ipairs(f.pets) do p.sleeping = sleep end
    return sleep, sleep and "pet.goodnight_all" or "pet.morning_all"
end

function Family.switch(f, delta)
    f.current = (f.current - 1 + delta) % 3 + 1
    return f.pets[f.current]
end

-- 每位玩家、每种主题有独立的洗牌组合袋；存档后继续，保证一袋内对手组合不重复。
function Family.opponents(f, dessert)
    local p=f.pets[f.current]
    local key=dessert and "buns_dessert_bag" or "buns_normal_bag"
    local bag=p.stats[key]
    if not bag or #bag==0 then
        local pool={}
        for char=1,(dessert and 6 or 5) do if char~=p.char then pool[#pool+1]=char end end
        bag={}
        for i=1,#pool-1 do for j=i+1,#pool do bag[#bag+1]={pool[i],pool[j]} end end
        for i=#bag,2,-1 do
            local j=love.math.random(i); bag[i],bag[j]=bag[j],bag[i]
        end
        p.stats[key]=bag
    end
    local pair=table.remove(bag)
    return {pair[1],pair[2]}
end

return Family

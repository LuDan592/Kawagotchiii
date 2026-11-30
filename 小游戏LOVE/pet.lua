-- 宠物状态：饱腹 / 开心 / 干净 / 精力，按真实时间（秒）变化；关机期间开机时补算。
-- 温和版：数值最低到 0，不会死；状态差时只会不开心。
local Pet = {}

local HOUR = 3600
-- 每秒变化量（满值 100）
local RATE = {
    hunger = 100 / (8 * HOUR),   -- 8 小时饿光
    clean  = 100 / (12 * HOUR),  -- 12 小时脏透
    happy  = 100 / (14 * HOUR),  -- 14 小时无聊透（2026-10-25 g1：去掉「玩耍」后开心主要靠外出活动补，
                                 -- 10 小时一天下来照顾得好也会见底；饿/脏时仍然掉得快一倍）
    energy = 100 / (16 * HOUR),  -- 醒着 16 小时累透
    sleep  = 100 / (6 * HOUR),   -- 睡 6 小时回满
}
-- 心情下降速度（life2，2026-10-26 作者：乌萨奇一般不会很不开心，降到谷底的概率要比其他小很多）：
-- 乌萨奇「开心」值掉得只有吉伊/小八的一半，表情档位的门槛也更低（见 Pet.tier），
-- 所以几乎只有长时间饿着脏着才会到「无所谓」那一档。键 = 角色序号（1 吉伊、2 小八、3 乌萨奇）。
local HAPPY_SPEED = { 1, 1, 0.5 }
local OFFLINE_CAP = 48 * HOUR    -- 关机太久也只补算 48 小时

local function clamp(v) return math.max(0, math.min(100, v)) end

function Pet.new(char, now)
    return {
        char = char, born = now, last = now,
        hunger = 80, clean = 80, happy = 80, energy = 80,
        sleeping = false, owned = {}, coins = 0,
        stats = { buns_games = 0, buns_wins = 0, meals = 0 },
    }
end

-- 推进到 now；返回实际推进的秒数。
-- 长时间（关机期间）按 10 分钟一段补算，"饿了掉开心更快"这类规则才按真实先后生效。
local CHUNK = 600
local function step(p, dt)
    p.hunger = clamp(p.hunger - RATE.hunger * dt * (p.sleeping and 0.3 or 1))
    p.clean  = clamp(p.clean  - RATE.clean * dt)
    -- 饿或脏的时候不开心掉得快一倍
    local sad = (p.hunger < 25 or p.clean < 25) and 2 or 1
    p.happy  = clamp(p.happy  - RATE.happy * dt * sad * (p.sleeping and 0 or 1) * (HAPPY_SPEED[p.char] or 1))
    if p.sleeping then
        p.energy = clamp(p.energy + RATE.sleep * dt)
    else
        p.energy = clamp(p.energy - RATE.energy * dt)
    end
end

-- 小幅回拨（校时）保持 last 不后退，避免重复扣；回拨超过一天多半是掌机 RTC 掉电/改错日期，
-- 若仍等旧时间，状态会冻结数月且天数为负，所以从当前时间重新起算（这段不补算）。
local ROLLBACK_REBASE = 24 * HOUR
function Pet.advance(p, now)
    if p.last - now > ROLLBACK_REBASE then
        p.last = now
        if p.born > now then p.born = now end
        return 0
    end
    local dt = math.min(now - p.last, OFFLINE_CAP)
    if dt <= 0 then
        if now==p.last and require('daytime').bedtime(now) then p.sleeping=true end
        return 0
    end
    local cursor=now-dt
    -- 超过补算上限仍从窗口起点按实际昼夜分段；每个 06:00/22:00 都准确落在边界。
    while cursor < now do
        local date=os.date('*t',cursor)
        local h=date.hour+date.min/60+date.sec/3600
        if h>=22 or h<6 then p.sleeping=true end
        local edge=os.date('*t',cursor)
        edge.hour,edge.min,edge.sec=h<6 and 6 or h<22 and 22 or 6,0,0
        if h>=22 then edge.day=edge.day+1 end
        edge.isdst=nil -- 由本地日历推断夏令时，不能把前一晚的 DST 标志带到早上。
        local boundary=os.time(edge)
        local d=math.min(CHUNK,now-cursor,boundary-cursor)
        step(p,d); cursor=cursor+d
        if p.sleeping and p.energy>=20 then p.needs_rest=nil end
        if p.energy<=0 then p.needs_rest=true end
        if cursor==boundary then
            if edge.hour==6 then p.sleeping=false; p.energy=100; p.needs_rest=nil
            else p.sleeping=true end
        end
    end
    p.last=now
    return dt
end

-- 心情：根据最差的一项决定表情/台词
function Pet.mood(p)
    if p.sleeping then return "sleep" end
    local key, lowest = Pet.worst(p)
    if lowest < 30 then return key end
    if p.happy > 70 and p.hunger > 50 then return "happy" end
    return "ok"
end

-- 心情档位（看「开心」值）：1 开心、2 普通、3 低落、4 很难过；睡着时不换表情（返回 2）。
-- 吉伊、小八：≥70 开心、≥45 普通、≥20 低落、其余很难过（吉伊会哭）。
-- 乌萨奇门槛放低：≥70 开心、≥30 普通、≥8 低落、其余「无所谓」脸——再加上掉得慢一半，很少见到最低档。
Pet.TIER_CUT = { [1] = { 70, 45, 20 }, [2] = { 70, 45, 20 }, [3] = { 70, 30, 8 } }
function Pet.tier(p)
    if p.sleeping then return 2 end
    local cut = Pet.TIER_CUT[p.char] or Pet.TIER_CUT[1]
    if p.happy >= cut[1] then return 1 end
    if p.happy >= cut[2] then return 2 end
    if p.happy >= cut[3] then return 3 end
    return 4
end

-- 头顶需求按真正最低的一项显示，睡眠单独标识。
function Pet.worst(p)
    if p.sleeping then return "sleep", p.energy end
    local key, lowest = "hungry", p.hunger
    for _, pair in ipairs({ { "dirty", p.clean }, { "tired", p.energy }, { "bored", p.happy } }) do
        if pair[2] < lowest then key, lowest = pair[1], pair[2] end
    end
    return key, lowest
end

-- 动作返回 ok, 本地化 key；显示层负责翻译，状态逻辑不持有某种语言的文字。
-- 现在能不能吃（每天一次的白米饭团等先问这个，吃不下就不用掉今天那一次）
function Pet.can_feed(p)
    if p.sleeping then return false, "pet.sleeping" end
    if p.hunger >= 95 then return false, "pet.full" end
    return true
end
function Pet.feed(p, food)
    local can, why = Pet.can_feed(p)
    if not can then return false, why end
    p.hunger = clamp(p.hunger + food.hunger)
    p.happy = clamp(p.happy + (food.happy or 0))
    p.stats.meals = p.stats.meals + 1
    return true, food.msg
end

function Pet.bath(p)
    if p.sleeping then return false, "pet.sleeping" end
    p.clean = 100
    p.happy = clamp(p.happy + 5)
    p.stats.baths = (p.stats.baths or 0) + 1   -- 每日小目标（goals.lua）用
    return true, "pet.bathed"
end

function Pet.toggle_sleep(p)
    p.sleeping = not p.sleeping
    return true, p.sleeping and "pet.goodnight" or "pet.morning"
end

function Pet.can_compete(p)
    return not p.sleeping and not p.needs_rest and p.energy >= 10
end

-- 比赛确定结果时调用一次；吃完整份才增加饱腹。
function Pet.after_buns(p, result, family, party)
    if result.started == false then return 0 end
    p.stats.buns_games = p.stats.buns_games + 1
    if result.won then p.stats.buns_wins = p.stats.buns_wins + 1 end
    local servings = 0
    for _, n in ipairs(result.counts or {}) do servings = servings + n end
    p.hunger = clamp(p.hunger + math.min(25, servings * 2))
    p.happy = clamp(p.happy + 5)
    local coins = require("economy").contest(result.score, result.won)
    if family then require("economy").share(family,coins,party or {p.char})
    else require("economy").earn(p,coins) end
    return coins
end

-- 除草打工：每拔 3 丛给 1 金币（一碗拉面 10 金币）
function Pet.weeds_coins(pulled) return math.floor(pulled / 3) end

-- 按一场最多冒出的草丛数折算状态，工资和经验仍按实拔数量。
function Pet.after_weeds(p, pulled)
    if pulled <= 0 then return 0 end
    local fraction = math.min(1, pulled / require('weeds').MAX_PULLS)
    p.stats.weeds = (p.stats.weeds or 0) + pulled
    local coins = Pet.weeds_coins(pulled)
    require("economy").earn(p, coins)
    p.energy = clamp(p.energy - 12 * fraction)
    p.clean = clamp(p.clean - 20 * fraction)
    p.hunger = clamp(p.hunger - 10 * fraction)
    p.happy = clamp(p.happy + 5 * fraction)
    local ups=require('rpg').add_xp(p,math.min(8,math.floor(pulled/3)))
    if ups>0 then require('sfx').play('boost_start'); p.stats.rpg_notice=require('rpg').state(p).level end
    return coins
end

-- 去朋友家玩
function Pet.visit(p)
    if p.energy < 10 then return false end
    p.happy = clamp(p.happy + 20)
    p.energy = clamp(p.energy - 5)
    p.stats.visits = (p.stats.visits or 0) + 1
    return true
end

-- 讨伐结束：result = "win" / "lose" / "retreat"；赢了才有报酬
function Pet.after_toubatsu(p, result, reward)
    p.stats.toubatsu = (p.stats.toubatsu or 0) + 1
    if result == 'retreat' then return 0 end
    if result == 'lose' then p.energy=clamp(p.energy-5); p.needs_rest=true; return 0 end
    p.energy = clamp(p.energy - 15)
    p.clean = clamp(p.clean - 15)
    p.hunger = clamp(p.hunger - 10)
    if result == "win" then
        p.stats.toubatsu_win = (p.stats.toubatsu_win or 0) + 1
        require("economy").earn(p, reward)   -- 出手的这只角色拿报酬
        p.happy = clamp(p.happy + 10)
        return reward
    end
    p.happy = clamp(p.happy - 5)
    return 0
end

-- ---------------- 服装 ----------------
-- p.owned[id] = true 买过的衣服；p.wear = 今天穿的（nil = 不穿）；p.wear_day = 哪天决定的
function Pet.buy_outfit(p, o)
    p.owned = p.owned or {}
    if p.owned[o.id] then return false, "pet.owned" end
    if not require("economy").spend(p, o.price) then return false, "pet.no_coins" end   -- 从这只角色自己的钱包扣
    p.owned[o.id] = true
    p.wear, p.wear_day = o.id, nil   -- 买了马上穿上，第二天再随机
    return true, "pet.bought"
end

-- 每天（按真实日期）从买过的衣服里随机挑一件穿，也可能不穿；day 形如 "20261021"
function Pet.daily_wear(p, day, available, rng)
    if p.wear_day == day then return false end
    if p.wear_day == nil and p.wear ~= nil then p.wear_day = day; return false end  -- 刚买的今天先穿着
    p.wear_day = day
    local ids = {}
    for _, id in ipairs(available) do if p.owned and p.owned[id] then ids[#ids + 1] = id end end
    if #ids == 0 then p.wear = nil; return false end
    local k = rng(#ids + 1)          -- 多一个"今天不穿"的选项
    p.wear = ids[k]                  -- k = #ids+1 时是 nil
    return true
end

Pet.RATE = RATE
Pet.HAPPY_SPEED = HAPPY_SPEED
return Pet

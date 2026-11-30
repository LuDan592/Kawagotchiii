-- 每日小目标（2026-11-04；11-03 作者 同意「1 每日小目标」）。
-- 每天按日期抽 3 个（同一天结果固定），进度 = 当天开始时全家累计数的差值，所以不用在各处埋点，
-- 只要 pet.stats 里的累计数在涨就算。三个目标各自完成时，给当时正在照顾的那只发金币（只发一次）。
local G = {}
G.POOL = {
    { id = "meal",    stat = "meals",      n = 3,  coins = 8 },
    { id = "bath",    stat = "baths",      n = 2,  coins = 6 },
    { id = "outdoor", stat = "outdoor",    n = 1,  coins = 8 },
    { id = "weeds",   stat = "weeds",      n = 10, coins = 10 },
    { id = "contest", stat = "buns_games", n = 1,  coins = 10 },
    { id = "cook",    stat = "cook",       n = 1,  coins = 10 },
    { id = "visit",   stat = "visits",     n = 1,  coins = 8 },
    { id = "hunt",    stat = "hunt_wins",  n = 1,  coins = 12 },
}
G.COUNT = 3

local function total(f, stat)
    local n = 0
    for _, p in ipairs(f.pets) do n = n + (tonumber(p.stats and p.stats[stat]) or 0) end
    return n
end

local function def(id) for _, d in ipairs(G.POOL) do if d.id == id then return d end end end

local function settle_day(f, goals, pet)
    local first
    for _, e in ipairs(goals.list) do
        local d = not e.paid and def(e.id)
        if d and total(f, d.stat) - e.base >= d.n then
            e.paid = true
            require('economy').earn(pet, d.coins)
            f.goal_notices = f.goal_notices or {}
            f.goal_notices[#f.goal_notices + 1] = d.id
            first = first or d
        end
    end
    return first
end

-- 按日期挑 3 个不重复的目标；记下当天起点
function G.today(f, day)
    local g = f.goals
    if type(g) ~= "table" or g.day ~= day then
        -- 旧版只在回家结算，先补发旧存档里已经完成的目标。
        if type(g) == "table" then settle_day(f, g, f.pets[f.current]) end
        local seed = tonumber((day:gsub("-", ""))) or 1
        local rng = love.math.newRandomGenerator(seed * 31 + 7)
        local ids = {}
        for i = 1, #G.POOL do ids[i] = i end
        for i = #ids, 2, -1 do local j = rng:random(i); ids[i], ids[j] = ids[j], ids[i] end
        g = { day = day, list = {} }
        for k = 1, G.COUNT do
            local d = G.POOL[ids[k]]
            g.list[k] = { id = d.id, base = total(f, d.stat), paid = false }
        end
        f.goals = g
    end
    return g
end

-- 进度列表：{ {id, n, got, done, coins} ... }
function G.progress(f, day)
    local out = {}
    for _, e in ipairs(G.today(f, day).list) do
        local d = def(e.id)
        if d then
            local got = math.min(d.n, math.max(0, total(f, d.stat) - (tonumber(e.base) or 0)))
            out[#out + 1] = { id = d.id, n = d.n, got = got, done = got >= d.n, coins = d.coins, entry = e }
        end
    end
    return out
end

-- 活动更新统计后立刻发奖，回家的提示可以跨日保留。
function G.settle(f, day, pet)
    return settle_day(f, G.today(f, day), pet)
end

function G.pop_notice(f)
    local id = f.goal_notices and table.remove(f.goal_notices, 1)
    return id and def(id)
end

function G.migrate_notices(saved)
    if type(saved) ~= "table" then return nil end
    local notices = {}
    for _, id in ipairs(saved) do if def(id) then notices[#notices + 1] = id end end
    return notices
end

-- 存档读回时只认合法字段
function G.migrate(saved)
    if type(saved) ~= "table" or type(saved.day) ~= "string" or type(saved.list) ~= "table" then return nil end
    local g = { day = saved.day, list = {} }
    for k = 1, G.COUNT do
        local e = saved.list[k]
        if type(e) == "table" and def(e.id) then
            g.list[#g.list + 1] = { id = e.id, base = tonumber(e.base) or 0, paid = e.paid == true }
        end
    end
    return #g.list == G.COUNT and g or nil
end
return G

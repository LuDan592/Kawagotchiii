-- 外出地点注册表（2026-10-25 g1：比赛搬进拉面店、去掉主页「玩耍」、新增户外活动）。
--
-- ■ 格式：Outings.PLACES 是有序列表（地图上从上到下的顺序），一项一个地点：
--   { id  = "ramen",          -- 唯一 id。显示名 lang 键 "place.<id>"；Roam.areas[<id>] 是三只的站位；
--                             -- 来访区域、测试里的 place 名都用它（构建后 place.name = "place.<id>"）
--     bg  = "bg_ramen",       -- 背景：G.img 的键（main.lua love.load 的背景表要登记 assets/<bg>.png）
--     opts = {                -- 这个地点的选项，一行一个，按显示顺序：
--       { "option.ramen", function(c) ... end },   -- [1] lang 键，或返回显示文字的函数；[2] 按 A 时调用，c = ctx
--       Outings.activity("picnic"),                 -- 户外小活动（outdoor.lua 的 ACTIVITIES）一行接入
--       { "option.weeds", fn, tiring = true },      -- tiring：会耗体力的事。累了（精力 0 / 讨伐被打倒要休息）只拦这些，
--                                                   -- 吃饭、泡澡、喝牛奶、买东西、聊天照常（11-19 作者：泡澡却不变干净）
--     },
--     shop = true,            -- （可选）服装店：opts 由 main.lua 的 build_shop 按当前角色动态生成
--   }
-- ■ 新增地点：在 PLACES 里加一项 + lang.lua 加 "place.<id>" + roam.lua 的 Roam.areas 加 <id>（和 rest 同格式即可）。
--   地图列表行高会按地点数量自动收紧，不用改 main.lua。
-- ■ 新增选项：在对应地点的 opts 里加一行。需要新场景时：c.open(scene)，场景结束回调里 c.back(place_id) 回到该地点。
-- ■ ctx（main.lua 构建，见 OUTING_CTX）：
--   c.G, c.pet(), c.family(), c.now(), c.save(), c.toast(key, ...), c.open(scene), c.back(place_id),
--   c.back_home(key, ...), c.place(id), c.start_mini(kind), c.meet(area), c.start_meal(food), c.foods,
--   c.start_contest(), c.hunt_menu(), c.outdoor(id), c.read(), c.study(), c.cook(mode)（g4 煮饭："shelf" 做饭 / "book" 料理图鉴）
local Pet, Visits, Mini, Life, Weeds, Study = require("pet"), require("visits"), require("minigames"), require("life"), require("weeds"), require("study")
local Sfx = require("sfx")
local L = require("lang")
local Outdoor = require("outdoor")
local Outings = {}

-- 户外活动选项：标签是活动名（只在晚上的活动白天加注「夜」）
function Outings.activity(id)
    local d = assert(Outdoor.find(id), "Unknown outdoor activity " .. id)
    return { function()
        local name = L("outdoor." .. id .. ".name")
        return d.night and L("outdoor.night_label", name) or name
    end, function(c) c.outdoor(id) end, activity = id, tiring = not d.food }
end

-- 11-19 作者「外出都是共同活动」「一份价钱全包」：当前这只付一份钱，醒着、吃得下的几只一起吃（各自播吃饭动画）。
-- 谁都吃不下（都饱/都睡着）就不收钱，提示当前这只的原因。返回吃了几只。
function Outings.group_feed(c, food, price, on_paid)
    local pet = c.pet()
    if pet.coins < price then Sfx.play("no_money"); c.toast("pet.no_coins"); return 0 end
    local eaters, why = {}, nil
    for _, q in ipairs(c.family().pets) do
        local can, w = Pet.can_feed(q)
        if can then eaters[#eaters + 1] = q elseif q == pet then why = w end
    end
    if #eaters == 0 then c.toast(why or "pet.full"); return 0 end
    pet.coins = pet.coins - price
    local msg
    for _, q in ipairs(eaters) do
        local ok, m = Pet.feed(q, food)
        if ok then msg = msg or m; c.start_meal(food, q.char) end
    end
    if on_paid then on_paid() end
    c.save(); Sfx.play("purchase"); c.toast(msg)
    return #eaters
end

Outings.PLACES = {
    { id = "work", bg = "bg_board", opts = {
        { "option.weeds", function(c)
            local pet = c.pet()
            local coins, level
            c.open(Weeds.new(c.G, pet.char, function()
                if level then c.back_home('rpg.level_up',level)
                else c.back_home("outing.weeds_done", coins) end
            end, c.G.weeds_rng, function(n)
                if n == 0 then coins = 0; return end
                coins = Pet.after_weeds(pet, n)
                Study.weed(pet)
                level, pet.stats.rpg_notice = pet.stats.rpg_notice, nil
                c.save()
                if coins > 0 then Sfx.play("coin") end
            end))
        end, tiring = true },
        { "option.toubatsu", function(c) c.hunt_menu() end, tiring = true },
        { "option.grasscheck", function(c)
            if Mini.jobs(c.family()) < 3 then c.toast("game.locked") else c.start_mini("grass") end
        end, tiring = true },
        { "option.lemon", function(c) c.start_mini("lemon") end, tiring = true },
        { "option.visit", function(c) c.meet("work") end },
    } },
    -- 拉面店「郎」：吃拉面、点单练习，大胃王比赛（原来主页的「玩耍」）也在这里
    { id = "ramen", bg = "bg_ramen", opts = {
        { "option.ramen", function(c)
            Outings.group_feed(c, c.foods[2], 10)
        end },
        { "option.contest", function(c) c.start_contest() end, tiring = true },
        { "option.order", function(c) c.start_mini("rou") end, tiring = true },
        { "option.shisa", function(c)
            local st = Visits.state(c.family())
            if st.seen.shisa then c.toast("visit.shisa.work") else c.toast("visit.shisa.line") end
        end },
        { "pantry.entry.ramen", function(c) c.open(require('food_shop').new(c,'ramen')) end },
    } },
    { id = "shop", bg = "bg_shop", shop = true, opts = {} },
    -- 小八的洞窟 2026-10-25 起是三个家之一（homes.lua，g3），不再是外出地点
    { id = "books", bg = "bg_picnic", opts = {
        -- 古本屋会来家里（亲密度 2 档起），所以在书摊买书／翻书也涨亲密度（每天上限见 affinity.lua）
        { "book.exam", function(c) local r = Life.buy(c.family(), "exam"); if r == "book.bought" then Outings.like(c, "furuhonya", 2) end; c.toast(r); c.save() end },
        { "book.cook", function(c) local r = Life.buy(c.family(), "cook"); if r == "book.bought" then Outings.like(c, "furuhonya", 2) end; c.toast(r); c.save() end },
        { "book.read", function(c) Outings.like(c, "furuhonya", 2); c.read() end },
        { "life.study", function(c) c.study() end },
        { "rpg.shop.entry", function(c)
            c.open(require('rpg_shop').new(c.G,c.family(),c.pet(),function() c.back('books') end,c.save))
        end },
    } },
    -- 野外休息点：野餐桌。新增「野餐」（每天一次）
    { id = "rest", bg = "bg_picnic", opts = {
        { "rest.prepare", function(c)
            local st = Visits.state(c.family())
            if (tonumber(st.items.mushroom) or 0) > 0 then c.toast("rest.owned")
            else st.items.mushroom = 1; c.toast("rest.ready"); c.save() end
        end },
        { "option.grill", function(c) c.start_mini("grill") end, tiring = true },
        Outings.activity("picnic"),
        { "option.visit", function(c) c.meet("rest") end },
    } },
    -- 原っぱ（新地点，背景沿用讨伐用的草原图）：捡橡果、赏花、晚上看星星
    { id = "meadow", bg = "bg_forest", opts = {
        Outings.activity("acorns"),
        Outings.activity("flowers"),
        Outings.activity("stars"),
    } },
    -- g4 野外厨房（cooking.lua）：自由挑食材做菜、料理图鉴。c.cook 由 main.lua 的 OUTING_CTX 提供
    { id = "kitchen", bg = "bg_kitchen", opts = {
        { "cook.opt.cook", function(c) c.cook("shelf") end, tiring = true },
        { "cook.opt.book", function(c) c.cook("book") end },
    } },
    -- 11-03 拜访朋友常去的地方（资料/官方互动与料理.md 第 5 部分，最值得先做的三处）。
    -- needs_bg：背景图画好审过放进 assets 才在地图上出现（main.lua love.load 里筛掉没图的）。
    -- 海獭老师常去的喫茶店（第 54、179、249 话）：吃甜点、听讨伐建议
    { id = "cafe", bg = "bg_cafe", needs_bg = true, cast = { "rakko", 600, 410 }, opts = {
        { function() return L("cafe.dessert", 9) end, function(c)
            Outings.group_feed(c, Outings.food(c, "cake"), 9, function() Outings.like(c, "rakko", 2) end)
        end },
        { "cafe.advice", function(c)
            local n = Outings.daily(c, "cafe_advice") and math.random(3) or 0
            if n > 0 then Outings.like(c, "rakko", 2) end
            c.toast(n > 0 and "cafe.advice." .. n or "cafe.advice.done"); c.save()
        end },
        { "pantry.entry.cafe", function(c) c.open(require('food_shop').new(c,'cafe')) end },
    } },
    -- 无限白米涌出处（第 66、68、235 话）：每天捏一个饭团；飞鼠常在这里，偶尔抢走一个
    { id = "rice", bg = "bg_rice", needs_bg = true, cast = { "momonga", 600, 410 }, opts = {
        { "rice.onigiri", function(c)
            -- 11-19「外出都是共同活动」：今天还没捏过、醒着吃得下的几只一起捏（每只每天一个）
            local day = os.date("%Y-%m-%d", c.now())
            local eaters, done, why = {}, 0, nil
            for _, q in ipairs(c.family().pets) do
                q.stats = q.stats or {}
                local can, w = Pet.can_feed(q)
                if q.stats.day_rice == day then done = done + 1
                elseif can then eaters[#eaters + 1] = q
                elseif q == c.pet() then why = w end
            end
            -- 吃不下（太饱/睡着）先说，不用掉今天这一次（以前先记下今天再发现吃不下，饭团白白没了）
            if #eaters == 0 then c.toast(done > 0 and not why and "rice.done" or why or "pet.full"); return end
            for _, q in ipairs(eaters) do q.stats.day_rice = day end
            if math.random() < 0.3 then Outings.like(c, "momonga", 1); c.save(); c.toast("rice.momonga"); Sfx.play("wrong"); return end
            local food, msg = Outings.food(c, "onigiri"), nil
            for _, q in ipairs(eaters) do
                local ok, m = Pet.feed(q, food)
                if ok then msg = msg or m; c.start_meal(food, q.char) end
            end
            Outings.like(c, "momonga", 2); c.save()
            c.toast(msg)
        end },
    } },
    -- 澡堂（第 49、240、287 话；栗子馒头是常客）：泡澡 + 澡后喝咖啡牛奶
    { id = "sento", bg = "bg_sento", needs_bg = true, cast = { "kurimanju", 610, 410 }, opts = {
        { function() return L("sento.bath", 6) end, function(c)
            local pet = c.pet()
            if pet.coins < 6 then Sfx.play("no_money"); c.toast("pet.no_coins"); return end
            -- 11-19 作者：「外出去澡堂，那肯定是大伙一起泡澡了，三个都得干净」——醒着的都一起泡（以前只洗当前这只）；
            -- 一张 6 币的票由当前这只付。睡着的不叫起来。
            local ok, m = Pet.bath(pet)
            if ok then
                pet.coins = pet.coins - 6
                for _, q in ipairs(c.family().pets) do
                    if q ~= pet then Pet.bath(q) end   -- 睡着的 Pet.bath 自己会拒绝
                    if not q.sleeping then q.happy = math.min(100, q.happy + 10) end
                end
                Outings.like(c, "kurimanju", 2); c.save(); Sfx.play("purchase"); m = "sento.done"
            end
            c.toast(m)
        end },
        { function() return L("sento.milk", 4) end, function(c)
            local pet = c.pet()
            if pet.coins < 4 then Sfx.play("no_money"); c.toast("pet.no_coins"); return end
            if pet.sleeping then c.toast("pet.sleeping"); return end
            -- 11-19：一瓶的钱，醒着的几只一起喝
            pet.coins = pet.coins - 4
            for _, q in ipairs(c.family().pets) do
                if not q.sleeping then q.happy = math.min(100, q.happy + 6); q.hunger = math.min(100, q.hunger + 5) end
            end
            Outings.like(c, "kurimanju", 2); c.save(); Sfx.play("purchase"); c.toast("sento.milk.done")
        end },
    } },
}
Outings.PLACES_ALL = { unpack(Outings.PLACES) }   -- 筛掉没背景的地点之前的完整表（文字检查用）
function Outings.food(c, id)
    for _, f in ipairs(c.foods) do if f.id == id then return f end end
end
-- 在有朋友的地点互动：涨亲密度（affinity.lua），升档的消息回家后弹出
function Outings.like(c, cast, n)
    require("affinity").gain(c.family(), cast, n, os.date("%Y-%m-%d", c.now()))
end
-- 每只每天一次：今天第一次返回 true 并记下；peek=true 只看今天还有没有、不记下
function Outings.daily(c, key, peek)
    local pet, day = c.pet(), os.date("%Y-%m-%d", c.now())
    pet.stats = pet.stats or {}
    if pet.stats["day_" .. key] == day then return false end
    if not peek then pet.stats["day_" .. key] = day end
    return true
end
-- 联机比赛（net.lua）：放在「参加大胃王比赛」下一行；只在支持 enet/socket 的平台出现（网页版浏览器没有 UDP，不显示）
if require("net").available() then
    for _, p in ipairs(Outings.PLACES) do
        if p.id == "ramen" then table.insert(p.opts, 3, { "option.mp", function(c) c.start_mp() end, tiring = true }) end
    end
end
for _, p in ipairs(Outings.PLACES) do p.name = "place." .. p.id end
function Outings.find(id)
    for i, p in ipairs(Outings.PLACES) do if p.id == id then return p, i end end
end
return Outings

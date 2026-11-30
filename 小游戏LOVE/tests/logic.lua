-- 逻辑审查专项（2026-11-08，CHII_TEST=logic）：系统之间互相干扰、状态残留、边界条件。
-- 每一项先写成「玩家会遇到的样子」再断言；能直接调规则函数的同步跑，需要主循环（转场、提示条、洗澡特写、
-- 22 点作息）的放进协程，每帧经真实 love.update 推进、按键经 input 进入。
-- 每项单独记 OK/FAIL（一项失败不影响后面各项照常跑完），最后有任何 FAIL 就以非零退出。
local Family, Pet = require('family'), require('pet')
local V, E = require('visits'), require('encounters')
local Goals, Aff = require('goals'), require('affinity')
local Outings, Outfits = require('outings'), require('outfits')
local Cooking, Wardrobe, Buns = require('cooking'), require('wardrobe'), require('buns')
local Festival, Save, Time = require('festival'), require('persistence'), require('daytime')
local Outdoor, Pantry, Rpg = require('outdoor'), require('pantry'), require('rpg')
local M = { prepare = function() end }

function M.new(ctx)
    local G, log = ctx.G, ctx.log
    local m = G.logic_ctx()
    local DAY = Festival.date()   -- 小目标按节日日历的日期（run.py 固定 CHII_DATE），来访/偶遇按游戏时钟：两边对齐到同一天
    local y, mo, d = DAY:match('^(%d+)%-(%d+)%-(%d+)$')
    local function stamp(hour, min, sec) return os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = hour, min = min or 0, sec = sec or 0 }) end
    local failures, results = 0, {}
    local function record(name, ok, err)
        if ok then log('OK ' .. name) else failures = failures + 1; log('FAIL ' .. name .. ': ' .. tostring(err)) end
        results[#results + 1] = { name = name, ok = ok }
    end
    local function case(name, fn) local ok, err = pcall(fn); record(name, ok, err) end

    -- 主循环里的家庭：新档、指定钟点、回家；各项互不影响
    local function fresh(hour, min, sec)
        local t = stamp(hour or 12, min, sec)
        G.test_now, G.time_offset = t, 0
        local f = Family.new(t)
        f.settings.tips = false
        m.set_family(f); m.pick(1)
        G.meal_t, G.ramen_t, G.bath, G.shop_preview = {}, {}, nil, nil
        m.ui.menu, m.ui.fade = nil, nil
        m.clear_message()
        m.set_scene(m.Home.new())
        return f
    end
    local function clock(t)   -- 只拨游戏时钟（离线补算照常走 Family.advance）
        G.test_now, G.time_offset = t, 0
    end
    local function scene() return m.scene() end
    local function pet() return m.pet() end
    local function goals(f, id)
        f.goals = {day = DAY, list = {
            {id = id, base = 0}, {id = 'bath', base = 0}, {id = 'visit', base = 0},
        }}
    end
    local function title()
        m.ui.menu, m.ui.sel = 'pause', 3
        m.ui:input({a=true})
        assert(scene().id=='title')
    end
    local function save_and_quit()
        local quit, calls = love.event.quit, 0
        love.event.quit = function() calls=calls+1 end
        local ok,err=pcall(function()
            m.ui.menu,m.ui.sel='pause',4
            m.ui:input({a=true})
            assert(calls==1)
        end)
        love.event.quit=quit
        m.ui.menu=nil
        assert(ok,err)
    end
    local function contest()
        ctx.place('ramen')
        m.outing.start_contest()
        return scene()
    end

    -- ====================== 同步：规则函数 ======================
    case('removed_outfit_save_migration', function()
        local t = stamp(12)
        -- 用登记表里不存在的服装模拟下架项，覆盖家庭新档、旧钱包档、单宠档。
        local removed = 'retired_outfit_fixture'
        for _, version in ipairs({ 2, 3 }) do
            local f = Family.new(t)
            f.version = version; f.coins = 60
            local p = f.pets[2]
            p.owned[removed], p.owned.pajama = true, true
            p.wear, p.coins = removed, 37
            local back = assert(Save.decode('return ' .. Save.encode(f), t))
            assert(back.pets[2].wear == nil and back.pets[2].owned[removed] == nil)
            assert(back.pets[2].owned.pajama and back.pets[2].coins == (version == 2 and 20 or 37))
            assert(p.owned[removed], '迁移不能改动传入的旧存档对象')
            local again = assert(Save.decode('return ' .. Save.encode(back), t))
            assert(Save.encode(back) == Save.encode(again), '下架兼容须可重复读档')
        end
        local p = Pet.new(2, t)
        p.owned[removed], p.owned.pajama, p.wear = true, true, removed
        local single = assert(Save.decode('return ' .. Save.encode(p), t))
        assert(single.pets[2].wear == nil and single.pets[2].owned[removed] == nil)
        assert(single.pets[2].owned.pajama)
    end)

    -- 1. 「见一次朋友」小目标：来访/偶遇结算后要计数（以前统计字段 stats.visits 没人写）
    case('visits_count_for_goal', function()
        local t = stamp(12)
        local f = Family.new(t); V.calendar(f, t); E.state(f, t)
        f.goals = { day = DAY, list = { { id = 'visit', base = 0, paid = false }, { id = 'meal', base = 0, paid = false }, { id = 'bath', base = 0, paid = false } } }
        assert(V.finish(f, f.pets[f.current], 'momonga', 1), '来访结算')
        local g = Goals.progress(f, DAY)[1]
        assert(g.id == 'visit' and g.got == 1, '来访结算后「见一次朋友」进度应为 1/1，实际 ' .. g.got .. '/' .. g.n)
        local paid = Goals.settle(f, DAY, f.pets[f.current])
        assert(paid and paid.id == 'visit', '「见一次朋友」应能完成发奖')
        -- 偶遇：每见一位朋友算一次（不按在场人数乘三）；B 道别没有互动不算
        E.dismiss(f, 'momonga', 'books:am', t)
        local function total() local n = 0; for _, p in ipairs(f.pets) do n = n + (p.stats.visits or 0) end; return n end
        assert(total() == 1, 'B 道别不算见面互动，实际 ' .. total())
        E.finish(f, 'ode', 1, 'meadow:am', t, 1)
        E.finish(f, 'rakko', 1, 'work:am', t, 1)
        E.finish(f, 'kurimanju', 1, 'rest:pm', t, 1)
        E.finish(f, 'roudou', 1, 'work:pm', t, 1)
        assert(E.finish(f, 'roudou', 1, 'work:pm', t, 1) == nil, '同一处同一时段只结算一次')
        assert(total() == 5, '1 次来访 + 4 次偶遇应计 5 次见面，实际 ' .. total())
    end)

    -- 2. 料理中途离开不算「做了一道菜」（以前一按「开始做菜」就计数，半途 B 离开也完成小目标）
    case('cook_counts_only_finished_dishes', function()
        local f = Family.new(stamp(12)); local p = f.pets[1]
        f.goals = { day = DAY, list = { { id = 'cook', base = 0, paid = false }, { id = 'meal', base = 0, paid = false }, { id = 'bath', base = 0, paid = false } } }
        local s = Cooking.new(G, f, p, 'shelf', function() end, {})
        s.picks = { 'bun', 'patty' }; s.cur = #Cooking.INGREDIENTS + 1
        s:update({ a = true }); assert(s.phase == 'step', '开始做菜')
        s:update({ b = true }); assert(s.confirm, 'B 先问要不要离开')
        s:update({ b = true }); assert(s.closed, '再按 B 离开')
        assert((p.stats.cook or 0) == 0, '半途离开不应计入「做一道菜」，实际 cook=' .. tostring(p.stats.cook))
        assert(not Goals.progress(f, DAY)[1].done, '半途离开不应完成小目标「做一道菜」')
        local s2 = Cooking.new(G, f, p, 'shelf', function() end, {})
        s2.picks = { 'flour', 'egg', 'milk' }; s2:start_cooking()
        for k = 1, #s2.dish.steps do s2.scores[k] = 2 end
        s2:finish_dish(); s2:apply()
        assert(p.stats.cook == 1, '做完一道菜计 1，实际 ' .. tostring(p.stats.cook))
        local s3 = Cooking.new(G, f, p, 'shelf', function() end, {})
        s3.picks = { 'strawberry', 'patty', 'soy' }; s3:start_cooking(); s3:update({a=true}); assert(s3.phase == 'smoke', '黑暗料理')
        s3:finish_dish()
        assert(p.stats.cook == 2, '黑暗料理做完也算一道，实际 ' .. tostring(p.stats.cook))
    end)

    -- 3. 存档往返：所有家庭/角色字段原样保留（第二次往返逐字节相同）
    case('save_roundtrip_keeps_every_field', function()
        local t = stamp(12)
        local f = Family.new(t); local p = f.pets[2]
        f.current = 2; f.lang = 'ja'; f.contest_hold = true; f.contest_difficulty = 3; f.hunt_difficulty = 2
        f.bgm_volume, f.sfx_volume, f.voice_volume = 3, 4, 5; f.settings.tips = false; f.ui_seen['tip.food'] = true
        V.calendar(f, t); local life = V.state(f); life.items.mushroom = 2; life.books.exam = true; life.seen.rou = true
        life.pending.shisa = { area = 'map', day = life.day }; life.outdoor = { picnic = DAY, walk = t }; life.training = true
        local enc = E.state(f, t); enc.rolls['work:pm'] = 'roudou'; enc.today.roudou_yoroi = true; enc.met.ode = 3; enc.recent = { 'ode' }
        Goals.today(f, DAY); f.goals.list[1].paid = true
        Aff.gain(f, 'ode', 6, DAY); Aff.gain(f, 'rakko', 3, DAY)
        Cooking.record(f, 'hotcake', 3); require('rpg').loot_state(f).stock.forest_shroom = 4
        p.owned.pajama = true; p.wear, p.wear_day, p.manual_wear_day = 'pajama', nil, DAY; p.needs_rest = true
        p.stats.meals, p.stats.baths, p.stats.visits, p.stats.cook, p.stats.hunt_wins = 7, 2, 3, 1, 4
        p.stats.day_rice = DAY; require('study').record(p, 'rest'); require('rpg').add_xp(p, 50)
        for _, q in ipairs(f.pets) do q.coins = 10 + q.char end
        local function diff(x, y)
            for i = 1, math.max(#x, #y) do
                if x:sub(i, i) ~= y:sub(i, i) then return x:sub(math.max(1, i - 60), i + 60) .. '  <>  ' .. y:sub(math.max(1, i - 60), i + 60) end
            end
        end
        local once = Family.migrate(f, t)
        local a = Save.encode(once)
        local twice = assert(Save.decode('return ' .. a, t), '存档能解析')
        local b = Save.encode(twice)
        if a ~= b then error('存档往返后字段有变化：' .. tostring(diff(a, b))) end
        -- 原档里的每个值都要原样出现在读回的档里（读档只允许补默认值，不允许丢或改）
        local function subset(x, y, path)
            for k, v in pairs(x) do
                local w = y[k]
                if type(v) == 'table' then
                    if type(w) ~= 'table' then error('读档丢了 ' .. path .. '.' .. tostring(k)) end
                    subset(v, w, path .. '.' .. tostring(k))
                elseif w ~= v then error('读档改了 ' .. path .. '.' .. tostring(k) .. '：' .. tostring(v) .. '→' .. tostring(w)) end
            end
        end
        subset(f, twice, 'family')
    end)

    -- 4. 衣柜选「不穿」后，回家（任何一次 Home.new / 换日刷新）不能被随机换上一件已买的衣服
    case('wardrobe_none_survives_home', function()
        local f = fresh(12); local p = pet()
        local stock = Outfits.for_char(p.char, G.chars[p.char].outfit or {})
        assert(#stock >= 2, '至少两件有图的衣服')
        for k = 1, math.min(4, #stock) do p.owned[stock[k].id] = true end
        local items = Wardrobe.items(p, G.chars[p.char].outfit)
        assert(items[2].kind == 'none')
        local key = Wardrobe.choose(G, p, items[2]); assert(key == 'pet.undressed')
        assert(G.festival:wear_id(p) == nil, '刚选完不穿')
        local real = love.math.random
        love.math.random = function(n, ...) if n then return 1 end return real() end   -- 每日随机穿衣固定抽第一件
        local ok, err = pcall(function()
            m.apply_daily_wear()
            assert(G.festival:wear_id(p) == nil, '衣柜选了不穿，回家后被换成了 ' .. tostring(G.festival:wear_id(p)))
            m.set_scene(m.Home.new())
            assert(G.festival:wear_id(p) == nil, '回家后仍不穿')
        end)
        love.math.random = real
        assert(ok, err)
        -- 衣柜选一件：同样当天保持
        Wardrobe.choose(G, p, items[3]); m.apply_daily_wear()
        assert(G.festival:wear_id(p) == items[3].o.id, '衣柜选的衣服当天保持')
    end)

    -- 5. 白米饭团：吃不下（太饱/睡着）时不能白白用掉今天的一次
    case('rice_not_used_when_full', function()
        local rice = Outings.find('rice')
        if not rice then log('SKIP rice: 地图上没有白米涌出处（背景缺图）'); return end
        fresh(12); local p = pet()
        local real = math.random
        math.random = function(a, b) if a == nil then return 0.99 end return real(a, b) end   -- 不让飞鼠抢
        local ok, err = pcall(function()
            for _, q in ipairs(m.outing.family().pets) do q.hunger = 99 end   -- 11-19 饭团大家一起捏：三只都吃饱才是「吃不下」
            rice.opts[1][2](m.outing)
            local msg = m.message(); assert(msg and msg.key == 'pet.full', '太饱时提示吃不下，实际 ' .. tostring(msg and msg.key))
            p.hunger = 40; local meals = p.stats.meals
            rice.opts[1][2](m.outing)
            msg = m.message()
            assert(p.stats.meals == meals + 1 and p.hunger > 40, '饿了再去应能吃到今天的饭团，实际提示 ' .. tostring(msg and msg.key))
            rice.opts[1][2](m.outing)
            msg = m.message(); assert(msg and msg.key == 'rice.done', '吃过以后今天不能再捏')
            -- 被飞鼠抢走也算今天的一次（原设计）
            m.pick(2); m.pet().hunger = 40
            math.random = function(a, b) if a == nil then return 0.1 end return real(a, b) end
            rice.opts[1][2](m.outing); msg = m.message(); assert(msg and msg.key == 'rice.momonga', '飞鼠抢')
            rice.opts[1][2](m.outing); msg = m.message(); assert(msg and msg.key == 'rice.done', '抢走后今天也没了')
        end)
        math.random = real
        G.meal_t, G.ramen_t = {}, {}
        assert(ok, err)
    end)

    -- 6. 睡着时：家里不显示来客、不提示「按 B 见面」，挂着的来访作废
    case('visits_void_while_asleep', function()
        local f = fresh(15)
        local st = V.calendar(f, m.now()); st.pending.momonga = { area = 'home', day = st.day }
        assert(V.available(f, 'home') == 'momonga', '醒着时朋友在')
        for _, q in ipairs(f.pets) do q.sleeping = true end
        assert(V.available(f, 'home') == nil, '全家睡着时家里还站着来客（提示按 B 见面，按了只说在睡觉）')
        V.calendar(f, m.now())
        assert(not st.pending.momonga, '睡着后挂着的来访应作废')
        for _, q in ipairs(f.pets) do q.sleeping = false end
        assert(V.available(f, 'home') == nil, '醒来后不再冒出睡前的来客')
    end)

    case('hunt_result_saves_each_players_xp_and_one_drop', function()
        local f = fresh(12); goals(f,'cook')
        local T = require('toubatsu')
        Rpg.state(f.pets[2]).level = 20
        local tg = T.TARGETS[4]
        local expected = {}
        for i,p in ipairs(f.pets) do
            local copy = Save.decode('return '..Save.encode(f), m.now()).pets[i]
            Rpg.add_xp(copy, Rpg.hunt_xp(p,tg,1))
            expected[i] = Save.encode(Rpg.state(copy))
        end
        m.hunt_place.opts[4][2]()
        local hunt = scene()
        local random, rolls = love.math.random, 0
        love.math.random = function(n, ...)
            if n==100 and select('#',...)==0 then rolls=rolls+1; return 1 end
            if not n then return random() end
            return random(n, ...)
        end
        local ok, err = pcall(function() hunt:finish('win'); hunt:finish('win') end)
        love.math.random = random
        assert(ok,err)
        assert(hunt.reward_report.xp==60 and rolls==1 and #hunt.reward_report.drops==1)
        local saved = assert(m.load())
        assert(saved.pets[1].coins==tg.reward and saved.pets[1].stats.hunt_wins==1)
        assert(Rpg.loot_state(saved).stock.forest_shroom==1)
        for i,p in ipairs(saved.pets) do
            assert(Save.encode(Rpg.state(p))==expected[i], 'XP based on own level')
            assert(p.energy==65 and p.clean==65 and p.hunger==70)
        end
        title()
        assert(m.load().pets[1].coins==tg.reward)
    end)

    case('contest_countdown_and_finished_servings', function()
        local f = fresh(12); goals(f,'cook')
        local p = pet(); p.hunger,p.happy=40,40
        local b = contest()
        b:update({a=true}); b:update({b=true}); b:update({down=true}); b:update({a=true})
        assert(b.result.aborted and not b.result.started and p.stats.buns_games==0 and not p.stats.buns_starts)
        assert(p.hunger==40 and p.happy==40 and p.coins==0)
        b = contest()
        b:start_playing()
        b.racers[b.me].counts,b.racers[b.me].score={2,1,0},6500
        b:finish(); b:finish()
        assert(p.hunger==46 and p.happy==45 and p.stats.buns_games==1 and p.stats.buns_starts==1)
        assert(m.load().pets[1].coins==b.result.coins)
        save_and_quit()
        title()
        assert(m.load().pets[1].stats.buns_games==1 and p.coins==b.result.coins)
        local L = require('lang')
        local back = {zh='按 A 返回拉面店',ja='Aでラーメン屋へ',en='A to return to the ramen shop'}
        assert(L('buns.back')==back[L.current])
    end)

    case('weeds_zero_partial_and_exit_after_result', function()
        local f = fresh(12); goals(f,'cook')
        local p = pet(); local opt = Outings.find('work').opts[1][2]
        opt(m.outing)
        local weeds = scene(); weeds.f=30
        local before = Save.encode(p)
        weeds:update({b=true})
        assert(weeds.done and Save.encode(p)==before)
        opt(m.outing)
        weeds = scene(); weeds.f,weeds.pulled=30,10
        weeds:update({b=true}); weeds:finish()
        assert(p.energy==80-12/5 and p.clean==76 and p.hunger==78 and p.happy==81 and p.coins==3)
        assert(m.load().pets[1].stats.weeds==10)
        title()
        assert(m.load().pets[1].coins==3)
    end)

    case('walk_and_picnic_allow_awake_tired_members', function()
        local f = fresh(12); goals(f,'meal')
        local one,two,three = unpack(f.pets)
        for _,p in ipairs(f.pets) do p.sleeping=true; p.happy=40 end
        assert(not Outdoor.walk(f,m.now()) and not V.state(f).outdoor.walk)
        scene().sel=m.Home.index('outing'); scene():update({a=true})
        assert(not m.message() or m.message().key~='outing.walk')
        one.sleeping,two.sleeping=false,false
        one.needs_rest,one.energy=true,0
        assert(Outdoor.walk(f,m.now()) and not Outdoor.walk(f,m.now()))
        assert(one.happy==48 and two.happy==48 and three.happy==40)
        local rest=Outings.find('rest')
        ctx.place('rest')
        for i, opt in ipairs(rest.opts) do if opt.activity=='picnic' then ctx.option(i) end end
        two.hunger=99; two.stats.meals=2
        scene():update({a=true})
        local picnic=scene()
        assert(picnic.id=='outdoor' and #picnic.party==2 and #picnic.turns==1 and picnic.turns[1]==one.char)
        picnic:update({a=true})
        assert(one.stats.meals==1 and one.hunger==92 and two.stats.meals==2 and three.stats.meals==0)
        assert(two.happy==70 and three.happy==40, '吃饱的也一起野餐开心，睡着的不变')
        assert(one.coins==8 and m.load().pets[1].coins==8 and f.goals.list[1].paid)
        assert(not Outdoor.reward(Outdoor.find('picnic'),f,m.now()))
    end)

    case('mushroom_sharing_and_empty_bun_choices', function()
        local f = fresh(17); goals(f,'cook')
        local one,two,three = unpack(f.pets)
        for _,p in ipairs(f.pets) do p.happy,p.hunger=40,40 end
        three.sleeping=true
        local st = V.calendar(f,m.now()); st.items.mushroom=2
        local visit = V.new(G,f,one,'kurimanju',function() end)
        visit:update({a=true}); visit:update({a=true})
        assert(visit.eaters[1] and visit.eaters[2] and not visit.eaters[3])
        assert(st.items.mushroom==1 and one.happy==47 and two.happy==47 and three.happy==40)
        local outdoor = E.new({G=G,family=f,pet=one,now=m.now},'kurimanju','rest','rest:eve',function() end)
        outdoor.accept=0; outdoor:update({a=true}); outdoor:update({a=true})
        assert(outdoor.acts[1] and outdoor.acts[2] and not outdoor.acts[3])
        assert(st.items.mushroom==0 and one.hunger==56 and two.hunger==56 and three.hunger==40)
        visit = V.new(G,f,one,'momonga',function() end)
        outdoor = E.new({G=G,family=f,pet=one,now=m.now},'momonga','books','books:eve',function() end)
        outdoor.accept,visit.sel,outdoor.sel=0,2,2
        for _,s in ipairs({visit,outdoor}) do
            local before=Save.encode(f)
            s:update({a=true})
            assert(s.error=='visit.no_bun' and not s.done and Save.encode(f)==before)
            assert(Pantry.add(f,'bun',2)); s:update({a=true})
            assert(s.done and Pantry.count(f,'bun')==1)
            assert(Pantry.take(f,'bun'))
        end
    end)

    case('shared_reading_and_cached_friend_hours', function()
        local f = fresh(17)
        local Study=require('study')
        local one,two,three=unpack(f.pets); three.sleeping=true
        ctx.place('books'); m.outing.read()
        assert(scene().id=='reading' and Study.state(one).reads==1 and Study.state(two).reads==1)
        V.state(f).books.exam=true
        ctx.home()
        scene():update({b=true})
        assert(scene().id=='life')
        scene().sel=2; scene():update({a=true})
        assert(scene().child and scene().child.id=='reading')
        assert(Study.state(one).reads==2 and Study.state(two).reads==2 and Study.state(three).reads==0)
        local enc=E.state(f,m.now())
        enc.rolls['work:eve'],enc.today.rakko='rakko',true
        assert(E.roll(f,'work',stamp(18,59))=='rakko')
        assert(not E.roll(f,'work',stamp(19)) and enc.rolls['work:eve']=='rakko' and enc.today.rakko)
    end)

    case('save_failure_survives_success_toast_and_can_retry', function()
        local f = fresh(12); goals(f,'cook')
        pet().coins=30
        assert(m.outing.save()==true)
        local write = love.filesystem.write
        love.filesystem.write=function() return false,'disk full' end
        local ok,err=pcall(function()
            assert(m.outing.save()==false)
            ctx.place('ramen')
            Outings.find('ramen').opts[1][2](m.outing)
            assert(G.save_failed and m.message().key=='food.ramen.msg')
            assert(m.load().pets[1].coins==30)
            m.ui.menu,m.ui.sel='pause',3
            m.ui:input({a=true})
            assert(m.ui.menu=='pause' and scene().id=='outing')
        end)
        love.filesystem.write=write
        assert(ok,err)
        title()
        assert(not G.save_failed and m.load().pets[1].coins==20)
    end)

    case('cooking_cost_starts_at_first_step_once', function()
        local f = fresh(12); goals(f,'meal')
        local p=pet(); local stock=Rpg.loot_state(f).stock
        local function prepare()
            ctx.place('kitchen'); m.outing.cook('shelf')
            local s=scene()
            s.picks={'rice','soy','egg','forest_shroom'}
            s:start_cooking()
            assert(s.sub=='ready' and stock.forest_shroom==2 and p.energy==80)
            return s
        end
        stock.forest_shroom=2
        local s=prepare()
        s:update({b=true}); s:update({b=true})
        assert(s.closed and stock.forest_shroom==2 and p.energy==80)
        s=prepare(); s:update({a=true})
        assert(s.sub=='play' and stock.forest_shroom==1 and p.energy==75)
        s:begin_step(); s:update({a=true})
        assert(stock.forest_shroom==1 and p.energy==75)
    end)

    -- ====================== 协程：主循环 ======================
    local co
    local function wait(n) for _ = 1, n or 1 do coroutine.yield() end end
    local function press(k) ctx.press(k); wait(1) end
    local function settle() wait(1); while m.ui:busy() do wait(1) end; wait(2) end
    local function until_(pred, limit, what)
        for _ = 1, limit or 600 do if pred() then return end; wait(1) end
        error('等待超时：' .. (what or '?'))
    end
    local function flow(name, fn) local ok, err = pcall(fn); record(name, ok, err) end

    local function run()
        -- 7. 比赛/联机/书店回到地点：光标停在刚才的选项（以前跳回第 1 项，接着按 A 会买拉面/教材）
        flow('back_place_keeps_cursor', function()
            fresh(12); local p = pet(); p.coins = 50
            ctx.place('ramen'); settle()
            assert(scene().place and scene().place.id == 'ramen', '在拉面店')
            ctx.option(2); press('a'); settle()
            assert(getmetatable(scene()) == Buns and scene().phase == 'select', '进比赛选难度')
            press('b'); settle()
            assert(scene().place and scene().place.id == 'ramen', '取消回拉面店')
            assert(scene().osel == 2, '取消比赛回来光标应在「参加大胃王比赛」，实际第 ' .. scene().osel .. ' 项')
            local coins = p.coins
            press('a'); settle()
            assert(getmetatable(scene()) == Buns and p.coins == coins, '紧接着按 A 应再进比赛，不该买拉面（金币 ' .. coins .. '→' .. p.coins .. '）')
            press('b'); settle()
            local opts = scene().place.opts
            for i, o in ipairs(opts) do
                if o[1] == 'option.mp' then
                    ctx.option(i); press('a'); settle()
                    assert(scene().id == 'mp', '进联机')
                    press('b'); settle()
                    assert(scene().place and scene().place.id == 'ramen' and scene().osel == i, '联机返回光标应在联机这一项，实际 ' .. tostring(scene().osel))
                end
            end
            ctx.place('books'); settle()
            local shop_i
            for i, o in ipairs(scene().place.opts) do if o[1] == 'rpg.shop.entry' then shop_i = i end end
            ctx.option(shop_i); press('a'); settle()
            assert(scene().id == 'rpg_shop', '进书店')
            press('b'); settle()
            assert(scene().place and scene().place.id == 'books' and scene().osel == shop_i, '书店返回光标应在书店这一项，实际 ' .. tostring(scene().osel))
        end)

        -- 8. 讨伐木牌按 B 回到告示板（以前直接退回地图，跳过了上一层）
        flow('hunt_list_b_returns_to_board', function()
            local f = fresh(12)
            for _, q in ipairs(f.pets) do q.stats.toubatsu = 3 end
            ctx.place('work'); settle()
            ctx.option(2); press('a'); settle()
            assert(scene().place == m.hunt_place, '进讨伐木牌')
            -- 告示板等着的海獭老师：在讨伐木牌里挑对象（闲置 45 秒以上）不能把它清掉
            local st = V.calendar(f, m.now()); st.pending.rakko = { area = 'work', day = st.day }
            for _ = 1, 60 * 46 do m.poll_visits() end
            assert(st.pending.rakko, '在讨伐木牌里停留，告示板等着的来访被清掉了')
            press('b'); settle()
            assert(scene().place and scene().place.id == 'work', '讨伐木牌按 B 应回告示板，实际在 ' .. tostring(scene().place and scene().place.name or '地图'))
            assert(scene().osel == 2, '光标停在「讨伐」')
            press('b'); settle()
            assert(scene().draw == m.Outing.draw and not scene().place, '告示板再按 B 回地图')
        end)

        -- 9. 洗澡特写期间完成的小目标：提示条要等特写结束后再出（以前在特写底下播完，玩家看不到）
        flow('goal_toast_not_hidden_by_bath', function()
            local f = fresh(12); local p = pet()
            local function baths() local n = 0; for _, q in ipairs(f.pets) do n = n + (q.stats.baths or 0) end; return n end
            f.goals = { day = G.festival.day, list = { { id = 'bath', base = baths() - 1, paid = false }, { id = 'cook', base = 0, paid = false }, { id = 'hunt', base = 0, paid = false } } }
            wait(2)
            scene().sel = m.Home.index('bath'); local coins = p.coins
            press('a')
            assert(G.bath, '开始洗澡')
            local shown_during, shown_after
            until_(function()
                local msg, t = m.message()
                if msg and msg.key == 'goal.done' then
                    if G.bath and G.bath:blocking() then shown_during = true else shown_after = t end
                end
                return shown_during or shown_after
            end, 900, '小目标提示')
            assert(not shown_during, '小目标提示出现在洗澡特写期间（被特写盖住，等特写结束提示已经没了）')
            assert(shown_after and shown_after >= 140, '小目标提示要完整显示')
            assert(p.coins == coins + 6, '小目标金币只发一次')
        end)

        -- 10. 小目标 + 亲密度升档同一刻：一个一个来，提示条不叠在专属动画上、回家后也不被清掉
        flow('celebrations_one_at_a_time', function()
            G.test_affinity_screens = true
            local ok, err = pcall(function()
                local f = fresh(12); local p = pet()
                for _, q in ipairs(f.pets) do q.stats.meals = 0 end
                assert(require('pantry').buy(f,p,'ramen','bun'))
                f.goals = { day = G.festival.day, list = { { id = 'meal', base = -2, paid = false }, { id = 'cook', base = 0, paid = false }, { id = 'hunt', base = 0, paid = false } } }
                wait(2)
                scene().sel = m.Home.index('food'); press('a')   -- 打开吃饭菜单（子菜单开着时不庆祝）
                assert(scene().sub == 'food', '吃饭菜单')
                Aff.state(f).pts.ode = 5; Aff.gain(f, 'ode', 1, G.festival.day)   -- 同一刻奥德升到 1 档
                press('a')   -- 吃包子：「吃饭 3 次」完成
                local seen, order, overlap, meal_frames = {}, {}, false, 0
                local first_msg = m.message()
                assert(first_msg and first_msg.key == 'food.bun.msg', '先出吃饭的提示')
                local function note(k) if not seen[k] then seen[k] = true; order[#order + 1] = k end end
                for _ = 1, 2400 do
                    local s, msg, t = scene(), m.message()
                    if s.id == 'affinity_up' then note('affinity'); if msg and t > 0 and msg.key == 'goal.done' then overlap = true end; if s.t > 0.8 then ctx.press('a') end end
                    if s.id == 'home' and msg and msg.key == 'goal.done' then note('goal') end
                    if s.id == 'home' and msg and msg.key == 'food.bun.msg' and t > 0 and not seen.affinity then meal_frames = meal_frames + 1 end
                    if seen.goal and seen.affinity then break end
                    wait(1)
                end
                local got = table.concat(order, '>')
                assert(not overlap, '小目标提示叠在升档动画上（顺序 ' .. got .. '）')
                assert(seen.affinity and seen.goal, '两个庆祝没全部出现（小目标提示回家后被清掉）：' .. got)
                assert(meal_frames >= 140, '吃饭提示只显示了 ' .. meal_frames .. ' 帧就被庆祝盖掉')
                assert(order[#order] == 'goal', '有专属动画的先放，回家后再出小目标提示：' .. got)
                local _, t = m.message()
                assert(t >= 140, '回家后的小目标提示完整显示')
            end)
            G.test_affinity_screens = nil
            assert(ok, err)
        end)

        -- 做完一份打工立即到账，到 22 点回家时保持原奖励。
        flow('bedtime_settles_finished_minigame', function()
            local f = fresh(21, 59); local p = pet()
            for _, q in ipairs(f.pets) do q.last = m.now() end
            ctx.place('work'); settle()
            local lemon
            for i, o in ipairs(scene().place.opts) do if o[1] == 'option.lemon' then lemon = i end end
            ctx.option(lemon); press('a'); settle()
            assert(scene().kind == 'lemon', '贴柠檬标签')
            local coins, done = p.coins, p.stats.mini_lemon or 0
            local job = scene()
            job.step, job.offset = 6, 0
            job:update({a=true})
            assert(job.complete and p.coins==coins+3 and p.stats.mini_lemon==done+1)
            assert(m.load().pets[1].coins==coins+3)
            clock(stamp(22, 0, 5)); wait(3)
            assert(scene().id == 'home', '22 点送回家')
            assert(p.coins == coins + 3 and (p.stats.mini_lemon or 0) == done + 1, '做完的柠檬打工到 22 点没发钱（' .. coins .. '→' .. p.coins .. '）')
            -- 没做完：不给
            f = fresh(21, 59); p = pet()
            for _, q in ipairs(f.pets) do q.last = m.now() end
            ctx.place('work'); settle(); ctx.option(lemon); press('a'); settle()
            coins = p.coins; clock(stamp(22, 0, 5)); wait(3)
            assert(scene().id == 'home' and p.coins == coins, '没做完的不给钱')
        end)

        flow('away_report_stays_open_after_bedtime', function()
            local f=fresh(20)
            title(); clock(stamp(23))
            press('a'); settle()
            assert(scene().id=='away_report' and scene().elapsed==10800 and Family.all_asleep(f))
            assert(#scene().before.pets==3)
            press('a')
            assert(scene().id=='away_report')
            wait(90)
            assert(scene().id=='away_report')
            press('a'); settle()
            assert(scene().id=='home' and Family.all_asleep(f))
        end)

        flow('plated_meal_is_served_before_sleep', function()
            local f=fresh(21,59,59); goals(f,'cook')
            f.goals.list[2]={id='meal',base=0}
            ctx.place('kitchen'); m.outing.cook('shelf')
            local dish=scene()
            dish.picks={'flour','egg','milk'}
            dish:start_cooking(); dish:update({a=true})
            for i=1,#dish.dish.steps do dish.scores[i]=2 end
            dish:finish_dish()
            assert(dish.phase=='plate' and not dish.applied and pet().coins==10 and m.load().pets[1].coins==10)
            clock(stamp(22)); wait(3)
            assert(scene().id=='home' and dish.applied and Family.all_asleep(f) and pet().coins==18)
            local saved=m.load()
            for i,p in ipairs(saved.pets) do
                assert(p.stats.meals==1 and p.hunger>80 and p.sleeping and dish.members[i]==i)
            end
            dish:apply()
            assert(pet().stats.meals==1 and pet().coins==18)
        end)

        flow('goals_pay_the_finisher_across_midnight', function()
            local f=fresh(17); goals(f,'cook')
            ctx.place('work'); settle()
            local s=E.new({G=G,family=f,pet=pet(),now=m.now,save=m.outing.save},'rakko','work','work:eve',function() end)
            m.set_scene(s)
            s.accept=0; s:update({a=true}); s:update({a=true})
            assert(f.pets[1].coins==8 and f.pets[2].coins==0 and m.load().pets[1].coins==8)
            m.pick(2); title()
            local saved=m.load()
            m.set_family(saved)
            clock(stamp(12)+86400); m.ui.fade=nil
            press('a'); settle()
            assert(scene().id=='away_report')
            wait(60); press('a'); settle()
            local msg=m.message()
            assert(saved.pets[1].coins==8 and saved.pets[2].coins==0 and saved.goals.day~=DAY)
            assert(scene().id=='home' and msg and msg.key=='goal.done' and not next(saved.goal_notices))
            assert(m.load().pets[1].coins==8)
        end)

        flow('resuming_after_22_closes_stargazing_and_checks_reward_time', function()
            local f=fresh(21); goals(f,'cook')
            ctx.place('meadow'); m.outing.outdoor('stars'); settle()
            local s=scene()
            assert(s.id=='outdoor')
            s:advance(); s:advance()
            clock(stamp(12)+86400); press('a'); settle()
            assert(scene().id=='home' and not s.summary and not Family.all_asleep(f))
            for _,p in ipairs(f.pets) do assert(not p.stats.outdoor) end
            local stars=Outdoor.find('stars')
            for _,hour in ipairs({12,22,1}) do
                local award,why=Outdoor.reward(stars,f,stamp(hour))
                assert(not award and why=='outdoor.night_only')
            end
        end)
        -- 12. 睡着时的来访：22 点入睡后，家里挂着的飞鼠来访（0–24 点）不能整晚站在屋里
        flow('bedtime_clears_home_guest', function()
            local f = fresh(21, 59, 50)
            for _, q in ipairs(f.pets) do q.last = m.now() end
            local st = V.calendar(f, m.now()); st.pending.momonga = { area = 'home', day = st.day }
            assert(V.available(f, 'home') == 'momonga')
            clock(stamp(22, 0, 30)); wait(3)
            assert(require('family').all_asleep(f), '22 点三只都睡了')
            m.poll_visits()
            assert(V.available(f, 'home') == nil, '睡着后飞鼠还站在屋里')
        end)

        -- 13. 正在吃东西时按 B（来访/读书菜单）不能提示「嘘……在睡觉呢」：大家醒着，只是要等吃完
        flow('busy_eating_is_not_asleep', function()
            local f = fresh(12)
            wait(2)
            m.start_meal(m.outing.foods[1], 1); wait(1)
            assert(next(G.meal_t), '正在吃')
            press('b')
            local msg = m.message()
            assert(scene().id == 'home', '吃东西时不进读书/来访菜单')
            assert(msg and msg.key ~= 'home.hush', '醒着在吃东西，却提示「嘘……在睡觉呢」')
            assert(msg.key == 'home.eating', '提示等吃完：' .. tostring(msg.key))
            for _, q in ipairs(f.pets) do q.sleeping = true end
            G.meal_t, G.ramen_t = {}, {}
            m.clear_message(); press('b')
            msg = m.message(); assert(msg and msg.key == 'home.hush', '真睡着时仍提示在睡觉')
        end)

        -- 14. 11-20 作者：过场漫画全部删掉 → 节日当天回家不再弹过场，回家提示完整显示
        flow('festival_no_cutscene', function()
            local real_event = G.festival.event
            local ok, err = pcall(function()
                assert(not love.filesystem.getInfo('assets/cut'), 'assets/cut 里不应再有过场图')
                fresh(12); wait(2)
                G.festival.event = Festival.events[1]   -- 当天按万圣节算（只换节日事件，不改日期）
                m.back_home('outing.weeds_done', 5)
                local shown = 0
                for _ = 1, 600 do
                    local s, msg, t = scene(), m.message()
                    assert(s.id ~= 'cutscene', '节日过场不该再出现')
                    if s.id == 'home' and msg and msg.key == 'outing.weeds_done' and t > 0 then shown = shown + 1 end
                    wait(1)
                end
                assert(shown >= 140, '回家提示只显示了 ' .. shown .. ' 帧')
                assert(scene().id == 'home', '一直留在家里')
            end)
            G.festival.event = real_event
            assert(ok, err)
        end)

        ctx.finish(failures > 0 and 1 or 0)
    end

    -- 同步部分先跑
    log(string.format('logic: day=%s', DAY))
    co = coroutine.create(function()
        local ok, err = xpcall(run, debug.traceback)
        if not ok then record('coroutine', false, err); ctx.finish(1) end
    end)
    local s = {}
    function s:before()
        if coroutine.status(co) == 'dead' then return end
        local ok, err = coroutine.resume(co)
        if not ok then record('resume', false, err); ctx.finish(1) end
    end
    function s:after_draw() end
    return s
end
return M

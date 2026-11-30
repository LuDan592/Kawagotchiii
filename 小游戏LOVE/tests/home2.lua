-- g2（2026-10-25 作者 试玩）：在家吃饭每种食物有自己的吃法（含穿衣）、洗澡动画、乌萨奇睡觉不蠕动、窗外天空随时间。
-- 走真实 Home 场景：按菜单键进吃饭/洗澡/睡觉，逐帧推进，截图写到 CHII_SHOTS。
local Homes = require("homes")
local Foods, WindowSky, Bath, Anim, Pet = require("foods"), require("window_sky"), require("bath"), require("anim"), require("pet")
local M = {}
M.__index = M

function M.new(ctx)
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
local function trace(t) io.stderr:write("home2: " .. t .. "\n"); io.stderr:flush() end

function M:press(key) self.ctx.input({ [key] = true }); wait(1) end

function M:run()
    local c, G, log = self.ctx, self.ctx.G, self.ctx.log
    local fam = c.family()
        for _, p in ipairs(fam.pets) do p.hunger, p.energy, p.clean, p.sleeping = 10, 90, 40, false end
    for _, p in ipairs(fam.pets) do p.coins = 500 end
    G.home_force = "chiikawa"
    c.home(); wait(5)
    -- 11-04 状态小图标：三只分别饿、脏、困时头顶冒对应小泡（不改脸），截图；之后恢复
    do
        local N = require("need_icons")
        local keep = {}
        for i, p in ipairs(fam.pets) do keep[i] = { p.hunger, p.clean, p.energy, p.happy } end
        for _, p in ipairs(fam.pets) do p.hunger, p.clean, p.energy, p.happy = 80, 80, 80, 80 end
        fam.pets[1].hunger = 10; fam.pets[2].clean = 10; fam.pets[3].energy = 5
        assert(N.pick(fam.pets[1]) == "bowl" and N.pick(fam.pets[2]) == "drop" and N.pick(fam.pets[3]) == "zzz", "Need icon picks lowest need")
        wait(20); c.shot("h00_need_icons")
        for i, p in ipairs(fam.pets) do p.hunger, p.clean, p.energy, p.happy = unpack(keep[i]) end
        assert(fam.pets[1].hunger == keep[1][1], "Restored")
    end

    trace("step 1")
    -- 1. 食物清单：原作食物 ≥6 种（美术到位的才上架），包子/拉面在前两位
    local list = Foods.available()
    log("foods available: " .. #list)
    assert(list[1].id == "bun" and list[2].id == "ramen", "Bun and ramen keep their slots")
    for _, f in ipairs(Foods.list) do
        assert(f.name and f.msg and f.hunger > 0 and f.cost >= 0, "Food data " .. f.id)
    end

    -- 通过两家店备好每种两份，吃掉一份后仍保留原有菜单位置。
    local Pantry=require('pantry')
    for shop,ids in pairs(Pantry.SHOPS) do
        for _,id in ipairs(ids) do for _=1,2 do assert(Pantry.buy(fam,fam.pets[1],shop,id)) end end
    end
    trace("step 2")
    -- 2. 吃饭菜单：两列格子，方向键选到每一格，A 吃到对应的食物
    for k, f in ipairs(list) do
        c.home(); wait(2)
        local s = c.scene()
        s.sel = 1; self:press("a")
        assert(s.sub == "food", "Food menu opens")
        -- 用方向键走到第 k 格
        local guard = 0
        while s.fsel ~= k and guard < 20 do
            local row, want = math.floor((s.fsel-1)/2), math.floor((k-1)/2)
            if row < want then self:press("down") elseif row > want then self:press("up")
            else self:press(s.fsel < k and "right" or "left") end
            guard = guard + 1
        end
        assert(s.fsel == k, "Reach food " .. f.id)
        if k == 1 then c.shot("h01_food_menu") end
        local p = fam.pets[fam.current]
        local reward=0
        for _, goal in ipairs(require('goals').progress(fam,os.date('%Y-%m-%d',p.last))) do
            if goal.id=='meal' and not goal.entry.paid and goal.got+1==goal.n then reward=goal.coins end
        end
        local meals, coins, stock = p.stats.meals, p.coins, Pantry.count(fam,f.id)
        p.hunger = 10
        self:press("a")
        assert(p.stats.meals == meals + 1 and p.coins == coins+reward and Pantry.count(fam,f.id)==stock-1, "Ate one owned serving without paying again " .. f.id)
        local a = G.anims[p.char]
        assert(a.food == f and a.action == Foods.action(G.chars[p.char], f, c.wear(p.char)), "Meal clip for " .. f.id)
        wait(8); c.shot("h02_eat_" .. f.id .. "_" .. p.char)
        -- 吃完回到待机
        local guard2 = 0
        while G.meal_t[p.char] and guard2 < 1200 do wait(1); guard2 = guard2 + 1 end
        wait(2)
        assert(not G.meal_t[p.char] and a.action == "idle", "Meal ends for " .. f.id)
        fam.current = fam.current % 3 + 1
    end
    log("food menu: every food reachable with the d-pad and eaten with its clip=OK")

    trace("step 3")
    -- 3. 三只 × 每种食物 × 不穿/穿衣：动作选择正确、捧手吃有咬一口换阶段、穿衣不再是整段静止服装图
    for char = 1, 3 do
        local ch = G.chars[char]
        for _, f in ipairs(list) do
            local action = Foods.action(ch, f)
            if f.style == "ramen" then assert(action == "ramen") end
            if f.id == "bun" and (ch.anim.eat.real or ch.anim.eat.retired) then
                assert(action == "eat", "Real or safely retired bun clip")
            end
            if f.id ~= "bun" and f.style ~= "ramen" and ch.anim.hold.real then assert(action == "hold") end
            if action == "hold" then
                local n = ch.anim.hold.base
                local seen = {}
                for i = 1, #ch.anim.hold.frames do seen[Foods.stage(i, n)] = true end
                assert(seen[1] and seen[2] and seen[3], "Bite stages whole→bitten→small")
                local hands = Foods.HANDS[ch.hands_key]
                assert(hands and #hands == n, "Hand anchors for every hold frame " .. ch.hands_key)
            end
        end
        -- 服装捧手帧：登记了手位的要逐帧都有（没登记的＝捧手框.json _skip，吃饭退回立绘）；
        -- 上架的 g8 限定服装（舞妓三只、南瓜乌萨奇）有捧手帧就必须有手位、吃饭走服装捧手帧（merge-g2 接入）
        for _, set in pairs(ch.outfit_sets or {}) do
            local hands = set.hold and Foods.HANDS[set.hold.key]
            if hands then assert(#hands == set.hold.base, "Hand anchors for every frame of " .. set.hold.key) end
        end
        for _, o in ipairs(require("outfits_ltd")) do
            local img = ch.outfit[o.id]
            if img and ch.outfit_hold[img] then
                assert(Foods.HANDS[ch.outfit_hold[img].key] and Foods.action(ch, Foods.onigiri, img) == "hold", "Listed limited outfit eats with its hold set: " .. ch.outfit_hold[img].key)
            end
        end
    end
    -- 穿着节日衣服吃：没有该服装的捧手帧时，按 Anim.DRESSED_MEAL 后备；有就用服装帧
    for char = 1, 3 do
        local p = fam.pets[char]
        local ids = {}
        for id in pairs(G.chars[char].outfit) do ids[#ids+1] = id end
        table.sort(ids)
        local id = G.chars[char].outfit.ghost and "ghost" or ids[1]
        p.owned[id] = true; p.wear = id; p.manual_wear_day = G.festival.day
    end
    c.home(); wait(3)
    local pick = { list[1] }
    for _, f in ipairs(list) do if f.style == "spoon" or f.style == "fork" or f.id == "cake" then pick[#pick+1] = f end end
    if #pick == 1 then pick[2] = list[2] end
    for k, f in ipairs(pick) do
        for char = 1, 3 do fam.pets[char].hunger = 10; c.meal(f, char) end
        wait(12); c.shot("h03_dressed_eat_" .. f.id)
        for char = 1, 3 do
            local a = G.anims[char]
            assert(Anim.MEAL[a.action], "Dressed still plays a meal clip")
        end
        local guard = 0
        while next(G.meal_t) and guard < 1500 do wait(1); guard = guard + 1 end
        wait(2)
    end
    for char = 1, 3 do fam.pets[char].wear = nil; fam.pets[char].manual_wear_day = nil end
    log("dressed meals play a real eating clip (outfit set or " .. Anim.DRESSED_MEAL .. " fallback)=OK")

    trace("step 4")
    -- 4. 洗澡：渐暗 → 澡盆特写 → 回家闪光；特写时按键不生效；洗完干净
    c.home(); wait(3)
    local s = c.scene()
    local p = fam.pets[fam.current]
    p.clean = 20
    s.sel = 2; self:press("a")   -- 菜单：吃饭 洗澡 睡觉 外出 状态（g1 去掉了玩耍）
    assert(G.bath and p.clean > 99.9, "Bath starts and cleans")
    wait(math.floor(Bath.FADE_OUT * 60) + 60)
    c.shot("h04_bath_soak")
    local sel = s.sel
    self:press("right")
    assert(s.sel == sel, "Bath close-up blocks menu input")
    wait(60); c.shot("h05_bath_soak2")
    wait(70); c.shot("h05b_bath_towel")   -- 11-03 泡到后段顶上毛巾
    local guard = 0
    while G.bath and G.bath:blocking() and guard < 600 do wait(1); guard = guard + 1 end
    wait(20); c.shot("h06_bath_sparkle")
    local m = c.message()
    assert(m and m:len() > 0, "Bathed toast shown after returning home")
    while G.bath and guard < 1200 do wait(1); guard = guard + 1 end
    assert(not G.bath, "Bath animation finishes")
    self:press("right"); assert(s.sel == sel % 5 + 1, "Input works after bath")
    log("bath: fade → tub close-up (input blocked) → sparkle → toast=OK")

    trace("step 5")
    -- 5. 睡觉：乌萨奇只用一张睡觉图（不再 4 张来回换＝蠕动），呼吸 ≤1px
    assert(#G.chars[3].anim.sleep.frames == 1, "Usagi sleeps on one calm frame")
    for _, pp in ipairs(fam.pets) do pp.sleeping = true end
    wait(30); c.shot("h07_sleep_all")
    local a = G.anims[3]
    local first = a:image()
    for _ = 1, 240 do wait(1); assert(a:image() == first, "Usagi sleep frame never changes") end
    for _, pp in ipairs(fam.pets) do pp.sleeping = false end
    wait(5)
    log("usagi sleep: 1 frame, slow breathing=OK")

    trace("step 6")
    -- 6. 窗外天空：早晨/白天/傍晚/夜晚，按游戏时钟；天气按日期固定；冬天下雪
    local base = os.time({ year = 2026, month = 3, day = 15, hour = 12 })
    local function at(h, day, month)
        return os.time({ year = 2026, month = month or 3, day = day or 15, hour = math.floor(h), min = math.floor((h % 1) * 60) })
    end
    local expect = { { 3, "night" }, { 6, "morning" }, { 12, "day" }, { 17.5, "evening" }, { 22, "night" } }
    for _, e in ipairs(expect) do
        local st = WindowSky.state(at(e[1]))
        assert(st.a == e[2] or st.b == e[2], "Sky phase at " .. e[1] .. "h: " .. st.a .. "/" .. st.b)
    end
    -- 和户外时段（daytime.lua）一致
    local Time = require("daytime")
    for _, h in ipairs({ 3, 6, 12, 17.5, 22 }) do
        local st = WindowSky.state(at(h))
        assert(st.a == WindowSky.NAME[Time.period(at(h))], "Window sky follows Time.period at " .. h)
    end
    assert(WindowSky.state(at(22)).night > 0.99 and WindowSky.state(at(12)).night == 0, "Night amount")
    assert(WindowSky.state(at(22)).room[1] < 0.8, "Room tinted at night")
    assert(WindowSky.weather(at(9)) == WindowSky.weather(at(20)), "Weather fixed for the whole day")
    local kinds = {}
    for d = 1, 60 do kinds[WindowSky.weather(os.time({ year = 2026, month = 1 + (d - 1) % 12, day = 1 + d % 28, hour = 12 }))] = true end
    assert(kinds.sunny and kinds.cloudy and (kinds.rain or kinds.snow), "Weather varies by day")
    for d = 1, 28 do assert(WindowSky.weather(os.time({ year = 2026, month = 7, day = d, hour = 12 })) ~= "snow", "No snow in July") end
    -- 截图：四个时段 + 各种天气（找一个对应天气的日子）
    local function day_with(kind, month)
        for d = 1, 28 do
            local t = os.time({ year = 2026, month = month, day = d, hour = 12 })
            if WindowSky.weather(t) == kind then return d end
        end
    end
    G.home_force = "chiikawa"; c.home(); wait(2)
    local sunny = day_with("sunny", 3)
    for _, e in ipairs({ { 6, "morning" }, { 12, "day" }, { 17.5, "evening" }, { 22, "night" } }) do
        c.set_now(at(e[1], sunny)); wait(3); c.shot("h08_window_" .. e[2])
    end
    for _, w in ipairs({ { "cloudy", 3 }, { "rain", 3 }, { "snow", 1 } }) do
        local d = day_with(w[1], w[2])
        assert(d, "Some day has " .. w[1])
        c.set_now(at(12, d, w[2])); wait(20); c.shot("h09_window_" .. w[1])
        c.set_now(at(22, d, w[2])); wait(20); c.shot("h09_window_" .. w[1] .. "_night")
    end
    -- 其他家：乌萨奇家的窗也跟着变；洞窟没窗只调房间色
    for _, hid in ipairs({ "usagi", "hachiware" }) do
        G.home_force = hid; c.home(); c.set_now(at(22, sunny)); wait(20); c.shot("h10_" .. hid .. "_night")
        c.set_now(at(17.5, sunny)); wait(3); c.shot("h10_" .. hid .. "_evening")
    end
    G.home_force = nil
    c.set_now(base)
    -- 窗户登记表格式（给其他家用）
    for key, def in pairs(WindowSky.WINDOWS) do
        local list = def.patch and { def } or def
        for _, w in ipairs(list) do
            assert(love.filesystem.getInfo(w.patch, "file") and #w.sky == 4 and w.x and w.y, "Window entry " .. key)
        end
    end
    log("window sky: morning/day/evening/night + daily weather + night room tint=OK")

    -- 7. 野餐：篮子里是饭团，按 A 的那只吃饭团（不是包子）
    for _, pp in ipairs(fam.pets) do pp.sleeping = false end
    local Outdoor = require("outdoor")
    local pic = Outdoor.new({ G = G, family = fam, now = os.time, wear = c.wear }, "picnic", function() end)
    pic:advance()
    local who = pic.party[1]
    local pl = pic.players[who]
    assert(pl.food and pl.food.id == "onigiri", "Picnic eats rice balls")
    assert(pl.action == Foods.action(G.chars[who], Foods.onigiri, c.wear(who)), "Picnic uses the rice-ball eating clip")
    log("picnic eats onigiri with its own clip=OK")
    self:away()
end

-- 离开 48 小时后「标题 → 按 A 继续」进家（11-09 作者 真机 1.5：「你不在的48小时里…」之后闪出几个画面还没看清就没了）。
-- 原因：只有一条 150 帧的提示条，任何按键（家里 A=吃饭）都会把它顶掉，之后亲密度全屏画面一个接一个，一按就过。
-- 现在：先停在「离开期间」汇总卡片（不自动消失、出现 0.8 秒内按键无效、按 A 才进家），再由庆祝流程一个一个放，
-- 每个亲密度画面连按 A 也至少显示 1.5 秒。
function M:away()
    local c, G, log = self.ctx, self.ctx.G, self.ctx.log
    local fam = c.family()
    local Away, Aff = require("away"), require("affinity")
    G.test_affinity_screens = true
    local base = os.time({ year = 2026, month = 3, day = 15, hour = 12 })
    G.test_now, G.time_offset = base, 0
    for _, p in ipairs(fam.pets) do
        p.sleeping = false; p.hunger, p.clean, p.energy, p.happy = 80, 80, 80, 80
        p.stats.meals, p.stats.hunt_wins, p.stats.buns_wins, p.stats.cook = 60, 1, 1, 1
        p.stats.weeds, p.stats.baths, p.stats.outdoor, p.stats.visits = 100, 30, 10, 5
        p.last = base - 48 * 3600   -- 离开 48 小时（时钟不动，存档里的「上次」往前拨）
    end
    Aff.state(fam).news = { { cast = "momonga", tier = 1 }, { cast = "ode", tier = 2 } }
    local want_news = Away.pending(fam)
    assert(want_news == 2, "Fixture has 2 affinity waiting")
    -- 测试模式下标题 15 帧后自己按 A（main.lua test_language_select），协程在标题期间不被调度
    c.title(); wait(1)
    local s = c.scene()
    assert(s.id == "away_report", "Coming home after 48h opens the away card, got " .. tostring(s.id))
    assert(s.elapsed >= 48 * 3600 and s.friends == 2, "Card counts the waiting celebrations")
    assert(c.feedback() == nil, "No one-slot toast competes with the card")
    local frames = 0
    local function card_wait(n, inp) for _ = 1, n do if inp then c.input(inp) end; wait(1); frames = frames + 1 end end
    card_wait(10); c.shot("away_card_early")
    card_wait(5, { a = true })
    assert(c.scene() == s, "A within the first 0.8 s is ignored")
    card_wait(600)
    assert(c.scene() == s, "Card stays up with no key (600 frames)")
    c.shot("away_card"); log("away card: stays 600+ frames without a key, early A ignored=OK")
    c.input({ a = true }); wait(1)
    assert(c.scene().id ~= "away_report", "A after the hold closes the card")
    -- 回家后的庆祝队列：一直连按 A（最坏情况），每个全屏画面都要至少 1.5 秒
    local seen, cur, len = {}, nil, 0
    local function full(sc) return sc.id == "affinity_up" end
    for n = 1, 4000 do
        local sc = c.scene()
        if full(sc) then
            if cur ~= sc then
                cur, len = sc, 0; seen[#seen + 1] = { id = sc.id, len = 0 }
                if #seen == 1 or #seen == 10 then c.shot("away_queue_" .. #seen) end
            end
            len = len + 1; seen[#seen].len = len
            c.input({ a = true })
        else
            cur = nil
            if sc.id == "home" and n > 60 and #seen >= want_news then break end
        end
        wait(1)
    end
    assert(#seen == want_news, "Every waiting celebration is shown one by one: " .. #seen)
    for i, e in ipairs(seen) do
        assert(e.len >= 90, string.format("Screen %d (%s) shown only %d frames", i, e.id, e.len))
    end
    log(string.format("away queue: %d full-screen scenes one by one under constant A, each >= 90 frames (min %d)", #seen,
        (function() local m = 1e9; for _, e in ipairs(seen) do m = math.min(m, e.len) end; return m end)()))
    G.test_affinity_screens = nil
end

return M

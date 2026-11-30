-- 户外小活动（2026-10-25 作者：「再添加一些外出可以做的事情」「去户外参加活动是可以增加心情的」）。
--
-- 活动注册格式（Outdoor.ACTIVITIES，有序列表，一项一个活动）：
--   { id="acorns",               -- 唯一 id；文字 lang 键 outdoor.<id>.name / .desc / .act / .done
--     bg="bg_forest",            -- 背景：G.img 的键，或 assets/ 下文件名（不带 .png）
--     feet=400,                  -- 三只脚底 y；front="picnic" 表示站在野餐桌后（桌子盖住脚）
--     clips={ambient={...},act={...}},  -- 每只（1 吉伊 2 小八 3 乌萨奇）的常驻/按 A 时动作名（anim 里的 act_* / eat / idle）
--     goal=6,                    -- 按几次 A 完成；"party" = 参加人数
--     reward={happy=10,hunger=0,energy=-5}, item={acorn=6},  -- 每位参加者的变化；item 记在 life.items
--     night=true / daily=true,   -- 只在就寝前的晚上（19:00–21:59）/ 每天一次
--   }
-- 在 outings.lua 某个地点的 opts 里写一行 Outings.activity("<id>") 就接入。参加者＝醒着的三主角（一起出门）。
-- 只用已验收的单人动作图（同一比例 SCALE，不拉伸），道具是 assets/outdoor/ 真图；游戏化设定，原作出处见各条注释。
local Textures = require("textures")
local UI, L, Anim = require("ui"), require("lang"), require("anim")
local Activities, Sfx, Voice = require("activities"), require("sfx"), require("voice")
local V = require("visits")
local Pet = require("pet")
local Time, Backdrop = require("daytime"), require("backdrop")
local Outdoor = { art = {} }
Outdoor.SCALE = 0.8
Outdoor.X = { 200, 360, 520 }
Outdoor.ACTIVITIES = {
    -- 野餐：休息处的野餐桌，大家拿出饭团一起吃（原作常有三人野外吃便当的日常；游戏化）
    -- food：按 A 时吃哪种食物（foods.lua；篮子里是饭团，吃饭团的捧手吃，g2 2026-10-25）
    { id="picnic", bg="bg_picnic", feet=350, front="picnic", goal="party", daily=true, food="onigiri",
      clips={ act={ "eat", "eat", "eat" } },
      reward={ happy=22, hunger=12 }, voice="meal" },
    -- 捡橡果：原作 2022-10-30「どんぐりDJ」里三人都戴橡果帽、乌萨奇磨橡果；这里只捡橡果，不做 DJ
    { id="acorns", bg="bg_forest", feet=400, goal=6,
      clips={ act={ "act_happy_hop", "act_stretch", "act_proud" } },
      reward={ happy=22, energy=-8 }, item={ acorn=6 }, voice="happy" },
    -- 赏花：草地上的小野花一朵朵开，小八用相机拍下来（小八拍照是游戏里已有的动作；游戏化）
    { id="flowers", bg="bg_forest", feet=400, goal=5,
      clips={ ambient={ "act_sit_daze", "act_camera", "idle" }, act={ "act_happy_hop", nil, "act_proud" } },
      reward={ happy=20, energy=-6 }, voice="happy" },
    -- 看星星：原作 2020-10-09 小八在夜里看流星（动画第 48 话前后）；三只坐着等流星，只有晚上能去
    -- 背景就是原っぱ：晚上 Backdrop 自动换成夜晚图（bg_forest_night），角色也按时段轻微偏蓝（g7）
    { id="stars", bg="bg_forest", feet=400, goal=3, night=true,
      clips={ ambient={ "act_sit_daze", "act_daze", "idle" } },
      reward={ happy=22, energy=-4 }, voice="happy" },
}
function Outdoor.find(id)
    for _, d in ipairs(Outdoor.ACTIVITIES) do if d.id == id then return d end end
end
-- 道具真图（assets/outdoor/）。缺图时该道具不画，不用程序图冒充。
local PROPS = { "picnic_basket", "acorn", "acorn_pile", "flowers", "shooting_star" }
local function image(path)
    if not love.filesystem.getInfo(path, "file") then return nil end
    local ok, img = pcall(Textures.image, path)
    return ok and img or nil
end
function Outdoor.load()
    local paths={}
    for _,name in ipairs(PROPS) do paths[name]="assets/outdoor/"..name..".png" end
    Outdoor.art=Textures.lazy_images(paths)
end
local function prop(name, x, by, h, alpha, sx)
    local img = Outdoor.art[name]
    if not img then return false end
    local k = h / img:getHeight()
    -- 道具在场景里，跟背景同样按时段变暗；流星自己发光不压暗
    if name == "shooting_star" then love.graphics.setColor(1, 1, 1, alpha or 1) else Time.apply_prop(1, 1, 1, alpha or 1) end
    Textures.draw(img, x, by, 0, k * (sx or 1), k, img:getWidth() / 2, img:getHeight())
    return true
end

-- 规则 -------------------------------------------------------------------------------------------
-- 晚上＝daytime.lua 的 night 时段（19:00–4:59），和背景换夜空用同一个函数
function Outdoor.is_night(t) return Time.is_night(t) end
local function state(f)
    local st = V.state(f)
    st.outdoor = type(st.outdoor) == "table" and st.outdoor or {}
    return st
end
local function can_join(p, d)
    if d and d.food then return not p.sleeping end
    return not p.sleeping and p.energy>0 and not p.needs_rest
end
function Outdoor.party(f, d, eaters_only)
    local list = {}
    for i, p in ipairs(f.pets) do
        if can_join(p,d) and (not eaters_only or Pet.can_feed(p)) then list[#list + 1] = i end
    end
    return list
end
-- 能不能开始：返回 nil 或提示的 lang 键
function Outdoor.blocked(d, f, pet, t)
    if not d.food and (pet.sleeping or pet.needs_rest or pet.energy < 10) then return "outing.too_tired" end
    if d.night and (not Outdoor.is_night(t) or Time.bedtime(t)) then return "outdoor.night_only" end
    if d.daily and state(f).outdoor[d.id] == os.date("%Y-%m-%d", t) then return "outdoor." .. d.id .. ".today" end
    -- 11-19 野餐：吃饱的也一起坐着开心，只有吃得下的才吃饭团；全家都睡着才不能开
    if d.food and #Outdoor.party(f,d) == 0 then return "pet.sleeping" end
end
local function clamp(v) return math.max(0, math.min(100, v)) end
-- 完成：每位参加者开心/饱腹/精力变化，物品记在家庭；返回给提示用的数值。
function Outdoor.reward(d, f, t, started_party)
    if d.night and (not Outdoor.is_night(t) or Time.bedtime(t)) then return nil, "outdoor.night_only" end
    local st = state(f)
    local day = d.daily and os.date("%Y-%m-%d", t)
    if day and st.outdoor[d.id] == day then return nil, "outdoor." .. d.id .. ".today" end
    local count_joined = 0
    for _, i in ipairs(started_party or Outdoor.party(f,d)) do
        local p = f.pets[i]
        if can_join(p,d) then
            count_joined = count_joined + 1
            if d.food then
                if not Pet.feed(p,d.reward) then p.happy = clamp(p.happy + (d.reward.happy or 0)) end
            else
                p.happy = clamp(p.happy + (d.reward.happy or 0))
                p.hunger = clamp(p.hunger + (d.reward.hunger or 0))
                p.energy = clamp(p.energy + (d.reward.energy or 0))
            end
            p.stats.outdoor = (p.stats.outdoor or 0) + 1
        end
    end
    if count_joined == 0 then return nil, d.food and "pet.sleeping" or "outing.too_tired" end
    local item, count, total
    for k, n in pairs(d.item or {}) do
        st.items[k] = (tonumber(st.items[k]) or 0) + n
        item, count, total = k, n, st.items[k]
    end
    if day then st.outdoor[d.id] = day end
    return { happy = d.reward.happy or 0, party = count_joined, item = item, count = count, total = total }
end
-- 数值（2026-10-25 g1 调）：开心 14 小时掉光；正常照顾（饿了喂、脏了洗）+ 每天出门 2 次各做一件事 ≈ 睡前 50，
-- 3 次 ≈ 80，只出 1 次会见底——开心主要靠外出。main.lua CHII_TEST=outing 末尾有按这套规则跑一周的断言。
-- 出门散步：从家出门时，醒着的每只开心 +WALK（每 2 小时最多一次，不能进出刷）。返回是否生效。
Outdoor.WALK, Outdoor.WALK_GAP = 8, 2 * 3600
function Outdoor.walk(f, t)
    local st = state(f)
    local last = tonumber(st.outdoor.walk) or -math.huge
    if t - last < Outdoor.WALK_GAP and t >= last then return false end
    local walked = false
    for _, p in ipairs(f.pets) do
        if not p.sleeping then p.happy = clamp(p.happy + Outdoor.WALK); walked = true end
    end
    if walked then st.outdoor.walk = t end
    return walked
end

-- 场景 -------------------------------------------------------------------------------------------
-- ctx: G, family, pet, now(), wear(i)；done(summary 或 nil)
function Outdoor.new(ctx, id, done)
    local d = assert(Outdoor.find(id), "Unknown outdoor activity " .. tostring(id))
    local G, f = ctx.G, ctx.family
    Voice.stop()
    local s = { id = "outdoor", def = d, t = 0, step = 0, players = {}, acts = {}, pops = {}, party = Outdoor.party(f,d),
        accept = 0, bg = G.img[d.bg] or G.img.bg_picnic }
    s.turns = d.food and Outdoor.party(f,d,true) or s.party
    if #s.turns == 0 then s.turns = s.party end
    s.goal = d.goal == "party" and #s.turns or d.goal
    for _, i in ipairs(s.party) do
        local pl = Anim.new(G.chars[i], (i - 1) * 0.39)
        s.players[i] = pl
        local amb = d.clips.ambient and d.clips.ambient[i]
        if amb and amb ~= "idle" and G.chars[i].anim[amb] then pl:play(amb, true, "timeline"); s.acts[i] = { clip = amb, t = 0, len = math.huge } end
    end
    local function dressed(i) return ctx.wear and ctx.wear(i) end
    -- 穿着的衣服有这个动作的服装动作套（资料/服装动作规范.md）就照播，没有才退回立绘小跳
    local function bare(i, clip)
        local o = dressed(i)
        if not o then return true end
        local sets = G.chars[i].outfit_sets
        local name = Anim.dressed_clip(G.chars[i], clip)
        return sets and sets[o] and name and sets[o][name] and true or false
    end
    -- 按 A：轮到下一位做自己的动作；dur 秒后回到常驻动作
    local function act(i, clip, dur)
        local pl, c = s.players[i], G.chars[i]
        if not pl or not clip or not c.anim[clip] then return end
        if clip == "eat" then
            -- 吃 d.food（默认包子）：按食物选吃法（捧手吃 + 食物画在手里；穿衣有服装捧手帧就用）
            local Foods = require("foods")
            local food = Foods[d.food or "bun"] or Foods.bun
            local action = Foods.action(c, food, dressed(i))
            pl:play(action, true); pl.food, pl.meal_len = food, Anim.duration(c, action)
            s.acts[i] = nil; return
        end
        if not bare(i, clip) then s.acts[i] = { clip = "idle", t = 0, len = dur, hop = true }; return end
        pl:play(clip, true, "timeline"); s.acts[i] = { clip = clip, t = 0, len = dur }
    end
    local function resume(i)
        local amb = d.clips.ambient and d.clips.ambient[i]
        if amb and amb ~= "idle" and bare(i, amb) then
            s.players[i]:play(amb, true, "timeline"); s.acts[i] = { clip = amb, t = 0, len = math.huge }
        else s.players[i]:play("idle"); s.acts[i] = nil end
    end
    function s:advance()
        local clock = ctx.now()
        if d.night and (not Outdoor.is_night(clock) or Time.bedtime(clock)) then
            self.closed = true; done(nil, "outdoor.night_only"); return
        end
        self.step = self.step + 1
        local who = #self.turns > 0 and self.turns[(self.step - 1) % #self.turns + 1]
        local clip = who and d.clips.act and d.clips.act[who]
        if who then act(who, clip, 1.6) end
        self.pops[#self.pops + 1] = { n = self.step, t = 0, who = who }
        if who and G.react then G.react(who, d.voice or "happy") end
        Sfx.play(self.step >= self.goal and "stamp" or "ok")
        if self.step >= self.goal then
            self.complete = true
            local why
            self.summary, why = Outdoor.reward(d, f, clock, self.party)
            if not self.summary then self.closed = true; done(nil, why)
            elseif ctx.save then ctx.save() end
        end
    end
    function s:update(inp)
        self.t = self.t + 1 / 60
        for i, pl in pairs(self.players) do
            pl:update(1 / 60)
            local a = self.acts[i]
            if a then
                a.t = a.t + 1 / 60
                if a.t >= a.len then resume(i) end
            end
        end
        for _, p in ipairs(self.pops) do p.t = p.t + 1 / 60 end
        if self.closed then return end
        if self.complete then
            if (inp.a or inp.b) and self.t >= self.accept then self.closed = true; Sfx.play("back"); done(self.summary) end
            return
        end
        if inp.b then self.closed = true; Sfx.play("back"); done(nil); return end
        -- 一次动作留 0.4 秒，连按不会一眨眼做完
        if inp.a and self.t >= self.accept then
            self.accept = self.t + 0.4
            self:advance()
            if self.complete then self.accept = self.t + 0.6 end
        end
    end
    -- 道具层 -----------------------------------------------------------------
    -- 橡果落在三只脚边的空地上（角色占 x 150–250 / 310–410 / 470–570），捡到的飞进右下的叶子堆
    local ACORNS = { { 105, 420 }, { 280, 418 }, { 440, 422 }, { 40, 410 }, { 288, 396 }, { 432, 398 } }
    local PILE = { 660, 426 }
    local FLOWERS = { { 96, 330 }, { 640, 318 }, { 268, 300 }, { 470, 298 }, { 690, 360 } }
    local function ease(x) x = math.max(0, math.min(1, x)); return 1 - (1 - x) ^ 3 end
    function s:draw_back()
        if d.id == "acorns" then
            for n, pos in ipairs(ACORNS) do
                if n > self.step then prop("acorn", pos[1], pos[2], 30) end
            end
            -- 捡到的橡果飞进左下的叶子堆里
            for _, p in ipairs(self.pops) do
                local pos = ACORNS[p.n]
                local k = ease(p.t / 0.5)
                if pos and k < 1 then
                    prop("acorn", pos[1] + (PILE[1] - pos[1]) * k, pos[2] + (PILE[2] - 16 - pos[2]) * k - math.sin(k * math.pi) * 60, 30)
                end
            end
            if self.step > 0 then prop("acorn_pile", PILE[1], PILE[2], 34 + math.min(self.step, 6) * 5) end
        elseif d.id == "flowers" then
            for _, p in ipairs(self.pops) do
                local pos = FLOWERS[(p.n - 1) % #FLOWERS + 1]
                local k = ease(p.t / 0.35)
                prop("flowers", pos[1], pos[2], 50 * (0.4 + 0.6 * k), k)
            end
        elseif d.id == "stars" then
            for _, p in ipairs(self.pops) do
                local k = p.t / 1.3
                if k < 1 then
                    -- 流星在标题面板下面的夜空里（图底 y 170–270，图高 54）从右上滑向左下，淡出
                    local x, y = 650 - 380 * k - (p.n % 2) * 40, 170 + 80 * k + (p.n % 3) * 10
                    prop("shooting_star", x, y, 54, 1 - k * k)
                end
            end
        end
    end
    function s:draw_front()
        if d.id == "picnic" then prop("picnic_basket", 360, 398, 74) end
    end
    function s:draw()
        Backdrop.draw(G.img[d.bg] and d.bg or "bg_picnic", ctx.now(), self.bg)   -- 按时段换图、跨时段 2 秒淡化
        self:draw_back()
        local n = #self.party
        for k, i in ipairs(self.party) do
            local pl = self.players[i]
            local x = n == 1 and 360 or n == 2 and (k == 1 and 280 or 440) or Outdoor.X[k]
            local face = (k == n and n > 1) and -1 or 1
            local a = self.acts[i]
            local index, dy
            if a and a.clip ~= "idle" then
                local clip = G.chars[i].anim[a.clip]
                local phase, t = "loop", a.t
                if a.len < math.huge then
                    if a.t < 0.28 then phase = "start"
                    elseif a.t > a.len - 0.32 then phase, t = "finish", a.t - (a.len - 0.32)
                    else t = a.t - 0.28 end
                end
                index = Anim.activity_frame(clip, phase, t)
            elseif a and a.hop then dy = -math.abs(math.sin(a.t * math.pi / 0.4)) * 10 * (1 - a.t / a.len) end
            pl:draw(x, d.feet + (dy or 0), Outdoor.SCALE, face, ctx.wear and ctx.wear(i), nil, index)   -- tint=nil：用时段环境色
        end
        if d.front == "picnic" then UI.picnic_front(self.bg) end
        self:draw_front()
        UI.panel(16, 14, 688, 86, 0.96)
        UI.fit(L("outdoor." .. d.id .. ".name"), 30, 22, 3, nil, 660, "center")
        UI.fit(L("outdoor." .. d.id .. ".desc"), 30, 66, 1, nil, 660, "center")
        if self.complete and self.summary then
            local r = self.summary
            -- 结算面板放在标题下面的天空里（y 106–200），不盖住三只的头
            local h = r.item and 94 or 70
            UI.panel(150, 106, 420, h, 0.97)
            UI.fit(L("outdoor." .. d.id .. ".done"), 166, 112, 2, nil, 388, "center")
            UI.fit(L("outdoor.reward", r.happy, r.party), 166, 142, 2, UI.C.red, 388, "center")
            if r.item then UI.fit(L("outdoor.item." .. r.item, r.count, r.total), 166, 174, 1, nil, 388, "center") end
        end
        if not G.tip_on then
            UI.panel(16, 436, 688, 34, 0.98)
            local key = self.complete and "outdoor.finish" or "outdoor.controls"
            UI.fit(L(key, L("outdoor." .. d.id .. ".act"), math.min(self.step, self.goal), self.goal), 28, 444, 1, nil, 664, "center")
        end
    end
    function s:controls_key() return "tip.outdoor" end
    return s
end
return Outdoor

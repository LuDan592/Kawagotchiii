-- 外出偶遇原作朋友（2026-10-25 g6，作者：「外出希望可以碰到随机官方友人角色」）。
--
-- ■ 规则（游戏设计）：从地图走进一个地点时抽一次，约 35% 有朋友在那里。同一地点按时段（上午／下午／傍晚）
--   各抽一次；每天最多遇见 DAILY_MAX 位；同一位朋友一天只遇一次；最近遇过的两位先让给别人（轮换）；
--   和家里/外出来访（visits.lua）同一角色同一天不重复（双向：来访也会避开今天偶遇过的角色）。
--   抽签只由「存档里的种子 + 日期 + 地点 + 时段」决定（同一天同一处结果固定，换存档种子才变）。
-- ■ 人选按原作（资料/角色与玩法/角色设定.md、资料/官方设定调研.md）：
--   海獭老师＝讨伐榜首，在告示板；劳动铠甲先生＝劳动窗口接待；飞鼠＝到处求关注（古本屋的朋友）；
--   栗子馒头＝傍晚在野外喝饮料「ハーッ」、会分食物；奥德＝原野，说话短句、自称「オデ」，初见时介绍蘑菇好吃。
--   不放：狮萨（拉面店里本来就在）、古本屋（书摊本来就在）、ちいかぶ（原作已长大离开，不做常驻偶遇）、哥布林（牢狱篇对立方）。
--   三主角不喝饮料（原作饮酒要资格）；朋友的台词只用短句或声音。
-- ■ 朋友一律走 Cast.draw（和来访同一路径，节日饰品等叠加会自动生效），与三主角同一比例 SCALE，不按框缩放。
local Textures = require("textures")
local UI, L, Anim = require("ui"), require("lang"), require("anim")
local Cast, Sfx, Voice = require("cast"), require("sfx"), require("voice")
local V, Study = require("visits"), require("study")
local E = {}
E.ROTATE = 2
E.SCALE = 0.7          -- 和来访 V.SCALE 一样：主角和朋友都按头宽校准过的固定比例
E.X = { 100, 222, 344 } -- 三主角脚底 x；朋友站右边
E.FRIEND_X = 560
-- 每处背景和脚底：告示板地面 350（同来访）；野餐图站桌后 360（桌子盖住脚）；原野草地 370
E.SETS = {
    work = { bg = "bg_board", feet = 350 },
    -- 书摊：画真书摊（古本屋照常站在 x=535 摊前），朋友站到古本屋右边
    books = { bg = "bg_picnic", feet = 360, front = "picnic", stall = true, friend_x = 640 },
    rest = { bg = "bg_picnic", feet = 360, front = "picnic" },
    meadow = { bg = "bg_forest", feet = 370 },
}
local HAPPY = { "act_happy_hop", "act_stretch", "act_proud" }
local REST = { "act_sit_daze", "act_daze", "idle" }
-- 吃朋友分的东西：用三只已验收的「鼓腮嚼」单张图（和来访分香菇同一画法），不用拿着包子的吃饭动画
local CHEW = { "chew", "chew", "chew" }
-- line：朋友说的话（lang 键）；choices：{ label, result, reward={happy,hunger,energy,coins}, item={k=n}, clips, loop, prop, study }
E.CHANCE, E.DAILY_MAX = 0.5, 3   -- 2026-11-07：以前 35%／2 位，常常只抽到飞鼠；放宽后每天更容易遇到不同的人
-- 打招呼的回复：{ 回应(lang 键)、reward、aff(亲密度)、clips、loop、prop、study、item }；第 1 个回复＝最好（开心/亲密度最高）
local function replies(id, list)
    for i, r in ipairs(list) do r[1] = "greet." .. id .. ".r" .. i end
    return list
end
local function hello(id, list)   -- 单个「打招呼」选项：说一句 → 选回复（回复标签 greet.<id>.c<i>）
    local g = replies(id, list)
    return { "visit.hi", g[1][1], reward = g[1].reward, clips = g[1].clips, greet = g }
end
-- 朋友的地点和时段按原作：乐啦＝讨伐告示板和原野；劳动铠甲＝劳动窗口；栗子馒头＝休息处／原野（下午到晚上）；
-- 奥德＝原野；飞鼠＝古本屋、休息处、原野（白天）
E.FRIENDS = {
    { id = "rakko", cast = "rakko", places = { "work", "meadow" }, hours = { 8, 19 }, line = "greet.rakko.say",
      choices = { hello("rakko", {
        { reward = { happy = 8 }, aff = 4, clips = HAPPY, study = "weapons" },
        { reward = { happy = 6 }, aff = 3, clips = REST, loop = true },
        { reward = { happy = 3 }, aff = 2, clips = HAPPY } }) } },
    { id = "roudou", cast = "roudou_yoroi", places = { "work" }, hours = { 9, 17 }, line = "greet.roudou.say",
      choices = { hello("roudou", {
        { reward = { happy = 4, energy = -4, coins = 8 }, aff = 4, clips = HAPPY, prop = "reward_bag" },
        { reward = { happy = 3 }, aff = 3, clips = HAPPY },
        { reward = { happy = 2 }, aff = 2, clips = HAPPY } }) } },
    { id = "momonga", cast = "momonga", places = { "books", "rest", "meadow" }, hours = { 9, 17 }, line = "visit.momonga.line",
      choices = {
        hello("momonga", {
            { reward = { happy = 9 }, aff = 4, clips = HAPPY },
            { reward = { happy = 6 }, aff = 3, clips = HAPPY },
            { reward = { happy = 3 }, aff = 2, clips = HAPPY } }),
        { "visit.snack", "enc.momonga.r2", reward = { happy = 7 }, clips = HAPPY, prop = "bun" },
      } },
    { id = "kurimanju", cast = "kurimanju", places = { "rest", "meadow" }, hours = { 15, 22 }, line = "visit.kurimanju.line", cup = true,
      choices = { hello("kurimanju", {
        { reward = V.MUSHROOM_REWARD, aff = 4, clips = CHEW, loop = true, prop = "mushroom_cooked" },
        { reward = { happy = 5 }, aff = 3, clips = REST, loop = true },
        { reward = { happy = 3 }, aff = 2, clips = REST, loop = true } }) } },
    { id = "ode", cast = "ode", places = { "meadow" }, hours = { 10, 17 }, line = "greet.ode.say",
      choices = { hello("ode", {
        { reward = { happy = 7 }, aff = 4, item = { mushroom = 1 }, clips = HAPPY, prop = "mushroom_top" },
        { reward = { happy = 5 }, aff = 3, clips = REST, loop = true },
        { reward = { happy = 3 }, aff = 2, clips = HAPPY } }) } },
}
function E.find(id) for _, d in ipairs(E.FRIENDS) do if d.id == id then return d end end end

-- 规则 -------------------------------------------------------------------------------------------
-- 确定的伪随机：同一个字符串永远得到同一个 [0,1) 数（LuaJIT/5.1 都一样，不依赖 bit 库）
function E.rand(...)
    local s, h = table.concat({ ... }, "|"), 7
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    for _ = 1, 3 do h = (h * 48271) % 2147483647 end
    return h / 2147483647
end
function E.slot(hour) return hour < 12 and "am" or hour < 17 and "pm" or "eve" end
function E.state(f, t)
    local life = V.state(f)
    local s = type(life.enc) == "table" and life.enc or {}
    life.enc = s
    if type(s.seed) ~= "number" then s.seed = love.math.random(1, 2 ^ 30) end
    for _, k in ipairs({ "met", "recent", "rolls", "today", "done" }) do if type(s[k]) ~= "table" then s[k] = {} end end
    if t then
        local day = os.date("%Y-%m-%d", t)
        if s.day ~= day then s.day, s.rolls, s.today, s.done = day, {}, {}, {} end
    end
    return s
end
-- 今天已经偶遇过这个角色（visits.lua 用来避开同一天重复来访）
function E.met_today(f, cast, day)
    local s = V.state(f).enc
    return type(s) == "table" and s.day == day and type(s.today) == "table" and s.today[cast] == true
end
local function visited_today(f, cast)
    local life = V.state(f)
    for _, e in ipairs(V.events) do
        if e.cast == cast then
            local p = life.pending[e.id]
            if p and p.day == life.day then return true end
            if life.last[e.id] and life.last[e.id] == life.active and life.day then return true end
        end
    end
    return false
end
local function in_hours(d, hour) return d and hour >= d.hours[1] and hour < d.hours[2] end
function E.candidates(f, place, t)
    local s = E.state(f, t)
    V.calendar(f, t)
    local hour = os.date("*t", t).hour
    local list, fresh = {}, {}
    for _, d in ipairs(E.FRIENDS) do
        local here = false
        for _, p in ipairs(d.places) do if p == place then here = true end end
        if here and in_hours(d, hour) and not s.today[d.cast] and not visited_today(f, d.cast) then
            list[#list + 1] = d
            local recent = false
            for _, r in ipairs(s.recent) do if r == d.id then recent = true end end
            if not recent then fresh[#fresh + 1] = d end
        end
    end
    return #fresh > 0 and fresh or list
end
-- 走进地点时调用：返回 id, key（还没见面/道别的偶遇），否则 nil。结果当天固定。
function E.roll(f, place, t)
    if not E.SETS[place] then return nil end
    local s = E.state(f, t)
    local hour = os.date("*t", t).hour
    local key = place .. ":" .. E.slot(hour)
    if s.rolls[key] == nil then
        local id = false
        local count = 0
        for _ in pairs(s.today) do count = count + 1 end
        if count < E.DAILY_MAX and E.rand(s.seed, s.day, key, "chance") < E.CHANCE then
            local list = E.candidates(f, place, t)
            if #list > 0 then
                local d = list[math.floor(E.rand(s.seed, s.day, key, "who") * #list) + 1]
                id = d.id; s.today[d.cast] = true
            end
        end
        s.rolls[key] = id
    end
    local id = s.rolls[key]
    if id and not s.done[key] and in_hours(E.find(id), hour) then return id, key end
end
local function clamp(v) return math.max(0, math.min(100, v)) end
local function remember(s, d)
    s.met[d.id] = (tonumber(s.met[d.id]) or 0) + 1
    table.insert(s.recent, 1, d.id)
    while #s.recent > E.ROTATE do table.remove(s.recent) end
end
-- 选完：醒着的每只得到奖励，金币和物品记在家里；返回结算用的数值。同一 key 只结算一次。
function E.finish(f, id, choice, key, t, reply)
    local d = assert(E.find(id), "Unknown friend " .. tostring(id))
    local c = assert(d.choices[choice], "Unknown choice")
    if c.greet then c = assert(c.greet[reply or 1], "Unknown reply") end   -- 打招呼：按所选回复结算
    local s = E.state(f, t)
    if key and s.done[key] then return nil end
    if c.prop == "bun" and not require('pantry').take(f,'bun') then return nil, 'visit.no_bun' end
    if d.cast == "momonga" then V.state(f).seen.momonga_outside = true end   -- 飞鼠第一次见面在外面（偶遇），之后才会来家里
    if key then s.done[key] = true end
    -- 偶遇画面可能跨午夜；回应这一天也已经见过，继续计入同日去重和人数上限。
    s.today[d.cast] = true
    remember(s, d)
    -- 偶遇和来访共用「见一次朋友」计数，每次互动记一次，直接道别不计。
    local cur = f.pets[f.current]
    if cur then cur.stats.visits = (cur.stats.visits or 0) + 1 end
    local r, aff = c.reward, c.aff
    local eaters = r == V.MUSHROOM_REWARD and V.share_mushroom(f)
    local party_chars = {}
    for _, p in ipairs(f.pets) do
        if not p.sleeping then
            party_chars[#party_chars + 1] = p.char
            if not eaters then
                p.happy = clamp(p.happy + (r.happy or 0))
                p.hunger = clamp(p.hunger + (r.hunger or 0))
            end
            p.energy = clamp(p.energy + (r.energy or 0))
            p.stats.friends = (p.stats.friends or 0) + 1
            if c.study then Study.record(p, c.study) end
        end
    end
    -- 朋友的谢礼是大家一起收的：按在场（醒着）的参与者平分，零头给当前照顾的角色（economy.lua 钱包规则）
    require("economy").share(f, r.coins or 0, party_chars)
    -- 亲密度（affinity.lua）：偶遇互动 +3，送吃的／分东西 +4
    require("affinity").gain(f, d.cast, aff or ((c.item or c.prop == "bun" or c.prop == "mushroom_cooked") and 4 or 3), s.day)
    local life = V.state(f)
    local item, count
    for k, n in pairs(c.item or {}) do life.items[k] = (tonumber(life.items[k]) or 0) + n; item, count = k, n end
    return { happy = r.happy or 0, hunger = r.hunger or 0, energy = r.energy or 0, coins = r.coins or 0, item = item, count = count,
        party = #party_chars, eaters = eaters }
end
-- B 道别：见过面就记进「遇见过的朋友」，没有奖励
function E.dismiss(f, id, key, t)
    local s = E.state(f, t)
    if key and s.done[key] then return end
    if key then s.done[key] = true end
    local d=assert(E.find(id))
    if d.cast == "momonga" then V.state(f).seen.momonga_outside = true end
    s.today[d.cast] = true
    remember(s, d)
end
function E.known(f) local n = 0; for _, d in ipairs(E.FRIENDS) do if (tonumber(E.state(f).met[d.id]) or 0) > 0 then n = n + 1 end end; return n end
function E.reward_text(r)
    local parts = { L("enc.r.happy", r.happy) }
    if r.hunger ~= 0 then parts[#parts + 1] = L("enc.r.hunger", r.hunger) end
    if r.coins > 0 then parts[#parts + 1] = L("enc.r.coins", r.coins) end
    if r.item then parts[#parts + 1] = L("enc.item." .. r.item, r.count) end
    return table.concat(parts, L("enc.r.sep"))
end

-- 道具 -------------------------------------------------------------------------------------------
local art = {}
local PROP_PATHS = { reward_bag = "assets/minigames/reward_bag.png", mushroom_cooked = "assets/minigames/mushroom_cooked.png",
    mushroom_top = "assets/minigames/mushroom_top.png", cup = "assets/visit/cup.png", plate = "assets/minigames/plate.png" }
local function prop_img(G, name)
    if name == "bun" then return G.img.bun end
    if art[name] == nil then
        local path = PROP_PATHS[name]
        local ok, img = false, nil
        if path and love.filesystem.getInfo(path, "file") then ok, img = pcall(Textures.image, path) end
        art[name] = ok and img or false
    end
    return art[name] or nil
end
local function prop(G, name, x, by, h)
    local img = prop_img(G, name)
    if img then UI.char(img, x, by, h / img:getHeight()) end
end

-- 场景 -------------------------------------------------------------------------------------------
-- ctx: G, family, pet, now(), wear(i)；done(summary 或 nil)
function E.new(ctx, id, place, key, done)
    local d = assert(E.find(id), "Unknown friend " .. tostring(id))
    local set = E.SETS[place] or E.SETS.meadow
    local G, f = ctx.G, ctx.family
    Voice.stop()
    local s = { id = "encounter", friend = d, place = place, key = key, sel = 1, t = 0, done = false, players = {}, acts = {},
        bg = G.img[set.bg] or G.img.bg_picnic, set = set, accept = 0.1 }
    s.party = {}
    for i, p in ipairs(f.pets) do
        if not p.sleeping then
            s.party[#s.party + 1] = i
            s.players[i] = Anim.new(G.chars[i], (i - 1) * 0.39)
        end
    end
    local function dressed(i) return ctx.wear and ctx.wear(i) end
    local function react(c, eaters)
        for _, i in ipairs(s.party) do
            if not eaters or eaters[i] then
                local clip, ch = c.clips[i], G.chars[i]
                if clip == "chew" and ch.chew and not dressed(i) then
                    s.players[i]:play("idle"); s.acts[i] = { clip = "chew", t = 0, len = math.huge }
                elseif dressed(i) or not clip or not ch.anim[clip] then
                    s.acts[i] = { clip = "idle", t = 0, len = 1.6, hop = true }
                else
                    s.players[i]:play(clip, true, "timeline")
                    s.acts[i] = { clip = clip, t = 0, len = c.loop and math.huge or 1.6 }
                end
            end
        end
        if G.react then G.react(ctx.pet.char, c.clips == CHEW and "meal" or "happy") end
    end
    function s:update(inp)
        self.t = self.t + 1 / 60
        for i, pl in pairs(self.players) do
            pl:update(1 / 60)
            local a = self.acts[i]
            if a then
                a.t = a.t + 1 / 60
                if a.t >= a.len then self.players[i]:play("idle"); self.acts[i] = nil end
            end
        end
        if self.closed or self.t < self.accept then return end
        if self.done then
            if inp.a or inp.b then self.closed = true; Sfx.play("back"); done(self.summary) end
            return
        end
        if self.greet then   -- 打招呼：上下选回复，B 回上一步
            if inp.b then self.greet = nil; Sfx.play("back"); return end
            if inp.up or inp.down then self.greet.sel = (self.greet.sel - 1 + (inp.up and -1 or 1)) % 3 + 1; Sfx.play("move") end
            if not inp.a then return end
        elseif inp.b then
            E.dismiss(f, d.id, key, ctx.now()); self.closed = true; Sfx.play("back"); done(nil); return
        end
        if not self.greet and (inp.left or inp.right) then
            self.error = nil
            self.sel = (self.sel - 1 + (inp.left and -1 or 1)) % #d.choices + 1; Sfx.play("move")
        end
        if inp.a and d.choices[self.sel].greet and not self.greet then
            self.greet = { sel = 1 }; Sfx.play("ok"); return
        end
        if inp.a then
            local c = d.choices[self.sel]
            local reply = self.greet and self.greet.sel
            self.greet = nil
            self.cur = reply and c.greet[reply] or c
            self.result_key = reply and self.cur[1] or c[2]   -- 打招呼回复条目 [1] 是结果台词；普通选项 [1] 是按钮名、[2] 才是结果（11-07 分包子误显示按钮名）
            self.summary, self.error = E.finish(f, d.id, self.sel, key, ctx.now(), reply)
            if self.error then Sfx.play("wrong"); return end
            if ctx.save then ctx.save() end
            self.done, self.done_t, self.accept = true, self.t, self.t + 0.12   -- 连按 A 不会一下子跳过结算
            if self.summary then
                Sfx.play(self.summary.coins > 0 and "coin" or "stamp")
                react(self.cur, self.summary.eaters)
            end
        end
    end
    function s:draw()
        require("backdrop").draw_image(self.bg)   -- 户外偶遇按时段（fix-feastnight：以前写死白天）
        local feet = set.feet
        local fx = set.friend_x or E.FRIEND_X
        if set.stall then require("life").bookstall() end   -- 书摊在角色后面（先画），和外出地点里一样
        local c = self.done and self.summary and self.cur
        -- 朋友：静态立绘 + 轻微上下（不变形）；选完后跳一下
        local bob = math.sin(self.t * 2.4) * 1.5
        if self.done then
            local k = (self.t - self.done_t) / 0.5
            if k < 1 then bob = -math.sin(k * math.pi) * 8 end
        end
        Cast.draw(d.cast, fx, feet + bob, nil, nil, E.SCALE)
        for k, i in ipairs(self.party) do
            local pl, a = self.players[i], self.acts[i]
            local index, dy
            if a and a.clip == "chew" then
                UI.char(G.chars[i].chew, E.X[k], feet - math.abs(math.sin(a.t * 5)) * 2, E.SCALE)
            elseif a and a.clip ~= "idle" then
                local clip = G.chars[i].anim[a.clip]
                local phase, t = "loop", a.t
                if a.t < 0.28 then phase = "start"
                elseif a.len < math.huge and a.t > a.len - 0.32 then phase, t = "finish", a.t - (a.len - 0.32)
                else t = a.t - 0.28 end
                index = Anim.activity_frame(clip, phase, t)
            elseif a and a.hop then dy = -math.abs(math.sin(a.t * math.pi / 0.4)) * 10 * (1 - a.t / a.len) end
            if not (a and a.clip == "chew") then pl:draw(E.X[k], feet + (dy or 0), E.SCALE, 1, dressed(i), nil, index) end
        end
        if set.front == "picnic" then UI.picnic_front(self.bg) end
        -- 道具（前景之后画：桌面上的东西不被桌子盖住）
        local top = set.front == "picnic" and 358 or feet
        if d.cup then prop(G, "cup", fx + 62, top, 26) end
        if c and c.prop == "bun" then prop(G, "bun", fx - 52, top, 30)
        elseif c and c.prop == "reward_bag" then prop(G, "reward_bag", fx - 70, top, 40)
        elseif c and c.prop == "mushroom_cooked" then
            -- 栗子馒头面前一只盘子，剩两朵烤香菇（大家各拿了一朵在嚼）
            local dish = prop_img(G, "plate")
            if dish then
                love.graphics.setColor(1, 1, 1)
                Textures.draw(dish, 468, top + 2, 0, 74 / dish:getWidth() * 1.2, 30 / dish:getHeight(), dish:getWidth() / 2, dish:getHeight())
            end
            prop(G, "mushroom_cooked", 458, top - 6, 16); prop(G, "mushroom_cooked", 478, top - 6, 16)
        elseif c and c.prop == "mushroom_top" then prop(G, "mushroom_top", fx - 96, top, 26) end
        local name = L("cast." .. d.cast)
        UI.panel(20, 14, 680, 62, 0.96)
        UI.fit(L("enc.title", name), 36, 24, 3, nil, 648, "center")
        UI.panel(18, 382, 684, 88, 0.97)
        if self.done then
            UI.fit(L(self.summary and self.result_key or "visit.result.repeat"), 30, 388, 2, nil, 660, "center")
            if self.summary then UI.fit(E.reward_text(self.summary), 30, 416, 2, UI.C.red, 660, "center") end
            UI.fit(L("enc.back"), 30, 443, 1, nil, 660, "center")
        else
            if self.greet then
                UI.fit(L("enc.say", name, L("greet." .. d.id .. ".say")), 30, 388, 2, nil, 660, "center")
                UI.fit(L("visit.hi.controls"), 30, 443, 1, nil, 660, "center")
                V.draw_replies(84, self.greet.sel, d.id)
            else
                UI.fit(L("enc.say", name, L(d.line)), 30, 388, 2, nil, 660, "center")
                UI.fit(self.error and L(self.error) or L("enc.choice", L(d.choices[self.sel][1]), self.sel, #d.choices), 30, 416, 2, nil, 660, "center")
                UI.fit(L("enc.controls"), 30, 443, 1, nil, 660, "center")
            end   -- 英文 y 下伸离底框 ≥2px（text_on_border）
        end
    end
    return s
end

-- 「遇见过的朋友」（状态页 L1）：外出偶遇的 5 位 + 只在来访／店里见到的 3 位（亲密度 affinity.lua 也显示在这里）
E.EXTRA = {
    { id = "pochette", cast = "pochette", places = { "shop" } },
    { id = "shisa", cast = "shisa", places = { "ramen" } },
    { id = "furuhonya", cast = "furuhonya", places = { "books" } },
}
function E.catalog_list()
    local list = {}
    for _, d in ipairs(E.FRIENDS) do list[#list + 1] = d end
    for _, d in ipairs(E.EXTRA) do list[#list + 1] = d end
    return list
end
function E.catalog(G, f, done)
    local Aff, list = require("affinity"), E.catalog_list()
    local function met(d) return (tonumber(E.state(f).met[d.id]) or 0) end
    local function seen(d) return met(d) > 0 or Aff.known(f, d.cast) end
    return { id = "friends", sel = 1, li = 0, update = function(self, inp)
        if inp.b then done(); Sfx.play("back"); return end
        if inp.up then self.sel = (self.sel - 2) % #list + 1; self.li = 0; Sfx.play("move") end
        if inp.down then self.sel = self.sel % #list + 1; self.li = 0; Sfx.play("move") end
        -- 左右翻已解锁的台词
        local tier = Aff.tier(f, list[self.sel].cast)
        if tier > 0 and (inp.left or inp.right) then
            local cur = self.li == 0 and tier or self.li
            self.li = (cur - 1 + (inp.left and -1 or 1)) % tier + 1; Sfx.play("move")
        end
    end, draw = function(self)
        UI.image(G.img.bg_home or G.img.bg_picnic, 360, 240)
        UI.panel(24, 18, 672, 444, 0.98)
        local known = 0
        for _, d in ipairs(list) do if seen(d) then known = known + 1 end end
        UI.fit(L("friends.title"), 44, 30, 3, nil, 632, "center")
        UI.fit(L("friends.progress", known, #list), 44, 70, 1, nil, 632, "center")
        for i, d in ipairs(list) do
            local y = 100 + (i - 1) * 34
            if i == self.sel then
                love.graphics.setColor(UI.C.yellow); love.graphics.rectangle("fill", 40, y - 2, 252, 32, 6, 6)
            end
            UI.fit(seen(d) and L("cast." .. d.cast) or L("friends.unknown"), 52, y + 1, 2, nil, 156, "left")
            if seen(d) then Aff.draw_hearts(246, y + 14, Aff.tier(f, d.cast), 5) end
        end
        local d = list[self.sel]
        local n = met(d)
        local tier = Aff.tier(f, d.cast)
        if seen(d) then
            -- 立绘框 316–676 × 100–260：所有朋友同一比例 0.5（最高的奥德 300→150 放得下），彼此高矮和原作一致
            Cast.draw(d.cast, 496, 262, nil, nil, 0.5)
            UI.fit(L("cast." .. d.cast), 316, 266, 2, nil, 360, "center")
            UI.fit(n > 0 and L("friends.count", n) or L("friends.visit_only"), 316, 294, 1, nil, 360, "center")
            local where = {}
            for k, p in ipairs(d.places) do if k <= 2 then where[#where + 1] = L("place." .. p) end end   -- 最多写两处，英文不超框
            UI.fit(L("friends.where", table.concat(where, L("enc.r.sep"))), 316, 314, 1, nil, 360, "center")
            local need = Aff.next_need(f, d.cast)
            UI.fit(need and L("friends.aff", tier, #Aff.TIERS, need) or L("friends.aff_max"), 316, 334, 1, nil, 360, "center")
            Aff.draw_hearts(496, 372, tier, 9)
            local li = self.li == 0 and tier or math.min(self.li, tier)
            UI.fit(tier > 0 and L("friends.line", li, tier, L(Aff.line_key(d.cast, li))) or L("friends.noline"), 44, 392, 1, nil, 632, "center")
        else UI.fit(L("friends.locked"), 316, 229, 2, nil, 360, "center") end
        UI.fit(L("friends.note"), 44, 416, 1, nil, 632, "center")
        UI.fit(L("friends.controls"), 44, 438, 1, nil, 632, "center")
    end }
end
return E

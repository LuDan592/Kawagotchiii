local boot_started = love.timer.getTime()
local Textures = require("textures")
-- Kawagotchiii（类拓麻歌子），LÖVE 11.5，给 muOS / PortMaster 掌机用
-- 逻辑画布 720×480（RG34XX 原生分辨率），其他分辨率等比缩放居中。
-- 逻辑 60 帧/秒固定步长；宠物状态按真实时间（os.time）变化，存档在 LÖVE 存档目录。
local UI = require("ui")
local Pet = require("pet")
local Family = require("family")
local Trial = require("trial")
local Anim = require("anim")
local Roam = require("roam")
local Voice = require("voice")
local Buns = require("buns")
local Weeds = require("weeds")
local Toubatsu = require("toubatsu")
local Outfits = require("outfits")
local Festival = require("festival")
require("npc_festival").install()   -- 节日配角饰品（g5）
local Sfx = require("sfx")
local Bgm = require("bgm")
local Controls = require("controls")
local Touch = require("touch")
local L = require("lang")
local Cast, Visits, Study = require("cast"), require("visits"), require("study")
local Mini, Life = require("minigames"), require("life")
local Cooking = require("cooking")
local Interface, Settings = require("interface"), require("settings")
local Bath, WindowSky = require("bath"), require("window_sky")
local Homes = require("homes")
local Outings, Outdoor = require("outings"), require("outdoor")
local Away = require("away")
local Time, Backdrop = require("daytime"), require("backdrop")   -- 外出背景按时段（g7）

local W, H = UI.W, UI.H
local STEP = 1 / 60

local G = {
    chars = {
        { file = "assets/chiikawa.png" },
        { file = "assets/hachiware.png" },
        { file = "assets/usagi.png" },
    },
    img = {},
    ramen_t = {},
    meal_t = {},
    festival = Festival.new(),
    time_offset = 0,   -- 测试用：快进时间
}
G.Goals = require("goals")   -- 11-04 每日小目标
G.NeedIcons = require("need_icons")   -- 11-04 状态小图标
G.Affinity = require("affinity")   -- 11-06 朋友亲密度

-- 在家能吃的：foods.lua（7 种原作食物，美术到位的才上菜单）；FOODS[1] 包子、FOODS[2] 拉面顺序不变
G.Wardrobe = require("wardrobe")

local Foods = require("foods")
local FOODS = Foods.available()

local family, pet, scene, canvas, acc, frame
local interface
local Home, Outing
local open_visit, open_life, start_mini, meet_nearby
local input = {}
local msg, msg_t = nil, 0 -- { key, args }，切换语言时尚未消失的提示也即时翻译

local function now() return (G.test_now or os.time()) + G.time_offset end

-- 每只角色都保留自己的衣服、动画和睡眠状态。
local function wear_img(cidx)
    local c, p = G.chars[cidx], family and family.pets[cidx]
    -- 服装店预览（2026-11-03 作者：选中就能看穿上的样子，不用先买）：只认刚刚还在刷新的预览，离开商店自动失效
    local pv = G.shop_preview
    if pv and pv.char == cidx and love.timer.getTime() - pv.t < 0.3 then return pv.id and c.outfit[pv.id] or nil end
    local id = p and G.festival:wear_id(p)
    return id and c.outfit[id] or nil
end
local function apply_daily_wear()
    if not family then return end
    G.festival:sync(G.chars)
    for _, p in ipairs(family.pets) do
        local list = {}
        for _, o in ipairs(Outfits.for_char(p.char, G.chars[p.char].outfit or {})) do list[#list + 1] = o.id end
        if not G.festival.wear[p.char] or p.manual_wear_day==G.festival.day then
            Pet.daily_wear(p, G.festival.day:gsub("-", ""), list, function(n) return love.math.random(n) end)
        end
    end
end
local function ensure_roam()
    if not G.roam or G.roam.family ~= family then
        G.roam = Roam.new(G, family); G.roam.wear = wear_img
        -- 进家时已经在睡的躺到这个家的睡觉位置（Homes.sleep）
        G.roam.after_area = function(r, key)
            if key == "home" or key == "home_guest" then Homes.place_sleepers(G, r, family) end
        end
    end
    return G.roam
end
-- 今天在谁的家（日期 + 存档种子固定），换家时站位带/背景一起换
local function apply_home()
    return Homes.apply(G, family, Festival.date(), Roam)
end
-- love.load 已接近 LuaJIT 60 个 upvalue 上限：那里经 G 调用，不再多占一个
G.apply_home = apply_home

-- 每种食物有自己的吃法（foods.lua F.action）：包子有专用真图的用专用图、拉面用吃拉面真图、
-- 其他用通用捧手帧 + 食物按帧画在手里（咬一口少一块）。
local function start_meal(food, char)
    char = char or pet.char
    local c = G.chars[char]
    local action = Foods.action(c, food, wear_img(char))
    local duration = Anim.duration(c, action)
    G.ramen_t[char] = action == "ramen" and duration or nil
    G.meal_t[char] = duration
    Sfx.play("meal_pickup")
    G.meal_sfx=G.meal_sfx or {}; G.meal_sfx[char]=.29
    local a = G.anims[char]
    a:play(action, true)
    a.food, a.meal_len = food, duration
end

-- ---------------- 存档 ----------------
local SAVE = "save.lua"
local Persistence = require("persistence")
local toast
local function save(goal_actor)
    if not family then return true end
    local clock = now()
    G.Goals.settle(family, os.date("%Y-%m-%d", G.settlement_time or clock), goal_actor or pet)
    family.lang=L.current
    local ok, result = pcall(Persistence.save, family, clock)
    local saved = ok and result == true
    if not saved and not G.save_failed then print("Save failed: "..tostring(result)) end
    G.save_failed = not saved
    return saved
end
-- 网页版测试金币（2026-11-03 作者「给我 99999 金币试试水」）：网址带 ?coins=N 时，页面把 N 写进 /gift_coins，
-- 读到存档后三只的钱包各设成 N，文件用完就删（只生效一次，掌机和电脑没有这个文件）。
local function apply_gift(f)
    local file = f and io.open("/gift_coins", "r")
    if not file then return f end
    local n = tonumber(file:read("*l")); file:close(); os.remove("/gift_coins")
    if n then for _, p in ipairs(f.pets) do p.coins = math.floor(math.max(0, math.min(n, 999999))) end end
    return f
end
-- 试玩版金币见 trial.lua：只有安卓 APK 包里有 trial.flag，其他版本 Trial.apply 原样返回。
local function load_save() return Trial.apply(apply_gift(Persistence.load(now()))) end

function toast(key, ...) msg, msg_t = { key = key, args = { ... } }, 150 end
local function message()
    if not msg then return nil end
    local args = {}
    for i, v in ipairs(msg.args) do args[i] = type(v) == "table" and L(v.key) or v end
    return L(msg.key, unpack(args))
end
local function set_language(code)
    L.set(code)
    love.window.setTitle(L("app.title"))
end

-- ---------------- 场景：首次选择语言 ----------------
local Language = {}
-- CHII_TEST=cutscene 用：新开存档走一次选语言（tests/cutscene.lua）
function G.cutscene_test_ctx()
    return { new_game = function() scene = Language.new(); scene:update({ a = true }) end,
        scene = function() return scene end, family = function() return family end }
end
function Language.new()
    return { id="language", idx = L.index(), update = Language.update, draw = Language.draw }
end
function Language.update(s, inp)
    if inp.up or inp.left then s.idx = (s.idx - 2) % #L.order + 1; Sfx.play("move") end
    if inp.down or inp.right then s.idx = s.idx % #L.order + 1; Sfx.play("move") end
    set_language(L.order[s.idx])
    if inp.a then
        Sfx.play("ok")
        family = Trial.apply(apply_gift(Family.new(now()))); pet = family.pets[family.current]
        interface:adopt(family)
        save(); scene = Home.new(); toast("home.trio")
    end
end
function Language.draw(s)
    Backdrop.draw_image(G.img.bg_picnic)
    UI.outlined(L("language.title"), 0, 34, 3)
    UI.panel(170, 110, 380, 228, 0.97)
    for i, code in ipairs(L.order) do
        local y = 130 + (i - 1) * 64
        if i == s.idx then
            love.graphics.setColor(UI.C.yellow)
            love.graphics.rectangle("fill", 186, y - 4, 348, 52, 8, 8)
        end
        UI.text(L("language." .. code), 190, y, 3, nil, 340, "center")
    end
    UI.panel(150, 410, 420, 44)
    UI.fit(L("language.hint"), 166, 420, 2, nil, 388, "center")
end

-- ---------------- 场景：家（主界面） ----------------
Home = {}
-- 2026-10-25 作者：去掉「玩耍」（大胃王比赛搬进外出 → 拉面店「郎」），其余五个按钮平均排开。
local MENU = { "food", "bath", "sleep", "outing", "status" }
Home.MENU = MENU
function Home.index(name) for i, m in ipairs(MENU) do if m == name then return i end end end
function Home.new()
    Visits.calendar(family,now())
    apply_daily_wear()
    apply_home()
    ensure_roam():set_area("home")
    G.festival:greet(G.roam)
    G.bath = nil
    return { id="home", sel = 1, sub = nil, focus_t = 0, update = Home.update, draw = Home.draw }
end

local function start_buns()
    local player = pet
    local function pick(dessert)
        local opponents=Family.opponents(family,dessert)
        save()
        return opponents
    end
    -- 比赛在拉面店「郎」里举行：取消或结束都回到拉面店（不回家）
    scene = Buns.new(G, player.char, pick(false), function(result)
        if not result then G.back_place("ramen"); return end
        G.back_place("ramen", result.won and "buns.home_win" or "buns.home_lose", result.coins)
    end, {hold_to_eat=family.contest_hold, pick=pick, difficulty=family.contest_difficulty,
        on_start=function()
            player.stats.buns_starts=(player.stats.buns_starts or player.stats.buns_games)+1
            save(player)
        end,
        on_result=function(result)
            local coins = Pet.after_buns(player, result)
            if coins > 0 then Sfx.play("coin") end
            if result.started then save(player) end
        end,
        on_difficulty=function(value) family.contest_difficulty=value; save() end})
end

-- 联机大胃王比赛（net.lua / mp.lua）：拉面店「郎」→ 联机比赛。结算后奖励发到各自存档。
function G.mp_context()
    return {G=G, hold=function() return family.contest_hold end,
        difficulty=function() return math.max(1, math.min(3, math.floor(tonumber(family.contest_difficulty) or 1))) end,
        set_difficulty=function(v) family.contest_difficulty=v; save() end,
        name=function() return L("mp.room_name", L.line(pet.char, "name")) end,
        open=function(s) scene=s end,
        exit=function(key) G.back_place("ramen", key) end,
        eligible=function(pick)
            return Pet.can_compete(family.pets[require('economy').net_recipient(family,pick)])
        end,
        settle=function(result)
            local recipient=family.pets[require('economy').net_recipient(family,result.char)]
            local coins = Pet.after_buns(recipient,result)
            if coins > 0 then Sfx.play("coin") end
            save(recipient)
        end,
        finish=function(result, reason)
            if not result then G.back_place("ramen", reason == "host_lost" and "mp.host_lost" or nil); return end
            G.back_place("ramen", result.won and "buns.home_win" or "buns.home_lose", result.coins)
        end}
end
function G.start_mp()
    if not Pet.can_compete(pet) then toast("rpg.need_sleep"); return end
    scene = require("mp").new(G.mp_context())
end

-- 洗澡动画放到一半时不接受按键（画面是泡澡特写，按了也看不到菜单）。
-- 固定帧脚本不等洗澡动画；home2/playbot 和正式游戏使用完整的输入阻挡。
local TEST = os.getenv("CHII_TEST")
local function bath_blocks() return G.bath and G.bath:blocking() and (not TEST or TEST == "home2" or TEST == "playbot") end
-- 等洗澡特写和上一条提示结束，再展示亲密度升档，最后显示每日小目标提示。
local function celebrate(s)
    if not family or s.sub or msg_t > 0 or (G.bath and G.bath:blocking()) then return false end
    -- 朋友亲密度升档：弹台词和回礼（回礼在 pop 时发）；测试里只给提示条
    local up = G.Affinity.pop(family)
    if up then
        save()
        if not TEST or TEST == "" or G.test_affinity_screens then
            scene = G.Affinity.show(G, up.cast, up.tier, function() scene = s end)
            return true
        end
        toast("aff.up", L("cast." .. up.cast)); return false
    end
    -- 奖金已经到账，回家只播放提示。
    local done = G.Goals.pop_notice(family)
    if done then Sfx.play("coin"); toast("goal.done", L("goal." .. done.id, done.n), done.coins); save() end
    return false
end
function Home.update(s, inp)
    if celebrate(s) then return end
    if bath_blocks() then return end
    s.focus_t = math.max(0, (s.focus_t or 0)-STEP)
    if next(inp) then s.focus_t = 1.8 end
    -- 子菜单：吃什么 / 状态
    if s.sub == "food" then
        if inp.b then s.sub = nil; Sfx.play("menu_close"); return end
        -- 两列格子：左右换列、上下换行（只剩一列的最后一格也能到）
        local foods = require('pantry').owned(family)
        local n = #foods
        if n == 0 then return end
        s.fsel = math.max(1, math.min(s.fsel or 1, n))
        if inp.left or inp.right then
            local t = s.fsel + ((s.fsel % 2 == 1) and 1 or -1)
            if t >= 1 and t <= n then s.fsel = t; Sfx.play("move") end
        end
        if inp.up then s.fsel = s.fsel - 2 < 1 and s.fsel + 2*math.floor((n - s.fsel)/2) or s.fsel - 2; Sfx.play("move") end
        if inp.down then s.fsel = s.fsel + 2 > n and (s.fsel - 1) % 2 + 1 or s.fsel + 2; Sfx.play("move") end
        if inp.a then
            Sfx.play("ok")
            local f = foods[s.fsel]
            do
                local ok, m = require('pantry').eat(family, pet, f)
                -- 2026-11-09：吃不下时有对得上台词的角色说一句（小八「明日食べよ」）
                if not ok and m == "pet.full" and L.has_voice_event(pet.char, "full") then G.react(pet.char, "full") end
                if ok then
                    start_meal(f)
                end
                toast(m); save()
            end
            s.sub = nil
        end
        return
    elseif s.sub == "wardrobe" then
        -- 衣柜：从状态页 A 进入，给当前照顾的这只角色单独换装（wardrobe.lua）
        s.ward = s.ward or G.Wardrobe.new(G,pet)
        if G.Wardrobe.update(G, pet, s.ward, inp, Sfx, save, toast) == "close" then s.sub = "status" end
        return
    elseif s.sub == "status" then
        if inp.b then Sfx.play("menu_close"); s.sub=nil; return end
        if inp.r1 then
            Sfx.play("ok"); scene=Toubatsu.catalog(G,family,function() scene=s end); return
        end
        if inp.l1 then   -- 遇见过的朋友（外出偶遇）
            Sfx.play("ok"); scene=require("encounters").catalog(G,family,function() scene=s end); return
        end
        if inp.down then
            family.contest_hold=not family.contest_hold; Sfx.play("move"); save()
        end
        if inp.left or inp.right then
            set_language(L.cycle(inp.left and -1 or 1))
            Sfx.play("move"); save()
        end
        if inp.up then
            Sfx.play("ok")
            scene=Study.new(G,family,pet,function() save(); scene=s end)
        end
        if inp.a then Sfx.play("menu_open"); s.sub = "wardrobe"; s.ward = G.Wardrobe.new(G, pet) end   -- 换装
        return
    end

    if inp.b then
        -- 有人在吃东西：大家醒着，只是要等吃完（以前也说「嘘……在睡觉呢」）
        if Family.all_asleep(family) then toast("home.hush")
        elseif next(G.meal_t) then toast("home.eating")
        else open_life() end
        return
    end
    if inp.up or inp.down or inp.l1 or inp.r1 then
        pet = Family.switch(family, (inp.up or inp.l1) and -1 or 1)
        msg, msg_t = nil, 0
        G.react(pet.char, "call")
        Sfx.play("switch_character"); save()
    end
    if inp.left then s.sel = (s.sel - 2) % #MENU + 1; Sfx.play("move") end
    if inp.right then s.sel = s.sel % #MENU + 1; Sfx.play("move") end
    if inp.a then
        Sfx.play("ok")
        local m = MENU[s.sel]
        if pet.sleeping and m ~= "sleep" and m ~= "status" then toast("home.hush")
        elseif m == "food" then s.sub, s.fsel = "food", 1; Sfx.play("menu_open")
        elseif m == "bath" then
            local ok, t = Pet.bath(pet)
            -- 洗澡动画（含水声）；「洗得香喷喷」等回到家里再提示（泡澡特写时提示被盖住看不到）
            if ok then G.bath = Bath.new(G, pet.char); G.bath.msg = t else toast(t) end
            save()
        elseif m == "sleep" then
            -- 一次让三只一起睡 / 一起起床（2026-10-25 作者：「起床睡觉按钮可以一次控制三只」）
            -- 2026-11-09：一起睡之前，有对得上台词的角色说一句（小八「今日はいろんなことあった」）
            if not Family.all_asleep(family) and L.has_voice_event(pet.char, "sleep") then G.react(pet.char, "sleep") end
            local asleep, t = Family.toggle_sleep(family,now())
            Sfx.play(asleep and "sleep_start" or "wake"); toast(t); save()
            -- 2026-11-09：叫醒后当前这只打招呼（greet 事件：吉伊点头、小八「眠気が飛んで、お腹すいちゃった」、乌萨奇「ヤッホー」）
            if not asleep then G.react(pet.char, "greet") end
        elseif m == "outing" then
            -- 11-19：外出是大家一起的，当前这只累了也能出门（泡澡、吃东西不耗体力）；外面耗体力的选项（tiring）自己拦
            do
                scene = Outing.new()
                -- 出门走走：醒着的几只心情小涨（2 小时内只算一次）
                if Outdoor.walk(family, now()) then toast("outing.walk", Outdoor.WALK); save() end
            end
        elseif m == "status" then s.sub = "status"; Sfx.play("menu_open") end
    end
end

-- 底部菜单高亮跟着当前画面走：开着状态页就亮「状态」、开着吃什么就亮「吃饭」，否则是光标位置
-- （2026-10-25 终审 A：以前只看 s.sel，从别处进状态页时会亮「吃饭」）。
function Home.highlight(s)
    if s.sub == "status" or s.sub == "wardrobe" then return Home.index("status") elseif s.sub == "food" then return Home.index("food") end
    return s.sel
end
-- 睡觉/起床按钮管三只：三只都在睡才写「起床」（按下去三只一起起床），否则写「睡觉」（三只一起睡）
function Home.label(m) return "menu." .. ((m == "sleep" and family and Family.all_asleep(family)) and "wake" or m) end
G.home = Home
-- 背景上的小字操作提示垫一条浅色圆角底：直接写在窗户/桌子图上看不清（2026-10-24 录像）
local function soft_line(text,x,y,w,size)
    local font=UI.font[size or 1]
    local tw=math.min(w,font:getWidth(text))+18
    love.graphics.setColor(1,0.98,0.92,0.92)   -- 0.78 在奶油色墙/粉桌上几乎看不出底（2026-10-25 终审 A）
    local bh=font:getHeight()*(size==2 and 0.8 or 1)+3
    love.graphics.rectangle("fill",x+w/2-tw/2,y-1,tw,bh,10,10)
    -- 细淡边：奶油色墙上也看得出是一条底（和「正在照顾」同款）
    love.graphics.setColor(UI.C.ink[1],UI.C.ink[2],UI.C.ink[3],0.28); love.graphics.setLineWidth(1.5)
    love.graphics.rectangle("line",x+w/2-tw/2,y-1,tw,bh,10,10); love.graphics.setLineWidth(1)
    UI.fit(text,x,y,size or 1,nil,w,"center")
end
function Home.draw(s)
    -- 背景（今天轮到的家）+ 窗外天空（随游戏时钟早/午/傍晚/夜、每天天气，窗户登记在 window_sky.lua）+ 夜里房间轻微调暗
    local home = G.house or Homes.list[1]
    if G.img.bg_home then WindowSky.draw_bg(G.img.bg_home, home.bg, now(), G.festival.time)
    else UI.image(G.img.bg_picnic, W / 2, H / 2) end
    require("season").draw(now(), "home")   -- 季节色调 + 小粒子：画在角色之前、HUD 之前（season.lua）
    local detail = s.sub == "status" or s.sub == "wardrobe"   -- 状态页和衣柜独占中间区域
    if not detail then
        -- 来访的朋友站在后排地面上（先画，三主角在前面），和主角同一比例；以前是半空中的小图标
        local id=not s.sub and Visits.available(family,"home")
        ensure_roam():set_area(id and "home_guest" or "home")
        local front = Homes.front(G)
        if id then
            Cast.draw(Visits.cast(id),home.guest_pos[1],home.guest_pos[2],nil,nil,0.9)
        end
        -- 规则 13：前景家具（花盆柜子、角落石头等）盖在角色前面、名字后面
        G.roam:draw(wear_img, G.ramen_t, front and function() UI.image(front, W / 2, H / 2) end)
        G.NeedIcons.draw(G.roam, family)   -- 11-04 状态小图标：需求低时头顶冒小泡（不改脸）
    end

    -- 状态详情独占中间区域，不把上一层 HUD 的字留在半透明面板下面。
    if not detail then
    -- 主页两列留出长耳和高头套的空间。食物菜单出现时，状态改回一列，留出右边的库存。
    local food_menu = s.sub == "food"
    UI.panel(14, 8, food_menu and 210 or 380, food_menu and 98 or 54)
    UI.bar(L("stat.hunger"), pet.hunger, 26, 10, UI.C.bunD)
    UI.bar(L("stat.happy"), pet.happy, food_menu and 26 or 208, food_menu and 33 or 10, UI.C.pink)
    UI.bar(L("stat.clean"), pet.clean, 26, food_menu and 56 or 33, UI.C.blue)
    UI.bar(L("stat.energy"), pet.energy, food_menu and 26 or 208, food_menu and 79 or 33, UI.C.green)
    -- 今天的小目标：家里显示完成数和下一个目标，完整列表在状态页。
    if not s.sub then
        local list = G.Goals.progress(family, os.date("%Y-%m-%d", now()))
        -- 两行（标题+完成数、下一个没完成的目标），都在角色活动区上方。
        local done, nxt = 0, nil
        for _, g in ipairs(list) do if g.done then done = done + 1 elseif not nxt then nxt = g end end
        UI.panel(14, 65, 210, 44, 0.9)
        UI.fit(L("goal.title"), 22, 66, 1, { 0.45, 0.4, 0.38 }, 150, "left")
        UI.fit(done .. "/" .. #list, 172, 66, 1, done == #list and UI.C.green or { 0.45, 0.4, 0.38 }, 44, "right")
        if nxt then
            UI.fit(L("goal." .. nxt.id, nxt.n), 22, 85, 1, UI.C.ink, 150, "left")
            UI.fit(nxt.got .. "/" .. nxt.n, 172, 85, 1, nil, 44, "right")
        else
            UI.fit(L("goal.ok"), 22, 85, 1, UI.C.green, 194, "left")
        end
    end
    -- 顶部横条出现时，照顾对象和家名先让位。存档失败始终优先于临时提示。
    local top_busy = G.save_failed or (msg_t > 0 and not s.sub) or G.tip_on
    if not top_busy and not s.sub then top_busy = G.roam:draw_caption() end
    if s.sub ~= "food" then
        UI.panel(560, 12, 146, 44)
        UI.fit(L("coins", pet.coins), 568, 20, 2, nil, 130, "center")   -- 当前照顾的角色自己的钱，换角色跟着变
        if not top_busy then
            soft_line(L("home.current", L.line(pet.char, "name")), 242, 64, 302, 2)
            soft_line(L(home.label), 242, 94, 302, 1)
            soft_line(L(require("season").label(now())), 560, 60, 146, 1)   -- 当前季节（真实日期）
        end
    end
    if msg_t > 0 and not s.sub and not G.save_failed then
        -- 顶部中间横条（状态面板与金币之间），不压角色和名字
        UI.notice(message(), 64, UI.TOP_NOTICE_W, UI.TOP_NOTICE_X)
    end
    end
    G.festival:draw("home")
    -- 底部菜单
    -- 按钮数量变了也平均铺满 20…700：五个按钮各 128 宽、间距 15
    local gap = 15
    local bw = math.floor((680 - gap * (#MENU - 1)) / #MENU)
    local lit = Home.highlight(s)
    -- 11-18 作者：「换角色/选动作」「来访/一起读书」两行提示从屋子中间挪到按钮栏下面（合成一行），
    -- 按钮栏从 410–464 压到 406–450，给底下这行留位置；不再挡屋子里的东西
    if s.sub == "food" and G.tip_on then
        soft_line(L("tip.food"), 20, 455, 680, 1)
    elseif not detail and s.sub ~= "food" then
        local id = not s.sub and Visits.available(family, "home")
        soft_line(L("home.switch") .. "　·　" .. L(id and "life.wait" or "life.hint"), 20, 455, 680, 1)
    end
    for i, m in ipairs(MENU) do
        local x = 20 + (i - 1) * (bw + gap)
        local label = L(Home.label(m))
        if i == lit then
            love.graphics.setColor(UI.C.yellow)
            love.graphics.rectangle("fill", x, 406, bw, 44, 12, 12)
            love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3)
            love.graphics.rectangle("line", x, 406, bw, 44, 12, 12)
        else
            UI.panel(x, 406, bw, 44)
        end
        UI.icon(m, x + bw/2, 409)
        UI.fit(label, x + 6, 416, 2, nil, bw - 12, "center")   -- 按钮 406–450：416 让英文 Sleep 的 p 下伸不压底框（text_on_border），也不碰上面的图标
    end

    -- 子菜单
    if s.sub == "food" then
        -- 放到角色头顶以上，打开选项时没有角色藏在面板背后行走。
        -- 两列两行（食物图、名字、库存），随选中项滚动，库存满七种也不伸进角色区。
        -- 首次提示使用按钮下的提示栏，不进入角色区。
        local px, py, pw = 236, 8, 470
        local foods = require('pantry').owned(family)
        local selected = math.max(1, math.min(s.fsel or 1, #foods))
        local first_row = math.max(0, math.floor((selected - 1) / 2) - 1)
        UI.panel(px, py, pw, 90, 0.97)
        UI.fit(L("food.title"), px + 14, py + 7, 1, nil, 210, "left")   -- 小字：大字底边会被第一行高亮条盖住（三语文字检查）
        UI.fit(L("pantry.shared"), px + pw - 200, py + 5, 1, nil, 186, "right")
        if #foods > 4 then UI.fit("↑↓", px + 224, py + 5, 1, nil, 40, "center") end
        if #foods == 0 then
            UI.fit(L('pantry.empty'),px+14,py+34,1,nil,pw-28,'center')
            UI.fit(L('pantry.where'),px+14,py+62,1,nil,pw-28,'center')
        end
        for i = first_row * 2 + 1, math.min(#foods, first_row * 2 + 4) do
            local f = foods[i]
            local col, row = (i - 1) % 2, math.floor((i - 1) / 2) - first_row
            local x, y = px + 10 + col * 228, py + 30 + row * 28
            if i == selected then
                love.graphics.setColor(UI.C.yellow)
                love.graphics.rectangle("fill", x, y - 1, 222, 26, 8, 8)
            end
            local icon = Foods.icon(f)
            if icon then
                local k = math.min(28 / icon:getWidth(), 24 / icon:getHeight())
                love.graphics.setColor(1, 1, 1)
                Textures.draw(icon, x + 18, y + 13, 0, k, k, icon:getWidth()/2, icon:getHeight()/2)
            end
            UI.fit(L(f.name), x + 36, y - 2, 2, nil, 106, "left")   -- 上移 2px：英文下伸字母不被下一行高亮盖住
            UI.fit(L("pantry.count",require('pantry').count(family,f.id)), x + 150, y + 2, 1, nil, 68, "right")
        end
    elseif s.sub == "status" then
        UI.panel(60,32,600,372,.97)
        UI.fit(L("status.title",L.line(pet.char,"name")),80,43,3,nil,560,"center")
        require('rpg_ui').status(G,pet)
        UI.fit(L("goal.title"),80,290,1,nil,560,"left")
        for i, goal in ipairs(G.Goals.progress(family, os.date("%Y-%m-%d", now()))) do
            local x = 80 + (i - 1) * 187
            local colour = goal.done and UI.C.green or UI.C.ink
            UI.fit(L("goal." .. goal.id, goal.n), x, 311, 1, nil, 140, "left")
            UI.fit(goal.got .. "/" .. goal.n, x + 143, 311, 1, colour, 34, "right")
        end
        local wallets={}
        for i,q in ipairs(family.pets) do wallets[#wallets+1]=L.line(i,"name"); wallets[#wallets+1]=q.coins end
        UI.fit(L("status.wallets",unpack(wallets)),80,334,1,nil,560,"center")
        UI.fit(L("language.status", L("language." .. L.current)), 80, 356, 1, nil, 270, "center")
        UI.fit(L(family.contest_hold and "settings.hold_on" or "settings.hold_off"), 360, 356, 1, nil, 280, "center")
        UI.fit(L("status.study"),80,379,1,nil,560,"center")
    elseif s.sub == "wardrobe" then
        s.ward = s.ward or G.Wardrobe.new(G, pet)
        G.Wardrobe.draw(G, pet, s.ward)
    end
    if G.bath then
        local a = G.roam and G.roam.actors[G.bath.char]
        G.bath:draw(a and a.x, a and a.y, a and a.height or 120)
    end
end

-- ---------------- 场景：外出（选地方 → 地方里的选项） ----------------
local function back_home(key, ...) scene = Home.new(); scene.sel = Home.index("outing"); if key then toast(key, ...) end end

-- 夜间作息在真实主循环统一收口；菜单/活动里到 22:00 也送回家。
function G.enforce_bedtime(clock, edge)
    if not family or scene.id=='home' or scene.id=='title' or scene.id=='language' or scene.id=='away_report' then return false end
    clock=clock or now()
    if not edge and (not Time.bedtime(clock) or not Family.all_asleep(family)) then return false end
    local leaving=scene
    if edge then
        -- 装盘的菜按 22 点前的参加状态一起吃；再补算这一晚的睡醒和消耗。
        Family.advance(family,edge-1)
        G.settlement_time = edge-1
    end
    if getmetatable(scene)==Toubatsu then
        scene:finish('retreat')
    elseif getmetatable(scene)==Weeds then
        scene:finish()
    elseif scene.id=='cooking' and scene.phase=='plate' then
        scene:apply()
    end
    G.settlement_time = nil
    if edge then Family.advance(family,clock) end
    if leaving.net then leaving.net:close() elseif leaving.id=='mp' and leaving.S then leaving.S:close() end
    if leaving.browser then leaving.browser:close() end
    Voice.stop(); back_home('rpg.bedtime'); save()
    return true
end

function G.advance_game_clock()
    if not family or scene.id=='title' then return false end
    local clock, last = now(), family.pets[1].last
    if clock > last then
        local edge = Time.next_bedtime(last)
        if clock >= edge and G.enforce_bedtime(clock,edge) then return true end
    end
    Family.advance(family,clock)
    return G.enforce_bedtime(clock)
end

local TOUBATSU_PLACE
local function start_toubatsu(tg)
    if not require('daytime').hunt_allowed(now()) then toast('rpg.night_hunt'); return end
    if pet.sleeping or pet.energy < 20 or pet.needs_rest then toast("rpg.need_sleep"); return end
    local player = pet
    scene = Toubatsu.new(G, player.char, tg, function(result)
        if result == "win" then
            back_home("outing.hunt_win", tg.reward)
        elseif result=="lose" then back_home("rpg.sent_home") else back_home("outing.hunt_back") end
    end, {pet=player,family=family,on_use=save,difficulty=family.hunt_difficulty,on_result=function(result,battle)
        local coins = Pet.after_toubatsu(player, result, tg.reward)
        local R, report = require('rpg'), nil
        if result=='win' then
            report=R.reward(family,player,tg,battle.difficulty,love.math.random)
            player.stats.hunt_wins=(player.stats.hunt_wins or 0)+1
        end
        for _,actor in ipairs(battle.party) do
            local q = actor.p
            if q~=player and result~='retreat' then q.energy=math.max(0,q.energy-(result=='lose' and 5 or 15)) end
            if q~=player and report then
                q.clean=math.max(0,q.clean-15); q.hunger=math.max(0,q.hunger-10); q.happy=math.min(100,q.happy+10)
                report.levels=report.levels+R.add_xp(q,R.hunt_xp(q,tg,battle.difficulty))
            end
            if actor.hp<=0 then q.needs_rest=true end
        end
        save(player)
        if coins > 0 then Sfx.play("coin") end
        return report
    end,on_encounter=function(id) Toubatsu.record(player,id); save() end})
end
TOUBATSU_PLACE = { name = "place.toubatsu", bg = "bg_board", opts = {} }
for _, tg in ipairs(Toubatsu.TARGETS) do
    table.insert(TOUBATSU_PLACE.opts, { function() return L("rpg.target", L(tg.name), require("rpg").RECOMMENDED[tg.id], tg.reward) end, function() start_toubatsu(tg) end })
end
table.insert(TOUBATSU_PLACE.opts, {
    function() return L('hunt.choose_difficulty',L('hunt.difficulty.'..Toubatsu.DIFFICULTIES[family.hunt_difficulty or 1].id)) end,
    function() family.hunt_difficulty=(family.hunt_difficulty or 1)%3+1; save() end,
})

-- 外出地点和每处的选项都在 outings.lua（注册表格式写在那个文件开头）；这里只提供 ctx 和服装店的动态选项。
local PLACES = Outings.PLACES
-- 服装店：选项按当前角色动态生成（原作穿过 + 有图）
local SHOP_PLACE = Outings.find("shop")
local function build_shop()
    SHOP_PLACE.opts = {}
    for _, o in ipairs(Outfits.for_char(pet.char, G.chars[pet.char].outfit or {})) do
        local owned = pet.owned and pet.owned[o.id]
        table.insert(SHOP_PLACE.opts, { function()
            local nm = Outfits.name(o, pet.char)
            return owned and L("option.wear", nm) or L("option.buy", nm, o.price)
        end, function()
            local name = { key = Outfits.key(o, pet.char) }
            if owned then Sfx.play("outfit"); pet.wear, pet.wear_day = o.id, nil; pet.manual_wear_day=G.festival.day; save(); toast("pet.wearing", name); return end
            local ok, m = Pet.buy_outfit(pet, o)
            if ok then pet.manual_wear_day=G.festival.day; Sfx.play("purchase"); Sfx.play("outfit"); require("affinity").gain(family,"pochette",2,G.festival.day); save(); build_shop() else Sfx.play("no_money") end
            if ok then toast(m, name) else toast(m) end
        end, festival = Festival.is_outfit(o.id), outfit = o.id, cat = o.category, tag = Outfits.tag(o) })
    end
    table.insert(SHOP_PLACE.opts, { "option.no_outfit", cat = "none", function() Sfx.play("outfit"); pet.wear, pet.wear_day = nil, G.festival.day:gsub("-", ""); pet.manual_wear_day=G.festival.day; save(); toast("pet.undressed") end })
end

open_visit=function(id)
    local previous=scene
    msg,msg_t=nil,0
    if not Visits.awake(family) or next(G.meal_t) then toast(Visits.awake(family) and "home.eating" or "home.hush"); return end
    G.roam_active=false -- Visits.new 已停漫游音轨，保留随后精确绑定的来访原声。
    scene=Visits.new(G,family,pet,id,function() Voice.stop(); save(); scene=previous end,save)
end
open_life=function()
    local previous=scene
    msg,msg_t=nil,0   -- 家里刚弹的提示（如「洗得香喷喷」）不带进读书菜单，免得压住菜单底部两行字
    scene=Life.new(G,family,pet,now,open_visit,function() save(); scene=previous end,save)
end
meet_nearby=function(area)
    Visits.calendar(family,now())
    local id=Visits.available(family,area)
    if id then open_visit(id) else toast("life.none") end
end
start_mini=function(kind)
    local previous=scene
    msg,msg_t=nil,0
    scene=Mini.new(G,family,pet,kind,function(result)
        scene=previous
        if result then
            if result.coins>0 then toast("mini.reward.work",result.coins,result.happy)
            else toast("mini.reward.food",result.food,result.happy) end
        else save() end
    end,save)
end

-- 回到某个外出地点（比赛、户外活动结束后），光标停在刚才的选项上
-- 从比赛/联机/书店这类子场景回来时 scene 已经是子场景（没有 place），光标改用进去时记下的那一项
-- （以前总回到第 1 项：比赛后紧接着按 A 会买拉面、书店出来按 A 会买教材）。
function G.back_place(id, key, ...)
    local place, index = Outings.find(id)
    local last = G.place_osel; G.place_osel = nil
    local osel = scene and scene.place == place and scene.osel or (last and last.place == place and last.osel) or 1
    scene = Outing.new(); scene.sel, scene.place = index, place
    scene.osel = math.max(1, math.min(osel or 1, #place.opts))
    if key then toast(key, ...) end
end
local function open_scene(s) msg, msg_t = nil, 0; scene = s end
local OUTING_CTX = {
    G = G, foods = FOODS, now = now, save = save, toast = function(...) toast(...) end,
    pet = function() return pet end, family = function() return family end,
    open = open_scene, back_home = back_home, back = function(id, key, ...) G.back_place(id, key, ...) end,
    place = function(id) return Outings.find(id) end,
    start_mini = function(kind) start_mini(kind) end, meet = function(area) meet_nearby(area) end,
    start_meal = start_meal,
    start_contest = function()
        if not Pet.can_compete(pet) then toast("rpg.need_sleep") else start_buns() end
    end,
    start_mp = function() G.start_mp() end,
    hunt_menu = function() scene.place, scene.osel = TOUBATSU_PLACE, 1 end,
    read = function()
        local prev = scene
        msg, msg_t = nil, 0
        scene = Life.read(G, family, pet, "exam", now(), function() scene = prev end, true) or prev
        if scene~=prev then save() else toast("home.hush") end
    end,
    study = function()
        local prev = scene; msg, msg_t = nil, 0; scene = Study.new(G, family, pet, function() save(); scene = prev end)
    end,
    outdoor = function(id)
        local d = Outdoor.find(id)
        local blocked = Outdoor.blocked(d, family, pet, now())
        if blocked then Sfx.play("no_money"); toast(blocked); return end
        local prev = scene
        msg, msg_t = nil, 0
        scene = Outdoor.new({ G = G, family = family, pet = pet, now = now, wear = wear_img, save = save }, id, function(summary, why)
            scene = prev
            if summary then toast("outdoor.toast", L("outdoor." .. id .. ".name"), summary.happy) end
            if why then toast(why) end
        end)
    end,
}
-- g4 煮饭（cooking.lua）：野外厨房地点的两个选项调 c.cook("shelf"/"book")，做完回到厨房并提示结果
OUTING_CTX.cook = function(mode)
    if mode ~= "book" and (pet.energy < 10 or pet.needs_rest) then toast("rpg.need_sleep"); return end
    local prev = scene
    msg, msg_t = nil, 0
    scene = require("cooking").new(G, family, pet, mode, function(result)
        save(); scene = prev
        if result then
            if result.dark then toast("cook.reward_dark", result.happy)
            else toast("cook.reward", { key = "cook.dish." .. result.dish }, result.happy) end
        end
    end, { wear = wear_img, save = save, react = function(char, event) G.react(char, event) end })
end
-- 外出偶遇原作朋友（encounters.lua）：从地图走进地点时抽一次。来访（visits）在同一处等着时不抽；
-- 固定流程脚本关掉偶遇；encounters/playbot 和正式游戏均按真实条件抽签。
function OUTING_CTX.encounter(place_id)
    local mode = os.getenv("CHII_TEST")
    if mode and mode ~= "encounters" and mode ~= "playbot" then return end
    if not Visits.awake(family) or next(G.meal_t) or Visits.available(family, place_id) then return end
    local Enc = require("encounters")
    local id, key = Enc.roll(family, place_id, now())
    if not id then return end
    local prev = scene
    msg, msg_t = nil, 0
    scene = Enc.new({ G = G, family = family, pet = pet, now = now, wear = wear_img, save = save }, id, place_id, key, function()
        save(); scene = prev
    end)
    save()
    return true
end
G.outing_ctx = OUTING_CTX

Outing = {}
function Outing.new()
    if family then Visits.clear_area(family,"home") end   -- 出门了：家里等着的来访作废，回家不会立刻冒出来
    ensure_roam():set_area("map")
    return { id="outing", sel = 1, place = nil, osel = 1, update = Outing.update, draw = Outing.draw }
end
function Outing.update(s, inp)
    -- 同帧 A+B 只取消；返回后不能继续执行旧地点的付款/活动回调。
    if inp.b then
        G.shop_preview = nil   -- 离开服装店立刻换回原来的衣服
        if s.place == TOUBATSU_PLACE then
            -- 讨伐木牌是告示板的下一层：B 回告示板，光标停在「讨伐」（以前直接退回地图）
            local board, index = Outings.find("work")
            s.place, s.sel, s.osel = board, index, 1
            for i, o in ipairs(board.opts) do if o[1] == "option.toubatsu" then s.osel = i end end
        elseif s.place then Visits.clear_area(family, s.place.name:match("place%.(.+)")); s.place=nil else back_home() end   -- 离开地点：那里等着的来访作废
        Sfx.play("back"); return
    end
    -- 外出时 L1/R1 换角色（2026-11-03 作者），见朋友改用 X
    if inp.x and Visits.available(family,s.place and s.place.name:match("place%.(.+)") or "map") then
        meet_nearby(s.place and s.place.name:match("place%.(.+)") or "map"); return
    end
    if inp.l1 or inp.r1 then
        pet = Family.switch(family, inp.l1 and -1 or 1)
        msg, msg_t = nil, 0
        G.react(pet.char, "call")
        Sfx.play("switch_character"); save()
        if s.place and s.place.shop then build_shop(); s.osel = math.min(s.osel, #s.place.opts) end
    end
    if not s.place then
        if inp.up then s.sel = (s.sel - 2) % #PLACES + 1; Sfx.play("move") end
        if inp.down then s.sel = s.sel % #PLACES + 1; Sfx.play("move") end
        if inp.a then
            if PLACES[s.sel].shop then build_shop() end
            s.place, s.osel = PLACES[s.sel], 1; Sfx.play("ok")
            if s.place.name=="place.ramen" then Visits.state(family).seen.rou=true; save() end
            if s.place.id then OUTING_CTX.encounter(s.place.id) end
        end
    else
        local opts = s.place.opts
        -- 服装店 ←→：跳到上/下一个分类（原作 / 地区限定 / 公仔限定）的第一件，列表长也好翻
        if s.place.shop and (inp.left or inp.right) then
            local j = Outing.shop_jump(opts, s.osel, inp.left and -1 or 1)
            if j then s.osel = j; Sfx.play("move") end
        end
        if inp.up then s.osel = (s.osel - 2) % #opts + 1; Sfx.play("move") end
        if inp.down then s.osel = s.osel % #opts + 1; Sfx.play("move") end
        if s.place.shop then
            local o = opts[s.osel]
            if o.outfit or o.cat == "none" then G.shop_preview = { char = pet.char, id = o.outfit or false, t = love.timer.getTime() } end
        end
        if inp.a then
            Sfx.play("ok")
            local fn = opts[s.osel][2]
            -- 11-19 作者「去澡堂泡澡干净度却不能变干净」：以前累了（精力 0，或讨伐被打倒记成要休息）所有选项都拦，
            -- 精力还有六七十也泡不了澡、吃不了东西。累了只拦耗体力的项目；野餐按醒着的成员开席。
            local o = opts[s.osel]
            local asleep = pet.sleeping and o.activity~='picnic'
            if s.place.id~='books' and (asleep or ((pet.energy<=0 or pet.needs_rest) and o.tiring)) then toast('rpg.need_sleep'); return end
            G.place_osel = { place = s.place, osel = s.osel }   -- G.back_place 回来时光标停在这一项
            if fn then fn(OUTING_CTX) else toast("outing.closed") end
        end
    end
end
-- 分类起点（第一件所在行）；cat 相同的连续行算一类，「今天不换装」单独一类放最后
function Outing.shop_sections(opts)
    local list = {}
    for i, o in ipairs(opts) do
        if i == 1 or opts[i - 1].cat ~= o.cat then list[#list + 1] = { cat = o.cat, first = i, n = 0 } end
        list[#list].n = list[#list].n + 1
    end
    return list
end
function Outing.shop_jump(opts, sel, dir)
    local secs, cur = Outing.shop_sections(opts), 1
    for i, sec in ipairs(secs) do if sel >= sec.first then cur = i end end
    local nxt = secs[(cur - 1 + dir) % #secs + 1]
    return nxt and nxt.first ~= sel and nxt.first or nil
end
G.outing = Outing   -- 衣柜（wardrobe.lua）沿用服装店的分类条
function Outing.row_h() return math.min(48, math.floor((392 - 60) / #PLACES)) end
function G.prefetch_next()
    local images={}
    local function add(im) if im then images[#images+1]=im end end
    if scene.draw==Home.draw and MENU[scene.sel]=="outing" and not scene.sub then
        images=Backdrop.prefetch(PLACES[1].bg,now())
    elseif scene.draw==Outing.draw then
        local p=scene.place or PLACES[scene.sel]
        images=Backdrop.prefetch(p.bg,now())
        if p.shop then
            local opt=scene.place and p.opts[scene.osel]
            if opt and opt.outfit then
                local im=G.chars[pet.char].outfit[opt.outfit]; add(im)
                local sets=im and G.chars[pet.char].outfit_sets[im]
                if sets and sets.walk then for _,f in ipairs(sets.walk.frames) do add(f) end end
            end
        elseif p.id=="kitchen" then
            for _,id in ipairs(Cooking.INGREDIENTS) do add(Cooking.art["i_"..id]) end
        elseif p.id=="ramen" then
            -- 比赛首屏固定部分；比赛全套动作仍在真正入场时登记。
            G.contest_preview=G.contest_preview or Textures.lazy_images({bg="assets/contest/bg_rou.png",table="assets/contest/table.png",plate="assets/contest/plate.png"})
            add(G.contest_preview.bg); add(G.contest_preview.table); add(G.contest_preview.plate)
        elseif p.id=="work" then add(Cast.images.roudou_yoroi)
        end
        if scene.place==TOUBATSU_PLACE then
            local tg=Toubatsu.TARGETS[scene.osel]
            if tg then images=Backdrop.prefetch(tg.bg,now()); add(G.img["mon_"..tg.id]) end
        end
    end
    Textures.hint(images)
end

function Outing.draw(s)
    local p = s.place or PLACES[s.sel]
    Backdrop.draw_image(G.img[p.bg] or G.img.bg_picnic)   -- 按时段：日出/白天/黄昏/夜晚（g7）
    local area=s.place and p.name:match("place%.(.+)") or "map"
    local id=Visits.available(family,area)
    if not s.place then ensure_roam():set_area((p.shop and 'map_shop' or 'map')..(id and '_guest' or '')) end
    -- 附近的朋友站在后排地面（先画），和该处三主角同一比例；以前悬在摊位/天空上
    local picnic = (p.bg == "bg_picnic" or not G.img[p.bg]) and G.img.bg_picnic
    if id and not (area=="books" and Visits.cast(id)=="furuhonya") then
        -- 来客独占右侧地面；地图来客出现时四人一起采用0.5比例，给右侧留出站位。
        local x=s.place and (area=='work' and 474 or area=='books' and 650 or 535) or (p.shop and 612 or 675)
        local y=s.place and (picnic and 356 or 414) or (p.shop and 438 or 353)
        Cast.draw(Visits.cast(id),x,y,nil,nil,s.place and 0.65 or 0.5)
    end
    if s.place and p.name=="place.books" then Life.bookstall() end   -- 书摊在角色后面（先画）
    -- 地图预览的角色站在柜台前地板上；只重画真正位于他们前方的底部篮子。
    local front = picnic and function() UI.picnic_front(picnic) end
        or p.bg == "bg_shop" and G.img.bg_shop and function()
            UI.front(G.img.bg_shop,s.place and UI.SHOP_FRONT or {{0,352,52,128},{628,404,92,76}})
        end
    G.roam:draw(wear_img, G.ramen_t, front)
    if not s.place then
        local list_w=p.shop and 260 or 300   -- 手作店给地板留空间，角色仍用统一的地图比例 0.58。
        -- 地点变多时行高自动收紧（列表底边不压到 y=420 的提示条），最多 48
        local row = Outing.row_h()
        UI.panel(20, 20, list_w, 60 + #PLACES * row, 0.95)
        UI.fit(L("outing.title"), 36, 30, 3, nil, list_w-32, "center")
        for i, pl in ipairs(PLACES) do
            local y = 80 + (i - 1) * row
            if i == s.sel then
                love.graphics.setColor(UI.C.yellow)
                -- 地点多时行距只有 32：高亮框收在本行（y-1…y+row-5），不压上一行字的下沿（11-03 地点增加到 10 个）
                love.graphics.rectangle("fill", 32, y - 1, list_w-24, row - 4, 8, 8)
            end
            UI.fit(L(pl.name), 48, y + 2, 2, nil, list_w-56, "left")
        end
        soft_line(L("outing.current", L.line(pet.char, "name")), 340, 28, 360, 2)
        UI.panel(20, 420, list_w, 40); UI.fit(L("outing.hint"), 36, 428, 2, nil, list_w-32, "center")
    else
        -- 店员在右侧地面，商品列表采用紧凑行高，留出完整站立区域。
        if p.name=="place.ramen" then
            -- 固定比例（和地点里三主角 0.65 一致），不按框缩放（拉面铠以前被缩成半个头大）
            -- 11-03 场景配角小动作：狮萨端面、飞鼠在吧台护着碗吃面（有图才出现，没图狮萨照旧站着）
            local mx = Cast.frames("momonga","ramen") and not id
            Cast.draw("ramen_yoroi",mx and 445 or 480,400,nil,nil,0.65)
            if mx then Cast.draw_act("momonga","ramen",545,404,0.6) end
            if not Cast.draw_act("shisa","serve",mx and 650 or 605,405,0.65) then Cast.draw("shisa",mx and 650 or 605,405,nil,nil,0.65) end
        elseif p.name=="place.rest" and not id and Cast.frames("kurimanju","drink") then
            -- 栗子馒头傍晚在野外休息点喝一杯「ハーッ」（第 45 话）；有来访朋友时让位
            Cast.draw_act("kurimanju","drink",650,372,0.65)
        elseif p.name=="place.work" then Cast.draw("grass_yoroi",630,418,nil,nil,0.65)
        elseif p.cast and not id then Cast.draw(p.cast[1],p.cast[2],p.cast[3],nil,nil,0.65) end   -- 拜访地点的朋友
        if p.shop and G.img.shopkeeper then UI.char(G.img.shopkeeper, 586, 416, 0.65) end
        UI.panel(20, 20, 300, 56, 0.95); UI.fit(L(p.name), 36, 26, 3, nil, 268, "center")   -- 英文 Hunt jobs 的 j 下伸不压底框
        if not p.shop then soft_line(L("outing.current", L.line(pet.char, "name")), 20, 84, 282, 1) end
        local n = #p.opts
        local first = math.max(1, math.min(s.osel - 3, n - 6))
        local shown = math.min(n, 7)
        local compact = p.shop or p.name=="place.ramen" -- 外带入口加入后，六行仍须避开拉面铠甲的头部。
        local row_h = compact and 34 or p.name=="place.books" and 38 or p.name=="place.work" and 42 or 48
        UI.panel(400, 20, 300, 20 + shown * row_h, 0.95)
        for i, o in ipairs(p.opts) do
          if i >= first and i < first + shown then
            local y = 32 + (i - first) * row_h
            if i == s.osel then
                love.graphics.setColor(UI.C.yellow)
                -- 商店行距 34：高亮框收在本行（y-2…y+28），不再压到上一行文字下沿
                love.graphics.rectangle("fill", 410, y - (compact and 2 or 4), 280, compact and 30 or p.name=="place.books" and 34 or 40, 8, 8)
            end
            local label = type(o[1]) == "function" and o[1]() or L(o[1])
            local tag = o.tag or (o.festival and "festival.limited")   -- 限定服装写地区/系列（更具体），原作节日服装写「节日限定」
            UI.fit(label, 420, y + 2, 2, o[2] and UI.C.ink or { 0.5, 0.5, 0.5 }, tag and 178 or 260, "left")   -- 带标签的行：文字到 598，标签框从 600 开始
            if tag then
                -- 节日=橙底红字；地区限定=浅绿底；公仔限定=浅蓝底
                love.graphics.setColor(o.festival and {1,0.88,0.69} or o.cat == "regional" and {0.80,0.93,0.78} or {0.80,0.88,1})
                -- 标签字在框里垂直居中（final-b：以前框 21 高、字从 y+7 起，字底超出框下沿约 4px）
                love.graphics.rectangle("fill",600,y,82,27,4,4)
                UI.fit(L(tag),604,y+math.floor((27-UI.font[1]:getHeight())/2),1,o.festival and UI.C.red or UI.C.ink,74,"center")
            end
          end
        end
        if p.shop then
            -- 换角色后要看得出是谁的钱包（2026-11-03 外出 L1/R1 换角色）
            UI.panel(20, 90, 240, 44, 0.95); UI.fit(L("shop.wallet", L.line(pet.char, "name"), pet.coins), 36, 98, 2, nil, 208, "center")
            -- 分类页签（←→ 切换）：左下一行，只列这只角色店里真有货的分类，当前所在分类高亮，后面是件数。
            -- 放左下是因为购买/换装提示框占左侧 y 144–222（final 文字检查：以前放 y146 被提示盖住）
            local secs, cur = {}, nil
            for _, sec in ipairs(Outing.shop_sections(p.opts)) do
                if sec.cat ~= "none" then secs[#secs + 1] = sec; if s.osel >= sec.first and s.osel < sec.first + sec.n then cur = #secs end end
            end
            if #secs > 1 then
                UI.panel(20, 430, 410, 38, 0.95)
                local hw = 32   -- 「←→」只占一小格，分类格尽量宽（ja「ぬいぐるみ 99」也要放得下，final 文字检查 10-26）
                UI.fit(L("shop.cat.hint"), 26, 438, 1, { 0.45, 0.4, 0.38 }, hw, "center")
                local cw = (410 - hw - 16) / #secs
                for i, sec in ipairs(secs) do
                    local tx = 26 + hw + 2 + (i - 1) * cw
                    if i == cur then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle("fill", tx, 435, cw - 4, 28, 6, 6) end
                    UI.fit(L("shop.cat." .. sec.cat, sec.n), tx + 3, 438, 1, nil, cw - 10, "center")
                end
            end
        end
        UI.panel(440, 430, 260, 38); UI.fit(L("option.hint"), 456, 436, 2, nil, 228, "center")
    end
    if id then
        -- 旧书摊左半是遮阳伞／古本旗／书箱，提示放到右侧菜单下方的空处（2026-10-24 以前压在旗子上）
        local books=s.place and p.name=="place.books"
        soft_line(L("life.nearby"),books and 400 or s.place and 20 or 340,books and 228 or s.place and 175 or 110,books and 300 or s.place and 300 or 360)
    end
    G.festival:draw(s.place and (p.shop and "shop" or "place") or "map")
end

-- 游戏事件的共同入口：家庭场景经漫游角色播放原声，其他场景直接播放。
function G.react(char, event)
    if not family or family.pets[char].sleeping then return end
    if G.reaction_counts then
        local counts = G.reaction_counts[char] or {}
        counts[event] = (counts[event] or 0)+1
        G.reaction_counts[char] = counts
    end
    if scene and (scene.draw == Home.draw or scene.draw == Outing.draw) then
        return ensure_roam():say(char, event, true)
    end
    local key = L.voice_key(char, event)
    Voice.play(L.characters[char], key, true)
    return L.voice_line(char, key)
end

local function update_roam(dt)
    local active = family and (scene.draw == Home.draw or scene.draw == Outing.draw)
    if active then
        local r = ensure_roam()
        local key = scene.draw == Home.draw and "home" or (scene.place and scene.place.name:match("place%.(.+)") or "map")
        if key=='map' and PLACES[scene.sel].shop then key='map_shop' end
        if (key=='map' or key=='map_shop') and Visits.available(family,"map") then key=key.."_guest" end
        if key=='home' and not scene.sub and Visits.available(family,"home") then key="home_guest" end
        r:set_area(key)
        local focus = scene.draw == Outing.draw or scene.sub or (scene.focus_t or 0) > 0
        -- 吃饭/泡澡的那只不被漫游和互动打断（life2：泡澡时角色也算「忙」）
        local busy = G.meal_t
        if G.bath then busy = setmetatable({ [G.bath.char] = true }, { __index = G.meal_t }) end
        r:update(dt or 0, focus and family.current, scene.sub == "status" or scene.sub == "wardrobe", busy)
    elseif G.roam_active then
        if G.roam and G.roam.scene then G.roam:scene_end(G.roam.scene,false) end
        Voice.stop()
        for i, a in ipairs(G.anims) do
            if not family.pets[i].sleeping and not G.meal_t[i] then a:play("idle") end
        end
    end
    G.roam_active = active
end

-- 正常游戏每次 love.update 使用真实 dt；测试才以固定 1/60 秒驱动同一条路径。
-- 计分、按键和旧小游戏规则仍保留固定逻辑步长，视觉不等待逻辑累积满一帧。
-- 配乐每帧实时读取家庭（或标题/选语言阶段的临时）三路音量；暂停和转场时也继续淡化。
local function update_audio(dt)
    local audio_scene = (scene.id == "title" or scene.draw == Language.draw) and "language"
        or scene.draw == Home.draw and "home" or (scene.draw == Outing.draw or scene.id == "food_shop") and "outing"
        or getmetatable(scene) == Buns and "contest" or getmetatable(scene) == Toubatsu and "toubatsu"
        or "minigame"
    Bgm.apply_settings(family or (interface and interface.temporary))
    Bgm.set_scene(audio_scene, audio_scene == "home" and pet and pet.sleeping)
    Sfx.update(dt)
    Bgm.update(dt)
end
local function update_visuals(dt)
    if scene.id == "title" then scene:animate(dt); update_audio(dt); return end
    if family and G.festival.day ~= Festival.date() then
        apply_daily_wear()
        apply_home()
        if scene.draw == Home.draw then G.festival:greet(ensure_roam()) end
    end
    G.festival.time = G.festival.time + dt
    if G.bath then
        G.bath:update(dt)
        if G.bath.msg and not G.bath:blocking() then
            if scene.draw == Home.draw then toast(G.bath.msg) end
            G.bath.msg = nil
        end
        if G.bath:done() then G.bath = nil end
    end
    update_roam(dt)
    if family then
        for i,p in ipairs(family.pets) do
            local a=G.anims[i]
            if p.sleeping then a:play("sleep"); Voice.stop(L.characters[i])
            elseif a.action == "sleep" then a:play("idle") end
            a:update(dt)
            if G.meal_t[i] then
                G.meal_sfx=G.meal_sfx or {}
                local age=(G.meal_sfx[i] or .29)+dt
                if age>=.45 and not p.sleeping then
                    Sfx.play("meal_bite"); Sfx.play("chew"); age=age-.45
                end
                G.meal_sfx[i]=age
                G.meal_t[i]=math.max(0,G.meal_t[i]-dt)
                if p.sleeping or G.meal_t[i] <= 1e-9 then
                    G.meal_t[i],G.ramen_t[i]=nil,nil
                    if not p.sleeping then Sfx.play("meal_satisfied"); G.react(i,"meal") end
                    G.meal_sfx[i]=nil
                end
            end
        end
    end
    if scene.animate then scene:animate(dt) end
    update_audio(dt)
end

-- ---------------- 自动测试 ----------------
-- CHII_TEST=life：从新存档开始，按脚本操作、快进时间、截图；CHII_TEST=reload：读回存档检查
local TEST_LANG = os.getenv("CHII_LANG") or "zh"
local SHOTS = os.getenv("CHII_SHOTS") or ((TEST == "smooth" or TEST == "festival" or TEST == "contest" or TEST=="visits" or TEST=="minigames" or TEST=="cooking" or TEST=="outfits" or TEST=="wallet" or TEST=="ui")
    and (love.filesystem.getSource():match("^(.*)/[^/]+$") or "..").."/测试截图/"
        ..(TEST=="ui" and ("界面/"..TEST_LANG) or (TEST=="visits" or TEST=="minigames") and ("配角/"..TEST_LANG.."/"..TEST) or TEST == "smooth" and "流畅" or TEST=="contest" and ("比赛/"..TEST_LANG) or ("节日/"..TEST_LANG.."/"..Festival.date())) or ".")
if TEST == "smooth" or TEST == "festival" or TEST=="contest" or TEST=="visits" or TEST=="minigames" or TEST=="cooking" or TEST=="outfits" or TEST=="wallet" or TEST=="ui" then require("tests."..TEST).prepare(SHOTS) end
local playbot
local tf = 0
local report = {}
local test_finished = false
local function shot(name)
    local f = io.open(SHOTS .. "/" .. name .. ".png", "wb")
    local pixels=canvas:newImageData(); local png=pixels:encode("png")
    f:write(png:getString()); f:close(); png:release(); pixels:release()
    -- 原图用于回归对照；可选屏幕截图检查缩放、居中和黑边。
    if os.getenv("CHII_SCREENSHOTS") == "1" then
        love.graphics.captureScreenshot(function(data)
            local screen = assert(io.open(SHOTS .. "/" .. name .. "_screen.png", "wb"))
            screen:write(data:encode("png"):getString()); screen:close()
        end)
    end
end
local function log(s) report[#report + 1] = s end
local function finish(code)
    test_finished = true
    local f = io.open(SHOTS .. "/result.txt", "w"); f:write(table.concat(report, "\n") .. "\n"); f:close()
    love.event.quit(code or 0)
end
if TEST then
    function love.errorhandler(err)
        local trace = debug.traceback(tostring(err), 2)
        io.stderr:write(trace .. "\n"); io.stderr:flush()
        if playbot then log(playbot:diagnostics()) end
        log("FAIL " .. trace)
        finish(1)
        return function() return 1 end
    end
end
local function snapshot(tag)
    log(string.format("%s char=%d hunger=%.0f happy=%.0f clean=%.0f energy=%.0f coins=%d sleeping=%s",
        tag, pet.char, pet.hunger, pet.happy, pet.clean, pet.energy, pet.coins, tostring(pet.sleeping)))
end

-- 在原有脚本之前确认语言，不改变原脚本的帧数和操作。
local language_test_frame = 0
local title_test_frame = 0
local function test_language_select()
    if scene.id == "title" then
        title_test_frame=title_test_frame+1
        if title_test_frame==10 then shot("00_title") end
        if title_test_frame==15 then input.a=true end
        return true
    end
    if scene.draw ~= Language.draw then return false end
    language_test_frame = language_test_frame + 1
    if language_test_frame == 10 then shot("00_language") end
    if language_test_frame == 15 then input.a = true end
    return true
end

local SCRIPT_LIFE = {
    { 20, function() assert(scene.draw == Home.draw, "life start scene="..tostring(scene.id)); assert(require("pantry").buy(family,pet,"ramen","bun")); shot("01_trio") end },
    { 25, "down" }, { 30, "down" },                       -- 切到乌萨奇
    { 60, function() snapshot("start"); shot("02_home") end },
    { 70, "a" },                                             -- 吃饭
    { 80, function() shot("03_food_menu") end },
    { 85, "a" },                                             -- 吃包子（免费）
    { 100, function() snapshot("after_bun"); shot("04_eating") end },
    { 108, function() shot("04b_eating_bite") end },
    { 110, function() G.time_offset = G.time_offset + 6 * 3600 end }, -- 快进 6 小时
    { 120, function() snapshot("after_6h"); shot("05_after_6h") end },
    { 130, "right" }, { 135, "a" },                          -- 洗澡
    { 140, function() snapshot("after_bath") end },
    { 145, "right" }, { 150, "a" },                          -- 睡觉（三只一起）
    { 155, function()
        for _, p in ipairs(family.pets) do assert(p.sleeping, "Sleep puts all three to bed") end
        assert(Home.label("sleep") == "menu.wake", "Button now wakes everyone")
    end },
    { 160, function() shot("06_sleep") end },
    { 165, function() G.time_offset = G.time_offset + 12 * 3600 end }, -- 跨午夜直到 06:00 自动起床
    { 175, function() snapshot("after_sleep6h") end },
    { 180, function() log("06:00 automatically wakes all three") end },
    { 183, function()
        for _, p in ipairs(family.pets) do assert(not p.sleeping and p.energy > 99, "Wake gets all three up") end
    end },
    -- 大胃王比赛在拉面店「郎」：外出 → 拉面店 → 参加大胃王比赛（主页不再有「玩耍」）
    { 185, "right" }, { 190, "a" },                          -- 外出
    { 195, "down" }, { 200, "a" },                           -- 拉面店
    { 205, "down" }, { 210, "a" },                           -- 参加大胃王比赛
    { 215, "a" },
    { 245, function() shot("07_buns_countdown") end },
}
local function test_step()
    tf = tf + 1
    for _, st in ipairs(SCRIPT_LIFE) do
        if st[1] == tf then
            if type(st[2]) == "function" then st[2]() else input[st[2]] = true end
        end
    end
    if tf==216 then
        assert(getmetatable(scene)==Buns and scene.phase=="ready",
            string.format("Life must enter contest: phase=%s selection=%s sleeping=%s menu=%s",
                tostring(scene.phase),tostring(scene.sel),tostring(pet.sleeping),tostring(interface.menu)))
        report.coins_before_contest,report.contest_goal_coins=pet.coins,0
        for _,goal in ipairs(G.Goals.progress(family,os.date("%Y-%m-%d",now()))) do
            if goal.id=="contest" and not goal.entry.paid and goal.got+1==goal.n then report.contest_goal_coins=goal.coins end
        end
    end
    if scene.phase=="playing" then
        if scene.elapsed==120 then shot("07b_buns_eating") end
        if scene.elapsed%8==0 then input.a=true end -- 好手：每秒 7.5 下 + 加速（2026-10-25 起每秒 3 下会输）
    end
    if scene.result and not report.res_f then report.res_f = tf end
    if report.res_f and tf == report.res_f + Buns.TIME_UP+Buns.RESULT_WAIT+150 then shot("08_buns_win") end
    if report.res_f and tf == report.res_f + Buns.TIME_UP+Buns.RESULT_WAIT+Buns.PODIUM_WAIT+10 then
        assert(scene.result.won and scene.result.coins==require("economy").contest(scene.result.score,true))
        report.contest_coins = scene.result.coins
        input.a = true
    end
    if report.res_f and tf == report.res_f + Buns.TIME_UP+Buns.RESULT_WAIT+Buns.PODIUM_WAIT+30 then
        assert(scene.draw == Outing.draw and scene.place and scene.place.name == "place.ramen", "Contest returns to the ramen shop")
        assert(pet.char == 3 and pet.stats.meals == 1 and pet.stats.buns_games == 1
            and pet.stats.buns_wins == 1 and not pet.sleeping, "Life regression")
        assert(pet.coins == report.coins_before_contest + report.contest_coins + report.contest_goal_coins, "Contest and daily rewards each pay once")
        for i = 1, 2 do
            assert(family.pets[i].stats.meals == 0 and family.pets[i].stats.buns_games == 0, "Other members unchanged")
        end
        snapshot("after_buns"); shot("09_ramen_after_game"); save()
        scene = Home.new(); scene.sel = Home.index("status"); input.a = true
    end
    if report.res_f and tf == report.res_f + Buns.TIME_UP+Buns.RESULT_WAIT+Buns.PODIUM_WAIT+45 then shot("10_status"); finish(0) end
    if tf > 5500 then
        log(string.format("TIMEOUT phase=%s round=%s elapsed=%s paused=%s menu=%s result_at=%s",
            tostring(scene.phase),tostring(scene.round),tostring(scene.elapsed),tostring(scene.paused),
            tostring(interface.menu),tostring(report.res_f)))
        finish(1)
    end
end

-- CHII_TEST=voice（2026-11-09）：原声素材/台词池专项——manifest、三语字幕、洗牌袋不重复（tests/voice.lua）
function G.setup_voice()
    local V = require("tests.voice")
    local ok, err = pcall(function() V.audit(log); V.audit_variety(log) end)
    if not ok then log("FAIL voice: " .. tostring(err)) end
    finish(ok and 0 or 1)
end

function G.setup_balance()
    require('tests.rpg_balance').run({G=G,shots=SHOTS,log=log})
    finish(0)
end

-- CHII_TEST=outing：外出 → 告示板除草（自动玩）→ 拉面店 → 小八的洞窟
-- 每步：{ 等几帧, 动作 }；动作是按键名、函数，或 "weeds"（自动玩到除草结束）
local SEQ_OUTING = {
    { 20, function() assert(pet.char == 1 and #family.pets == 3) end },
    { 20, function()
        pet.coins = 30
        for _, goal in ipairs(G.Goals.today(family, os.date("%Y-%m-%d", now())).list) do goal.paid = true end
        snapshot("start")
    end },
    { 5, "right" }, { 5, "right" }, { 5, "right" }, { 5, "a" },   -- 外出（第 4 个按钮）
    { 20, function() shot("o1_map") end },
    { 5, "a" },                                          -- 劳动告示板
    { 20, function() shot("o2_board") end },
    { 5, "a" },                                          -- 除草打工
    { 1, "weeds" },
    { 1, function() shot("o4_weeds_done"); log("weeds pulled=" .. scene.pulled) end },
    { 40, "a" },                                         -- 回家
    { 20, function() snapshot("after_weeds"); shot("o5_home_after_weeds") end },
    { 5, "a" },                                          -- 外出（光标还在外出）
    { 10, "down" }, { 5, "a" },                          -- 拉面店
    { 20, function() shot("o6_ramen") end },
    { 5, "a" },                                          -- 吃拉面
    { 10, function()
        assert(G.anims[pet.char].action == "ramen", "Ramen shop uses ramen clip")
        snapshot("after_ramen"); shot("o7_ramen_eat")
    end },
    { 5, "b" },                                          -- 回地图：小八的洞窟已改成三个家之一，不在外出列表里
    { 10, function()
        for _, p in ipairs(PLACES) do assert(p.name ~= "place.cave" and p.bg ~= "bg_cave", "Cave is a home, not an outing place") end
        assert(pet.stats.meals == 1 and pet.stats.weeds > 0, "Outing regression")
        assert(pet.coins == 20 + Pet.weeds_coins(pet.stats.weeds), "Shared weeds pay and ramen cost")
        for i = 2, 3 do   -- 11-19 外出拉面大家一起吃（一份钱）：醒着吃得下的另两只也各吃一碗；除草/拜访仍只算做事的那只
            local q = family.pets[i]
            assert(q.stats.meals <= 1 and not q.stats.weeds and not q.stats.visits)
            assert(q.stats.meals == 1 or q.sleeping or q.hunger >= 95, "Awake hungry friends join the ramen")
        end
        snapshot("after_visit"); shot("o8_map_no_cave")
    end },
    -- 11-03 拜访地点：喫茶店 / 白米涌出处 / 澡堂（背景图在才在地图上）
    { 5, function()
        local found = {}
        for _, p in ipairs(PLACES) do if p.needs_bg then found[p.id] = p end end
        for _, id in ipairs({ "cafe", "rice", "sento" }) do
            local p = found[id]
            if p then
                scene = Outing.new(); scene.place = p; scene.osel = 1
                ensure_roam():set_area(id)
                local coins, happy = pet.coins, pet.happy
                pet.coins = 50; pet.hunger = 40; pet.sleeping = false
                p.opts[1][2](OUTING_CTX)
                assert(pet.coins < 50 or id == "rice", "Visit place charges: " .. id)
                love.draw(); shot("o_visit_" .. id)
                if id == "rice" then assert(not Outings.daily(OUTING_CTX, "rice"), "Rice is once a day") end
                G.meal_t = {}
            end
        end
        scene = Outing.new()   -- 回地图，后面的步骤从地图接着走
        log("visit places: " .. (found.cafe and "cafe " or "") .. (found.rice and "rice " or "") .. (found.sento and "sento" or ""))
    end },
    -- 户外小活动（2026-10-25）：白天 14:00 → 休息点野餐（每天一次）→ 原っぱ捡橡果、赏花 → 看星星白天不行、21:00 可以
    { 5, function()
        local t = os.date("*t", now())
        local target = os.time({ year = t.year, month = t.month, day = t.day + 1, hour = 14, min = 0 })
        G.time_offset = G.time_offset + target - now()
        Family.advance(family, now())
        for _, p in ipairs(family.pets) do p.happy, p.hunger, p.energy, p.sleeping = 40, 50, 80, false end
        report.out_before = {}
        -- 已在地图（洞窟不再是外出地点）：光标放到休息点上两格，下面按两次 ↓ 正好到休息点
        assert(scene.draw == Outing.draw and not scene.place, "On the map")
        scene.sel = select(2, Outings.find("rest")) - 2
    end },
    { 5, "down" }, { 5, "down" }, { 5, "a" },            -- 野外休息点
    { 10, function() assert(scene.place.name == "place.rest"); shot("o9_rest_options") end },
    { 5, "down" }, { 5, "down" }, { 5, "a" },            -- 野餐
    { 3, function() assert(scene.id == "outdoor" and scene.goal == 3, "Picnic with all three") end },
    { 1, "activity" },
    { 1, function()
        shot("o10_picnic_done")
        for _, p in ipairs(family.pets) do assert(math.abs(p.happy-62)<0.5 and math.abs(p.hunger-62)<0.5 and p.stats.outdoor == 1, "Picnic feeds and cheers all three") end
    end },
    { 45, "a" },
    { 10, function() assert(scene.place.name == "place.rest" and scene.osel == 3, "Back at the resting spot") end },
    { 5, "a" },                                          -- 今天再野餐：不行
    { 5, function() assert(scene.draw == Outing.draw and msg.key == "outdoor.picnic.today", "Picnic once a day") end },
    { 5, "b" }, { 5, "down" }, { 5, "a" },               -- 原っぱ
    { 10, function() assert(scene.place.name == "place.meadow"); shot("o11_meadow") end },
    { 5, "a" },                                          -- 捡橡果
    { 3, function() assert(scene.id == "outdoor" and scene.def.id == "acorns") end },
    { 40, "a" }, { 45, "a" }, { 20, function() shot("o12_acorns_mid") end },
    { 1, "activity" },
    { 1, function()
        shot("o13_acorns_done")
        assert(Visits.state(family).items.acorn == 6, "Six acorns at home")
        for _, p in ipairs(family.pets) do assert(math.abs(p.happy-84)<0.5 and p.energy < 73, "Acorns: mood up, a little tired") end
    end },
    { 45, "b" },
    { 10, "down" }, { 5, "a" },                          -- 赏花
    { 40, "a" }, { 45, "a" }, { 45, "a" }, { 20, function() shot("o14_flowers_mid") end },
    { 1, "activity" },
    { 1, function()
        shot("o15_flowers_done")
        for _, p in ipairs(family.pets) do assert(math.abs(p.happy-100)<0.5, "Flowers cheer everyone") end
    end },
    { 45, "a" },
    { 10, "down" }, { 5, "a" },                          -- 看星星（白天）
    { 5, function()
        assert(scene.draw == Outing.draw and msg.key == "outdoor.night_only", "Stars only at night")
        G.time_offset = G.time_offset + 7 * 3600; Family.advance(family, now())
        for _, p in ipairs(family.pets) do p.energy = 80 end
        report.happy_night = family.pets[1].happy
    end },
    { 5, "a" },
    { 3, function() assert(scene.id == "outdoor" and scene.def.id == "stars") end },
    { 40, "a" }, { 15, function() shot("o16_stars_wish") end },
    { 1, "activity" },
    { 1, function()
        shot("o17_stars_done")
        assert(math.abs(family.pets[1].happy - math.min(100, report.happy_night + 22)) < 0.5, "Stargazing mood")
    end },
    { 45, "b" },
    { 5, function()
        assert(scene.place.name == "place.meadow")
        log("outdoor: picnic once a day, acorns x6 item, flowers, stars night-only; rewards for the awake trio=OK")
        -- 心情一天下来要平衡（真规则跑一周）：每 3 小时看一眼（饿了喂包子、脏了洗澡），22 点睡、7 点起。
        -- 每天出门 2 次（各做一件户外活动）→ 睡前开心稳定在 15–80（06:00 自动起床后多醒一小时）；不出门 → 见底；出门 3 次 ≤ 100 且明显更高。
        local function week(outings)
            local t=os.time({year=2026,month=3,day=15,hour=7}); local f=Family.new(t); local q=f.pets[1]; local beds={}
            local acts = { "acorns", "flowers", "acorns" }
            for day = 1, 7 do
                local clock = 7
                for _, hour in ipairs({ 7, 10, 13, 16, 19, 21 }) do
                    t = t + (hour - clock) * 3600; clock = hour; Family.advance(f, t)
                    while q.hunger < 70 do Pet.feed(q, FOODS[1]) end
                    if q.clean < 50 then Pet.bath(q) end
                    for k, at in ipairs(outings) do
                        if at == hour then Outdoor.walk(f, t); Outdoor.reward(Outdoor.find(acts[k]), f, t); q.energy = 80 end
                    end
                end
                t = t + 3600; Family.advance(f, t); beds[day] = q.happy
                t = t + 9 * 3600; Family.advance(f, t)
            end
            return beds
        end
        local two, none, three = week({ 13, 19 }), week({}), week({ 10, 16, 19 })
        log("new dawn mood: "..table.concat(two,","))
        for day = 3, 7 do assert(two[day] >= 15 and two[day] <= 80, "Two outings a day keep mood balanced: day " .. day .. " " .. two[day]) end
        assert(none[7] < 10 and three[7] > two[7] + 10, "Mood mainly comes from going out")
        log(string.format("mood week (bedtime): two outings/day %.0f..%.0f, none %.0f, three %.0f", math.min(unpack(two, 3)), math.max(unpack(two, 3)), none[7], three[7]))
        finish(0)
    end },
}
-- CHII_TEST=toubatsu：讨伐（虫、蚁狮各赢一次，大鸟撤退）→ 服装店买衣服 → 回家看穿上
local SEQ_TOUBATSU = {
    { 20, function()
        require('tests.toubatsu').run({G=G,family=family,log=log,
            start=start_toubatsu,scene=function() return scene end,
            place=function(id,osel) G.back_place(id); scene.osel=osel; return scene end,
            set=function(s) msg,msg_t=nil,0; scene=s end,
            reload=function() save();return load_save() end,
            now=now,clock=function(t) G.time_offset=t-(G.test_now or os.time()) end,
            capture=function(s,name)
                love.graphics.push('all'); love.graphics.setCanvas(canvas)
                love.graphics.clear(.98,.94,.84); s:draw(); love.graphics.pop(); shot(name)
            end})
        finish(0)
    end },
}

-- CHII_TEST=trio：真实菜单按键覆盖成员切换、各自照顾、家庭钱包与重载。
local SEQ_TRIO = {}
local trio_before, trio_price = {}, {}   -- trio_price[角色] = 这只在服装店花掉的钱（各自钱包）
local function trio_add(wait, action) SEQ_TRIO[#SEQ_TRIO+1] = { wait, action } end
trio_add(10, function()
    assert(scene.draw == Home.draw and #family.pets == 3 and pet.char == 1, "Language leads directly home")
    for original = 1, 3 do
        local old = Pet.new(original, now()-3600)
        old.coins, old.lang, old.hunger, old.sleeping = 88, L.current, 23, true   -- 旧档：全家共用 88 币
        old.owned, old.wear, old.wear_day = { pajama = true }, "pajama", "20261020"
        old.stats.meals, old.stats.buns_games = 9, 4
        assert(love.filesystem.write(SAVE, "return " .. Persistence.encode(old)))
        local f = assert(load_save())
        assert(f.version == 3 and f.current == original and f.coins == nil and f.lang == L.current)
        for i, p in ipairs(f.pets) do
            -- 共用金币平分（88 = 29×3 + 1，零头给吉伊）；已买的睡衣三只都有
            assert(p.char == i and p.coins == (i == 1 and 30 or 29) and p.owned.pajama)
            if i == original then
                assert(p.hunger == 23 and p.sleeping and p.born == old.born and p.last == old.last)
                assert(p.wear == "pajama" and p.wear_day == "20261020" and p.stats.meals == 9)
            else assert(p.hunger == 80 and not p.sleeping and p.wear == nil and p.stats.meals == 0) end
        end
    end
    family = Family.new(now()); pet = family.pets[1]; for _, p in ipairs(family.pets) do p.coins = 200 end   -- 三只各 200
    G.Goals.today = function() return { day = '*trio', list = {} } end; G.Affinity.gain = function() return 0 end   -- 11-06：本测试只验各自钱包记账，关掉每日小目标金币（洗澡目标 +6）和亲密度回礼（三只平分），两者各有单元测试
    for i, p in ipairs(family.pets) do p.hunger, p.clean, p.happy, p.energy = 20+i, 30+i, 40+i, 50+i end
    scene = Home.new(); msg_t = 0; save()
    log("legacy migration: original=1/2/3 state/sleep/outfits/stats/coins/language=OK")
end)
trio_add(10, function() shot("r01_trio_home") end)
trio_add(3, "l1")
trio_add(3, function() assert(pet.char == 3, "L1 wraps backwards") end)
trio_add(3, "r1")
trio_add(3, function() assert(pet.char == 1, "R1 wraps forwards") end)
trio_add(3, "up")
trio_add(3, function() assert(pet.char == 3, "Up switches member") end)
trio_add(3, "down")
for char = 1, 3 do
    local cidx = char
    trio_add(5, function()
        assert(pet.char == cidx)
        -- 家里只吃已取得的食物；每只先从拉面店领一份包子，再走真实喂食菜单。
        local pantry = require('pantry')
        assert(pantry.count(family, 'bun') == 0, "Previous member consumed their bun")
        assert(pantry.buy(family, pet, 'ramen', 'bun'), "Collect bun before feeding")
        for i, p in ipairs(family.pets) do
            trio_before[i] = { hunger = p.hunger, clean = p.clean, meals = p.stats.meals, sleeping = p.sleeping }
        end
        scene.sel = 1
    end)
    trio_add(3, "a"); trio_add(3, "a")
    trio_add(12, function()
        assert(pet.stats.meals == 1 and pet.hunger > trio_before[cidx].hunger+29)
        assert(require('pantry').count(family, 'bun') == 0, "Feeding consumes one stored bun")
        assert(G.anims[cidx].action == Foods.action(G.chars[cidx], Foods.bun, wear_img(cidx)), "Bun meal clip")   -- 乌萨奇用捧手吃
        for i, p in ipairs(family.pets) do
            if i ~= cidx then
                assert(math.abs(p.hunger-trio_before[i].hunger)<0.1 and p.stats.meals == trio_before[i].meals)
            end
        end
        shot("r" .. cidx .. "_feed"); scene.sel = Home.index("bath")
    end)
    trio_add(3, "a")
    trio_add(5, function()
        assert(pet.clean > 99.9)
        for i, p in ipairs(family.pets) do if i ~= cidx then assert(math.abs(p.clean-trio_before[i].clean)<0.1) end end
    end)
    if char < 3 then trio_add(3, "down") end
end
-- 睡觉按钮一次管三只（2026-10-25 作者）：从吉伊按下，三只一起睡；按钮变「起床」
trio_add(3, function()
    assert(pet.char == 3 and Home.label("sleep") == "menu.sleep"); scene.sel = Home.index("sleep")
end)
trio_add(3, "a")
trio_add(12, function()
    for i, p in ipairs(family.pets) do assert(p.sleeping and G.anims[i].action == "sleep", "All three sleep") end
    assert(Home.label("sleep") == "menu.wake" and Home.highlight(scene) == Home.index("sleep"))
    shot("r04_all_sleep")
end)
trio_add(5, function()
    local trial = Family.migrate(family, now())
    trial.pets[2].sleeping = false
    local e1, e2 = trial.pets[1].energy, trial.pets[2].energy
    Family.advance(trial, now()+3600)
    assert(trial.pets[1].energy > e1 and trial.pets[2].energy < e2, "Independent offline sleep")
    assert(trial.pets[1].hunger < family.pets[1].hunger, "Offline status advance")
    log("switch up/down/L1/R1 and independent feed/bath/sleep/offline=OK")
end)
-- 一次叫醒三只，再逐只去商店买衣服；金币只从买衣服那只自己的钱包扣，另外两只的钱不动。
trio_add(3, function() scene.sel = Home.index("sleep") end)
trio_add(3, "a")
trio_add(5, function()
    for _, p in ipairs(family.pets) do assert(not p.sleeping, "Wake gets everyone up") end
    assert(Home.label("sleep") == "menu.sleep")
    -- 旧档里只有一只在睡：按钮写「睡觉」，按下去三只都睡；再按三只都起
    family.pets[2].sleeping = true
    assert(not Family.all_asleep(family) and Home.label("sleep") == "menu.sleep")
    assert(Family.toggle_sleep(family,now()) == true and Family.all_asleep(family))
    assert(Family.toggle_sleep(family,now()) == false)
    for _, p in ipairs(family.pets) do assert(not p.sleeping) end
end)
trio_add(3, "down")
for char = 1, 3 do
    local cidx = char
    trio_add(3, function() assert(pet.char == cidx and not pet.sleeping); scene.sel = Home.index("outing") end)
    trio_add(3, "a")
    trio_add(3, function() assert(scene.draw == Outing.draw); scene.sel = 3 end)
    trio_add(3, "a")
    trio_add(5, function()
        assert(scene.place == SHOP_PLACE)
        for _, o in ipairs(Outfits.for_char(cidx, G.chars[cidx].outfit)) do
            assert(o.id ~= "apron" or cidx == 1, "Canonical stock")
        end
        local stock = Outfits.for_char(cidx, G.chars[cidx].outfit)
        assert(#stock > 0, "Real outfit fixture required")
        trio_price[cidx] = stock[1].price
    end)
    trio_add(3, "a")
    trio_add(10, function()
        local id = Outfits.for_char(cidx, G.chars[cidx].outfit)[1].id
        assert(pet.owned[id] and pet.wear == id and pet.coins == 200-trio_price[cidx])
        for i = cidx+1, 3 do assert(next(family.pets[i].owned) == nil and family.pets[i].coins == 200, "Only buyer owns outfit and pays") end
        shot("r" .. cidx .. "_shop")
    end)
    trio_add(3, "b"); trio_add(3, "b")
    if char < 3 then trio_add(3, "down") end
end
trio_add(10, function() shot("r05_three_outfits"); scene.sel = Home.index("status") end)
trio_add(3, "a")
trio_add(5, "right")
trio_add(5, function() assert(load_save().lang == L.current); shot("r06_language_status") end)
trio_add(3, "left"); trio_add(3, "b")
-- 完整三人比赛 + 对手组合袋跨重载继续（同一袋不会抽到重复组合）。
local trio_pairs={}
local function record_opponents()
    assert(scene.player==3 and #scene.racers==3 and scene.racers[2].char==3)
    local a,b=unpack(scene.opponents)
    assert(a~=3 and b~=3 and a~=b and a<=5 and b<=5)
    local key=math.min(a,b)..":"..math.max(a,b)
    assert(not trio_pairs[key],"Opponent pair rotates")
    trio_pairs[key]=true
end
-- 比赛入口：拉面店「郎」的第 2 个选项（真实选项函数）
local function trio_ramen_contest()
    scene = Outing.new(); scene.sel = 2; scene.place = PLACES[2]; scene.osel = 2
    assert(scene.place.name == "place.ramen" and scene.place.opts[2][1] == "option.contest")
    input.a = true
end
trio_add(3, trio_ramen_contest)
trio_add(5, record_opponents)
trio_add(0, "contest")
trio_add(10, function()
    assert(pet.stats.buns_games == 1 and pet.stats.buns_wins == 1)
    assert(family.pets[1].stats.buns_games == 0 and family.pets[2].stats.buns_games == 0)
    assert(pet.coins == 200-trio_price[3]+report.trio_contest, "Contest pays the contestant's own wallet once")
    for i = 1, 2 do assert(family.pets[i].coins == 200-trio_price[i], "Other wallets untouched by the contest") end
    assert(scene.draw == Outing.draw and scene.place.name == "place.ramen", "Contest returns to the ramen shop")
    trio_ramen_contest()
end)
trio_add(5, function()
    record_opponents()
    scene = Home.new(); save()
    family = load_save(); pet = family.pets[family.current]
    assert(pet.stats.buns_starts == 1 and #pet.stats.buns_normal_bag == 4, "Opponent rotation saved without counting unplayed entries")
    trio_ramen_contest()
end)
trio_add(5, function()
    record_opponents()
    scene = Home.new(); save()
    local loaded = load_save()
    assert(loaded.current == 3 and loaded.lang == L.current)
    for i, p in ipairs(loaded.pets) do assert(p.coins == family.pets[i].coins, "Wallets persist per pet") end
    for i, p in ipairs(loaded.pets) do
        assert(p.stats.meals == 1 and p.owned.pajama and p.wear == "pajama" and not p.sleeping)
        assert(p.owned ~= loaded.pets[i%3+1].owned and p.stats ~= loaded.pets[i%3+1].stats)
    end
    log("wallet/current-only canonical shop/three-seat contest/pair rotation/save-reload=OK")
    -- 三个家：强制进小八的洞窟，切换角色、读档后仍是同一个家
    G.home_force = "hachiware"; scene = Home.new()
end)
trio_add(10, function()
    assert(G.house.id == "hachiware" and G.img.bg_home == G.img.bg_cave, "Cave home")
    shot("r08_home_cave"); input.up = true
end)
trio_add(5, function()
    assert(pet.char == 2 and G.house.id == "hachiware")
    family = load_save(); pet = family.pets[family.current]; scene = Home.new()
    assert(G.house.id == "hachiware", "Home survives reload")
    G.home_force = G.img.bg_home_usagi and "usagi" or "chiikawa"; scene = Home.new()
end)
trio_add(10, function() shot("r09_home_" .. G.house.id); G.home_force = nil; scene = Home.new() end)
trio_add(10, function()
    local h = G.house
    family = load_save(); pet = family.pets[family.current]; scene = Home.new()
    assert(G.house == h, "Daily home is deterministic across reload")
    shot("r10_home_today_" .. h.id); finish(0)
end)

local seq_i, seq_wait = 1, nil
local function test_outing()
    tf = tf + 1
    if tf > 8500 then log("TIMEOUT"); finish(1); return end
    local st = (TEST == "trio" and SEQ_TRIO or TEST == "toubatsu" and SEQ_TOUBATSU or SEQ_OUTING)[seq_i]
    if not st then return end
    if st[2]=="contest" then
        if scene.phase=="select" or (scene.phase=="playing" and scene.elapsed%8==0) then input.a=true end
        if scene.phase=="podium" and scene.phase_f>=Buns.PODIUM_WAIT then
            assert(scene.result.won and scene.result.coins==require("economy").contest(scene.result.score,true))
            report.trio_contest=scene.result.coins
            shot("r07_contest"); input.a=true; seq_i,seq_wait=seq_i+1,nil
        end
        return
    end
    if st[2] == "fight_win" or st[2] == "fight_lose" then
        if scene.result then seq_i, seq_wait = seq_i + 1, nil; return end
        if scene.atk == 16 and not report.atk_shot then report.atk_shot = true; love.draw(); shot("t2b_attack") end -- 先按当前出手帧重画再截
        if os.getenv("CHII_GIF") and scene.f >= 40 and scene.f % 2 == 0 then shot(string.format("gif_%04d", tf)) end
        if scene.f > 45 and not scene.atk then input.a = true end
        return
    end
    if st[2] == "activity" then
        if scene.id ~= "outdoor" then error("activity step outside an activity") end
        if scene.complete then seq_i, seq_wait = seq_i + 1, nil; return end
        if tf % 30 == 0 then input.a = true end
        return
    end
    if st[2] == "weeds" then
        if scene.done then seq_i, seq_wait = seq_i + 1, nil; return end
        if scene.f == 90 then shot("o3_weeds") end      -- 前 100 帧不拔，先拍到草冒出来的样子
        if scene.f > 100 and tf % 3 == 0 and scene.weeds then
            -- 找一丛草，光标不在就往那边走，在就拔
            local target
            for i = 1, 6 do if scene.weeds[i] then target = i; break end end
            if target then
                local c = scene.cur
                if c == target then input.a = true
                elseif math.floor((c - 1) / 3) ~= math.floor((target - 1) / 3) then
                    input[c < target and "down" or "up"] = true
                else input[c < target and "right" or "left"] = true end
            end
        end
        return
    end
    seq_wait = (seq_wait or st[1]) - 1
    if seq_wait > 0 then return end
    if type(st[2]) == "function" then st[2]() else input[st[2]] = true end
    seq_i, seq_wait = seq_i + 1, nil
end

-- 语言专项：真实按键切换、存读档、旧档默认值，以及三位角色的服装长名称。
local i18n_steps, i18n_step = nil, 0
local function test_i18n()
    tf = tf + 1
    if not i18n_steps then
        local original = L.current
        i18n_steps = {
            function() assert(scene.draw == Home.draw); shot("q01_trio") end,
            function() assert(#family.pets == 3) end,
            function() assert(family.lang == original); scene.sel = Home.index("status"); input.a = true end,
            function() input.right = true end,
            function()
                assert(scene.sub == "status" and L.current ~= original)
                assert(load_save().lang == L.current, "Status language was not saved")
                shot("q02_status_switched")
            end,
            function() input.left = true end,
            function()
                assert(L.current == original and load_save().lang == original)
                set_language("invalid")
                family = load_save(); pet = family.pets[family.current]; set_language(family.lang)
                assert(L.current == original, "Saved language did not reload")
                local legacy = load_save(); legacy.lang = nil
                love.filesystem.write(SAVE, "return " .. Persistence.encode(legacy))
                family = load_save(); pet = family.pets[family.current]; set_language(family.lang)
                assert(L.current == "zh", "Old save must default to Chinese")
                set_language(original); save()
                log("status language switch/save/reload/legacy=OK")
            end,
        }
        for char = 1, 3 do
            local cidx = char
            i18n_steps[#i18n_steps + 1] = function()
                family = Family.new(now()); family.current = cidx; pet = family.pets[cidx]; pet.coins = 999; pet.owned = {}
                for _, o in ipairs(Outfits) do
                    pet.owned[o.id] = true
                    -- 只在文字专项里用原角色图充当商品图夹具；不添加或改动素材。
                    G.chars[cidx].outfit[o.id] = G.chars[cidx].outfit[o.id] or G.chars[cidx].img
                end
                pet.wear, pet.wear_day = "raincoat", os.date("%Y%m%d", now())
                msg, msg_t = nil, 0
                scene = Home.new(); scene.sub = "status"
            end
            i18n_steps[#i18n_steps + 1] = function() shot("q" .. cidx .. "_status_raincoat"); scene.sub = nil end
            i18n_steps[#i18n_steps + 1] = function()
                shot("q" .. cidx .. "_happy")
                pet.hunger = 10
            end
            i18n_steps[#i18n_steps + 1] = function()
                shot("q" .. cidx .. "_hungry")
                pet.hunger = 80; pet.clean = 10
            end
            i18n_steps[#i18n_steps + 1] = function()
                shot("q" .. cidx .. "_dirty")
                pet.clean = 80; pet.energy = 10
            end
            i18n_steps[#i18n_steps + 1] = function()
                shot("q" .. cidx .. "_tired")
                pet.energy = 80; pet.happy = 10
            end
            i18n_steps[#i18n_steps + 1] = function()
                shot("q" .. cidx .. "_bored")
                build_shop(); scene = Outing.new(); scene.place = SHOP_PLACE
            end
            i18n_steps[#i18n_steps + 1] = function() shot("q" .. cidx .. "_shop_top"); scene.osel = #SHOP_PLACE.opts end
            i18n_steps[#i18n_steps + 1] = function() shot("q" .. cidx .. "_shop_bottom") end
        end
        i18n_steps[#i18n_steps + 1] = function()
            log("character moods/outfit variants=OK (text fixtures use base sprites when outfit images are absent)")
            finish(0)
        end
    end
    if tf % 10 ~= 0 then return end
    i18n_step = i18n_step + 1
    i18n_steps[i18n_step]()
end

local roam_test, roam_capture, smooth_test, festival_test, contest_test, daily_test, ui_test
local function test_roam()
    if not roam_test then
        roam_test = require("tests.roam").new({
            G=G, family=family, shots=SHOTS, shot=shot, log=log, finish=finish,
            enter=function(key)
                msg, msg_t = nil, 0
                for _, p in ipairs(family.pets) do p.sleeping=false; p.energy=80; p.hunger=80 end
                -- home_<id>：强制那个家漫游（三个家都要跑）；其他阶段用当天的家
                G.home_force = key:match("^home_(%a+)$")
                if G.home_force then scene=Home.new(); return end
                local meal_char = tonumber(key:match("^meal(%d)$"))
                local ramen_place,ramen_char=key:match("^ramen_(%a+)(%d)$")
                if ramen_char then
                    family.current=tonumber(ramen_char); pet=family.pets[family.current]
                    pet.hunger=40; pet.coins=30
                    G.reaction_counts[pet.char]={}
                    if ramen_place == "home" then
                        scene=Home.new()
                        family.pantry={}; assert(require('pantry').buy(family,pet,'ramen','ramen'))
                        -- 家中只显示刚买到的拉面，第一格直接吃。
                        Home.update(scene,{a=true}); Home.update(scene,{a=true})
                    else
                        scene=Outing.new(); scene.place=PLACES[2]
                        Outing.update(scene,{a=true})
                    end
                    assert(G.anims[pet.char].action == "ramen" and G.ramen_t[pet.char]
                        and G.meal_t[pet.char] == Anim.duration(G.chars[pet.char],"ramen"))
                elseif meal_char then
                    family.current = (meal_char-2)%3+1; pet=family.pets[family.current]
                    scene=Home.new(); G.reaction_counts[meal_char]={}
                    Home.update(scene,{down=true})
                    assert(pet.char==meal_char and G.reaction_counts[meal_char].call==1, "Name switch answers once")
                    pet.hunger=40
                    assert(require('pantry').buy(family,pet,'ramen','bun'))
                    Home.update(scene,{a=true}); Home.update(scene,{a=true})
                    assert(G.meal_t[meal_char]==Anim.duration(G.chars[meal_char],Foods.action(G.chars[meal_char],Foods.bun,wear_img(meal_char)))
                        and not G.reaction_counts[meal_char].meal, "Meal reaction waits until finished")
                elseif key=="home" or key=="food" or key=="status" or key=="sleep" or key=="poor" then
                    scene=Home.new()
                    if key=="food" then scene.sub="food"; scene.fsel=1
                    elseif key=="status" then scene.sub="status"
                    elseif key=="sleep" then family.pets[2].sleeping=true
                    elseif key=="poor" then family.pets[3].energy=5; family.pets[3].hunger=5 end
                elseif key=="buns" then scene=Buns.new(G,1,{2,3},function() end)
                elseif key=="weeds" then scene=Weeds.new(G,1,function() end,G.weeds_rng)
                elseif key=="hunt" then scene=Toubatsu.new(G,1,Toubatsu.TARGETS[1],function() end)
                else
                    scene=Outing.new()
                    if key=="toubatsu" then scene.place=TOUBATSU_PLACE
                    elseif key~="map" then
                        for _, p in ipairs(PLACES) do if p.name=="place."..key then scene.place=p end end
                    end
                    if key=="shop" then build_shop() end
                end
                update_roam()
            end,
        })
    end
    roam_test()
end

-- LuaJIT 单个函数最多 60 个上值：标题/暂停界面和音频专项的初始化独立成函数，love.load 只调用。
local function setup_interface()
    interface = Interface.new({G=G, family=function() return family end, save=save,
        language=function(code)
            set_language(code)
            if scene.draw==Language.draw then scene.idx=L.index() end
        end,
        clear_held=function() if G.clear_held then G.clear_held() end end,
        -- 首次提示的位置：避开当前场景的面板和角色（y, 最大宽, 中心x）
        tip_place=function()
            if scene.draw==Outing.draw and not scene.place then return 76, 370, 515 end   -- 地点列表右侧
            if scene.kind or scene.id=="outdoor" or scene.id=="cooking" then return 436, 660, 360, 1 end   -- 小游戏/户外活动/煮饭：顶部是标题面板，提示盖在底部操作条上（内容就是操作说明）
        end,
        tip_text=function() if (scene.kind or scene.id=="outdoor") and scene.controls_key then return L(scene:controls_key()) end end,
        hold=function(value) if scene.options then scene.options.hold_to_eat=value end end,
        title=function() msg,msg_t=nil,0; if scene.net then scene.net:close() elseif scene.id=="mp" and scene.S then scene.S:close() end; scene=interface:title() end,
        enter=function()
            if family then
                -- 离开超过 1 小时：先停在「离开期间」汇总卡片上，按 A 才进家（tests/home2.lua away）
                local before=Away.snapshot(family)
                local elapsed=Family.advance(family,now()); save()
                local home=Home.new()
                if elapsed>Away.MIN_AWAY then scene=Away.new(G,family,before,elapsed,function() scene=home end)
                else scene=home end
            else scene=Language.new() end
        end})
    Settings.apply(family or interface.temporary)
    scene=interface:title()
    if TEST=="ui" then
        love.window.setMode(640,480,{vsync=0, resizable=false})
        ui_test=require("tests.ui").new({G=G, ui=interface, shot=shot, log=log, finish=finish,
            scene=function() return scene end, family=function() return family end,
            press=function(key) input[key]=true end,
            reload=load_save, save=save,
            home=function() msg,msg_t=nil,0; scene=Home.new() end,
            place=function(i) scene=Outing.new(); scene.sel=i end,
            place_count=function() return #PLACES end,
            menu=function(i) scene.sel=i end,
            menu=function(i) scene.sel=type(i)=="string" and Home.index(i) or i end,
            option=function(i) scene.osel=i end,
            hunt=function() scene=Outing.new(); scene.place=TOUBATSU_PLACE; scene.osel=1 end,
            mini=start_mini})
    end
end
local function setup_audio_test()
    family=Family.new(now()); pet=family.pets[1]; scene=Home.new()
    daily_test=require("tests.audio").new({G=G,family=family,log=log,finish=finish,
        home=function() scene=Home.new() end, outing=function() scene=Outing.new() end,
        contest=start_buns, toubatsu=function() start_toubatsu(Toubatsu.TARGETS[1]) end,
        mini=function() start_mini("grass") end,
        reload=function() save(); return load_save() end})
end

-- ---------------- LÖVE 回调 ----------------
-- CHII_TEST=home2（g2 在家吃饭/洗澡/睡觉/窗外）；放在 love.load 外面，love.load 的上值已到 Lua 60 个上限
local function setup_home2()
    family=Family.new(now()); pet=family.pets[1]; scene=Home.new()
    G.test_now = G.test_now or os.time({year=2026,month=3,day=15,hour=12})
    daily_test=require("tests.home2").new({G=G,log=log,finish=finish,shot=shot,
        family=function() return family end, scene=function() return scene end,
        input=function(inp) for k,v in pairs(inp) do input[k]=v end end,
        home=function() msg,msg_t=nil,0; scene=Home.new(); pet=family.pets[family.current] end,
        meal=function(food,char) start_meal(food,char) end,
        wear=wear_img,
        -- 离开期间回家专项（tests/home2.lua 的 away）：标题 → 按 A 继续的真实入口、提示槽和转场状态
        title=function() msg,msg_t=nil,0; interface.fade=nil; scene=interface:title() end,
        feedback=function() return msg,msg_t end, ui=interface,
        message=message, set_now=function(t)
            -- 窗外光照夹具只换日期，照顾状态的 last 同步平移；离线补算另由作息专项验证。
            local before=now();G.test_now=t;G.time_offset=0
            for _,p in ipairs(family.pets) do p.last=p.last+t-before end
        end})
end

G.setup_home2 = setup_home2

-- CHII_TEST=life2（家里随机角色互动 / 心情表情 / 乌萨奇心情慢）：同样放在 love.load 外面
local function setup_life2()
    family=Family.new(now()); pet=family.pets[1]; scene=Home.new()
    G.test_now = G.test_now or os.time({year=2026,month=3,day=15,hour=12})
    daily_test=require("tests.life2").new({G=G,log=log,finish=finish,shot=shot,
        family=function() return family end, scene=function() return scene end,
        input=function(inp) for k,v in pairs(inp) do input[k]=v end end,
        home=function() msg,msg_t=nil,0; scene=Home.new(); pet=family.pets[family.current] end,
        wear=wear_img, shots=SHOTS,
        set_now=function(t) G.test_now=t; G.time_offset=0 end})
end
G.setup_life2 = setup_life2

-- 时段测试（g7，CHII_TEST=daytime）用：把游戏时钟拨到某个 unix 时间、直接开除草/讨伐/户外活动、读画面像素。
-- 挂在 G 上：love.load 的 upvalue 已到 Lua 上限 60，再多一个局部函数就编译不过。
function G.daytime_test_ctx()
    return {
        now=now, clock=function(t) G.time_offset=t-(G.test_now or os.time()) end,
        weeds=function() msg,msg_t=nil,0; scene=Weeds.new(G,pet.char,function() end,G.weeds_rng) end,
        toubatsu=function(id)
            msg,msg_t=nil,0
            for _,tg in ipairs(Toubatsu.TARGETS) do
                if tg.id==id then scene=Toubatsu.new(G,pet.char,tg,function() end,{}); return end
            end
            error("Unknown toubatsu target "..id)
        end,
        outdoor=function(id)
            msg,msg_t=nil,0
            scene=Outdoor.new({ G = G, family = family, pet = pet, now = now, wear = wear_img }, id, function() end)
        end,
        -- fix-feastnight：宴会壁纸 / 偶遇 / 草地摊位和烤蘑菇小游戏 的时段测试入口
        feast=function(dark)
            msg,msg_t=nil,0
            local C=Cooking
            scene=C.new(G,family,pet,"shelf",function() end,{wear=wear_img})
            scene.dish=dark and C.DARK or C.DISHES[1]; scene.phase,scene.t="wall",0
            scene.members={1,2,3}; scene.guests={C.GUESTS[1],C.GUESTS[3]}; scene.stars=2
            scene.effect={happy=10,hunger=10}
        end,
        encounter=function(place)
            msg,msg_t=nil,0
            local Enc=require("encounters")
            scene=Enc.new({ G=G, family=family, pet=pet, now=now, wear=wear_img }, Enc.FRIENDS[1].id, place, "test", function() end)
        end,
        canvas=function() return canvas end,
    }
end
function love.load()
    if os.getenv("CHII_PORTMASTER") == "1" then
        local sw, sh = love.graphics.getDimensions()
        print(string.format("Display: %dx%d fullscreen=%s", sw, sh, tostring(love.window.getFullscreen())))
        print("Save directory: " .. love.filesystem.getSaveDirectory())
        for _, joystick in ipairs(love.joystick.getJoysticks()) do
            print("Controller: " .. joystick:getName() .. " GUID=" .. joystick:getGUID())
            if joystick:isGamepad() then print("SDL mapping: " .. joystick:getGamepadMappingString()) end
        end
    end
    if TEST then
        G.reaction_counts = {}
        love.math.setRandomSeed(20261021)
        love.filesystem.setIdentity(os.getenv("CHII_TEST_IDENTITY") or (TEST == "perf" and "chiikawa_pet_perf" or "chiikawa_pet_test"))
        if TEST ~= "reload" and not (TEST=="playbot" and os.getenv("CHII_PLAYBOT_PHASE")=="resume") then Persistence.clear_test() end
        if TEST then
            local clock=os.date('*t');clock.hour,clock.min,clock.sec=12,0,0
            G.test_now=TEST=='playbot' and os.time({year=2026,month=3,day=15,hour=12}) or os.time(clock)
            G.time_offset=0
        end
        G.weeds_rng = love.math.newRandomGenerator(12345)   -- 测试时草冒出来的位置固定
    end
    love.graphics.setDefaultFilter("linear", "linear")
    UI.load()
    if TEST and TEST ~= "perf" then require("tests.i18n").audit(L, UI, log) end
    Sfx.load()
    Voice.load()
    Cast.load(); Mini.load(); require("outdoor").load(); require("cooking").load()   -- require 而非上值：love.load 已接近 LuaJIT 60 个上值上限
    for _, c in ipairs(G.chars) do
        c.img = Textures.image(c.file)
        -- 吃包子动作两帧（准备咬 / 嚼），有图才用
        local base = c.file:gsub("%.png$", "")
        for k = 1, 2 do
            local f = base .. "_eat" .. k .. ".png"
            if love.filesystem.getInfo(f) then c["eat" .. k] = Textures.image(f) end
        end
        -- 讨伐：拿武器准备 / 出手
        for _, k in ipairs({ "ready", "strike" }) do
            local f = base .. "_" .. k .. ".png"
            if love.filesystem.getInfo(f) then c[k] = Textures.image(f) end
        end
        -- 衣服：assets/outfit/<角色>_<id>.png
        c.outfit = {}
        local cname = base:match("([^/]+)$")
        for _, o in ipairs(Outfits) do
            local f = "assets/outfit/" .. cname .. "_" .. o.id .. ".png"
            if love.filesystem.getInfo(f) then
                c.outfit[o.id] = Textures.image(f)
                if o.proc then c.outfit_proc = c.outfit_proc or {}; c.outfit_proc[c.outfit[o.id]] = true end
                if o.no_mirror then c.outfit_no_mirror = c.outfit_no_mirror or {}; c.outfit_no_mirror[c.outfit[o.id]] = true end
            end
        end
        -- 吃肉包比赛用：张嘴咬 / 鼓腮嚼（手里不拿东西）
        for _, k in ipairs({ "bite", "chew" }) do
            local f = base .. "_" .. k .. ".png"
            if love.filesystem.getInfo(f) then c[k] = Textures.image(f) end
        end
    end
    G.anims = {}
    for i, c in ipairs(G.chars) do
        Anim.load(c, c.file:match("([^/]+)%.png$"))
        Anim.load_outfit_sets(c, c.file:match("([^/]+)%.png$"))
        G.anims[i] = Anim.new(c, (i-1)*0.39)
    end
    if TEST and TEST ~= "perf" then require("tests.anim").audit(G, log) end
    if TEST and TEST ~= "perf" then require("tests.outfits").audit(G, log, Outing.shop_jump) end
    G.img.bg_picnic = Textures.image("assets/bg.png")
    require("backdrop").init(G, now)
    G.img.bun = Textures.image("assets/bun.png")
    G.img.bun_small = Textures.image("assets/bun_small.png")
    -- 有图就用，没有就退回野餐背景（场景图陆续画好再放进 assets）
    for _, k in ipairs({ "bg_home", "bg_home_usagi", "home_front_chiikawa", "home_front_hachiware", "home_front_usagi", "bg_board", "bg_weeds", "bg_ramen", "bg_cave", "weed", "ramen",
                         "bigbun0", "bigbun1", "bigbun2", "bg_forest", "bg_sandpit", "bg_shop",
                         "shopkeeper", "mon_bug", "mon_antlion", "mon_bird", "bg_kitchen",
                         "bg_cafe", "bg_rice", "bg_sento" }) do
        if love.filesystem.getInfo("assets/" .. k .. ".png") then
            G.img[k] = Textures.image("assets/" .. k .. ".png")
        end
    end
    -- 11-03 拜访地点：背景还没画好（没审过）的地点不出现在地图上
    for i = #PLACES, 1, -1 do if PLACES[i].needs_bg and not G.img[PLACES[i].bg] then table.remove(PLACES, i) end end
    G.img.bg_kitchen = G.img.bg_kitchen or G.img.bg_forest   -- g4：野外厨房图还没画好时用空草地背景（没有前景桌子）
    -- 吉伊的家原图另存一个键：G.img.bg_home 每天指向当天的家（Homes.apply）
    G.img.bg_home_chiikawa = G.img.bg_home
    G.contest=Textures.lazy_value(function() return Buns.load(G) end)
    canvas = love.graphics.newCanvas(W, H)
    if not TEST then love.mouse.setVisible(false) end
    acc, frame = 0, 0

    family = load_save()
    Bgm.load(family)
    pet = family and family.pets[family.current]
    G.apply_home()
    set_language(TEST and TEST ~= "reload" and TEST_LANG or (family and family.lang))
    setup_interface()
    if TEST == "smooth" then
        love.math.setRandomSeed(20261021)
        family=Family.new(now()); pet=family.pets[family.current]
        for _,p in ipairs(family.pets) do p.hunger=45; p.energy=90 end
        if os.getenv("CHII_WEAR") then   -- 展示录像：三只都穿指定服装（只在测试环境变量下生效）
            for _,p in ipairs(family.pets) do p.owned[os.getenv("CHII_WEAR")]=true; p.wear=os.getenv("CHII_WEAR"); p.manual_wear_day=G.festival.day end
        end
        scene=Home.new()
        smooth_test=require("tests.smooth").new({
            G=G,family=family,shots=SHOTS,shot=shot,log=log,finish=finish,
            press=function(key) input[key]=true end,
        })
    end
    if TEST=="roam" and os.getenv("CHII_ROAM_CAPTURE")=="1" then
        family=Family.new(now()); pet=family.pets[1]
        for _,p in ipairs(family.pets) do p.hunger=80; p.energy=90; p.clean=90 end
        love.math.setRandomSeed(12345)
        G.roam=Roam.new(G,family)
        scene=Home.new()
        if os.getenv("CHII_OUTFITB") then
            family.pets[3].wear=os.getenv("CHII_OUTFITB"); G.roam.wear=wear_img
            G.festival=G.festival or Festival.new()
            roam_capture=require("tests.outfitb_capture").new({G=G,shots=SHOTS,shot=shot,log=log,finish=finish})
        else
        roam_capture=require("tests.roam_capture").new({G=G,shots=SHOTS,shot=shot,log=log,finish=finish})
        end
    end
    if TEST == "festival" then
        require("tests.festival").fixtures(G, log)
        G.festival = Festival.new()
        family=Family.new(now()); pet=family.pets[1]
        for _,p in ipairs(family.pets) do
            p.owned.pajama=true; p.wear="pajama"; p.wear_day=Festival.date():gsub("-", "")
        end
        scene=Home.new()
        festival_test=require("tests.festival").new({
            G=G,family=family,shot=shot,log=log,finish=finish,wear_img=wear_img,shots=SHOTS,
            home=function() scene=Home.new(); msg,msg_t=nil,0 end,
            outing=function() scene=Outing.new() end,
            shop=function(char)
                family.current=char; pet=family.pets[char]; build_shop()
                scene=Outing.new(); scene.place=SHOP_PLACE
                return SHOP_PLACE
            end,
            refresh=apply_daily_wear, tick=update_visuals,
            select=function(i) scene.osel=i end,
            reload=function() save(); family=load_save(); pet=family.pets[family.current]; return family end,
        })
    end
    if TEST=="contest" then
        family=Family.new(now()); pet=family.pets[1]
        pet.hunger,pet.happy=40,40
        scene=Home.new()
        contest_test=require("tests.contest").new({G=G,family=family,shot=shot,log=log,finish=finish,shots=SHOTS,
            scene=function() return scene end, start=start_buns,
            press=function(key) input[key]=true end,
            reload=function() save(); return load_save() end})
    end
    if TEST=="visits" or TEST=="minigames" or TEST=="cooking" or TEST=="encounters" or TEST=="daytime" or TEST=="outfits" or TEST=="readfix" or TEST=="dodge" or TEST=="wallet" or TEST=="greetvideo" or TEST=="logic" or TEST=="pantry" then
        family=Family.new(now()); pet=family.pets[1]; scene=Home.new()
        daily_test=require("tests."..TEST).new({G=G,family=family,shot=shot,log=log,finish=finish,
            scene=function() return scene end,
            press=function(key) input[key]=true end,
            home=function() msg,msg_t=nil,0; scene=Home.new() end,
            status=function() scene.sub="status" end,
            visit=open_visit,
            place=function(key)
                msg,msg_t=nil,0; scene=Outing.new()
                for i,p in ipairs(PLACES) do
                    if p.name=="place."..key then scene.sel=i; Outing.update(scene,{a=true}); return end
                end
                error("Unknown test place "..key)
            end,
            option=function(i) scene.osel=i end, now=now,
            paused=function() return interface.menu~=nil end,
            pick=function(c) family.current=c; pet=family.pets[c] end,
            set_scene=function(s) msg,msg_t=nil,0; scene=s end,
            reload=function() save(); return load_save() end,
            daytime=G.daytime_test_ctx()})
    end
    if TEST == "mp" then G.setup_mp() end   -- 联机专项（tests/mp.lua）：同样经 G 调用
    if TEST == "home2" then G.setup_home2() end   -- 经 G 调用：love.load 的上值已到 Lua 60 个上限
    if TEST == "balance" then G.setup_balance() end
    if TEST == "voice" then G.setup_voice() end
    if TEST == "life2" then G.setup_life2() end
    if TEST == "anim" then finish(0) end
    if TEST == "touch" then require("tests.touch").run({G=G,log=log,finish=finish,input=function() return input end}) end
    if TEST == "audio" then setup_audio_test() end
    if TEST == "sfx" then
        family=Family.new(now()); pet=family.pets[1]; pet.coins=100; scene=Home.new()
        daily_test=require("tests.sfx").new({G=G,family=family,log=log,finish=finish,
            home=function() scene=Home.new(); interface.fade=nil; msg,msg_t=nil,0 end,
            menu=function(i) scene.sel=type(i)=="string" and Home.index(i) or i end, place=function(i) scene.sel=i end,
            contest=start_buns, scene=function() return scene end,
            input=function(inp) for k,v in pairs(inp) do input[k]=v end end,
            tick=update_visuals})
    end
    if TEST=="playbot" then
        playbot=require("tests.playbot").new({G=G,ui=interface,log=log,finish=finish,shot=shot,shots=SHOTS,
            scene=function() return scene end, family=function() return family end,
            save=save, reload=load_save, now=now,
            report=function() local f=assert(io.open(SHOTS.."/result.txt","w")); f:write(table.concat(report,"\n").."\n"); f:close() end,
            clock=function(seconds) G.time_offset=seconds end,
            menu_count=#MENU, menu_index=Home.index, places=PLACES, place_index=function(id) return select(2,Outings.find(id)) end,
        })
    end
    if TEST == "cutscene" then require("tests.cutscene").run(G.cutscene_test_ctx(), log, finish) end
    if TEST == "reload" then
        if pet then
            assert(L.current == TEST_LANG and family.lang == TEST_LANG, "Reload saved language")
            assert(family.version == 3 and #family.pets == 3 and family.current == 3 and pet.coins > 32)
            assert(pet.stats.meals == 1 and pet.stats.buns_wins == 1)
            for i = 1, 2 do
                assert(family.pets[i].stats.meals == 0 and family.pets[i].stats.buns_games == 0)
            end
            log("three members/current/shared wallet/independent stats persisted=OK")
            snapshot("reloaded"); log("language=" .. L.current)
        else log("NO SAVE") end
        finish(pet and 0 or 1)
    end
end

local KEYMAP = { z = "a", x = "b", space = "a", ["return"] = "a", backspace = "b", escape="start", p="start",
                 left = "left", right = "right", up = "up", down = "down", q = "l1", e = "r1", c = "x" }
local held_keys,held_pads={},{}
-- 触屏虚拟键：按键名同手柄，经 PADMAP 变成同样的游戏动作；按住 A 同样算 a_down（比赛「按住 A 连吃」）。
local PADMAP
local touch = Touch.new({
    on_press=function(button)
        local action=PADMAP[button]   -- 屏幕上写的就是 A/B，不做掌机的 A/B 互换
        if action then input[action]=true end
    end,
})
G.touch=touch
function G.clear_held() held_keys,held_pads={},{}; touch:reset() end
-- 当前是否有任何来源按住 A（键盘 / 手柄 / 触屏）
local function a_held()
    for key in pairs(held_keys) do if KEYMAP[key]=="a" then return true end end
    for _,key in pairs(held_pads) do if key=="a" then return true end end
    for button in pairs(touch.down) do if PADMAP[button]=="a" then return true end end
    return false
end
G.a_held=a_held
-- 切到后台（失焦/最小化）时整体静音，回来恢复；只动总音量，不停 Source，
-- 所以 BGM 位置、淡化与原声计时照常，不会回来时从头或叠音。掌机全屏通常不会失焦；
-- 万一系统只发了「失焦」没发「获得焦点」，玩家一按键就恢复声音，不会整局静音。
local audio_away={}
local function apply_background_audio()
    love.audio.setVolume((audio_away.unfocused or audio_away.hidden) and 0 or 1)
end
local function input_restores_audio()
    if audio_away.unfocused or audio_away.hidden then audio_away={}; apply_background_audio() end
end
function love.keypressed(key, scancode, isrepeat)
    input_restores_audio()
    if isrepeat then return end
    held_keys[key]=true
    if KEYMAP[key] then input[KEYMAP[key]] = true end
end
PADMAP = { a = "a", b = "b", start = "start", back="start", dpleft = "left", dpright = "right",
                 dpup = "up", dpdown = "down", leftshoulder = "l1", rightshoulder = "r1", x = "x" }
function love.keyreleased(key) held_keys[key]=nil end
function love.touchpressed(id, x, y)
    input_restores_audio()
    touch:pressed(id, x, y)
    -- 没按在虚拟键上的点击，才交给讨伐画面里的技能/方向按钮
    if touch.touches[id]==nil then G.toubatsu_tap(x, y) end
end
function love.touchmoved(id, x, y) touch:moved(id, x, y) end
function love.touchreleased(id) touch:released(id) end
-- 网页版在电脑浏览器里也能用鼠标点虚拟键（触摸产生的模拟鼠标事件不重复处理）。
function love.mousepressed(x, y, button, istouch)
    if istouch or button~=1 or not touch.enabled then return end
    input_restores_audio(); touch:pressed("mouse", x, y)
end
function love.mousemoved(x, y, dx, dy, istouch)
    if not istouch and touch.touches.mouse~=nil and love.mouse.isDown(1) then touch:moved("mouse", x, y) end
end
function love.mousereleased(x, y, button, istouch)
    if not istouch and button==1 then touch:released("mouse") end
end
-- 安卓/iOS：切到后台后系统可能直接杀进程（划掉最近任务不保证调 love.quit），离开前先存一次档。
local MOBILE_OS = love.system and (love.system.getOS()=="Android" or love.system.getOS()=="iOS")
function love.focus(focused)
    if not focused then held_keys,held_pads={},{}; touch:reset() end
    if not focused and MOBILE_OS then save() end
    audio_away.unfocused=not focused; apply_background_audio()
end
function love.visible(visible)
    if not visible and MOBILE_OS then save() end
    audio_away.hidden=not visible; apply_background_audio()
end
function love.gamepadreleased(joystick, button)
    held_pads[tostring(joystick:getID())..":"..button]=nil
end
function love.joystickremoved(joystick)
    held_pads={}
end
function love.gamepadpressed(joystick, button)
    input_restores_audio()
    local raw=button
    button = Controls.faceButton(joystick, button)
    held_pads[tostring(joystick:getID())..":"..raw]=PADMAP[button]
    if PADMAP[button] then input[PADMAP[button]] = true end
end

-- 触屏覆盖层使用同一 input；坐标按当前游戏画面位置还原（网页版虚拟键会让画面偏离居中），多指各只触发一次。
function G.toubatsu_tap(x,y)
    if scene.draw~=Toubatsu.draw or interface.menu or interface:busy() then return end
    G.touch_controls=true
    local sw,sh=love.graphics.getDimensions()
    local gx,gy,scale=touch:game_rect(sw,sh,W,H)
    local bx,by=(x-gx)/scale,(y-gy)/scale
    if scene.state=='choose' and by>=440 and by<=476 and bx>=24 and bx<=696 then
        scene.sel=math.min(4,math.floor((bx-24)/170)+1); input.a=true; return
    end
    local key=scene.state=='enemy' and by>=440 and 'b' or require('toubatsu_touch').key(bx,by,W,H)
    if key then input[key]=true end
end

if TEST then
    -- 自动回归期间，桌面上的真实按键/手柄事件会把脚本暂停或改选项。
    -- 仅隔离系统事件派发；tests/ui.lua 直接调用以上输入回调仍照常受测。
    -- 失焦/隐藏也隔离：桌面切窗口不能把回归测试静音；tests/audio.lua 直接调 love.focus 受测。
    for _,event in ipairs({'keypressed','keyreleased','gamepadpressed','gamepadreleased','joystickremoved','focus','visible',
                           'touchpressed','touchmoved','touchreleased','mousepressed','mousemoved','mousereleased'}) do
        love.handlers[event]=function() end
    end
end

local save_timer, visit_timer = 0, 0
local function poll_visits()
    if not family then return end
    Visits.calendar(family,now())
    -- 讨伐木牌是告示板里的选单，不算单独地点：在里面挑对象时不抽来访、不按「toubatsu」区域清掉告示板等着的朋友
    local idle=(scene.draw==Home.draw and not scene.sub and (scene.focus_t or 0)==0)
        or (scene.draw==Outing.draw and scene.place~=TOUBATSU_PLACE)
    if not idle or not Visits.awake(family) or next(G.meal_t) or next(input) then visit_timer=0; return end
    visit_timer=visit_timer+STEP
    if visit_timer<45 then return end
    visit_timer=0
    local area=scene.draw==Home.draw and "home" or scene.place and scene.place.name:match("place%.(.+)") or "map"
    local id,popup=Visits.poll(family,area,now())
    save()
    if id and popup then open_visit(id) end
end
local test_drew_step = false
local function first_hint()
    if scene.draw==Home.draw and scene.sub=="food" then return "tip.food" end
    if scene.draw==Outing.draw and not scene.place then return "tip.outing" end   -- 「选地点」提示只在地图上出
    if scene.draw==Buns.draw and not scene.net then return "tip.contest" end
    if scene.id=="outdoor" then return "tip.outdoor" end
    -- 讨伐自己画三语教学与常驻节拍条，不弹覆盖角色的通用提示。
    if scene.draw==Weeds.draw then return "tip.weeds" end
    if type(scene.kind)=="string" then return "tip."..scene.kind end
    if scene.id=="cooking" and scene.phase=="shelf" then return "tip.cook" end
end
-- 反馈属于当前场景/菜单/选项。记录上下文后清除旧消息，保留本次操作新产生的结果。
local function feedback_scope()
    return table.concat({tostring(scene),tostring(scene.place),tostring(scene.child),
        tostring(scene.sub),tostring(scene.sel),tostring(scene.fsel),tostring(scene.osel),
        tostring(interface.menu),tostring(interface.sel)},"|")
end
function love.update(dt)
    local speed = TEST and math.min(12, tonumber(os.getenv("CHII_SPEED")) or (TEST=="roam" and 4 or 1)) or 1
    if TEST == "smooth" or TEST == "festival" or TEST=="contest" or TEST=="perf" or TEST=="layout" or TEST=="text" or daily_test or ui_test then dt,acc,speed=STEP,0,1 end
    -- 每个 draw 对应两个 60 Hz 逻辑步，600 张均为不同的真实渲染帧。
    if roam_capture then dt,acc,speed=STEP*2,0,1 end
    if playbot then dt,acc,speed=STEP,0,tonumber(os.getenv("CHII_PLAYBOT_BATCH")) or 12 end
    acc = acc + math.min(dt, 0.1) * speed
    while acc >= STEP and not test_finished do
        acc = acc - STEP
        Backdrop.update(STEP)
        if playbot then
            playbot:before()
            -- 检查点快照/故意损坏的临时档已准备好；等待外部 SIGKILL 时整条逻辑冻结。
            -- 否则自动存档可能把后续1帧的精力写回，导致重启比较与快照差1/60秒。
            if playbot.checkpoint then return end
        end
        if test_finished then break end
        local old_scene, old_place, old_child = scene, scene.place, scene.child
        local old_scope,old_msg=feedback_scope(),msg
        local fading = interface:busy();
        interface:update(STEP)
        if ui_test then ui_test:before() end
        if fading and input.start then
            interface.fade=nil; interface:input(input)
        end
        if not fading then
        test_drew_step = true
        if TEST and TEST ~= "perf" and TEST ~= "layout" and TEST ~= "text" and not ui_test and not playbot and not test_language_select() then
            if TEST == "life" then test_step()
            elseif TEST == "outing" or TEST == "toubatsu" or TEST == "trio" then test_outing()
            elseif TEST == "i18n" then test_i18n() end
            if TEST == "roam" and not roam_capture then test_roam() end
            if TEST == "smooth" then smooth_test:before() end
            if TEST == "festival" then festival_test:before() end
            if TEST == "contest" then contest_test:before() end
            if G.mp_test then G.mp_test:before() end
            if daily_test then daily_test:before() end
        end
        if test_finished then break end
        if (not TEST or playbot) and a_held() then input.a_down=true end
        -- 暂停战斗节拍，真实日历与离线使用同一条养成/睡醒逻辑。
        local bedtime = G.advance_game_clock()
        if bedtime then for k in pairs(input) do input[k]=nil end end
        if family and scene.id~="title" then G.Goals.today(family, os.date("%Y-%m-%d", now())) end
        local consumed = interface:input(input)
        -- 联机比赛不能因为打开暂停菜单就停表（房主权威，别人还在吃）
        if consumed and scene.keep_running then scene:update({}) end
        if not consumed then
            scene:update(input)
            if not TEST or playbot then poll_visits() end
            if TEST then update_visuals(STEP) end
        end
        if old_scope~=feedback_scope() then
            if msg==old_msg then msg,msg_t=nil,0 end
            interface:clear_hint()
        end
        if scene~=old_scene or scene.place~=old_place or scene.child~=old_child then
            if scene~=old_scene or scene.place~=old_place then Sfx.play("door")
            else Sfx.play(scene.child and "menu_open" or "menu_close") end
            interface:transition(canvas)
        end
        -- 转场会清掉上一处的提示，所以新场景的首次提示在转场之后再判断
        if not consumed then interface:hint(first_hint()) end
        end
        for key in pairs(input) do input[key] = nil end
        if playbot then playbot:after() end
        frame = frame + 1
        if msg_t > 0 and not interface.menu and not fading then
            msg_t = msg_t - 1
            if msg_t==0 then msg=nil end
        end
        save_timer = save_timer + 1
        if save_timer >= 60 * 60 then save_timer = 0; save() end   -- 每分钟自动存档
    end
    touch:update(dt)
    G.render_alpha = TEST and 0 or acc/STEP
    if not TEST then
        if not interface.menu and not interface:busy() then update_visuals(dt) else update_audio(dt) end
    end
end

function love.quit() save(); Bgm.stop(); Voice.stop(); pcall(function() require("net").close_all() end) end

function love.draw()
    Textures.begin_frame(scene.place or scene.draw)
    Time.ambient, Time.prop = nil, nil   -- 户外场景画背景时（Backdrop.draw）再设
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0.98, 0.94, 0.84)
    G.tip_on = interface:tip_visible()   -- 小游戏首次提示显示时，底部那行说明让位，不叠字
    if interface.menu then
        -- 暂停/设置用当前背景；菜单下面不再绘制会被盖住的角色和名字。
        local bg=scene.bg or (scene.place and G.img[scene.place.bg])
            or (scene.draw==Outing.draw and G.img[PLACES[scene.sel].bg])
            or (scene.draw==Language.draw and G.img.bg_picnic)
            or (scene.draw==Weeds.draw and G.img.bg_weeds)
            or (scene.draw==Toubatsu.draw and G.img[scene.tg.bg])
            or (scene.draw==Buns.draw and (G.contest.bg or G.img.bg_ramen))
        if scene.kind then bg=G.img[scene.kind=='rou' and 'bg_ramen' or scene.kind=='grass' and 'bg_board' or 'bg_picnic'] end
        if scene.event then bg=G.img[scene.event.area=='home' and 'bg_home' or scene.event.area=='work' and 'bg_board' or 'bg_picnic'] end
        bg=bg or G.img.bg_home or G.img.bg_picnic
        Backdrop.draw_image(bg)
    else scene:draw() end
    if not interface.menu and msg_t > 0 and scene.draw ~= Home.draw and not scene.bites and msg then
        if scene.draw == Outing.draw and not scene.place then
            UI.notice(message(), 150, 370, 515)   -- 地图：列表右侧，不压角色和名字
        elseif scene.draw == Outing.draw and scene.place.name=='place.books' then
            UI.notice(message(), 390, 380, 210)   -- 书摊来客站在上方；长译文放在左下桌面空处。
        elseif scene.draw == Outing.draw then
            UI.notice(message(), 144, 360, 200)   -- 地点：左上标题/金币面板下方空地，不压脚下名字（以前 y=380 盖住名字）
        else UI.notice(message(), 362) end
    end
    -- 讨伐已有底部常驻操作提示，首次提示不再盖住角色；暂停和转场照常画。
    if scene.draw~=Toubatsu.draw or interface.menu or interface:busy() then
        interface:draw(scene.draw == Home.draw and scene.sub == "food")
    end
    if G.save_failed then
        local warning = L("save.failed")
        if interface.menu then
            UI.notice(warning, 0, nil, nil, 1)
        elseif scene.draw == Home.draw then
            if not scene.sub then
                UI.notice(warning, 64, UI.TOP_NOTICE_W, UI.TOP_NOTICE_X, 1)
            else
                UI.notice(warning, scene.sub == "food" and 104 or 0, nil, nil, 1)
            end
        elseif scene.draw == Outing.draw and scene.place and not scene.place.shop then
            UI.notice(warning, 109, 360, 200, 1)
        else
            UI.notice(warning, 104, nil, nil, 1)
        end
    end
    love.graphics.setCanvas()
    local sw, sh = love.graphics.getDimensions()
    local gx, gy, s = touch:game_rect(sw, sh, W, H)
    love.graphics.clear(0, 0, 0)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas, gx, gy, 0, s, s)
    touch:draw()
    G.prefetch_next()
    Textures.end_frame()
    if test_drew_step and not test_finished then
        if smooth_test then smooth_test:after_draw() end
        if roam_capture then roam_capture:after_draw() end
        if festival_test then festival_test:after_draw() end
        if contest_test then contest_test:after_draw() end
        if G.mp_test then G.mp_test:after_draw() end
        if daily_test then daily_test:after_draw() end
    end
    if ui_test and not test_finished then ui_test:after_draw() end
    if playbot and not test_finished then playbot:after_draw() end
    test_drew_step=false
end

-- 逻辑审查专项（tests/logic.lua，CHII_TEST=logic）：只把真实函数和主循环里的局部状态递给脚本，
-- 不改日常流程。放在 love.load 外面（love.load 的上值已近 60 个上限）。
function G.logic_ctx()
    return {
        scene = function() return scene end, set_scene = function(s) scene = s end,
        load = load_save,
        family = function() return family end, pet = function() return pet end,
        set_family = function(f) family = f; pet = f.pets[f.current] end,
        pick = function(i) family.current = i; pet = family.pets[i] end,
        message = function() return msg, msg_t end, clear_message = function() msg, msg_t = nil, 0 end,
        ui = interface, now = now,
        Home = Home, Outing = Outing, outing = OUTING_CTX, places = PLACES, hunt_place = TOUBATSU_PLACE, shop_place = SHOP_PLACE,
        apply_daily_wear = apply_daily_wear, enforce_bedtime = G.enforce_bedtime, poll_visits = poll_visits,
        back_home = back_home, toast = function(...) toast(...) end,
        start_meal = start_meal, build_shop = build_shop, wear = wear_img,
    }
end

-- 性能专项的测量器独立成文件；这里只暴露真实场景构造器，不改日常流程。
if TEST == "perf" then
    require("tests.perf").install({G=G,boot=boot_started,log=log,finish=finish,shot=shot,
        output=function(path) SHOTS=path end,
        setup=function()
            G.test_now=os.time({year=2026,month=3,day=15,hour=12}); G.time_offset=0
            family=Family.new(now()); pet=family.pets[1]
            for _,p in ipairs(family.pets) do p.hunger,p.energy,p.clean=70,90,90 end
        end,
        show=function(name)
            msg,msg_t=nil,0;interface:clear_hint() -- 独立性能场景清掉上一场景的首次提示。
            for _,p in ipairs(family.pets) do p.sleeping=false end
            G.test_now=os.time({year=2026,month=3,day=15,hour=12});G.time_offset=0
            for _,p in ipairs(family.pets) do p.last=now();p.happy=80;p.wear=nil end
            if name=="mood_gallery" then
                scene={id='mood_gallery',update=function() end,draw=function()
                    love.graphics.clear(.98,.96,.90)
                    for tier=1,4 do
                        local x=(tier-1)%2*360; local y=math.floor((tier-1)/2)*240
                        UI.panel(x+5,y+5,350,230,.98); UI.fit(tostring(tier),x+20,y+8,1,nil,320,'center')
                        local frames=Anim.mood_frames(G.chars[3],tier,'idle') or G.chars[3].anim.idle.frames
                        local im=frames[1]
                        love.graphics.setScissor(x+12,y+34,336,194);love.graphics.setColor(1,1,1)
                        Textures.draw(im,x+180,y+34+2*(im:getHeight()-55),0,2,2,im:getWidth()/2,im:getHeight())
                        love.graphics.setScissor()
                    end
                end}
            elseif name=="rpg_books" then
                scene=require('rpg_shop').new(G,family,pet,function() end)
            elseif name=="home_scene" then
                G.home_force='chiikawa';scene=Home.new();G.roam=nil
                local r=ensure_roam();r:set_area('home')
                local sc=r:scene_demo('cheese',{2,1,3});sc.state,sc.age='playing',4.8
                for _,actor in ipairs(sc.members) do actor.state='scene' end
            elseif name=="mp_menu" then scene=require('mp').new(G.mp_context())
            elseif name=="cook_book_new" then
                scene=Cooking.new(G,family,pet,'book',function() end,{wear=wear_img})
                for _,d in ipairs(Cooking.DISHES) do Cooking.record(family,d.id,3) end
                scene.book_sel=14
            elseif name=="cook_feast_night" then
                G.test_now=os.time({year=2026,month=3,day=15,hour=21});for _,p in ipairs(family.pets) do p.last=now() end
                Backdrop.reset();scene=Cooking.new(G,family,pet,'shelf',function() end,{wear=wear_img})
                scene.picks={'flour','egg','milk'};scene:start_cooking()
                for k=1,#scene.dish.steps do scene.scores[k]=2 end
                scene:finish_dish();scene:apply();scene.phase,scene.t='wall',40
            elseif name=="language" then scene=Language.new()
            elseif name=="home" or name=="home_return" or name:match("^home_") then
                local sub=name:match("^home_(.+)")
                G.home_force=sub and sub:match("^at_(.+)") or nil
                scene=Home.new()
                if sub=="food" then scene.sub,scene.fsel="food",1
                elseif sub=="status" then scene.sub="status"
                elseif sub=="wardrobe" then
                    pet.owned.pajama=true;scene.sub='wardrobe';scene.ward=G.Wardrobe.new(G,pet)
                elseif sub=="mood_low" or sub=="mood_sad" then
                    G.roam=nil;for _,p in ipairs(family.pets) do p.happy=sub=='mood_sad' and 3 or 25 end
                elseif sub=="sleep" then family.pets[2].sleeping=true
                elseif sub=="eat" or sub=="ramen" then start_meal(FOODS[sub=="eat" and 1 or 2])
                elseif sub and sub:match("^eat_") then start_meal(Foods[sub:sub(5)] or FOODS[1]) end
            elseif name=="map" or name:match("^place_") then
                scene=Outing.new()
                local key=name:match("^place_(.+)")
                if key=="shop" then build_shop() end
                if key=="toubatsu" then scene.place=TOUBATSU_PLACE end
                for _,p in ipairs(PLACES) do if p.name=="place."..(key or "") then scene.place=p end end
            elseif name:match("^visit_") then
                scene=Visits.new(G,family,pet,name:sub(7),function() end,function() end)
            elseif name:match("^mini_") then
                scene=Mini.new(G,family,pet,name:sub(6),function() end)
            elseif name:match("^hunt_") then
                for _,tg in ipairs(Toubatsu.TARGETS) do
                    if tg.id==name:sub(6) then
                        require('tests.rpg_driver').level(family,require('rpg').RECOMMENDED[tg.id])
                        scene=Toubatsu.new(G,pet.char,tg,function() end,{family=family,difficulty=family.hunt_difficulty})
                        assert(#scene.party==3,'Performance battle must render the full party')
                    end
                end
            elseif name=="weeds" then scene=Weeds.new(G,pet.char,function() end,G.weeds_rng)
            elseif name=="life" then scene=Life.new(G,family,pet,now(),function() end,function() end,function() end)
            elseif name=="read" then scene=Life.read(G,family,pet,"exam",now(),function() end,true)
            elseif name=="study" then scene=Study.new(G,family,pet,function() end)
            elseif name:match("^cook_") then
                scene=Cooking.new(G,family,pet,"shelf",function() end,{wear=wear_img})
                if name~="cook_shelf" then
                    scene.picks=name=="cook_dark" and {"strawberry","patty","soy"} or {"flour","egg","milk"}
                    scene:start_cooking()
                    if name=="cook_active" then scene.sub="play" end
                    if name=="cook_feast" or name=="cook_dark" then
                        for k=1,#scene.dish.steps do scene.scores[k]=2 end
                        scene:finish_dish(); scene:apply()
                        scene.guests={"kurimanju","furuhonya","momonga","shisa"}; scene.phase,scene.t="wall",40
                    end
                end
            elseif name=="contest" then scene=Buns.new(G,1,{4,5},function() end); scene:begin()
            else error("Unknown perf scene "..name) end
        end,
        drive=function(name,n)
            if name=="contest" and n%10==0 then input.a=true
            elseif name:match("^hunt_") then for k,v in pairs(require("tests.rpg_driver").input(scene)) do input[k]=v end
            elseif name=="weeds" then input.a=true; input.right=n%60==0
            elseif name=="mini_grass" and n%20==0 then scene.sel=scene.cards[scene.step] or 1; input.a=true
            elseif name=="mini_lemon" and n%20==0 then scene.offset=0; input.a=true
            elseif name=="mini_rou" and n%10==0 and not scene.complete then scene.sel=scene:expected(); input.a=true
            elseif name=="mini_grill" and n%45==0 then input.a=true
            elseif name=="place_shop" and n%60==0 then input.down=true end
        end,
    })
end

-- 联机专项只暴露真实构造器和输入；三个进程各自一份存档（CHII_TEST_IDENTITY），脚本在 tests/mp.lua。
function G.setup_mp()
    family = Family.new(now())
    local role = os.getenv("CHII_MP_ROLE") or "unit"
    local idx = ({host = 1, c1 = 2, c2 = 3})[role] or 1
    pet = family.pets[idx]; family.current = idx
    pet.coins = 100; family.settings.tips = false
    for _, p in ipairs(family.pets) do p.hunger, p.happy, p.energy, p.clean = 50, 70, 90, 90 end
    interface:adopt(family)
    scene = Home.new()
    G.mp_test = require("tests.mp").new({G = G, family = family, shot = shot, log = log, finish = finish, shots = SHOTS,
        scene = function() return scene end,
        message = function() return msg end,
        ui = function() return interface end,
        press = function(key) input[key] = true end,
        hold = function(on) input.a_down = on or nil end,
        ramen = function()
            msg, msg_t = nil, 0; scene = Outing.new()
            for i, p in ipairs(PLACES) do
                if p.name == "place.ramen" then scene.sel = i; Outing.update(scene, {a = true}) end
            end
            return scene
        end,
        reload = function() save(); return load_save() end})
end

-- 布局专项只暴露真实构造器和输入；检查器不参与正式游戏，也不改素材。
if TEST == 'layout' or TEST == 'text' then
    require('tests.layout').install({G=G,
        output=function(path) SHOTS=path end,log=log,finish=finish,shot=shot,
        scene=function() return scene end, family=function() return family end,
        ui=function() return interface end,
        input=function(inp) for k,v in pairs(inp) do input[k]=v end end,
        reset=function(char)
            love.math.setRandomSeed(20261024)
            family=Family.new(now()); family.current=char; pet=family.pets[char]; for _,q in ipairs(family.pets) do q.coins=99999 end
            for _,p in ipairs(family.pets) do p.hunger,p.happy,p.energy,p.clean=50,70,90,90 end
            interface.menu,interface.fade,interface.tip_t=nil,nil,0
            family.settings.tips=false
            msg,msg_t=nil,0; input={}; G.meal_t,G.ramen_t={},{}; G.touch_controls=false
            G.save_failed=false
            G.festival=Festival.new(); G.festival:sync(G.chars)
            G.roam=nil
            G.home_force='chiikawa'   -- 布局基线固定在吉伊的家；三个家用 place='home_<id>' / home=<id> 逐个查
            for i,c in ipairs(G.chars) do G.anims[i]=Anim.new(c) end
            scene=Home.new()
        end,
        show=function(kind,opt)
            opt=opt or {}
            msg,msg_t=nil,0; interface.menu,interface.fade,interface.tip_t=nil,nil,0
            if kind=='title' then
                if opt.no_save then family,pet=nil,nil end
                scene=interface:title()
            elseif kind=='language' then scene=Language.new()
            elseif kind=='home' or (opt.place or ''):match('^home_') then
                G.home_force=opt.home or (opt.place or ''):match('^home_(%a+)$') or G.home_force
                scene=Home.new(); scene.sub=opt.sub; scene.fsel=opt.fsel or 1; scene.sel=opt.sel or 1
                if opt.sub=='wardrobe' then scene.ward=G.Wardrobe.new(G,pet); scene.ward.sel=math.min(opt.wsel or scene.ward.sel, #scene.ward.items) end
            elseif kind=='map' or kind=='place' then
                scene=Outing.new()
                local selected=opt.place or 'work'
                if selected=='toubatsu' then scene.place=TOUBATSU_PLACE
                else for i,p in ipairs(PLACES) do if p.name=='place.'..selected then
                    scene.sel=i
                    if kind=='place' then Outing.update(scene,{a=true}) end
                end end end
                ensure_roam():set_area(kind=='map' and 'map' or selected)
                scene.osel=opt.option or 1
            elseif kind=='visit' then scene=Visits.new(G,family,pet,opt.id,function() end,function() end)
            elseif kind=='mini' then scene=Mini.new(G,family,pet,opt.kind,function() end)
            elseif kind=='outdoor' then scene=Outdoor.new({G=G,family=family,pet=pet,now=now,wear=wear_img},opt.id,function() end)
            elseif kind=='encounter' then
                local Enc=require('encounters')
                scene=Enc.new({G=G,family=family,pet=pet,now=now,wear=wear_img},opt.id,opt.place,nil,function() end)
            elseif kind=='friends' then
                local Enc=require('encounters')
                for _,id in ipairs(opt.met or {}) do Enc.state(family).met[id]=2 end
                scene=Enc.catalog(G,family,function() end)
            elseif kind=='weeds' then scene=Weeds.new(G,pet.char,function() end,love.math.newRandomGenerator(12345))
            elseif kind=='hunt' then
                for _,tg in ipairs(Toubatsu.TARGETS) do if tg.id==opt.id then
                    require('tests.rpg_driver').level(family,require('rpg').RECOMMENDED[tg.id])
                    scene=Toubatsu.new(G,pet.char,tg,function() end,{family=family,difficulty=opt.difficulty,rng=opt.rng})
                end end
            elseif kind=='catalog' then
                if opt.known then for _,tg in ipairs(Toubatsu.TARGETS) do Toubatsu.record(pet,tg.id) end end
                scene=Toubatsu.catalog(G,family,function() end)
            elseif kind=='life' then scene=Life.new(G,family,pet,now(),function() end,function() end,function() end)
            elseif kind=='read' then scene=Life.read(G,family,pet,opt.kind or 'exam',now(),function() end,true)
            elseif kind=='study' then
                if opt.known then for _,key in ipairs(Study.notes) do Study.record(pet,key) end end
                scene=Study.new(G,family,pet,function() end)
            elseif kind=='mp' then
                scene=require('mp').new(G.mp_context()); scene.mode=opt.mode or 'menu'; scene.sel=opt.sel or 1; scene.err=opt.err
                if opt.rooms then scene.browser={rooms=function() return opt.rooms end,close=function() end,update=function() end} end
                scene.S=opt.session
            elseif kind=='mp_match' then
                scene=Buns.new_net(G,{session=opt.session,chars={[1]=2,[2]=1,[3]=6},humans={[1]=2,[2]=1,[3]=3},me=opt.me,difficulty=1},function() end,{})
            elseif kind=='contest' then
                scene=Buns.new(G,pet.char,opt.opponents or (pet.char==1 and {2,3} or pet.char==2 and {1,3} or {1,2}),function() end,
                    {dessert=opt.dessert,difficulty=opt.difficulty})
            else error('Unknown layout scene '..kind) end
            return scene
        end,
        toast=toast,shop=build_shop,places=PLACES,foods=FOODS,
        set_scene=function(s) scene=s end,
        cook=function(mode,opt)
            msg,msg_t=nil,0; interface.menu,interface.fade,interface.tip_t=nil,nil,0
            scene=Cooking.new(G,family,pet,mode,function() end,{wear=wear_img})
            if opt then opt(scene) end
            return scene
        end,
        meal=start_meal,wear=wear_img,
        feedback=function() return msg,msg_t end, now=now,
        life=open_life,
    })
end

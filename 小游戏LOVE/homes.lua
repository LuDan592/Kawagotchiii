-- 三个家（2026-10-25 作者：「家这个场景应该可以随机 小八/乌萨奇/吉伊的家」）。
-- 每天按日期 + 存档种子固定选一个（读档不变、跨午夜才换）；每个家一份布局数据：
--   bg       背景图键（G.img[bg]）
--   area     家里自由活动的站位带（Roam.areas.home 用；x1/x2 是脚底中心范围，left/right 是身体外沿）
--   guest    有来客时三只让出右侧（Roam.areas.home_guest）；guest_pos 来客脚底
--   front    前景家具遮罩图键（规则 13：角色画完后盖上去）。assets/home_front_<id>.png 由 工具/家具前景.py
--            从背景按像素抠出（只有家具本体，地板透明），不用矩形重画（矩形会把地板也盖上、把腿切成直边）
--   sleep    三只睡觉的位置（脚底中心；进家时在睡的直接躺在这里，按 x 从左到右不交叉）
--   bed      背景里的床/被褥（只是说明位置，睡觉图自带被子枕头，不另画）
--   table    背景里的桌子（g2 吃饭可用）；plate 吃饭时地上小盘相对脚底的偏移
--   window   窗户（g2 窗外天空用）：{shape='ellipse',cx,cy,rx,ry} / {shape='rect',x,y,w,h} / nil＝没有窗
--   light    洞窟这类没窗的家：灯的位置（g2 夜里可只亮灯）
-- 洞窟原作：ハチワレ住在洞窟（裸灯泡、纸箱桌、ゴザ+布団）；乌萨奇的家原作没正式画出（游戏改编：
-- 跟踪回里有挂小牌的洞口和小木门、どら焼き当被子睡、磨橡果），见 资料/三个家_官方设定.md。
local Homes = {}

Homes.list = {
    {
        id = "chiikawa", owner = 1, bg = "bg_home_chiikawa", file = "assets/bg_home.png",
        label = "home.at.chiikawa",
        -- 左下角花盆（x<50，y 282–370）+木柜（x<68，y≥370）、右下角箱子堆（x≥648，y≥300）是前景：
        -- 三只身体外沿不进这两列；来客站在同一排最右，脚边被箱子堆挡住一点（站在箱子后面，规则 13）
        area = { x1=82, x2=638, y1=352, y2=370, scale=0.9, left=48, right=648 },
        guest = { x1=82, x2=500, y1=352, y2=370, scale=0.9, left=48, right=566 },
        guest_pos = { 630, 356 },
        front = "home_front_chiikawa",
        sleep = { {x=150,y=360}, {x=330,y=366}, {x=520,y=362} },
        bed = { x=40, y=160, w=270, h=92 },          -- 背景左后方的粉色被褥
        table = { x=416, y=168, w=186, h=74 },       -- 粉色矮桌
        plate = { dx=40, dy=4 },
        window = { shape="ellipse", cx=393, cy=76, rx=76, ry=67 },
    },
    {
        id = "hachiware", owner = 2, bg = "bg_cave", file = "assets/bg_cave.png",
        label = "home.at.hachiware",
        -- 下面两角的大石头是前景（左 x<128 y≥372，右 x≥566 y≥352 起斜下去）：站位带在石头上沿以上、两块之间
        area = { x1=96, x2=600, y1=340, y2=352, scale=0.9, left=24, right=676 },
        -- 来客站右边（x≥576），高个的盔甲来客头部别被中间两行提示（英文最长到 x≈632）挡住；脚边在右下石头后面
        guest = { x1=96, x2=490, y1=340, y2=352, scale=0.9, left=24, right=572 },
        guest_pos = { 640, 352 },
        front = "home_front_hachiware",
        sleep = { {x=160,y=344}, {x=350,y=348}, {x=540,y=344} },
        bed = { x=0, y=196, w=152, h=94 },           -- 左后方 ゴザ（草席）+ 叠好的布団
        table = { x=154, y=196, w=118, h=54 },       -- 纸箱桌（提灯、碗、书）
        plate = { dx=40, dy=4 },
        window = nil,                                -- 洞窟没有窗
        light = { x=383, y=62, r=48 },               -- 天花板裸灯泡
    },
    {
        id = "usagi", owner = 3, bg = "bg_home_usagi", file = "assets/bg_home_usagi.png",
        label = "home.at.usagi",
        -- 游戏改编（原作没画乌萨奇真正的家）：暖色土洞 + 关着的小木门 + 巨大铜锣烧床 + 橡果。
        -- 前景只有两下角的木桶/橡果堆（y≥395，在脚底以下）；左右墙根 x<24、x>690
        area = { x1=82, x2=638, y1=352, y2=370, scale=0.9, left=24, right=690 },
        guest = { x1=82, x2=500, y1=352, y2=370, scale=0.9, left=24, right=572 },
        guest_pos = { 636, 356 },
        front = "home_front_usagi",
        sleep = { {x=150,y=360}, {x=340,y=366}, {x=540,y=362} },
        bed = { x=24, y=140, w=278, h=126 },         -- 后排左边的巨大铜锣烧床（官方：乌萨奇拿铜锣烧当被子睡）
        table = { x=448, y=180, w=84, h=54 },        -- 小木箱（上面一盆植物）
        plate = { dx=40, dy=4 },
        window = { shape="ellipse", cx=388, cy=86, rx=75, ry=64 },
    },
}
Homes.by_id = {}
for i, h in ipairs(Homes.list) do h.index = i; Homes.by_id[h.id] = h end

-- 有图才进轮换（乌萨奇的家图没接入时只在吉伊家/洞窟两个里选）
function Homes.available(G)
    local out = {}
    for _, h in ipairs(Homes.list) do
        if not G or not G.img or G.img[h.bg] then out[#out+1] = h end
    end
    return out
end

-- 日期 + 存档种子 → 家。纯函数：同一天同一存档永远同一个家。
-- 字符串先做多项式散列（< 2^31，双精度不丢位），再喂给 LÖVE 的确定性随机数（Xorshift，各平台一致），
-- 相邻日期也不会排成固定循环。
local function hash(s)
    local h = 7
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 2147483647 end
    return h
end
function Homes.pick(date, seed, list)
    list = list or Homes.list
    local rng = love.math.newRandomGenerator(hash(tostring(date) .. "|" .. tostring(seed or 0)) + 1)
    rng:random(); rng:random()   -- 丢掉前两个，种子相近时也拉开
    return list[rng:random(#list)]
end

-- 存档种子：家庭创建时间（第一只的 born）；没有存档时用 0
function Homes.seed(family)
    local p = family and family.pets and family.pets[1]
    return family and (family.home_seed or (p and p.born)) or 0
end

-- 今天的家。G.home_force（测试/调试）或环境变量 CHII_HOME 可指定。
function Homes.today(G, family, date)
    local forced = (G and G.home_force) or os.getenv("CHII_HOME")
    if forced and Homes.by_id[forced] and (not G or not G.img or G.img[Homes.by_id[forced].bg]) then
        return Homes.by_id[forced]
    end
    return Homes.pick(date, Homes.seed(family), Homes.available(G))
end

-- 把今天的家装进游戏：Roam.areas.home/home_guest 换成这个家的站位带，G.img.bg_home 指向这个家的背景
-- （来访、读书、讨伐结算、暂停菜单等用 bg_home 的画面都跟着换）。返回家和「是否换了」。
function Homes.apply(G, family, date, Roam)
    local h = Homes.today(G, family, date)
    local changed = G.house ~= h
    G.house = h
    if G.img and G.img[h.bg] then G.img.bg_home = G.img[h.bg] end
    if Roam then
        Roam.areas.home, Roam.areas.home_guest = h.area, h.guest
        -- 站位带换了：让漫游器下次 set_area 重新排位（否则 area_key 相同会直接 return）
        if changed and G.roam and (G.roam.area_key == "home" or G.roam.area_key == "home_guest") then
            G.roam.area_key = nil
        end
    end
    return h, changed
end

-- 规则 13：家具前景盖在角色前面（返回遮罩图；当天的家背景缺图退回别的家时也跟着那个家）
function Homes.front(G)
    local h = G.house
    return h and h.front and G.img[h.bg] and G.img[h.front] or nil
end

-- 进家时已经在睡的：躺到这个家的睡觉位置。按当前 x 排序分配位置，三只左右顺序不变、不穿过别人。
function Homes.place_sleepers(G, roam, family)
    local h = G.house
    if not (h and h.sleep and roam and roam.area) then return end
    local any = false
    for i, p in ipairs(family.pets) do if p.sleeping then any = true end end
    if not any then return end
    local order = { 1, 2, 3 }
    table.sort(order, function(a, b) return roam.actors[a].x < roam.actors[b].x end)
    local a = roam.area
    for rank, i in ipairs(order) do
        local s, spot = roam.actors[i], h.sleep[rank]
        if family.pets[i].sleeping and spot then
            s.x = math.max(a.x1, math.min(a.x2, spot.x))
            s.y = math.max(a.y1, math.min(a.y2, spot.y))
        end
    end
    -- 保证相邻间距（睡着的挪过去后，醒着的若被挤到就按顺序往外推，最后整体夹回边界内）
    for k = 2, 3 do
        local l, r = roam.actors[order[k-1]], roam.actors[order[k]]
        local gap = l.radius + r.radius + 4
        if r.x - l.x < gap then r.x = l.x + gap end
    end
    local last = roam.actors[order[3]]
    local over = last.x - math.min(a.x2, a.right - last.radius)
    if over > 0 then for _, i in ipairs(order) do roam.actors[i].x = roam.actors[i].x - over end end
end

return Homes

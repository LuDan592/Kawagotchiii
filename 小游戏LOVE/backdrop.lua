-- 外出背景按时段换图（g7，2026-10-25）。时段规则在 daytime.lua（Time.period）。
--
-- ■ 对外 API：
--   Backdrop.draw(key, clock[, day_img])   画整张 720×480 背景（key = G.img 的键，如 "bg_forest"）。
--        户外：dawn/dusk/night 各一张同构图的图，换时段时 2 秒交叉淡化（不跳变）；
--        室内：白天图 + 夜里暖灯调色 + 窗户玻璃贴片（窗外天空跟着变）。
--        同时把 Time.ambient 设成该时段的角色调色（户外才有），之后画的角色/怪物自动跟着光线。
--        clock 省略时用 Backdrop.now()（main.lua 设成游戏时钟）。day_img 省略时用 G.img[key]。
--   Backdrop.front(key, clock, rects[, day_img])  只重画几个矩形（前景家具盖住角色脚），和 draw 同一套图层。
--   Backdrop.update(dt)                    推进淡化计时（main.lua 每个逻辑帧调用）。
--   Backdrop.tint(key, clock)              该处此刻的角色调色（户外），室内返回 nil。
--
-- ■ 新增户外地点：图放 assets/time/<key>_dusk.png、<key>_night.png（GPT 按白天图改光照，构图必须对齐：
--   工具/时段对齐.py 检查），<key>_dawn.png 用 工具/时段调色.py dawn 从黄昏图调；再在 OUTDOOR 里加一行。
--   缺图时退回白天图乘时段色（不会崩，只是没那么好看）。
-- ■ 新增室内窗户：工具/时段调色.py 的 WINDOWS 加一项生成贴片，再在 INDOOR 里登记位置。
local Textures = require("textures")
local Time = require("daytime")
local Season = require("season")
local Backdrop = { t = 0, FADE = 2, now = os.time, G = nil }

-- 户外：key → 文件（白天图在 G.img[key]；变体缺省路径 assets/time/<key>_<period>.png）
Backdrop.OUTDOOR = {
    bg_picnic = {}, bg_board = {}, bg_sandpit = {}, bg_weeds = {},
    bg_forest = { night = "assets/bg_forest_night.png" },   -- g1 看星星时画的夜晚草地
    -- g4 野外厨房：fix-nighttint（2026-10-26）补了 GPT 黄昏/夜晚图（按白天图改光照，时段对齐.py 通过），日出由黄昏图调色
    bg_kitchen = {},
    bg_rice = { fallback = true },   -- 11-03 无限白米涌出处（户外）；黄昏/夜晚图还没出，先用乘色后备（11-06）
    -- fix-feastnight（2026-10-26）：煮饭宴会壁纸（白天图在 assets/cooking/）和两个小游戏的整张户外图（assets/minigames/）。
    -- wall_happy/mg_* 黄昏、夜晚是 GPT 按白天图改光照，日出由黄昏图调色；wall_dark 本来紫色阴沉，三个时段都是程序乘色（时段调色.py dark）
    wall_happy = {}, wall_dark = {}, mg_grass = {}, mg_grill = {},
}
-- 室内：窗户贴片位置（贴片 assets/time/<key>_win<i>_<period>.png，由 工具/时段调色.py windows 生成）
Backdrop.INDOOR = {
    bg_shop = { windows = { { 218, 86 } } },
    bg_rou = { windows = { { 0, 106 }, { 688, 107 } } },
    bg_ramen = { windows = {} },
    bg_cafe = { windows = {} }, bg_sento = { windows = {} },   -- 11-03 拜访地点（室内，夜里只加灯光暖色；11-06 补登记，daytime 检查发现漏了）
}
-- 室内灯光：夜里轻微暖色（乘法，整体只暗一点点）
Backdrop.LAMP = {
    dawn = { 0.98, 0.97, 0.98 }, day = { 1, 1, 1 }, dusk = { 1, 0.96, 0.90 }, night = { 0.97, 0.90, 0.80 },
}
-- 缺图后备：白天图乘这个颜色（新地点还没出图时；OUTDOOR 里写 fallback = true 就不去找图文件）
Backdrop.FALLBACK = {
    dawn = { 0.95, 0.88, 0.98 }, day = { 1, 1, 1 }, dusk = { 1, 0.78, 0.62 }, night = { 0.42, 0.48, 0.74 },
}

function Backdrop.init(G, now)
    Backdrop.G = G
    if now then Backdrop.now = now end
end
function Backdrop.update(dt) Backdrop.t = Backdrop.t + (dt or 0) end
function Backdrop.is_outdoor(key) return Backdrop.OUTDOOR[key] ~= nil end

local cache = {}
local function load(path)
    if cache[path] == nil then
        cache[path] = love.filesystem.getInfo(path, "file") and Textures.image(path) or false
    end
    return cache[path] or nil
end
-- 该时段的户外整图（day 返回白天图）；缺图返回 nil
function Backdrop.variant(key, period, day_img)
    if period == "day" then return day_img or (Backdrop.G and Backdrop.G.img[key]) end
    local def = Backdrop.OUTDOOR[key]
    if not def then return nil end
    if def.fallback and not def[period] then return nil end   -- 只用乘色后备，不去找不存在的文件
    return load(def[period] or ("assets/time/" .. key .. "_" .. period .. ".png"))
end

function Backdrop.prefetch(key, clock)
    local period=Time.period(clock or Backdrop.now())
    local day=Backdrop.G and Backdrop.G.img[key]
    local images={}
    local function add(im) if im then images[#images+1]=im end end
    if Backdrop.OUTDOOR[key] then add(Backdrop.variant(key,period,day) or day)
    else
        add(day)
        local def=Backdrop.INDOOR[key]
        if def and period~="day" then
            for i in ipairs(def.windows) do add(load("assets/time/"..key.."_win"..i.."_"..period..".png")) end
        end
    end
    return images
end

-- 淡化状态：每个 key 记住当前时段和上一个；刚进入（0.5 秒没画过）直接显示，不淡入
local states = {}
function Backdrop.state(key, clock)
    local p = Time.period(clock or Backdrop.now())
    local s = states[key]
    if not s or Backdrop.t - s.seen > 0.5 then
        s = { from = p, to = p, start = -math.huge }
        states[key] = s
    elseif p ~= s.to then
        s.from, s.to, s.start = s.to, p, Backdrop.t
    end
    s.seen = Backdrop.t
    s.k = math.min(1, math.max(0, (Backdrop.t - s.start) / Backdrop.FADE))
    if s.k >= 1 then s.from = s.to end
    return s
end
function Backdrop.reset() states = {} end

local function lerp3(a, b, k) return { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k } end

local function full(img, r, g, b, a)
    love.graphics.setColor(r, g, b, a)
    Textures.draw(img, 0, 0, 0, 720 / img:getWidth(), 480 / img:getHeight())
end
-- 画一个时段的整层（alpha 用于交叉淡化）
local function layer(key, period, alpha, day)
    if Backdrop.OUTDOOR[key] then
        local img = Backdrop.variant(key, period, day)
        if img then full(img, 1, 1, 1, alpha)
        else local c = Backdrop.FALLBACK[period]; full(day, c[1], c[2], c[3], alpha) end
        return
    end
    local c = Backdrop.LAMP[period] or Backdrop.LAMP.day
    full(day, c[1], c[2], c[3], alpha)
    local def = Backdrop.INDOOR[key]
    if def and period ~= "day" then
        for i, w in ipairs(def.windows) do
            local patch = load("assets/time/" .. key .. "_win" .. i .. "_" .. period .. ".png")
            if patch then
                love.graphics.setColor(c[1], c[2], c[3], alpha)
                Textures.draw(patch, w[1], w[2])
            end
        end
    end
end

function Backdrop.tint(key, clock)
    if not Backdrop.OUTDOOR[key] then return nil end
    local s = Backdrop.state(key, clock)
    return lerp3(Time.CHAR_TINT[s.from], Time.CHAR_TINT[s.to], s.k)
end

function Backdrop.draw(key, clock, day_img)
    local day = day_img or (Backdrop.G and Backdrop.G.img[key])
    if not day then return end
    local s = Backdrop.state(key, clock)
    love.graphics.push("all")
    layer(key, s.from, 1, day)
    if s.k > 0 and s.to ~= s.from then layer(key, s.to, s.k, day) end
    love.graphics.pop()
    love.graphics.setColor(1, 1, 1, 1)
    local out = Backdrop.OUTDOOR[key]
    -- 季节色调 + 粒子（season.lua）：只在户外整图、且不是前景家具局部重画时画；画在角色之前，盖不到脸和后画的 UI
    if out then Season.draw(clock or Backdrop.now(), "outdoor", Backdrop.in_front) end   -- 前景家具局部重画只补色调，不重画粒子
    Time.ambient = out and lerp3(Time.CHAR_TINT[s.from], Time.CHAR_TINT[s.to], s.k) or nil
    Time.prop = out and lerp3(Time.PROP_TINT[s.from], Time.PROP_TINT[s.to], s.k) or nil
    return s
end

-- 按图片找 key（G.img 里的背景，或 register 登记的，如比赛的 bg_rou）；不是登记过的背景返回 nil
local extra = {}
function Backdrop.register(key, img) extra[key] = img end
function Backdrop.key_of(img)
    if not img then return nil end
    for k, v in pairs(extra) do if v == img then return k end end
    local G = Backdrop.G
    if G and G.img then
        if G.img.bg_picnic == img then return "bg_picnic" end
        for k in pairs(Backdrop.OUTDOOR) do if G.img[k] == img then return k end end
        for k in pairs(Backdrop.INDOOR) do if G.img[k] == img then return k end end
    end
end
-- 只有图片的调用处（UI.front、暂停菜单底图）用：登记过的背景走时段，其他照常画
function Backdrop.draw_image(img, clock)
    local key = Backdrop.key_of(img)
    if key then return Backdrop.draw(key, clock, img) end
    full(img, 1, 1, 1, 1)
    love.graphics.setColor(1, 1, 1, 1)
end

function Backdrop.front(key, clock, rects, day_img)
    local ambient, prop = Time.ambient, Time.prop
    Backdrop.in_front = true
    for _, r in ipairs(rects) do
        love.graphics.push("all")
        love.graphics.setScissor(r[1], r[2], r[3], r[4])
        Backdrop.draw(key, clock, day_img)
        love.graphics.pop()
    end
    Backdrop.in_front = false
    Time.ambient, Time.prop = ambient, prop
end
Backdrop.PICNIC_FRONT = { { 0, 343, 720, 137 } }   -- 和 UI.PICNIC_TABLE_Y 一致

return Backdrop

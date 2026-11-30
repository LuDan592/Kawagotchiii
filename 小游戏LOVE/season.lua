-- 季节变化（2026-11-06，作者 11-03 批准）：按游戏时钟的月份分四季（日本原作：3–5 春、6–8 夏、9–11 秋、12–2 冬）。
-- 不画新角色图：只在「背景之后、角色之前」叠一层淡色调 + 代码画的像素小粒子，所以永远盖不到角色的脸，也盖不到后画的 UI。
--   Season.of(clock)            → "spring" | "summer" | "autumn" | "winter"（clock = 游戏时钟 unix 秒，测试里用 G.test_now 固定）
--   Season.label(clock)         → lang key，如 "season.spring"
--   Season.draw(clock[, mode])  → 画色调 + 地面季节层 + 粒子；mode = "home" 或 "outdoor"；
--                                 tint_only = 只补静态部分（色调、冬天地面薄雪、夏天光束），给前景家具局部重画用
--   Season.draw_window(r, clock, time, night) → 家里圆窗：窗洞矩形 r 内画季节景色（window_sky.lua 在 scissor 里、窗框贴片之前调用）
-- 返工（2026-11-06 质检：粒子看不见、春夏分不出）：粒子改成带深色描边的像素小图（2 倍像素格，和背景美术颗粒一致），
-- 同屏约 20–26 个慢慢飘；夏天加斜射阳光 + 闪光；窗外景色按季节变；户外冬天地面盖薄雪。
local Season = {}

local MONTH = { "winter", "winter", "spring", "spring", "spring", "summer", "summer", "summer", "autumn", "autumn", "autumn", "winter" }
function Season.of(clock)
    return MONTH[os.date("*t", math.floor(clock or os.time())).month]
end
function Season.label(clock) return "season." .. Season.of(clock) end

-- 色调：{r,g,b,alpha}。alpha 都很小，叠在已按时段（夜晚）调好的背景上，不会变脏
Season.TINT = {
    spring = { 1.00, 0.78, 0.86, 0.10 },   -- 暖粉
    summer = { 1.00, 0.93, 0.45, 0.08 },   -- 明亮偏黄（夏天另有阳光光束提亮）
    autumn = { 1.00, 0.58, 0.22, 0.13 },   -- 暖橙
    winter = { 0.62, 0.76, 1.00, 0.14 },   -- 冷蓝
}

-- 粒子数量：家里稍少（HUD 面板会盖掉一部分）
Season.COUNT = { home = 30, outdoor = 32 }
Season.SCALE = 3   -- 粒子像素格 = 3 屏幕像素（和 720×480 背景美术的颗粒、草地小花一样大）

-- ==== 像素小图（字符画）：o = 深色描边，f = 主色，h = 高光，. = 透明 ====
local PAL = {
    petal = { o = { 0.84, 0.36, 0.55 }, f = { 1.00, 0.70, 0.80 }, h = { 1.00, 0.92, 0.95 } },
    leaf_red = { o = { 0.50, 0.16, 0.06 }, f = { 0.90, 0.36, 0.12 }, h = { 1.00, 0.62, 0.28 } },
    leaf_yel = { o = { 0.58, 0.34, 0.04 }, f = { 0.98, 0.74, 0.16 }, h = { 1.00, 0.92, 0.52 } },
    leaf_brn = { o = { 0.42, 0.20, 0.08 }, f = { 0.78, 0.44, 0.18 }, h = { 0.94, 0.66, 0.34 } },
    snow = { o = { 0.46, 0.64, 0.90 }, f = { 1, 1, 1 }, h = { 1, 1, 1 } },   -- 浅蓝边：亮背景上也看得见
    spark = { o = { 1.00, 0.72, 0.18 }, f = { 1.00, 0.96, 0.62 }, h = { 1, 1, 1 } },
}
local SHAPES = {
    petal_a = { pal = "petal", ".o.o.", "offfo", "ofhfo", ".ofo.", "..o.." },     -- 樱花瓣（尖端有缺口）
    petal_b = { pal = "petal", ".oo..", "offo.", ".ofho", "..oo." },              -- 侧翻
    leaf_r = { pal = "leaf_red", "...oo", "..ofo", ".offo", "ohfo.", "oo..." },
    leaf_y = { pal = "leaf_yel", "..o..", ".ofo.", "offfo", ".ohfo", "..oo.", "...o." },
    leaf_b = { pal = "leaf_brn", ".oo..", "offo.", "ofhfo", ".offo", "..oo." },
    snow_a = { pal = "snow", ".oo.", "offo", "offo", ".oo." },
    snow_b = { pal = "snow", "..o..", ".ofo.", "offfo", ".ofo.", "..o.." },
    spark = { pal = "spark", "..o..", "..f..", "ofhfo", "..f..", "..o.." },
}
local SET = {
    spring = { "petal_a", "petal_b" },
    autumn = { "leaf_r", "leaf_y", "leaf_b" },
    winter = { "snow_a", "snow_b" },
}

-- 所有小图拼进一张图集（一张贴图 + Quad），连续画的粒子能自动合批，不增加 draw call
local atlas, sprites
local function build_atlas()
    local names = {}
    for name in pairs(SHAPES) do names[#names + 1] = name end
    table.sort(names)
    local W, H = 0, 0
    for _, name in ipairs(names) do W = W + #SHAPES[name][1] + 1; H = math.max(H, #SHAPES[name]) end
    local data = love.image.newImageData(W, H)   -- 默认全透明
    sprites = {}
    local x = 0
    for _, name in ipairs(names) do
        local def = SHAPES[name]
        local pal = PAL[def.pal]
        local w, h = #def[1], #def
        for yy = 1, h do
            for xx = 1, w do
                local c = pal[def[yy]:sub(xx, xx)]
                if c then data:setPixel(x + xx - 1, yy - 1, c[1], c[2], c[3], 1) end
            end
        end
        sprites[name] = { x = x, w = w, h = h }
        x = x + w + 1
    end
    atlas = love.graphics.newImage(data)
    atlas:setFilter("nearest", "nearest")
    for _, sp in pairs(sprites) do sp.quad = love.graphics.newQuad(sp.x, 0, sp.w, sp.h, W, H) end
end
local function sprite(name)
    if not atlas then build_atlas() end
    return sprites[name]
end

-- 确定性伪随机：粒子 i 的固定参数，位置只由时间决定，无状态、不消耗游戏随机序列
local function hash(i, k)
    local v = math.sin(i * 12.9898 + k * 78.233) * 43758.5453
    return v - math.floor(v)
end

local function stamp(name, x, y, alpha, flip, k)
    local s = sprite(name)
    k = k or Season.SCALE
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(atlas, s.quad, math.floor(x), math.floor(y), 0, flip and -k or k, k, flip and s.w or 0, 0)
end

-- 飘落类：春花瓣（斜飘、翻面）、秋叶（大摇摆、翻面）、冬雪（慢、几乎直落）
local FALL = { spring = 20, autumn = 26, winter = 16 }
local SWAY = { spring = 20, autumn = 30, winter = 7 }
local DRIFT = { spring = 14, autumn = 8, winter = 3 }   -- 每秒横移（风）
local function falling(season, i, t, W, H)
    local ph, sp, x0 = hash(i, 1), hash(i, 2), hash(i, 3)
    local fall = FALL[season] + sp * 12
    local span = H + 24
    local cycle = span / fall
    local u = ((t + ph * cycle) % cycle) / cycle   -- 0..1
    local y = -12 + u * span
    local x = (x0 * (W + 40) + math.sin(t * (0.6 + sp * 0.5) + ph * 6.28) * SWAY[season]
        + DRIFT[season] * (t + ph * cycle)) % (W + 40) - 20
    local fade = math.min(1, u * 14, (1 - u) * 14)
    local set = SET[season]
    local name = set[i % #set + 1]
    local flip = false
    if season == "spring" then
        local turn = math.sin(t * (1.6 + sp) + ph * 9)
        name = turn > 0.3 and "petal_b" or "petal_a"; flip = turn < -0.4
    elseif season == "autumn" then
        flip = math.sin(t * (1.2 + sp) + ph * 9) > 0
    end
    stamp(name, x, y, 0.95 * fade, flip)
end

-- 夏天：右上角暖光晕 + 斜射的几道阳光（很淡的长条四边形）+ 原地闪烁的小星光
local function summer(t, W, H, n, tint_only, sun)
    local pulse = 0.5 + 0.5 * math.sin(t * 0.7)
    for k = 1, 4 do
        love.graphics.setColor(1, 0.95, 0.62, (0.07 + 0.02 * pulse) * (5 - k) / 4 * sun)
        love.graphics.circle("fill", W - 30, -10, 60 + k * 45, 40)
    end
    -- 整体提亮一点（加法混合，比盖一层黄色干净）
    love.graphics.setBlendMode("add")
    love.graphics.setColor(0.07 * sun, 0.06 * sun, 0.0, 1)
    love.graphics.rectangle("fill", 0, 0, W, H)
    local beams = { { 520, 80, 0.16 }, { 370, 50, 0.12 }, { 230, 64, 0.09 } }
    for j, b in ipairs(beams) do
        local a = b[3] * (0.8 + 0.2 * math.sin(t * 0.5 + j * 1.7)) * sun
        love.graphics.setColor(a, a * 0.92, a * 0.55, 1)
        local x, w = b[1], b[2]
        love.graphics.polygon("fill", x + 260, -10, x + 260 + w, -10, x - 120 + w * 2, H + 10, x - 120, H + 10)
    end
    love.graphics.setBlendMode("alpha")
    if tint_only then return end
    for i = 1, n do
        local ph, sp = hash(i, 1), hash(i, 2)
        local x, y = 30 + hash(i, 3) * (W - 60), 20 + hash(i, 4) * (H - 60)
        local a = math.sin(t * (0.9 + sp * 0.8) + ph * 6.28)
        if a > 0.15 then stamp("spark", x, y, math.min(1, a * 1.4), false) end
    end
end

-- 户外地面季节层（静态、确定性；一张 360×120 小图放大 2 倍铺在画面下半部分）：
--   冬 = 越往下越白的薄雪 + 白色雪点；秋 = 草地上零星红橙黄落叶点；春 = 零星粉色花瓣点；夏 = 无
local GROUND = {
    winter = { ramp = 0.34, rate = 0.10, colors = { { 1, 1, 1 }, { 1, 1, 1 }, { 0.82, 0.9, 1 } } },
    autumn = { ramp = 0, rate = 0.03, colors = { { 0.88, 0.36, 0.12 }, { 0.96, 0.70, 0.16 }, { 0.70, 0.26, 0.10 } } },
    spring = { ramp = 0, rate = 0.025, colors = { { 1.00, 0.70, 0.80 }, { 0.92, 0.50, 0.66 } } },
}
local grounds = {}
local function ground(season, W, H)
    local def = GROUND[season]
    if not def then return end
    if not grounds[season] then
        local w, h = 360, 120
        local data = love.image.newImageData(w, h)
        for y = 0, h - 1 do
            local ramp = (y / (h - 1)) ^ 1.4
            for x = 0, w - 1 do
                local a, c = def.ramp * ramp, { 1, 1, 1 }
                local cx, cy = math.floor(x / 2), math.floor(y / 2)   -- 2×2 小格 = 屏幕上 4×4 的点，不是细碎噪点
                if hash(cx + cy * 997, 11) > 1 - def.rate * (0.3 + ramp) then
                    a = 0.92
                    c = def.colors[math.floor(hash(cx * 7 + cy * 3, 5) * #def.colors) + 1]
                end
                data:setPixel(x, y, c[1], c[2], c[3], a)
            end
        end
        grounds[season] = love.graphics.newImage(data)
        grounds[season]:setFilter("nearest", "nearest")
    end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(grounds[season], 0, H - 240, 0, W / 360, 2)
end

function Season.draw(clock, mode, tint_only)
    if Season.off then return end   -- daytime 测试量时段光线像素时关掉季节层
    local season = Season.of(clock)
    local W, H = 720, 480
    love.graphics.push("all")
    love.graphics.setBlendMode("alpha")
    local tn = Season.TINT[season]
    love.graphics.setColor(tn[1], tn[2], tn[3], tn[4])
    love.graphics.rectangle("fill", 0, 0, W, H)
    if mode ~= "home" then ground(season, W, H) end
    local t = love.timer and love.timer.getTime() or 0
    local n = Season.COUNT[mode or "outdoor"] or 20
    if season == "summer" then
        -- 阳光只在白天：5–8 点渐强、16–19 点渐弱，夜里只剩星光点（像萤火）
        local d = os.date("*t", math.floor(clock or os.time()))
        local h = d.hour + d.min / 60
        local sun = math.max(0, math.min(1, (h - 5) / 3, (19 - h) / 3))
        summer(t, W, H, math.floor(n * 0.7), tint_only, sun)
    elseif not tint_only then
        for i = 1, n do falling(season, i, t, W, H) end
    end
    love.graphics.pop()
    love.graphics.setColor(1, 1, 1, 1)
end

-- ==== 家里圆窗：窗洞里的季节景色 ====
-- 像素圆团（2px 一行），先描边再填色，再点高光
local function blob(cx, cy, rad, edge, fill, hi)
    for _, pass in ipairs({ { edge, 2 }, { fill, 0 } }) do
        love.graphics.setColor(pass[1][1], pass[1][2], pass[1][3], 1)
        local rr = rad + pass[2]
        for dy = -rr, rr - 1, 2 do
            local yy = dy + 1
            local half = math.floor(math.sqrt(math.max(0, rr * rr - yy * yy)) / 2 + 0.5) * 2
            if half > 0 then love.graphics.rectangle("fill", math.floor(cx - half), math.floor(cy + dy), half * 2, 2) end
        end
    end
    if hi then
        love.graphics.setColor(hi[1], hi[2], hi[3], 1)
        love.graphics.rectangle("fill", math.floor(cx - rad * 0.4), math.floor(cy - rad * 0.5), 4, 2)
    end
end

local TREES = {
    spring = { edge = { 0.80, 0.38, 0.55 }, fill = { 1.00, 0.74, 0.84 }, hi = { 1, 0.94, 0.96 }, dots = { 0.92, 0.48, 0.66 } },
    autumn = { edge = { 0.56, 0.20, 0.06 }, fill = { 0.94, 0.48, 0.14 }, hi = { 1.00, 0.80, 0.30 }, dots = { 0.80, 0.22, 0.12 } },
    winter = { edge = { 0.66, 0.78, 0.94 }, fill = { 1, 1, 1 }, hi = { 0.88, 0.94, 1 }, dots = { 0.80, 0.88, 1 } },
    summer = { edge = { 0.12, 0.42, 0.18 }, fill = { 0.30, 0.70, 0.26 }, hi = { 0.62, 0.88, 0.36 }, dots = { 0.20, 0.55, 0.22 } },
}

local function sunflower(x, y)
    love.graphics.setColor(0.24, 0.52, 0.18, 1)
    love.graphics.rectangle("fill", math.floor(x) - 1, math.floor(y), 2, 24)
    blob(x, y, 6, { 0.80, 0.50, 0.04 }, { 1.00, 0.82, 0.14 })
    love.graphics.setColor(0.48, 0.26, 0.10, 1)
    love.graphics.rectangle("fill", math.floor(x) - 2, math.floor(y) - 2, 4, 4)
end

function Season.draw_window(r, clock, time, night)
    if Season.off then return end
    local season = Season.of(clock)
    night = night or 0
    local tr = TREES[season]
    local x0, y0, w, h = r[1], r[2], r[3], r[4]
    time = time or 0
    love.graphics.push("all")
    love.graphics.setBlendMode("alpha")
    if season == "winter" then   -- 冬天天空泛白（夜里不提亮天空）
        love.graphics.setColor(0.92, 0.95, 1, 0.30 * (1 - night))
        love.graphics.rectangle("fill", x0, y0, w, h)
    elseif season == "summer" then   -- 夏天天空更亮更蓝
        love.graphics.setColor(0.55, 0.85, 1, 0.16 * (1 - night))
        love.graphics.rectangle("fill", x0, y0, w, h)
    end
    -- 窗下沿一排树冠（盖住原图远处树丛），确定性排布
    local base = y0 + h
    local n = math.max(5, math.floor(w / 22))
    for i = 0, n do
        local cx = x0 + (i + 0.5) * w / n + (hash(i, 21) - 0.5) * 8
        local rad = 10 + math.floor(hash(i, 22) * 4) * 2
        blob(cx, base - 10 - hash(i, 23) * 10, rad, tr.edge, tr.fill, tr.hi)
    end
    -- 树冠上的小点（花 / 叶 / 雪的颗粒感）
    love.graphics.setColor(tr.dots[1], tr.dots[2], tr.dots[3], 1)
    for i = 1, math.floor(w / 6) do
        local x = x0 + hash(i, 31) * w
        local y = base - 4 - hash(i, 32) * 26
        love.graphics.rectangle("fill", math.floor(x / 2) * 2, math.floor(y / 2) * 2, 2, 2)
    end
    if season == "winter" then   -- 窗下积雪 + 窗外小雪
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.rectangle("fill", x0, base - 6, w, 6)
        for i = 1, 10 do
            local y = y0 + ((hash(i, 41) * h) + time * 14) % h
            local x = x0 + (hash(i, 42) * w + math.sin(time + i) * 4) % w
            stamp("snow_a", x, y, 1, false, 2)
        end
    elseif season == "spring" then   -- 窗外飘的花瓣
        for i = 1, 6 do
            local y = y0 + ((hash(i, 41) * h) + time * 12) % h
            local x = x0 + (hash(i, 42) * w + time * 8) % w
            stamp("petal_a", x, y, 1, false, 2)
        end
    elseif season == "autumn" then   -- 窗外飘的落叶
        for i = 1, 5 do
            local y = y0 + ((hash(i, 41) * h) + time * 16) % h
            local x = x0 + (hash(i, 42) * w + math.sin(time * 0.8 + i) * 8) % w
            stamp(i % 2 == 0 and "leaf_y" or "leaf_r", x, y, 1, i % 2 == 0, 2)
        end
    else   -- 夏天：窗下一排向日葵
        for i = 1, 3 do sunflower(x0 + w * (i * 0.25) + (hash(i, 51) - 0.5) * 10, base - 30 + hash(i, 52) * 6) end
    end
    if night > 0 then   -- 夜里窗外景色跟天空一起暗下去
        love.graphics.setColor(0.10, 0.13, 0.30, 0.6 * night)   -- 只压窗下沿景色那一条，天空本身已是夜景
        love.graphics.rectangle("fill", x0, base - 46, w, 46)
    end
    love.graphics.pop()
    love.graphics.setColor(1, 1, 1, 1)
end

return Season

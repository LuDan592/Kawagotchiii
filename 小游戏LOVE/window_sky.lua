local Textures = require("textures")
local Season = require("season")
-- 窗外天空随时间和天气变化（g2，2026-10-25 作者：「窗外天气没有根据早晚变化」）。
--
-- 做法：背景照常画 → 窗户玻璃范围内画天空（早晨/白天/傍晚/夜晚，按游戏时钟交叉过渡）+ 雨/雪 →
-- 再盖一张「窗框贴片」（背景里窗户那一块，玻璃处挖空透明），窗框十字、窗沿都还是背景原图。
-- 夜里/傍晚整个房间轻微调色（multiply），天空本身不再调。
--
-- ==== 给其他家（g3：小八的洞窟、乌萨奇的家）登记窗户的格式 ====
--   WindowSky.register("<homes.lua 里的 bg>", {
--       patch = "assets/window/<背景>_window.png",  -- 窗框贴片：用 工具/窗户遮罩.py 从背景生成
--       x = 305, y = 2,                             -- 贴片左上角在 720×480 画面里的位置
--       sky = { x, y, w, h },                       -- 玻璃外接矩形（天空画在这里，被贴片盖住窗框）
--   })
--   生成贴片（木头窗框加 FRAME=warm）：python3 工具/窗户遮罩.py 小游戏LOVE/assets/<背景>.png 小游戏LOVE/assets/window/<背景>_window.png
--             x0 y0 x1 y1 [玻璃里的种子点 x,y ...]   （每块被窗框隔开的玻璃给一个种子点）
--   脚本最后一行打印的 { patch=…, x=…, y=…, sky={…} } 就是登记表内容。
--   多个窗户：def 可以是数组 { {patch=…}, {patch=…} }。
--   画：WindowSky.draw_bg(背景图, "<背景 key>", 现在的 unix 时间, 动画秒数)。没登记窗户的背景照常画、只调房间色。
local S = {}

S.WINDOWS = {
    -- 键 = homes.lua 里每个家的 bg（g3 三个家）；洞窟没有窗，只做房间调色
    bg_home_chiikawa = { patch = "assets/window/bg_home_window.png", x = 305, y = 2, sky = { 313, 8, 159, 135 } },
    bg_home_usagi = { patch = "assets/window/bg_home_usagi_window.png", x = 308, y = 12, sky = { 313, 23, 151, 127 } },
}
function S.register(key, def) S.WINDOWS[key] = def end

-- 时段跟 daytime.lua（g7 Time.period）一致：dawn 5–7 早晨、day 7–16 白天、dusk 16–19 傍晚、night 19–5 夜晚；
-- 每个分界前后各 0.5 小时交叉过渡（窗外天色不会一下跳变）。
local Time = require("daytime")
S.NAME = { dawn = "morning", day = "day", dusk = "evening", night = "night" }
local st_ = Time.STARTS
S.KEYS = {
    { 0, "night" }, { st_.dawn - 0.5, "night" }, { st_.dawn + 0.5, "morning" }, { st_.day - 0.5, "morning" },
    { st_.day + 0.5, "day" }, { st_.dusk - 0.5, "day" }, { st_.dusk + 0.5, "evening" }, { st_.night - 0.5, "evening" },
    { st_.night + 0.5, "night" }, { 24, "night" },
}
-- 房间调色（multiply）：白天不变；傍晚微暖；夜里偏蓝暗一点（不要暗到看不清角色脚下）
S.ROOM = { morning = { 1, 0.97, 0.94 }, day = { 1, 1, 1 }, evening = { 1, 0.9, 0.8 }, night = { 0.66, 0.7, 0.88 } }

local images = {}
local function image(path)
    if images[path] == nil then
        images[path] = love.filesystem.getInfo(path, "file") and Textures.image(path) or false
    end
    return images[path] or nil
end

-- 每天的天气：按日期固定（同一天进出家里不会变），12–2 月下雨改下雪。
-- 晴 55% / 多云 25% / 雨（雪）20%。游戏追加，不是原作设定。
function S.weather(t)
    local d = os.date("*t", t)
    local seed = (d.year * 372 + d.month * 31 + d.day) * 2654435761 % 4294967296
    local r = (seed % 1000) / 1000
    if r < 0.55 then return "sunny" end
    if r < 0.80 then return "cloudy" end
    return (d.month == 12 or d.month <= 2) and "snow" or "rain"
end

-- 返回当前天空：a, b 两个画面名和 b 的权重 k（0..1），以及房间调色
function S.state(t)
    local d = os.date("*t", t)
    local h = d.hour + d.min / 60 + d.sec / 3600
    local a, b, k = "day", "day", 0
    for i = 1, #S.KEYS - 1 do
        local p, q = S.KEYS[i], S.KEYS[i + 1]
        if h >= p[1] and h < q[1] then
            a, b = p[2], q[2]
            k = (h - p[1]) / (q[1] - p[1])
            break
        end
    end
    if a == b then k = 0 end
    local ra, rb = S.ROOM[a], S.ROOM[b]
    local room = { ra[1] + (rb[1] - ra[1]) * k, ra[2] + (rb[2] - ra[2]) * k, ra[3] + (rb[3] - ra[3]) * k }
    local night = (a == "night" and 1 - k or 0) + (b == "night" and k or 0)
    return { a = a, b = b, k = k, room = room, night = night, weather = S.weather(t), hour = h }
end

-- 天空画面：assets/window/sky_<名字>.png；阴天/雨天的白天用 sky_cloudy / sky_rain
local function sky_image(name, weather)
    if name == "day" and (weather == "cloudy" or weather == "rain" or weather == "snow") then
        return image("assets/window/sky_" .. (weather == "cloudy" and "cloudy" or "rain") .. ".png")
            or image("assets/window/sky_day.png")
    end
    return image("assets/window/sky_" .. name .. ".png")
end

-- 缺天空图时的简单色带后备（测试/美术未到位时用）
local FALLBACK = {
    morning = { { 1, 0.85, 0.8 }, { 1, 0.95, 0.8 } }, day = { { 0.45, 0.76, 0.99 }, { 0.75, 0.9, 1 } },
    evening = { { 0.95, 0.55, 0.45 }, { 1, 0.75, 0.4 } }, night = { { 0.1, 0.13, 0.3 }, { 0.2, 0.24, 0.45 } },
}
local function draw_panel(name, weather, r, alpha)
    local img = sky_image(name, weather)
    if img then
        -- 盖满玻璃矩形（等比放大、底边对齐：远处树丛在窗户下沿，多出来的天空在上面裁掉）
        local k = math.max(r[3] / img:getWidth(), r[4] / img:getHeight())
        love.graphics.setColor(1, 1, 1, alpha)
        Textures.draw(img, r[1] + r[3] / 2, r[2] + r[4], 0, k, k, img:getWidth() / 2, img:getHeight())
        return
    end
    local c = FALLBACK[name] or FALLBACK.day
    for i = 0, 5 do
        local t = i / 5
        love.graphics.setColor(c[1][1] + (c[2][1] - c[1][1]) * t, c[1][2] + (c[2][2] - c[1][2]) * t,
            c[1][3] + (c[2][3] - c[1][3]) * t, alpha)
        love.graphics.rectangle("fill", r[1], r[2] + r[4] * i / 6, r[3], r[4] / 6 + 1)
    end
end

-- 雨丝 / 雪花（确定性：只看时间，不用随机序列）
local function draw_precip(kind, r, time)
    if kind == "rain" then
        love.graphics.setColor(0.82, 0.88, 1, 0.75)
        love.graphics.setLineWidth(1.5)
        for i = 0, 22 do
            local x = r[1] + (i * 37.3) % r[3]
            local y = r[2] + ((i * 53.7) + time * 260) % (r[4] + 20) - 10
            love.graphics.line(x, y, x - 3, y + 9)
        end
        love.graphics.setLineWidth(1)
    elseif kind == "snow" then
        love.graphics.setColor(1, 1, 1, 0.92)
        for i = 0, 18 do
            local y = r[2] + ((i * 41.9) + time * 22) % (r[4] + 8) - 4
            local x = r[1] + (i * 29.1 + math.sin(time * 1.3 + i) * 6) % r[3]
            love.graphics.rectangle("fill", math.floor(x), math.floor(y), 3, 3)
        end
    end
end

local function windows(key)
    local w = S.WINDOWS[key]
    if not w then return {} end
    if w.patch then return { w } end
    return w
end

-- 背景 + 窗外天空 + 房间调色。t：unix 时间（游戏时钟）；time：动画秒数（雨雪飘动）
function S.draw_bg(bg, key, t, time)
    local st = S.state(t)
    love.graphics.setColor(st.room[1], st.room[2], st.room[3], 1)
    Textures.draw(bg, 0, 0, 0, 720 / bg:getWidth(), 480 / bg:getHeight())
    for _, w in ipairs(windows(key)) do
        local patch = image(w.patch)
        if patch then
            local r = w.sky
            love.graphics.push("all")
            love.graphics.setScissor(r[1], r[2], r[3], r[4])
            draw_panel(st.a, st.weather, r, 1)
            if st.k > 0 then draw_panel(st.b, st.weather, r, st.k) end
            -- 夜里阴雨天：盖一层暗云遮住星星
            if st.night > 0 and st.weather ~= "sunny" then
                love.graphics.setColor(0.2, 0.23, 0.33, 0.55 * st.night)
                love.graphics.rectangle("fill", r[1], r[2], r[3], r[4])
            end
            draw_precip(st.weather, r, time or 0)
            -- 季节景色（春樱花树/夏向日葵/秋红叶/冬积雪），仍在玻璃 scissor 里，之后窗框贴片盖上去（season.lua）
            Season.draw_window(r, t, time or 0, st.night)
            love.graphics.pop()
            love.graphics.setColor(st.room[1], st.room[2], st.room[3], 1)
            Textures.draw(patch, w.x, w.y)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
    return st
end

return S

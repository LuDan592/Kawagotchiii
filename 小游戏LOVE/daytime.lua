-- 一天的时段（g7，2026-10-25 作者：「不同时间段的外出背景是不同的：夜空和白天、黄昏、日出的区别」）。
--
-- ■ 对外 API（其他分支只用这几个）：
--   Time.period(clock)   → "dawn" | "day" | "dusk" | "night"
--                          clock = unix 秒（游戏时钟 main.lua now()，含测试偏移），按本地钟点：
--                          dawn 5:00–6:59，day 7:00–15:59，dusk 16:00–18:59，night 19:00–4:59
--   Time.is_night(clock) → period == "night"（看星星等「只在晚上」的活动都用它）
--   Time.hour(clock)     → 带小数的钟点 0..24
--   Time.CHAR_TINT[p]    → 该时段户外角色的轻微调色（每个通道最多降 10%，通道之间差不超过 10%：白仍是白、乌萨奇仍是黄）
--   Time.ambient         → 当前帧的环境调色（Backdrop.draw 画户外背景时设置，love.draw 每帧开头清空）；
--                          Anim/UI.char 没传 tint 时用它，角色跟背景同一光线、不像贴上去的
--   Time.apply(r,g,b,a)  → love.graphics.setColor 乘上环境调色（怪物、道具等自己 setColor 的地方用）
local Time = {}

Time.PERIODS = { "dawn", "day", "dusk", "night" }
-- 每个时段的开始钟点（含），按顺序首尾相接
Time.STARTS = { dawn = 5, day = 7, dusk = 16, night = 19 }

function Time.hour(clock)
    local d = os.date("*t", math.floor(clock or os.time()))
    return d.hour + d.min / 60 + d.sec / 3600
end

function Time.period(clock)
    local h = os.date("*t", math.floor(clock or os.time())).hour
    if h >= 19 or h < 5 then return "night" end
    if h < 7 then return "dawn" end
    if h < 16 then return "day" end
    return "dusk"
end

function Time.bedtime(clock)
    local h=Time.hour(clock); return h>=22 or h<6
end
function Time.next_bedtime(clock)
    local date = os.date("*t", clock)
    if date.hour >= 22 then date.day = date.day + 1 end
    date.hour, date.min, date.sec, date.isdst = 22, 0, 0, nil
    return os.time(date)
end
function Time.hunt_allowed(clock) return not Time.is_night(clock) and Time.hour(clock)>=6 end
function Time.is_night(clock) return Time.period(clock) == "night" end

-- 角色调色：只是轻轻跟着光线走（作者 认角色颜色，绝不压太暗）
-- 2026-10-26 fix-nighttint：原来夜里 0.86/0.88/1.00（红绿降、蓝不降）把白色压成淡紫、乌萨奇的黄压成灰
-- （黄靠「蓝比红绿低」，蓝不降红绿降就把这个差抹平了）。改成整体只暗一点 + 很轻的冷/暖偏：
-- 夜里白 254→234/236/244（微冷的白），乌萨奇黄 253/245/200→233/228/192（仍是黄）。
Time.CHAR_TINT = {
    dawn  = { 0.98, 0.97, 1.00 },
    day   = { 1, 1, 1 },
    dusk  = { 1.00, 0.95, 0.90 },
    night = { 0.92, 0.93, 0.96 },
}

-- 场景道具（书摊、杂草、橡果、野餐篮）：和背景同样暗，不受 15% 限制（它们本来就该是背景的一部分）
Time.PROP_TINT = {
    dawn  = { 0.95, 0.90, 0.97 },
    day   = { 1, 1, 1 },
    dusk  = { 1.00, 0.82, 0.70 },
    night = { 0.55, 0.60, 0.82 },
}

Time.ambient, Time.prop = nil, nil
local function apply(t, r, g, b, a)
    if t then r, g, b = r * t[1], g * t[2], b * t[3] end
    love.graphics.setColor(r, g, b, a or 1)
end
function Time.apply(r, g, b, a) apply(Time.ambient, r, g, b, a) end
--   Time.apply_prop(r,g,b,a) → 同上，用道具调色（Time.prop）
function Time.apply_prop(r, g, b, a) apply(Time.prop, r, g, b, a) end

return Time

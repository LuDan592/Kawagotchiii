local Textures = require("textures")
-- 在家吃的东西（g2，2026-10-25 作者：只有拉面包子太少、没有对应吃的动作）。
-- 都是原作里出现过的食物（资料/官方设定调研.md）：肉包、拉面郎的拉面、かためのプリン、ホットケーキ、
-- おにぎり、どら焼き（第 6 话）、ショートケーキ。价格和数值是游戏设定（游戏追加），不是原作数据。
--
-- 吃法 style：
--   hand  = 双手捧着咬：通用「空手捧在胸前」8 帧 + 食物图按帧画在手里，咬一口换一阶段（完整→咬过→剩一点）
--   spoon = 盘子捧在手里，咬的帧把勺子（盛着一口）送到嘴边（布丁）
--   fork  = 同上，叉子叉着一块（松饼，切一块吃）
--   ramen = 角色自己的吃拉面真图（三只都有）
-- 包子：吉伊（8 帧）、小八（22 帧）有手拿包子的专用真图就用专用图（bun_clip="eat"）；乌萨奇用通用捧手 + 包子图。
local F = {}

F.list = {
    { id="bun",     name="food.bun",     hunger=30, happy=5,  cost=0,  msg="food.bun.msg",     style="hand",
      stages={"assets/bigbun0.png","assets/bigbun1.png","assets/bigbun2.png"}, size=1.0, bun_clip="eat" },
    { id="ramen",   name="food.ramen",   hunger=60, happy=15, cost=10, msg="food.ramen.msg",   style="ramen",
      icon="assets/ramen.png", stages={"assets/ramen.png","assets/ramen.png","assets/ramen.png"} },   -- stages 只给穿衣后备（碗端在胸前）用
    { id="onigiri", name="food.onigiri", hunger=25, happy=6,  cost=3,  msg="food.onigiri.msg", style="hand", size=0.9 },
    { id="dorayaki",name="food.dorayaki",hunger=22, happy=12, cost=5,  msg="food.dorayaki.msg",style="hand", size=0.95 },
    { id="pudding", name="food.pudding", hunger=15, happy=18, cost=6,  msg="food.pudding.msg", style="spoon", size=1.1 },
    { id="hotcake", name="food.hotcake", hunger=35, happy=14, cost=8,  msg="food.hotcake.msg", style="fork",  size=1.2 },
    { id="cake",    name="food.cake",    hunger=15, happy=22, cost=9,  msg="food.cake.msg",    style="hand", size=0.95 },
}
for _, f in ipairs(F.list) do
    F[f.id] = f
    f.img = f.id                       -- 兼容旧字段：外出拉面店仍按 img=="ramen" 判断
    if not f.stages and f.style ~= "ramen" then
        f.stages = {}
        for k = 1, 3 do f.stages[k] = "assets/food/" .. f.id .. "_" .. k .. ".png" end
    end
    if f.style == "spoon" or f.style == "fork" then f.tool = "assets/food/" .. f.id .. "_tool.png" end
    f.icon = f.icon or (f.stages and f.stages[1])
end

local cache = {}
function F.image(path)
    if not path then return nil end
    if cache[path] == nil then
        cache[path] = love.filesystem.getInfo(path, "file") and Textures.image(path) or false
    end
    return cache[path] or nil
end
-- 菜单小图标
function F.icon(f) return F.image(f.icon) end
-- 这道菜的所有图都在才上菜单（美术没到位的不上架）
function F.ready(f)
    if f.style == "ramen" then return true end
    for _, p in ipairs(f.stages) do if not F.image(p) then return false end end
    return not f.tool or F.image(f.tool) ~= nil
end
function F.available()
    local out = {}
    for _, f in ipairs(F.list) do if F.ready(f) then out[#out+1] = f end end
    return out
end

-- 通用捧手 8 帧，播两遍＝咬两口：第 1 遍 1–3 帧完整、第 4 帧咬下去后是「咬过」，
-- 第 2 遍 1–3 帧仍是「咬过」、第 4 帧以后「剩一点」。
F.HOLD_PASSES = 2
F.BITE_FRAME = 4
function F.stage(index, nframes)
    local pass = math.floor((index-1) / nframes)
    local k = (index-1) % nframes + 1
    return math.min(3, 1 + pass + (k >= F.BITE_FRAME and 1 or 0))
end

-- 手的位置（原图像素，捧手帧画布左上角为原点），格式见 draw_in_hands。由 工具/捧手锚点.py 量出，换图要重量。
F.HANDS = require("food_hands")

-- 吃哪个动作：返回 action 名
-- outfit：正穿着的服装图（没穿为 nil）。穿着有专用捧手帧的衣服时，除拉面外都用 hold（衣服不会在吃饭时消失）。
function F.action(c, f, outfit)
    if f.style == "ramen" then return "ramen" end
    -- 服装捧手帧要有登记的手位置（food_hands.lua）才用；否则优先使用角色原版吃饭动作。
    local oh = outfit and c.outfit_hold and c.outfit_hold[outfit]
    if oh and F.HANDS[oh.key] then return "hold" end
    local bun = f.bun_clip and c.anim[f.bun_clip]
    if bun and (bun.real or bun.retired) then return f.bun_clip end
    if c.anim.hold and c.anim.hold.real then return "hold" end
    return "eat"
end

-- 在屏幕坐标画一份食物：(x, y) 是食物底边中点，width 是屏幕上的宽度
-- 同一种食物的三个阶段用同一个比例（按第 1 阶段＝完整的宽度算），咬过的小块才会真的变小
function F.draw_food(f, stage, x, y, width, flip, alpha)
    local food, whole = F.image(f.stages and f.stages[stage]), F.image(f.stages and f.stages[1])
    if not (food and whole) then return end
    local s = width / whole:getWidth()
    love.graphics.setColor(1, 1, 1, alpha or 1)
    Textures.draw(food, x, y, 0, s * (flip and -1 or 1), s, food:getWidth()/2, food:getHeight())
end

-- 画手里的食物（在角色身体之后画，盖在手心上）。
-- img/index：当前帧和播放序号（第几遍决定咬到哪一阶段）；x,y：画布底边中点在屏幕上的位置；sx,sy：带翻转的缩放。
-- hands[k] = { x=, y=, w=, h=[, mouth={x,y}] }（原图像素，food_hands.lua）：食物底边中点放 (x,y)，
-- 宽不超过 w、高不超过 h（平时食物顶不盖住嘴）。同一套帧里食物大小固定（取各帧限制的最小值），只跟着手移动。
local fit_cache = setmetatable({}, { __mode = "k" })
local function fit_width(hands, f)
    local first = F.image(f.stages[1])
    if not first then return 0 end
    local per = fit_cache[hands]
    if not per then per = {}; fit_cache[hands] = per end
    if not per[f] then
        local aspect = first:getWidth() / first:getHeight()
        local wmin = math.huge
        for _, h in ipairs(hands) do
            if not h.mouth then wmin = math.min(wmin, h.w * (f.size or 1), h.h * aspect) end
            -- 个别套装张嘴时下唇更低，显式上限也要参与整套固定食物尺寸。
            if h.fit_h then wmin = math.min(wmin, h.fit_h * aspect) end
        end
        per[f] = wmin
    end
    return per[f]
end
function F.draw_in_hands(f, hands, img, index, nframes, x, y, sx, sy, alpha)
    if not (f and hands) then return end
    local k = (index-1) % nframes + 1
    local h = hands[k]
    if not h then return end
    local stage = F.stage(index, nframes)
    local fx, fy = x + (h.x - img:getWidth()/2) * sx, y + (h.y - img:getHeight()) * sy
    local width = fit_width(hands, f) * math.abs(sy)
    F.draw_food(f, stage, fx, fy, width, sx < 0, alpha)
    -- 手的前景层：两只手画在食物前面（食物在手里，不是悬空，2026-10-26）
    local hand = h.hand and F.image(h.hand)
    if hand then
        love.graphics.setColor(1, 1, 1, alpha or 1)
        Textures.draw(hand, x, y, 0, sx, sy, hand:getWidth()/2, hand:getHeight())
    end
    -- 勺子/叉子：送到嘴边的帧，从盘子上方斜伸到嘴边（工具图：柄在左下、头在右上）
    if f.tool and h.mouth then
        local tool = F.image(f.tool)
        local first = F.image(f.stages[1])
        if tool and first then
            local mx, my = x + (h.mouth[1] - img:getWidth()/2) * sx, y + (h.mouth[2] - img:getHeight()) * sy
            local px = fx + width * 0.28 * (sx < 0 and -1 or 1)
            local py = fy - width / first:getWidth() * first:getHeight() * 0.7
            local len = math.sqrt((mx-px)^2 + (my-py)^2)
            local ts = math.max(len, width * 0.45) / math.sqrt(tool:getWidth()^2 + tool:getHeight()^2)
            love.graphics.setColor(1, 1, 1, alpha or 1)
            Textures.draw(tool, px, py, math.atan2(my-py, mx-px) + math.atan2(tool:getHeight(), tool:getWidth()), ts, ts, 0, tool:getHeight())
        end
    end
end

return F

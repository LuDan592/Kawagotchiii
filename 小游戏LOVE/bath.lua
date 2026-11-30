local Textures = require("textures")
-- 洗澡动画（g2，2026-10-25 作者：「洗澡功能也没有对应动画（渐入淡出的洗澡动画）」）。
-- 渐暗 → 小木澡盆里泡澡（真待机帧的头和肩露在泡沫上面，轻轻上下浮、会眨眼，泡泡往上冒、热气飘）
-- → 渐暗 → 回到家里，角色身边闪闪发亮。
-- 澡盆和泡沫是两张 GPT 像素图（assets/bath/tub.png、foam.png）：先画澡盆、再画角色（只画到水面以上）、
-- 最后泡沫盖住水面那条切口——身体在水下看不见，头还是角色自己的 idle 帧，眼睛和平时完全一样。
local Sfx = require("sfx")
local B = {}
B.__index = B

-- 11-03 洗澡细节（资料/官方互动与料理.md 2.2–2.3）：泡澡加长一点，留出各自的小动作和顶毛巾收尾
B.FADE_OUT, B.SOAK, B.FADE_IN, B.SPARKLE = 0.45, 4.2, 0.45, 1.6
B.SHIVER = 0.8      -- 吉伊怕烫：刚下水这么久里轻轻发抖（第 49/287 话「爱忍」），之后放松
B.TOWEL_AT = 2.9    -- 泡到这时头顶放上毛巾（游戏原创，有 assets/bath/towel.png 才画）
B.TOTAL = B.FADE_OUT + B.SOAK + B.FADE_IN + B.SPARKLE
-- 澡盆图里水面（盆口椭圆中线）的高度、盆口左右边，按图高/图宽的比例；换图要重量（澡盆图浅蓝水面像素的纵向中线和左右边，2026-10-25 量）
B.TUB = { water = 0.317, left = 0.083, right = 0.91 }
B.TUB_W = 300       -- 澡盆在屏幕上的宽度
B.CHAR_SCALE = 1.25 -- 泡澡特写里角色的比例（和家里 0.9 比放大一点，仍不出画面）
-- 脚底在水面下多深（占 idle 帧高）：泡沫团（约 90px 高）盖住整个身体，下巴刚好露在泡沫上面
B.SUBMERGE = { 0.03, 0.03, 0.03 }
B.FOAM_W = 0.92     -- 泡沫宽度（占盆口宽）

local images = {}
local function image(path)
    if images[path] == nil then
        images[path] = love.filesystem.getInfo(path, "file") and Textures.image(path) or false
    end
    return images[path] or nil
end

function B.new(G, char)
    Sfx.play("bath")
    return setmetatable({ G = G, char = char, t = 0, splash = false }, B)
end
function B:done() return self.t >= B.TOTAL end
-- 泡澡特写这段时间挡住输入（回到家里闪光时就能操作了）
function B:blocking() return self.t < B.FADE_OUT + B.SOAK + B.FADE_IN end
function B:update(dt)
    self.t = self.t + dt
    if not self.splash and self.t >= B.FADE_OUT + B.SOAK * 0.45 then
        self.splash = true; Sfx.play("bath")
    end
end

-- 0..1：泡澡特写有多「亮」（渐入渐出）
local function soak_alpha(t)
    local a = t - B.FADE_OUT
    if a < 0 or a > B.SOAK then return 0 end
    return math.min(1, a / 0.35, (B.SOAK - a) / 0.35)
end
-- 0..1：黑幕
local function curtain(t)
    if t < B.FADE_OUT then return t / B.FADE_OUT end
    local a = t - B.FADE_OUT
    if a <= B.SOAK then return 1 end
    a = a - B.SOAK
    if a < B.FADE_IN then return 1 - a / B.FADE_IN end
    return 0
end

local function bubble(x, y, r, alpha)
    love.graphics.setColor(1, 1, 1, 0.55 * alpha)
    love.graphics.circle("fill", x, y, r)
    love.graphics.setColor(0.45, 0.62, 0.8, 0.9 * alpha)
    love.graphics.setLineWidth(1.5)
    love.graphics.circle("line", x, y, r)
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.rectangle("fill", math.floor(x - r * 0.45), math.floor(y - r * 0.5), 2, 2)
end

function B.note(x, y, alpha)
    love.graphics.setColor(0.25, 0.35, 0.6, alpha)
    love.graphics.ellipse("fill", x, y, 5, 4)
    love.graphics.rectangle("fill", x + 3, y - 16, 2, 16)
    love.graphics.polygon("fill", x + 5, y - 16, x + 11, y - 12, x + 5, y - 10)
end

local function sparkle(x, y, r, alpha)
    love.graphics.setColor(1, 0.92, 0.45, alpha)
    love.graphics.polygon("fill", x, y - r, x + r * 0.28, y - r * 0.28, x + r, y, x + r * 0.28, y + r * 0.28,
        x, y + r, x - r * 0.28, y + r * 0.28, x - r, y, x - r * 0.28, y - r * 0.28)
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.rectangle("fill", x - 1, y - 1, 2, 2)
end

function B:draw_soak(alpha)
    local W, H = 720, 480
    -- 背景：浴室暖色瓷砖（简单色块，不抢画面）
    love.graphics.setColor(0.93, 0.89, 0.82, alpha)
    love.graphics.rectangle("fill", 0, 0, W, H)
    love.graphics.setColor(0.86, 0.8, 0.72, alpha)
    for x = 0, W, 48 do love.graphics.rectangle("fill", x, 0, 2, 330) end
    for y = 0, 330, 48 do love.graphics.rectangle("fill", 0, y, W, 2) end
    love.graphics.setColor(0.78, 0.7, 0.6, alpha)
    love.graphics.rectangle("fill", 0, 330, W, H - 330)

    local tub, foam = image("assets/bath/tub.png"), image("assets/bath/foam.png")
    local tw = B.TUB_W
    local tk = tub and tw / tub:getWidth() or 1
    local th = tub and tub:getHeight() * tk or 170
    local tx, tbottom = W / 2, 440
    local water = tbottom - th + th * B.TUB.water
    local t = self.t - B.FADE_OUT
    if tub then
        love.graphics.setColor(1, 1, 1, alpha)
        Textures.draw(tub, tx, tbottom, 0, tk, tk, tub:getWidth() / 2, tub:getHeight())
    else
        love.graphics.setColor(0.8, 0.6, 0.38, alpha)
        love.graphics.rectangle("fill", tx - tw / 2, water, tw, tbottom - water, 18, 18)
        love.graphics.setColor(0.6, 0.85, 0.95, alpha)
        love.graphics.ellipse("fill", tx, water, tw / 2 - 8, 16)
    end
    -- 角色：真待机帧（会眨眼），轻轻上下浮；只画到水面下一点，切口由泡沫盖住
    local c = self.G.chars[self.char]
    local frames = c.anim.idle.frames
    local img = frames[math.floor(self.t * 8) % #frames + 1]
    Textures.request(frames)
    local s = B.CHAR_SCALE
    -- 乌萨奇最享受：浮得慢而深；吉伊刚下水被烫得发抖
    local bob = self.char == 3 and math.sin(t * 1.4) * 4 or math.sin(t * 2.4) * 2.5
    if self.char == 1 and t < B.SHIVER then tx = tx + ((math.floor(t * 30) % 2) * 2 - 1) * 1.5 end
    local feet = water + img:getHeight() * s * B.SUBMERGE[self.char] + bob
    love.graphics.push("all")
    love.graphics.setScissor(0, 0, W, math.floor(water + 8))
    love.graphics.setColor(1, 1, 1, alpha)
    Textures.draw(img, tx, feet, 0, s, s, img:getWidth() / 2, img:getHeight())
    love.graphics.pop()
    local head_top = feet - img:getHeight() * s
    -- 顶毛巾：从上面轻轻落到头顶
    local towel = image("assets/bath/towel.png")
    if towel and t >= B.TOWEL_AT then
        local k = math.min(1, (t - B.TOWEL_AT) / 0.3)
        local tk2 = img:getWidth() * s * 0.42 / towel:getWidth()
        love.graphics.setColor(1, 1, 1, alpha * k)
        Textures.draw(towel, tx, head_top + img:getHeight() * s * (self.char == 3 and 0.42 or 0.16) - (1 - k) * 30, 0, tk2, tk2, towel:getWidth() / 2, towel:getHeight())
    end
    -- 小八泡着哼歌（第 240 话）：头边飘出音符
    if self.char == 2 then
        for i = 0, 2 do
            local life = (t * 0.55 + i / 3) % 1
            B.note(tx + 70 + i * 14 + math.sin(t * 2 + i) * 6, head_top + 40 - life * 70, alpha * math.sin(life * math.pi))
        end
    end
    -- 泡沫：盖住水面那条切口（横向和盆口一样宽，轻轻晃）
    local fw = tw * (B.TUB.right - B.TUB.left) * B.FOAM_W
    if foam then
        local fk = fw / foam:getWidth()
        love.graphics.setColor(1, 1, 1, alpha)
        Textures.draw(foam, tx + math.sin(t * 1.7) * 2, water + 16, 0, fk, fk, foam:getWidth() / 2, foam:getHeight())
    else
        for i = 0, 9 do bubble(tx - fw / 2 + 12 + i * (fw - 24) / 9, water + 4 + (i % 2) * 5, 13, alpha) end
    end
    -- 往上冒的泡泡
    for i = 0, 7 do
        local life = (t * 0.6 + i * 0.37) % 1.6
        -- 只从泡沫两侧往上冒（离中线 ≥75px），不飘过脸
        local side = i % 2 == 0 and -1 or 1
        local x = tx + side * (75 + (i * 23.7) % (fw / 2 - 85)) + math.sin(t * 3 + i) * 5
        local y = water - life * 120
        bubble(x, y, 4 + (i % 3) * 2, alpha * math.max(0, 1 - life / 1.6))
    end
    -- 热气：几缕淡白色往上飘（乌萨奇泡得最舒服，热气多一缕、大一圈）
    for i = 0, self.char == 3 and 3 or 2 do
        local life = (t * 0.35 + i / 3) % 1
        love.graphics.setColor(1, 1, 1, alpha * 0.35 * math.sin(life * math.pi))
        local x = tx - 90 + i * 90 + math.sin(t * 1.5 + i) * 10
        love.graphics.ellipse("fill", x, water - 150 - life * 90, self.char == 3 and 34 or 26, self.char == 3 and 15 or 12)
    end
end

-- 家里画完之后叠在最上面
function B:draw(actor_x, actor_y, actor_h)
    local t = self.t
    local a = soak_alpha(t)
    if a > 0 then self:draw_soak(1) end
    local cur = curtain(t)
    if a > 0 then cur = 1 - a end
    if cur > 0 then
        love.graphics.setColor(0.1, 0.08, 0.12, cur)
        love.graphics.rectangle("fill", 0, 0, 720, 480)
    end
    -- 洗完回家：身边一圈闪光
    local after = t - (B.FADE_OUT + B.SOAK + B.FADE_IN)
    if after > -B.FADE_IN and actor_x then
        local k = math.max(0, math.min(1, (after + B.FADE_IN) / 0.3)) * math.max(0, 1 - math.max(0, after) / B.SPARKLE)
        -- 澡后一瓶咖啡牛奶（第 287 话澡后收尾；有 assets/bath/milk.png 才画）：放在身边
        local milk = image("assets/bath/milk.png")
        if milk then
            local mk = actor_h * 0.32 / milk:getHeight()
            love.graphics.setColor(1, 1, 1, math.min(1, k * 1.5))
            Textures.draw(milk, actor_x + actor_h * 0.5, actor_y, 0, mk, mk, milk:getWidth() / 2, milk:getHeight())
        end
        -- 闪光只在身体两侧和头顶上方（不落在脸上，2026-10-25 截图自查）
        for i = 0, 6 do
            local life = (t * 1.4 + i * 0.29) % 1
            local x, y
            if i == 6 then x, y = actor_x + math.sin(t * 2) * 12, actor_y - actor_h - 10 - life * 6
            else
                local side = i % 2 == 0 and -1 or 1
                x = actor_x + side * (actor_h * 0.42 + 8 + (i % 3) * 7)
                y = actor_y - actor_h * (0.15 + 0.7 * ((i * 0.37) % 1)) - life * 8
            end
            sparkle(x, y, 5 + 4 * math.sin(life * math.pi), k * math.sin(life * math.pi))
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

return B

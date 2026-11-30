-- 节日配角饰品（g5 / g5b）
-- 作者 10-25「节日的时候 npc 也要有对应特殊服装吧」；10-26「每个角色戴着圣诞帽都特别不自然，根本没戴好」。
-- g5b：万圣节/圣诞的帽子不再是一张通用帽子贴在头顶，而是每个配角各自「真的戴上」的帽子层：
--   GPT 按该配角立绘重画戴帽版（参照官方玩偶的戴法），工具/g5b_戴帽.py 只取帽子那层（含帽檐下 1px 阴影），
--   脸、眼睛、身体一律用原立绘像素；帽子层按该配角基准立绘的头部锚点，换算到每一帧（比赛帧、小游戏帧、讨伐帧）。
-- 头上已经戴着头盔/帽子/头巾的（铠甲先生们、奥德、端盘的狮萨）不再叠第二顶帽子，改别小发夹（冬青/小南瓜）。
-- 新年梅花发饰、七夕星星发夹仍是别在头侧的小发夹。
-- 日期和三主角自动换节日装用同一个 Festival.for_date（同一天、同一时区、同一 CHII_DATE）。
-- 饰品是游戏补充（原作没有配角节日装的统一设定）；款式参照官方周边：
--   拉可圣诞帽、栗子馒头红白条纹派对帽、飞鼠小圣诞树头饰（FuRyu 2023 圣诞玩偶），拉可南瓜脸小礼帽（Parade 2025 万圣节玩偶）。
local Textures = require("textures")
local Festival = require("festival")
local N = {}
N.anchors = require("npc_anchors")
N.hats = require("npc_hats")     -- [npc][节日] = {path, x0, y0, scale}（基准立绘像素坐标），工具/g5b_汇总帽子.py 生成
-- 每个配角的基准立绘（帽子层就是对着它做的）
N.BASE = {
    kurimanju="assets/cast/kurimanju.png", momonga="assets/cast/momonga.png", rakko="assets/cast/rakko.png",
    shisa="assets/cast/shisa.png", furuhonya="assets/cast/furuhonya.png",
}
-- 发夹：新年/七夕所有配角；万圣节/圣诞只给头上已有头盔/帽子/头巾的配角
N.PINS = {
    newyear   = {path="assets/festival_npc/newyear_pin.png", pinw=0.36},
    tanabata  = {path="assets/festival_npc/star_pin.png", pinw=0.26},
    christmas = {path="assets/festival_npc/holly_pin.png", pinw=0.30},
    halloween = {path="assets/festival_npc/pumpkin_pin.png", pinw=0.28},
}
N.PIN_AT = {0.30, 0.15}                       -- 发夹中心相对头顶中心（头宽比例）

local cache = {t=-1}
-- 每秒最多查一次日期；测试可直接设 N.force（事件 id 或 false）
function N.event_id()
    if N.force ~= nil then return N.force or nil end
    local now = love.timer.getTime()
    if now - cache.t > 1 or now < cache.t then
        local e = Festival.for_date(Festival.date())
        cache.t, cache.id = now, e and e.id or nil
    end
    return cache.id
end

function N.reset() cache.t = -1 end

local imgs = {}
local function acc_image(path)
    if imgs[path] == nil then
        local ok, img = pcall(Textures.image, path)
        imgs[path] = ok and img or false
    end
    return imgs[path] or nil
end

-- 把图片像素坐标 (px,py) 按画这张图时同样的变换换到屏幕
local function point(x, y, r, sx, sy, ox, oy, px, py)
    local dx, dy = (px - ox) * sx, (py - oy) * sy
    local c, s = math.cos(r), math.sin(r)
    return x + dx * c - dy * s, y + dx * s + dy * c
end

-- 这张配角图在这个节日戴什么：{kind="layer", ...} / {kind="pin", ...} / nil
function N.style(path, id)
    local a = id and N.anchors[path]
    if not a then return end
    local hat = N.hats[a.npc] and N.hats[a.npc][id]
    if hat then return {kind="layer", hat=hat, base=N.anchors[N.BASE[a.npc]]} end
    local pin = N.PINS[id]
    -- 万圣节/圣诞：有帽子层的配角戴帽子；没有帽子层的（头盔、帽子、头巾）才别发夹
    if pin and (id == "newyear" or id == "tanabata" or not N.BASE[a.npc]) then return {kind="pin", pin=pin} end
end

-- 返回饰品在屏幕上的位置/缩放（测试也用）；没有节日/没有锚点/没有饰品图时返回 nil
function N.place(path, x, y, r, sx, sy, ox, oy, id)
    id = id or N.event_id()
    local st = N.style(path, id)
    if not st then return end
    local a = N.anchors[path]
    r, sx = r or 0, sx or 1
    sy, ox, oy = sy or sx, ox or 0, oy or 0
    local flip = sx < 0 and -1 or 1
    local scale = math.abs(sy)
    if st.kind == "layer" then
        local acc = acc_image(st.hat.path)
        if not acc or not st.base then return end
        -- 基准立绘坐标 -> 这一帧的图片坐标：以头顶中心对齐、按头宽缩放
        local k = a.w / st.base.w
        local px = a.cx + (st.hat.x0 - st.base.cx) * k
        local py = a.top + (st.hat.y0 - st.base.top) * k + (a.hy or 0) * a.w   -- hy：这一套帧头顶到眼睛比基准立绘短时把帽子抬一点
        local hx, hy = point(x, y, r, sx, sy, ox, oy, px, py)
        return {img=acc, x=hx, y=hy, r=r, s=k * st.hat.scale * scale, flip=flip, ox=0, oy=0, kind="layer"}
    end
    local acc = acc_image(st.pin.path)
    if not acc then return end
    local aw, ah = acc:getWidth(), acc:getHeight()
    local pin = a.pin or N.PIN_AT
    local k = a.w * st.pin.pinw * (a.pink or 1) / aw
    local px, py = a.cx + pin[1] * a.w, a.top + pin[2] * a.w
    local hx, hy = point(x, y, r, sx, sy, ox, oy, px, py)
    return {img=acc, x=hx, y=hy, r=r + 0.18 * flip, s=k * scale, flip=flip, ox=aw / 2, oy=ah / 2, kind="pin"}
end

local busy = false
function N.after_draw(im, x, y, r, sx, sy, ox, oy)
    if busy or not im.path or not N.anchors[im.path] then return end
    local p = N.place(im.path, x, y, r, sx, sy, ox, oy)
    if not p then return end
    busy = true
    Textures.draw(p.img, p.x, p.y, p.r, p.s * p.flip, p.s, p.ox, p.oy)
    busy = false
end

function N.install()
    Textures.after = N.after_draw
end
return N

-- 触屏虚拟按键（网页版 iPhone/iPad、iOS）。按键名与 SDL 手柄一致（a/b/x/y/start/back/
-- dpleft…/leftshoulder/rightshoulder），由 main.lua 经同一张 PADMAP 变成游戏动作。
-- 掌机（CHII_PORTMASTER=1）永远不启用、不绘制；Mac 桌面只有收到真实触摸事件才启用。
local Touch = {}
Touch.__index = Touch

Touch.LABEL = { a = "A", b = "B", x = "X", y = "Y", start = "START", back = "SELECT",
                leftshoulder = "L1", rightshoulder = "R1" }
local DIRS = { "dpup", "dpdown", "dpleft", "dpright" }

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

function Touch.new(opts)
    opts = opts or {}
    local os_name = opts.os or (love.system and love.system.getOS()) or "?"
    local handheld = opts.handheld
    if handheld == nil then handheld = os.getenv("CHII_PORTMASTER") == "1" end
    local self = setmetatable({
        handheld = handheld,
        enabled = (not handheld) and (os_name == "Web" or os_name == "iOS" or os_name == "Android"),
        touches = {}, down = {}, flash = {},
        on_press = opts.on_press or function() end,
        on_release = opts.on_release or function() end,
        fonts = {},
    }, Touch)
    return self
end

-- 收到触摸就启用（掌机除外）。返回是否处理这次事件。
function Touch:activate()
    if self.handheld then return false end
    self.enabled = true
    return true
end

-- 布局：单位是 love.graphics.getDimensions() 的逻辑像素（网页 = CSS 像素）。
-- side：横屏，游戏居中、按键在左右两侧；below：竖屏/方屏，游戏在上、按键在下。取游戏更大的一种。
function Touch.layout(sw, sh, W, H)
    W, H = W or 720, H or 480
    local k = clamp(math.min(sw, sh) / 390, 0.8, 1.4)
    local m, gap = 8 * k, 8 * k
    local br, d = 24 * k, 34 * k               -- 面键半径、到簇中心距离
    local cluster = 2 * (d + br)               -- 面键簇宽高
    local arm = 62 * k                         -- 十字键半长
    local pw, ph = 64 * k, 30 * k              -- L/R
    local sw2, sh2 = 60 * k, 24 * k            -- START/SELECT
    local panel = math.max(cluster, 2 * arm) + 2 * m
    local band = m + ph + gap + math.max(cluster, 2 * arm) + gap + sh2 + m
    local s_side = math.min((sw - 2 * panel) / W, sh / H)
    local s_below = math.min(sw / W, (sh - band) / H)
    local L = { k = k, controls = {} }
    local c = L.controls
    local function circle(id, x, y, r) c[#c + 1] = { id = id, shape = "circle", x = x, y = y, r = r } end
    local function pill(id, x, y, w, h) c[#c + 1] = { id = id, shape = "pill", x = x, y = y, w = w, h = h } end
    local dx, dy, fx, fy
    if s_side >= s_below then
        L.mode, L.s = "side", math.max(0.05, s_side)
        L.gw, L.gh = W * L.s, H * L.s
        L.gx, L.gy = (sw - L.gw) / 2, (sh - L.gh) / 2
        local top = m + ph + gap + arm
        local bottom = sh - m - sh2 - gap - arm
        local cy = clamp(sh * 0.6, top, math.max(top, bottom))
        dx, dy = panel / 2, cy
        fx, fy = sw - panel / 2, cy
        pill("leftshoulder", m, m, pw, ph)
        pill("rightshoulder", sw - m - pw, m, pw, ph)
        pill("back", panel / 2 - sw2 / 2, sh - m - sh2, sw2, sh2)
        pill("start", sw - panel / 2 - sw2 / 2, sh - m - sh2, sw2, sh2)
    else
        L.mode, L.s = "below", math.max(0.05, s_below)
        L.gw, L.gh = W * L.s, H * L.s
        L.gx, L.gy = (sw - L.gw) / 2, 0
        local area_top = L.gh
        local need = band - 2 * m
        local free = sh - area_top - need
        local top = area_top + clamp(free * 0.45, m, math.huge)   -- 多余空间偏上留一点，拇指在中下方
        local cy = top + ph + gap + math.max(cluster, 2 * arm) / 2
        local half = math.max(cluster, 2 * arm) / 2
        dx, dy = m + half + 4 * k, cy
        fx, fy = sw - m - half - 4 * k, cy
        pill("leftshoulder", m, top, pw, ph)
        pill("rightshoulder", sw - m - pw, top, pw, ph)
        local sy = cy + half + gap
        pill("back", sw / 2 - gap / 2 - sw2, sy, sw2, sh2)
        pill("start", sw / 2 + gap / 2, sy, sw2, sh2)
    end
    c[#c + 1] = { id = "dpad", shape = "dpad", x = dx, y = dy, r = arm, arm = arm, w = 40 * k }
    circle("a", fx + d, fy, br)    -- 掌机同款排布：A 右、B 下、X 上、Y 左
    circle("b", fx, fy + d, br)
    circle("x", fx, fy - d, br)
    circle("y", fx - d, fy, br)
    return L
end

-- 找到触点对应的按键名（十字键返回方向）。
function Touch.hit(L, x, y)
    local best, best_d
    for _, ctl in ipairs(L.controls) do
        if ctl.shape == "dpad" then
            local vx, vy = x - ctl.x, y - ctl.y
            local dist = math.sqrt(vx * vx + vy * vy)
            if dist <= ctl.arm * 1.35 then
                if dist < ctl.arm * 0.18 then return nil end
                if math.abs(vx) > math.abs(vy) then return vx < 0 and "dpleft" or "dpright" end
                return vy < 0 and "dpup" or "dpdown"
            end
        elseif ctl.shape == "circle" then
            local vx, vy = x - ctl.x, y - ctl.y
            local dist = math.sqrt(vx * vx + vy * vy)
            if dist <= ctl.r * 1.4 and (not best_d or dist < best_d) then best, best_d = ctl.id, dist end
        else
            local pad = 8 * L.k
            if x >= ctl.x - pad and x <= ctl.x + ctl.w + pad and y >= ctl.y - pad and y <= ctl.y + ctl.h + pad then
                return ctl.id
            end
        end
    end
    return best
end

function Touch:current_layout()
    local sw, sh = love.graphics.getDimensions()
    if not self.L or self.L_w ~= sw or self.L_h ~= sh then
        self.L, self.L_w, self.L_h = Touch.layout(sw, sh), sw, sh
    end
    return self.L
end

function Touch:set(id, button)
    local old = self.touches[id]
    if old == button then return end
    self.touches[id] = button
    if old then
        self.down[old] = (self.down[old] or 1) - 1
        if self.down[old] <= 0 then self.down[old] = nil; self.on_release(old) end
    end
    if button then
        local was = self.down[button]
        self.down[button] = (was or 0) + 1
        if not was then self.flash[button] = 1; self.on_press(button) end
    end
end

function Touch:pressed(id, x, y)
    if not self:activate() then return end
    self:set(id, Touch.hit(self:current_layout(), x, y))
end
-- 手指不离开屏幕滑到别的键：松开旧键、按下新键（十字键左右滑动换方向）。
function Touch:moved(id, x, y)
    if not self.enabled then return end
    self:set(id, Touch.hit(self:current_layout(), x, y))
end
function Touch:released(id)
    if not self.enabled then return end
    self:set(id, nil)
end
function Touch:reset()
    for id in pairs(self.touches) do self:set(id, nil) end
    self.touches, self.down = {}, {}
end
function Touch:is_down(button) return self.down[button] ~= nil end

-- 游戏画面放在哪里：未启用时与原来一样居中等比缩放。
function Touch:game_rect(sw, sh, W, H)
    if not self.enabled then
        local s = math.min(sw / W, sh / H)
        return (sw - W * s) / 2, (sh - H * s) / 2, s
    end
    local L = self:current_layout()
    return L.gx, L.gy, L.s
end

function Touch:update(dt)
    for k, v in pairs(self.flash) do
        v = v - dt * 4
        self.flash[k] = v > 0 and v or nil
    end
end

local function font(self, size)
    size = math.max(6, math.floor(size + 0.5))
    if not self.fonts[size] then self.fonts[size] = love.graphics.newFont(size) end
    return self.fonts[size]
end

function Touch:draw()
    if not self.enabled or self.handheld then return false end
    local L = self:current_layout()
    local g = love.graphics
    local old_font = g.getFont()
    local lw = g.getLineWidth()
    g.setLineWidth(math.max(1, 2 * L.k))
    local function label(text, x, y, size, alpha)
        local f = font(self, size)
        g.setFont(f)
        g.setColor(1, 1, 1, alpha)
        g.print(text, math.floor(x - f:getWidth(text) / 2 + 0.5), math.floor(y - f:getHeight() / 2 + 0.5))
    end
    for _, ctl in ipairs(L.controls) do
        if ctl.shape == "dpad" then
            local w, a = ctl.w, ctl.arm
            g.setColor(1, 1, 1, 0.16)
            g.rectangle("fill", ctl.x - w / 2, ctl.y - a, w, 2 * a, 6 * L.k)
            g.rectangle("fill", ctl.x - a, ctl.y - w / 2, 2 * a, w, 6 * L.k)
            g.setColor(1, 1, 1, 0.5)
            g.rectangle("line", ctl.x - w / 2, ctl.y - a, w, 2 * a, 6 * L.k)
            g.rectangle("line", ctl.x - a, ctl.y - w / 2, 2 * a, w, 6 * L.k)
            local arms = { dpup = { 0, -1 }, dpdown = { 0, 1 }, dpleft = { -1, 0 }, dpright = { 1, 0 } }
            for _, dir in ipairs(DIRS) do
                local v = arms[dir]
                local cx, cy = ctl.x + v[1] * a * 0.62, ctl.y + v[2] * a * 0.62
                if self.down[dir] then
                    g.setColor(1, 0.85, 0.4, 0.75)
                    g.rectangle("fill", cx - w / 2 + 2, cy - w / 2 + 2, w - 4, w - 4, 4 * L.k)
                end
                -- 小三角箭头
                local t = w * 0.22
                g.setColor(1, 1, 1, self.down[dir] and 1 or 0.7)
                if v[1] == 0 then
                    g.polygon("fill", cx - t, cy - v[2] * t * 0.6, cx + t, cy - v[2] * t * 0.6, cx, cy + v[2] * t * 0.8)
                else
                    g.polygon("fill", cx - v[1] * t * 0.6, cy - t, cx - v[1] * t * 0.6, cy + t, cx + v[1] * t * 0.8, cy)
                end
            end
        else
            local down = self.down[ctl.id] ~= nil
            local fl = self.flash[ctl.id] or 0
            local fill = down and 0.62 or 0.16 + fl * 0.3
            if ctl.shape == "circle" then
                local r = ctl.r * (down and 0.92 or 1)
                g.setColor(down and 1 or 1, down and 0.85 or 1, down and 0.4 or 1, fill)
                g.circle("fill", ctl.x, ctl.y, r)
                g.setColor(1, 1, 1, 0.55)
                g.circle("line", ctl.x, ctl.y, r)
                label(Touch.LABEL[ctl.id], ctl.x, ctl.y, ctl.r * 0.95, down and 1 or 0.85)
            else
                g.setColor(down and 1 or 1, down and 0.85 or 1, down and 0.4 or 1, fill)
                g.rectangle("fill", ctl.x, ctl.y, ctl.w, ctl.h, ctl.h / 2)
                g.setColor(1, 1, 1, 0.5)
                g.rectangle("line", ctl.x, ctl.y, ctl.w, ctl.h, ctl.h / 2)
                local text = Touch.LABEL[ctl.id]
                label(text, ctl.x + ctl.w / 2, ctl.y + ctl.h / 2, #text > 1 and ctl.h * 0.45 or ctl.h * 0.62, down and 1 or 0.85)
            end
        end
    end
    g.setLineWidth(lw)
    g.setFont(old_font)
    g.setColor(1, 1, 1, 1)
    return true
end

return Touch

local Textures = require("textures")
local Backdrop = require("backdrop")
local Time = require("daytime")
-- 除草小游戏（告示板接的打工）：草从 6 个位置冒出来，方向键移动、按 A 拔掉；30 秒
local UI = require("ui")
local Pet = require("pet")
local Sfx = require("sfx")
local L = require("lang")
local Anim, Motion = require("anim"), require("motion")
local Weeds = {}
Weeds.__index = Weeds

local TIME = 30 * 60        -- 30 秒
local SPAWN = 36            -- 每 36 帧冒一丛
local LIFE = 150            -- 冒出来 150 帧后缩回去
Weeds.MAX_PULLS = math.floor(TIME / SPAWN)
local SLOTS = {
    { 170, 300 }, { 360, 300 }, { 550, 300 },
    { 170, 410 }, { 360, 410 }, { 550, 410 },
}

-- rng：测试时传固定种子的随机数，保证每次一样
function Weeds.new(G, char, on_done, rng, on_result)
    return setmetatable({
        G = G, char = char, on_done = on_done, on_result = on_result, rng = rng or love.math.newRandomGenerator(os.time()),
        f = 0, cur = 2, weeds = {}, pulled = 0, pops = {}, done = false, done_f = 0,
        anim=Anim.new(G.chars[char]), x=SLOTS[2][1]-70, y=SLOTS[2][2]+10, travel=1, pull_t=1,
    }, Weeds)
end

function Weeds:finish()
    if self.done then return end
    self.done = true
    if self.on_result then self.on_result(self.pulled) end
end

function Weeds:update(inp)
    if self.closed then return end
    if self.done then
        self.done_f = self.done_f + 1
        if (inp.a or inp.b) and self.done_f > 30 then self.closed = true; self.on_done(self.pulled) end
        return
    end
    -- B 提前收工：和讨伐撤退、小游戏暂停离开一致，按已拔的数量结算（以前打工中 B 无反应）。
    if inp.b and self.f >= 30 then
        self:finish(); Sfx.play("back"); return
    end
    self.f = self.f + 1
    -- 飞草动画只活 20 帧，及时移除，避免整场持续扫描过期对象。
    for i = #self.pops, 1, -1 do
        if self.f - self.pops[i].f >= 20 then table.remove(self.pops, i) end
    end
    -- 光标：上下左右
    local c = self.cur
    if inp.left and (c - 1) % 3 ~= 0 then c = c - 1 end
    if inp.right and c % 3 ~= 0 then c = c + 1 end
    if inp.up and c > 3 then c = c - 3 end
    if inp.down and c <= 3 then c = c + 3 end
    if c ~= self.cur then
        Sfx.play("move") -- 换格和菜单移动同一轻声；撞到边缘不响
        self.from_x,self.from_y,self.travel=self.x,self.y,0
        self.anim:set_facing(SLOTS[c][1]-70 < self.x and -1 or 1)
        self.anim:play("walk")
    end
    self.cur = c

    if self.f % SPAWN == 0 then
        local empty = {}
        for i = 1, 6 do if not self.weeds[i] then empty[#empty + 1] = i end end
        if #empty > 0 then self.weeds[empty[self.rng:random(#empty)]] = self.f end
    end
    for i, born in pairs(self.weeds) do
        if self.f - born > LIFE then self.weeds[i] = nil end
    end
    if inp.a and self.weeds[c] then
        Sfx.play("weed_pull")
        self.weeds[c] = nil
        self.pulled = self.pulled + 1
        self.pops[#self.pops + 1] = { slot = c, f = self.f }
        self.pull_t=0
    end
    if self.f >= TIME then self:finish(); Sfx.play("win"); Sfx.play("stamp") end
end

function Weeds:animate(dt)
    self.travel,self.pull_t=math.min(1,self.travel+dt/0.28),self.pull_t+dt
    local pos=SLOTS[self.cur]
    self.x=Motion.lerp(self.from_x or self.x,pos[1]-70,Motion.inout(self.travel))
    self.y=Motion.lerp(self.from_y or self.y,pos[2]+10,Motion.inout(self.travel))
    if self.travel >= 1 then self.anim:play("idle") end
    self.anim:update(dt)
end

function Weeds:draw()
    local G = self.G
    Backdrop.draw_image(G.img.bg_weeds or G.img.bg_picnic)   -- 按时段（g7）

    for i, pos in ipairs(SLOTS) do
        -- 土坑
        Time.apply_prop(0.55, 0.40, 0.25, 0.9)   -- 土坑跟背景同一光线（g7）
        love.graphics.ellipse("fill", pos[1], pos[2], 48, 14)
        if i == self.cur then
            love.graphics.setColor(UI.C.yellow)
            love.graphics.setLineWidth(5)
            love.graphics.ellipse("line", pos[1], pos[2], 60, 20)
        end
        local born = self.weeds[i]
        if born then
            -- 冒出来的过程：前 10 帧从小变大
            local s = Motion.out((self.f+(G.render_alpha or 0)-born)/10)
            if G.img.weed then
                local img = G.img.weed
                local sc = 70 / img:getHeight() * s
                Time.apply_prop(1, 1, 1)   -- 杂草跟背景同一光线（g7）
                Textures.draw(img, pos[1], pos[2] + 6, 0, sc, sc, img:getWidth() / 2, img:getHeight())
            end
        end
    end
    -- 拔掉时往上飞的小草
    for _, p in ipairs(self.pops) do
        local t = self.f+(G.render_alpha or 0)-p.f
        if t < 20 and G.img.weed then
            local pos = SLOTS[p.slot]
            local img = G.img.weed
            local sc = 50 / img:getHeight()
            Time.apply_prop(1, 1, 1, 1 - t / 20)
            local k=Motion.out(t/20)
            Textures.draw(img, pos[1] + k*40, pos[2] - 30 - k*100, t / 6, sc, sc,
                img:getWidth() / 2, img:getHeight() / 2)
        end
    end
    -- 角色站在光标旁边
    local dy,sx,sy=Motion.jump(self.pull_t,0.28,5)
    self.anim:draw(self.done and 92 or self.x,self.done and 410 or self.y,0.55,nil,nil,nil,nil,{dy=dy,sx=sx,sy=sy})

    UI.panel(14, 12, 220, 50)
    UI.fit(L("weeds.pulled", self.pulled), 30, 22, 2, nil, 188, "center")
    UI.panel(486, 12, 220, 50)
    local left = math.max(0, math.ceil((TIME - self.f) / 60))
    UI.fit(L("weeds.time", left), 502, 22, 2, nil, 188, "center")

    if self.f < 90 and not self.done and not G.tip_on then UI.outlined(L("weeds.hint"), 0, 120, 3) end
    if self.done then
        UI.panel(160, 140, 400, 160, 0.97)
        UI.fit(L("weeds.done"), 176, 156, 3, nil, 368, "center")
        UI.fit(L("weeds.result", self.pulled, Pet.weeds_coins(self.pulled)), 176, 210, 2, nil, 368, "center")
        if self.done_f > 30 and math.floor(self.done_f / 25) % 2 == 0 then
            UI.text(L("back"), 160, 250, 2, nil, 400, "center")
        end
    end
end

return Weeds

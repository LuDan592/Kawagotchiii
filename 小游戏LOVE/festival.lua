-- 本地日历节日：福利只覆盖显示，不改购买记录或平时穿衣的存档。
local Outfits = require("outfits")
local Sfx=require("sfx")
local F = {}
F.__index = F
F.events = {
    { id="halloween", month=10, first=24, last=31,
      outfits={"blackcat","ghost","mushroom","devil","zombie","nurse","surgeon"},
      decorations={"pumpkin","bats"} },
    { id="christmas", month=12, first=18, last=25,
      outfits={"xmas2022","gingerman","whitexmas","roastchicken"},
      decorations={"lights","snow"} },
    { id="newyear", month=1, first=1, last=7,
      outfits={"hakama"}, decorations={"red_charm"} },
    { id="tanabata", month=7, first=1, last=7,
      outfits={"tanabata"}, decorations={"stars","bamboo"} },
}

-- 官方限定服装（outfits_ltd.lua）里标了 season 的，节日当天也会自动穿（如万圣节南瓜乌萨奇）
for _, o in ipairs(Outfits) do
    if o.season then
        for _, e in ipairs(F.events) do
            if e.id == o.season then e.outfits[#e.outfits + 1] = o.id end
        end
    end
end

local function valid_date(s)
    if type(s) ~= "string" then return false end
    local y,m,d = s:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    y,m,d = tonumber(y),tonumber(m),tonumber(d)
    if not y or y < 1 or m < 1 or m > 12 or d < 1 then return false end
    local leap = y%4 == 0 and (y%100 ~= 0 or y%400 == 0)
    local days = {31,leap and 29 or 28,31,30,31,30,31,31,30,31,30,31}
    return d <= days[m]
end

-- 不使用 UTC，也不受测试快进的宠物状态时钟影响；非法覆盖值回退到本机日期。
function F.date()
    local override = os.getenv("CHII_DATE")
    return valid_date(override) and override or os.date("%Y-%m-%d")
end

function F.for_date(date)
    if not valid_date(date) then return nil end
    local month,day = tonumber(date:sub(6,7)),tonumber(date:sub(9,10))
    for _, event in ipairs(F.events) do
        if month == event.month and day >= event.first and day <= event.last then return event end
    end
end

function F.is_outfit(id, event)
    for _, e in ipairs(event and {event} or F.events) do
        for _, candidate in ipairs(e.outfits) do if candidate == id then return true end end
    end
    return false
end

function F.available(event, char, imgs)
    local list = {}
    if event then
        for _, o in ipairs(Outfits.for_char(char, imgs)) do
            if F.is_outfit(o.id, event) then list[#list+1] = o.id end
        end
    end
    return list
end

function F.new()
    return setmetatable({wear={}, time=0}, F)
end

function F:sync(chars, date)
    date = date or F.date()
    if self.day == date then return false end
    self.day, self.event, self.wear = date, F.for_date(date), {}
    if self.event then Sfx.play("festival_bell") end
    for char, c in ipairs(chars) do
        local ids = F.available(self.event, char, c.outfit or {})
        if #ids > 0 then
            -- 各自独立的每日随机流：重启不重抽，也不扰动小游戏和漫游的随机数。
            local seed = tonumber((date:gsub("-", "")))*7 + char*104729
            self.wear[char] = ids[love.math.newRandomGenerator(seed):random(#ids)]
        end
    end
    return true
end

function F:wear_id(p)
    if p.manual_wear_day and p.manual_wear_day==self.day then return p.wear end
    return self.wear[p.char] or p.wear
end

function F:line(char)
    return self.event and ("festival."..self.event.id.."."..char) or nil
end

function F:greet(roam)
    if not self.event then return end
    for char, actor in ipairs(roam.actors) do
        if not roam.family.pets[char].sleeping then
            actor.bubble = {key=self:line(char), t=5}
            actor.cooldown = 6
        end
    end
end

function F:decorations()
    return self.event and self.event.decorations or {}
end

local function star(x,y,r)
    local points = {}
    for i=0,9 do
        local a = -math.pi/2+i*math.pi/5
        local radius = i%2 == 0 and r or r*0.42
        points[#points+1],points[#points+2] = x+math.cos(a)*radius,y+math.sin(a)*radius
    end
    love.graphics.polygon("fill",points)
end

-- 家里/地图的右上角，地点标题下的小角落；避开角色气泡、钱包和商品列表。
function F:draw(area)
    if not self.event then return end
    local g = love.graphics
    local right = area == "home" or area == "map"
    local x,y = right and 638 or (area == "shop" and 280 or 28), right and 60 or 84
    g.push("all")
    g.translate(x,y)
    g.scale(0.8,0.8)
    g.setLineWidth(2)
    for _, kind in ipairs(self:decorations()) do
        if kind == "pumpkin" then
            g.setColor(0.22,0.4,0.16); g.rectangle("fill",29,20,6,9,2)
            g.setColor(0.93,0.43,0.1); g.ellipse("fill",32,43,23,18)
            g.setColor(1,0.59,0.12); g.ellipse("fill",32,43,14,18)
            g.setColor(1,0.93,0.42)
            g.polygon("fill",19,40,24,33,28,41); g.polygon("fill",36,41,41,33,46,40)
            g.polygon("fill",22,47,32,51,43,46,38,55,27,55)
        elseif kind == "bats" then
            g.setColor(0.16,0.12,0.23)
            for i=1,2 do
                g.push(); g.translate(i*31-14,i == 1 and 5 or 17); g.scale(0.8,0.8)
                g.polygon("fill",-16,-5,-9,-2,-3,-6,0,-2,3,-6,9,-2,16,-5,10,5,5,3,0,7,-5,3,-10,5)
                g.pop()
            end
        elseif kind == "lights" then
            g.setColor(0.18,0.38,0.23); g.line(0,0,18,7,38,10,60,7,80,0)
            local colors={{1,0.28,0.24},{1,0.82,0.2},{0.35,0.8,0.48},{0.4,0.65,1}}
            for i=1,7 do
                g.setColor(colors[(i-1)%4+1]); g.circle("fill",i*10,5+math.sin(i/8*math.pi)*7,3.5)
            end
        elseif kind == "snow" then
            g.setColor(0.93,0.98,1,0.95)
            for i=1,9 do
                local sx=(i*29+math.sin(self.time+i)*4)%78
                local sy=(i*17+self.time*(9+i%3))%76+14
                g.line(sx-3,sy,sx+3,sy); g.line(sx,sy-3,sx,sy+3)
                g.line(sx-2,sy-2,sx+2,sy+2)
            end
        elseif kind == "red_charm" then
            g.setColor(0.7,0.12,0.12); g.line(40,0,40,18)
            g.setColor(0.85,0.16,0.2); g.polygon("fill",40,13,59,33,40,53,21,33)
            g.setColor(1,0.78,0.25); g.polygon("line",40,18,54,33,40,48,26,33)
            g.circle("fill",40,33,4)
            for dx=-5,5,5 do g.line(40+dx,53,40+dx,68) end
        elseif kind == "stars" then
            g.setColor(1,0.84,0.27); star(12,12,7); star(65,30,5); star(22,54,4)
        elseif kind == "bamboo" then
            g.setColor(0.2,0.52,0.29); g.line(44,75,47,4)
            for i=1,3 do
                local by=i*17
                g.line(46,by,30,by-9); g.line(46,by+2,62,by-5)
                g.ellipse("fill",29,by-10,9,3); g.ellipse("fill",62,by-6,9,3)
                g.setColor(0.62,0.78,0.43); g.line(43,by+7,49,by+7); g.setColor(0.2,0.52,0.29)
            end
            g.setColor(0.93,0.5,0.64); g.rectangle("fill",29,28,6,14)
            g.setColor(0.5,0.73,0.92); g.rectangle("fill",60,46,6,14)
        end
    end
    g.pop()
end
return F

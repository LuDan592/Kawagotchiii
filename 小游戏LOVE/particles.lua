-- 小型程序粒子；独立确定性变化，不消耗游戏行为的随机序列。
local P = {}
P.__index = P
function P.new() return setmetatable({ items={}, serial=0, emitted=0 }, P) end
function P:emit(kind, x, y)
    self.serial, self.emitted = self.serial+1, self.emitted+1
    local count = kind == "dust" and 3 or 1
    for i=1,count do
        local n = self.serial*3+i
        local spread = math.sin(n*2.4)
        self.items[#self.items+1] = {
            kind=kind == "meal" and (n%2 == 0 and "heart" or "star")
                or kind == "run" and (n%2 == 0 and "note" or "bang") or kind,
            x=x+spread*(kind == "dust" and 5 or 23), y=y,
            vx=spread*(kind == "dust" and 16 or 10),
            vy=kind == "dust" and -8-i*2 or -24,
            life=kind == "dust" and 0.38+i*0.06 or 0.9,
            age=0, size=kind == "dust" and 1.4+i*0.5 or 5,
        }
    end
end
function P:update(dt)
    for i=#self.items,1,-1 do
        local p=self.items[i]
        p.age=p.age+dt
        if p.age >= p.life then table.remove(self.items,i)
        else p.x=p.x+p.vx*dt; p.y=p.y+p.vy*dt end
    end
end
function P:draw(x,y,scale)
    love.graphics.push("all")
    love.graphics.translate(x or 0,y or 0)
    love.graphics.scale(scale or 1)
    for _,p in ipairs(self.items) do
        local alpha=(1-p.age/p.life)^2
        local r=p.size*(0.7+math.min(1,p.age*12)*0.3)
        if p.kind == "dust" then
            love.graphics.setColor(0.67,0.53,0.38,alpha*0.5)
            love.graphics.circle("fill",p.x,p.y,r)
        elseif p.kind == "heart" then
            love.graphics.setColor(1,0.43,0.56,alpha)
            love.graphics.circle("fill",p.x-r*0.4,p.y-r*0.2,r*0.55)
            love.graphics.circle("fill",p.x+r*0.4,p.y-r*0.2,r*0.55)
            love.graphics.polygon("fill",p.x-r*0.9,p.y,p.x+r*0.9,p.y,p.x,p.y+r)
        elseif p.kind == "star" then
            love.graphics.setColor(1,0.75,0.18,alpha)
            local points={}
            for j=0,9 do
                local a=-math.pi/2+j*math.pi/5
                local len=j%2 == 0 and r or r*0.42
                points[#points+1]=p.x+math.cos(a)*len; points[#points+1]=p.y+math.sin(a)*len
            end
            love.graphics.polygon("fill",points)
        else
            love.graphics.setColor(0.8,0.47,0.13,alpha)
            love.graphics.setLineWidth(2)
            if p.kind == "bang" then
                love.graphics.line(p.x,p.y-r,p.x,p.y+r*0.3)
                love.graphics.circle("fill",p.x,p.y+r,1.4)
            else
                love.graphics.ellipse("fill",p.x-2,p.y+4,3,2)
                love.graphics.line(p.x,p.y+4,p.x,p.y-6,p.x+5,p.y-3)
            end
        end
    end
    love.graphics.pop()
end
return P

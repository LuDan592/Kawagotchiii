-- 讨伐可选美术与程序后备。外形依据《官方设定调研》3.3；阶段动画属于游戏改编。
local Cast, Textures = require('cast'), require('textures')
local Art = { cache={} }
function Art.image(path)
    if Art.cache[path]==nil then
        Art.cache[path]=Textures.image(path) or false
    end
    return Art.cache[path] or nil
end

local ink={0.22,0.18,0.23}
local pink={0.97,0.57,0.69}
local cream={1,0.92,0.67}
local white={1,0.98,0.94}
local blue={0.40,0.65,0.88}
local Time=require("daytime")
local function colour(c,alpha,hit)
    -- 夜里/黄昏怪物跟背景同一光线（Time.ambient），受击偏红照旧
    Time.apply(c[1],c[2]*(hit and 0.6 or 1),c[3]*(hit and 0.6 or 1),alpha)
end
local function ellipse(c,x,y,rx,ry,a,hit)
    colour(c,a,hit); love.graphics.ellipse('fill',x,y,rx,ry)
    colour(ink,a,hit); love.graphics.ellipse('line',x,y,rx,ry)
end
local function line(a,...)
    colour(ink,a); love.graphics.line(...)
end
local function eyes(x,y,a)
    for _,dx in ipairs({-10,10}) do
        colour(ink,a); love.graphics.circle('fill',x+dx,y,3)
        colour(white,a); love.graphics.circle('fill',x+dx-0.7,y-1,0.9)
    end
end

-- 真图按高度 h 显示时的宽度（无真图返回 nil），用来把宽的二阶段图限制在画面内
function Art.width(G,tg,stage,h)
    local key=tg.img..(stage==2 and '_phase2' or '')
    local img=G.img and G.img[key] or Art.image('assets/'..key..'.png')
    if not img then return nil end
    return img:getWidth()*h/img:getHeight()
end
function Art.monster(G,tg,stage,x,y,h,opts)
    opts=opts or {}; local a=opts.alpha or 1
    local key=tg.img..(stage==2 and '_phase2' or '')
    local img=G.img and G.img[key] or Art.image('assets/'..key..'.png')
    if img and not opts.fallback and Textures.resolve(img) then
        colour({1,1,1},a,opts.hit)
        local sc=h/img:getHeight()
        Textures.draw(img,x,y,opts.rotation or 0,sc,sc,img:getWidth()/2,img:getHeight())
        return
    end
    love.graphics.push('all')
    love.graphics.translate(x,y); love.graphics.rotate(opts.rotation or 0)
    love.graphics.scale(h/200,h/200); love.graphics.setLineWidth(3)
    local id,hit=tg.id,opts.hit
    if id=='pink_bug' or id=='bug' then
        local large=id=='pink_bug' and stage==2
        if large then
            -- 黑色长肢体从上下粉壳之间伸出，区别于黄绿虫换色。
            love.graphics.setLineWidth(7)
            for _,side in ipairs({-1,1}) do
                line(a,side*35,-105,side*99,-83,side*108,-16,side*76,-3)
                line(a,side*25,-80,side*68,-60,side*56,-7)
            end
            love.graphics.setLineWidth(3)
        else
            for i=-2,2 do line(a,i*23,-40,i*26,-14) end
        end
        local c=id=='pink_bug' and pink or {0.69,0.80,0.26}
        ellipse(c,0,-66,70,30,a,hit)
        ellipse(white,0,-106,large and 42 or 35,large and 43 or 24,a,hit)
        ellipse(c,0,large and -150 or -146,68,large and 28 or 22,a,hit)
        if id=='bug' then
            colour({0.89,0.92,0.38},a,hit); love.graphics.rectangle('fill',-51,-144,102,8)
        end
        line(a,-22,-163,-33,-190); line(a,22,-163,35,-188)
        eyes(0,-111,a)
        line(a,-18,-94,-12,-89,-6,-94,0,-89,6,-94,12,-89,18,-94)
    elseif id=='amiabura' then
        for i=-3,3 do line(a,i*17,-37,i*20,-11,i*22,-5) end
        ellipse(blue,0,-94,83,82,a,hit)
        ellipse(white,0,-67,72,49,a,hit)
        for _,p in ipairs({{-40,-57},{-16,-37},{21,-48},{43,-65}}) do
            colour(blue,a,hit); love.graphics.circle('fill',p[1],p[2],5)
        end
        eyes(0,-116,a); ellipse(pink,0,-93,15,17,a,hit)
        colour(ink,a); love.graphics.ellipse('fill',0,-93,8,10)
    elseif id=='cream' then
        ellipse(cream,0,-78,87,71,a,hit)
        ellipse(cream,0,-126,60,49,a,hit)
        ellipse({0.91,0.23,0.29},0,-178,12,10,a,hit)
        eyes(0,-135,a)
        ellipse(pink,0,-99,20,22,a,hit)
        for i=0,11 do
            local r=i*math.pi/6
            line(a,math.cos(r)*12,-99+math.sin(r)*14,math.cos(r)*28,-99+math.sin(r)*30)
        end
    elseif id=='mimic_rabbit' then
        -- 耳根贴着头两侧，耳尖向下垂，不能画成主角乌萨奇的直立耳。
        ellipse(pink,-53,-116,18,44,a,hit); ellipse(pink,53,-116,18,44,a,hit)
        ellipse(pink,0,-56,49,46,a,hit); ellipse(pink,0,-122,51,43,a,hit)
        ellipse(pink,-27,-12,20,10,a,hit); ellipse(pink,27,-12,20,10,a,hit)
        eyes(0,-126,a); line(a,-6,-112,0,-108,6,-112)
        ellipse({1,0.80,0.25},0,-76,11,12,a,hit); line(a,0,-75,0,-67)
        for _,side in ipairs({-1,1}) do
            ellipse(stage==2 and {0.24,0.23,0.29} or pink,side*(stage==2 and 68 or 48),-62,
                stage==2 and 35 or 15,stage==2 and 38 or 17,a,hit)
            if stage==2 then
                for i=0,2 do line(a,side*50+i*side*10,-84,side*50+i*side*10,-62) end
            end
        end
    elseif id=='antlion' then
        colour({0.78,0.64,0.40},a); love.graphics.ellipse('fill',0,-9,97,13)
        ellipse({0.30,0.36,0.47},0,-65,70,58,a,hit)
        for _,side in ipairs({-1,1}) do
            colour({0.30,0.36,0.47},a,hit)
            love.graphics.polygon('fill',side*24,-109,side*60,-191,side*14,-145)
            line(a,side*24,-109,side*60,-191,side*14,-145)
        end
        eyes(0,-85,a)
    elseif id=='bird' then
        ellipse(white,-68,-78,28,55,a,hit); ellipse(white,68,-78,28,55,a,hit)
        ellipse(cream,-29,-11,23,9,a,hit); ellipse(cream,29,-11,23,9,a,hit)
        ellipse(white,0,-89,65,80,a,hit)
        line(a,-18,-163,-24,-194); line(a,18,-163,24,-194)
        eyes(0,-126,a); ellipse({1,0.79,0.25},0,-101,42,24,a,hit)
        line(a,-38,-101,38,-101)
    end
    love.graphics.pop()
end

function Art.rakko(x,y,scale,attack,alpha)
    local attack_img=attack and Art.image('assets/toubatsu/rakko_attack.png')
    local img=attack_img
    if not img or not Textures.resolve(img) then
        img=Cast.images.rakko
        if img and not Textures.resolve(img) then img=nil end
    end
    love.graphics.push('all'); colour({1,1,1},alpha)
    if img then Textures.draw(img,x,y,0,scale,scale,img:getWidth()/2,img:getHeight())
    else
        love.graphics.translate(x,y); love.graphics.scale(scale,scale)
        love.graphics.setLineWidth(2)
        ellipse(white,0,-44,55,43,alpha)
        ellipse(cream,0,-39,37,38,alpha)
        ellipse({0.47,0.32,0.23},-40,-111,11,13,alpha)
        ellipse({0.47,0.32,0.23},40,-111,11,13,alpha)
        ellipse(cream,0,-91,51,42,alpha)
        eyes(0,-87,alpha); ellipse(ink,0,-76,4,3,alpha)
        colour({0.62,0.40,0.20},alpha)
        love.graphics.polygon('fill',-26,-123,-23,-116,-16,-113,-23,-110,-26,-103,-29,-110,-36,-113,-29,-116)
        ellipse(white,0,-53,43,10,alpha)
    end
    love.graphics.pop()
    if attack_img and img==attack_img then
        local points=require('weapon_points')[attack_img.path]
        if points then return x+(points[1]/points[3]-.5)*img:getWidth()*scale,y+(points[2]/points[4]-1)*img:getHeight()*scale end
    end
end

function Art.bag(x,y,alpha)
    love.graphics.push('all')
    local img=Art.image('assets/minigames/reward_bag.png')
    if img and Textures.resolve(img) then
        colour({1,1,1},alpha); local sc=54/img:getHeight()
        Textures.draw(img,x,y,0,sc,sc,img:getWidth()/2,img:getHeight())
    else
        love.graphics.translate(x,y); love.graphics.setLineWidth(2)
        ellipse({0.85,0.64,0.37},0,-22,22,23,alpha)
        colour({0.95,0.78,0.46},alpha); love.graphics.polygon('fill',-12,-56,12,-56,7,-41,-7,-41)
        line(alpha,-13,-41,13,-41)
    end
    love.graphics.pop()
end
return Art

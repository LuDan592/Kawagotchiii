local Textures = require("textures")
-- 可选配角素材：缺图／坏图均使用带名字的圆形；不把其他角色染色冒充。
local UI, L = require('ui'), require('lang')
local Cast = { images={} }
function Cast.load(root)
    local paths={}
    for _, id in ipairs({'momonga','kurimanju','rakko','shisa','furuhonya','ode','goblin',
        'ramen_yoroi','roudou_yoroi','chiikabu','pochette','grass_yoroi'}) do
        paths[id]=function()
            local path=(root or 'assets/cast')..'/'..id..'.png'
            if id=='pochette' and not love.filesystem.getInfo(path) then path=(root or 'assets/cast')..'/pochette_yoroi.png' end
            if not root and id=='pochette' and not love.filesystem.getInfo(path) then path='assets/shopkeeper.png' end
            return path
        end
    end
    Cast.images=Textures.lazy_images(paths)
end
-- scale 给定时按固定比例画（和主角同一比例尺），否则按框缩放
function Cast.draw(id,x,y,w,h,scale)
    local img=Cast.images[id]
    w,h=w or (img and scale and img:getWidth()*scale) or 120,h or (img and scale and img:getHeight()*scale) or 140
    if img then UI.char(img,x,y,scale or math.min(w/img:getWidth(),h/img:getHeight()))
    else
        love.graphics.setColor(id=='grass_yoroi' and {1,0.65,0.43} or {0.92,0.84,0.78})
        love.graphics.circle('fill',x,y-h/2,math.min(w,h)*0.42)
        love.graphics.setColor(UI.C.ink); love.graphics.circle('line',x,y-h/2,math.min(w,h)*0.42)
        UI.fit(L('cast.'..id),x-w/2,y-h/2-12,1,nil,w,'center')
    end
end
-- 场景里的配角小动作（2026-11-03 资料/官方互动与料理.md 6.9 P1）：assets/cast/anim/<id>_<act>_N.png，GPT 出图审过才放进来。
-- 有图就循环播放，没有图返回 false（调用方决定画静态图还是干脆不出现）。
Cast.FPS = 4
local acts = {}
function Cast.frames(id, act)
    local key = id .. "_" .. act
    if acts[key] == nil then
        local list = {}
        for i = 1, 8 do
            local path = "assets/cast/anim/" .. key .. "_" .. i .. ".png"
            if not love.filesystem.getInfo(path, "file") then break end
            list[#list + 1] = Textures.image(path)
        end
        acts[key] = #list > 0 and list or false
    end
    return acts[key]
end
function Cast.draw_act(id, act, x, y, scale, t)
    local list = Cast.frames(id, act)
    if not list then return false end
    local img = list[math.floor((t or love.timer.getTime()) * Cast.FPS) % #list + 1]
    UI.char(img, x, y, scale)
    return true
end
return Cast

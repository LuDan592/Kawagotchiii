-- 可选场景素材的稳定入口；缺图或坏图返回 false，由调用者保留原画面。
local T,UI=require('textures'),require('ui')
local A={cache={}}
function A.draw(path,x,y,w,h)
    if A.cache[path]==nil then A.cache[path]=T.image(path) or false end
    local img=A.cache[path]
    if not img or not T.resolve(img) then return false end
    UI.char(img,x,y,math.min(w/img:getWidth(),h/img:getHeight()))
    return true
end
return A

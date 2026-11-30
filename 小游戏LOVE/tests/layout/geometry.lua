-- 几何独立于场景。只在 CHII_TEST=layout 加载；PNG 不透明像素阈值 0.5。
local M={}
function M.rect(x,y,w,h) return {x=x,y=y,w=w,h=h} end
function M.intersect(a,b)
    local x,y=math.max(a.x,b.x),math.max(a.y,b.y)
    return M.rect(x,y,math.max(0,math.min(a.x+a.w,b.x+b.w)-x),math.max(0,math.min(a.y+a.h,b.y+b.h)-y))
end
function M.area(r) return r.w*r.h end
function M.contains(r,x,y) return x>=r.x and y>=r.y and x<r.x+r.w and y<r.y+r.h end
function M.inside(a,b,epsilon)
    epsilon=epsilon or 0
    return a.x>=b.x-epsilon and a.y>=b.y-epsilon and a.x+a.w<=b.x+b.w+epsilon and a.y+a.h<=b.y+b.h+epsilon
end
function M.bounds(t,r)
    local x1,y1=t:transformPoint(r.x,r.y)
    local x2,y2=t:transformPoint(r.x+r.w,r.y)
    local x3,y3=t:transformPoint(r.x,r.y+r.h)
    local x4,y4=t:transformPoint(r.x+r.w,r.y+r.h)
    local x,y=math.min(x1,x2,x3,x4),math.min(y1,y2,y3,y4)
    return M.rect(x,y,math.max(x1,x2,x3,x4)-x,math.max(y1,y2,y3,y4)-y)
end
function M.mask_bounds(t,mask)
    -- 旋转后不能只转 alpha 包围盒的四角：透明角落会夸大真正轮廓。
    local ox,oy=t:transformPoint(0,0)
    local ax,ay=t:transformPoint(1,0)
    local bx,by=t:transformPoint(0,1)
    if math.abs(ay-oy)<.00001 and math.abs(bx-ox)<.00001 then return M.bounds(t,mask.box) end
    local left,top,right,bottom=math.huge,math.huge,-math.huge,-math.huge
    for y,spans in pairs(mask.rows) do for _,span in ipairs(spans) do
        local b=M.bounds(t,M.rect(span[1],y,span[2]-span[1],1))
        left,top,right,bottom=math.min(left,b.x),math.min(top,b.y),math.max(right,b.x+b.w),math.max(bottom,b.y+b.h)
    end end
    return M.rect(left,top,right-left,bottom-top)
end
function M.transform()
    -- LÖVE 11.5 没有 getTransform；用实际变换过的三个点重建仿射变换。
    local x,y=love.graphics.transformPoint(0,0)
    local xx,xy=love.graphics.transformPoint(1,0)
    local yx,yy=love.graphics.transformPoint(0,1)
    local t=love.math.newTransform()
    t:setMatrix(xx-x,yx-x,0,x,xy-y,yy-y,0,y,0,0,1,0,0,0,0,1)
    return t
end
function M.json(v)
    local kind=type(v)
    if kind=='string' then
        return '"'..v:gsub('[%z\1-\31\\"]',function(c)
            return ({['"']='\\"',['\\']='\\\\',['\n']='\\n',['\r']='\\r',['\t']='\\t'})[c] or string.format('\\u%04x',c:byte())
        end)..'"'
    elseif kind=='table' then
        local out={}
        if #v>0 then
            for _,value in ipairs(v) do out[#out+1]=M.json(value) end
            return '['..table.concat(out,',')..']'
        end
        local keys={}; for k in pairs(v) do keys[#keys+1]=k end; table.sort(keys)
        for _,k in ipairs(keys) do out[#out+1]=M.json(tostring(k))..':'..M.json(v[k]) end
        return '{'..table.concat(out,',')..'}'
    elseif kind=='nil' then return 'null'
    else return tostring(v) end
end
function M.selftest()
    local a,b=M.rect(0,0,10,10),M.rect(5,2,10,4)
    assert(M.area(M.intersect(a,b))==20)
    assert(not M.inside(b,a) and M.inside(M.rect(1,1,8,8),a))
    local t=love.math.newTransform(20,30,0,-2,3)
    local box=M.bounds(t,M.rect(1,2,4,5))
    assert(box.x==10 and box.y==36 and box.w==8 and box.h==15,'Flipped alpha bounds')
    local mask={box=M.rect(0,0,10,10),rows={[0]={{0,1}},[9]={{9,10}}}}
    local rotated=M.mask_bounds(love.math.newTransform(0,0,math.pi/4),mask)
    assert(math.abs(rotated.w-math.sqrt(2))<.00001,'Rotated transparent corners must not expand alpha bounds')
end
return M

-- 专用帧自动接入与「合成双人」（两只各播自己的单人图并排）绘制路径；夹具只在隔离测试存档里创建。
local Anim,A,Roam,Family=require("anim"),require("activities"),require("roam"),require("family")
local M={}
function M.audit(G,log)
    local root="activity_test_tmp"
    love.filesystem.createDirectory(root)
    local Textures=require("textures")
    local draw=Textures.draw
    local ok,err=pcall(function()
        local data=love.filesystem.read("assets/chiikawa.png")
        for n=1,8 do
            assert(love.filesystem.write(root.."/chiikawa_act_study_"..n..".png",data))
        end
        local c={img=G.chars[1].img}; Anim.load(c,"chiikawa",root)
        local clip=c.anim.act_study
        assert(clip.real and #clip.frames==8,"Auto-load solo naming convention")
        assert(not c.anim.act_shiver.real and c.anim.act_shiver.frames==c.anim.idle.frames,"Activity idle fallback")
        assert(Anim.activity_frame(clip,"start",0)==1 and Anim.activity_frame(clip,"start",0.15)==2)
        assert(Anim.activity_frame(clip,"loop",0)==3 and Anim.activity_frame(clip,"loop",0.375)==6)
        assert(Anim.activity_frame(clip,"loop",0.5)==3 and Anim.activity_frame(clip,"finish",0.15)==8)
        -- 2026-10-25：双人合图全部撤下（合图里身体比单人图大 10–60%），不得再加载任何 duo_* 图。
        assert(Anim.duo==nil,"No combined duo loader")
        for _,f in ipairs(love.filesystem.getDirectoryItems("assets/anim")) do
            assert(not f:match("^duo_"),"Combined duo image still in assets/anim: "..f)
        end
        local resources={chars=G.chars,anims={},img={}}
        for i,char in ipairs(G.chars) do resources.anims[i]=Anim.new(char) end
        local r=Roam.new(resources,Family.new(0),function() return 0.99 end)
        r:set_area("home")
        for _,s in ipairs(r.actors) do r:wait(s) end
        assert(r:try_duo(A.duo[1]),"Reserve two idle neighbours")
        local d=r.duos[1]
        for _=1,900 do
            r:update(1/60)
            for _,anim in ipairs(resources.anims) do anim:update(1/60) end
            if d.state=="playing" then break end
        end
        assert(d.state=="playing","Walk to meeting without teleport")
        M.composed(G,log)
        local ax,ay=d.members[1].x,d.members[1].y
        r:update(1/60,1)
        assert(not r.actors[1].duo and not r.actors[2].duo and #r.duos==0,"Menu cancels shared ownership atomically")
        assert(r.actors[1].x==ax and r.actors[1].y==ay and r.actors[1].face==1,"Menu stop has no teleport")
    end)
    Textures.draw=draw
    for _,f in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root.."/"..f) end
    love.filesystem.remove(root)
    assert(ok,err)
    log("activity real-frame fixture/phase ranges/fallback/no-duo-images/menu-cancel/cleanup=OK")
end
-- 不透明像素的左右边界（图内像素坐标），按路径缓存
local opaque_cache={}
local function opaque(img)
    local path=rawget(img,"path")
    if not opaque_cache[path] then
        local data=love.image.newImageData(path)
        local W,H=data:getDimensions(); local x0,x1=W,-1
        for y=0,H-1,1 do for x=0,W-1 do
            local _,_,_,a=data:getPixel(x,y)
            if a>0.5 then if x<x0 then x0=x end; if x>x1 then x1=x end end
        end end
        data:release()
        opaque_cache[path]={x0,x1+1,W}
    end
    return unpack(opaque_cache[path])
end
-- 每个双人活动：两只各画一次自己的单人图（同 area.scale、不压扁），不画任何 duo_* 图，两只身体框不重叠。
function M.composed(G,log)
    local Textures=require("textures")
    local draw=Textures.draw
    local names={"chiikawa","hachiware","usagi"}
    local checked=0
    local ok,err=pcall(function()
        for _,area in ipairs({"home","map"}) do for _,def in ipairs(A.duo) do
            local resources={chars=G.chars,anims={},img={}}
            for i,char in ipairs(G.chars) do resources.anims[i]=Anim.new(char) end
            local f=Family.new(0)
            local r=Roam.new(resources,f,function() return 0.5 end)
            r:set_area(area)
            for _,s in ipairs(r.actors) do r:wait(s); s.timer=99 end
            local a,b=r.actors[def.members[1]],r.actors[def.members[2]]
            -- 让两人相邻（第三人移到最边上）
            local third=r.actors[6-a.id-b.id]
            local lo=math.max(r.area.x1,r.area.left+a.radius)
            a.x=lo; b.x=lo+a.radius+b.radius+20
            third.x=math.min(r.area.x2,r.area.right-third.radius)
            assert(r:try_duo(def),"Start composed duo "..def.id)
            local d=r.duos[1]
            for _=1,1200 do
                r:update(1/60); for _,anim in ipairs(resources.anims) do anim:update(1/60) end
                if d.state=="playing" and d.phase=="loop" and d.phase_t>1.2 then break end
            end
            assert(d.state=="playing" and d.phase=="loop","Duo reached loop "..def.id)
            local calls={}
            Textures.draw=function(image,cx,by,rot,sx,sy,ox,oy,...)
                local path=type(image)=="table" and rawget(image,"path") or ""
                assert(not path:match("/duo_"),"Combined duo image drawn: "..path)
                calls[#calls+1]={path=path,img=image,x=cx,y=by,r=rot or 0,sx=sx or 1,sy=sy or sx or 1,ox=ox or 0}
                return draw(image,cx,by,rot,sx,sy,ox,oy,...)
            end
            r:draw(function() end,{})
            Textures.draw=draw
            local boxes={}
            for slot,id in ipairs(def.members) do
                local mine={}
                for _,c in ipairs(calls) do if c.path:match("^assets/anim/"..names[id].."_[%w_]+%.png$") or c.path:match("^assets/anim/mood/"..names[id].."_[%w_]+%.png$") or c.path:match("^assets/"..names[id].."_[%w_]+%.png$") then mine[#mine+1]=c end end
                assert(#mine==1,"Member drawn exactly once from own solo frames: "..def.id.."/"..names[id].." got "..#mine)
                local c=mine[1]
                local scale=r.area.scale
                assert(math.abs(math.abs(c.sx)-scale)<=scale*0.01 and math.abs(c.sy-scale)<=scale*0.01,
                    string.format("Solo scale %s/%s sx=%.3f sy=%.3f area=%.3f",def.id,names[id],c.sx,c.sy,scale))
                -- 播的就是该成员 compose 指定的单人动作（有真图时）
                local want=def.compose[slot].clip
                local clip=G.chars[id].anim[want]
                if want~="idle" and (clip.real or def.compose[slot].stills) then
                    local found=false
                    for _,img in ipairs(clip.frames) do if img==c.img then found=true end end
                    -- 心情表情帧（assets/anim/mood/，只改眉嘴泪的 idle/walk）也算自己的单人图
                    if not found and want=="idle" and c.path:match("^assets/anim/mood/") then found=true end
                    assert(found,"Plays own solo clip "..want.." in "..def.id)
                end
                local x0,x1,W=opaque(c.img)
                local k=math.abs(c.sx)
                local l,rr
                if c.sx>=0 then l,rr=c.x+(x0-c.ox)*k,c.x+(x1-c.ox)*k else l,rr=c.x-(x1-c.ox)*k,c.x-(x0-c.ox)*k end
                -- 微倾（≤0.05 rad）时头顶最多横移 h*0.05，留余量
                local lean=math.abs(c.r)*c.img:getHeight()*k
                boxes[#boxes+1]={l=l-lean,r=rr+lean,id=id}
            end
            table.sort(boxes,function(p,q) return p.l<q.l end)
            assert(boxes[1].r<=boxes[2].l,string.format("Sprite boxes overlap in %s/%s: %.1f > %.1f",area,def.id,boxes[1].r,boxes[2].l))
            local prop=def.compose.prop
            if prop=="plate" then
                local plate=false; for _,c in ipairs(calls) do if c.path:match("plate%.png$") then plate=c end end
                assert(plate,"Snack plate drawn between them")
                assert(plate.x>boxes[1].l and plate.x<boxes[2].r,"Plate sits between them")
            end
            log(string.format("composed duo %s/%s gap=%.1fpx scale=%.2f",area,def.id,boxes[2].l-boxes[1].r,r.area.scale))
            checked=checked+1
        end end
    end)
    Textures.draw=draw
    assert(ok,err)
    log("composed duos="..checked.." own-solo-frames/solo-scale<=1%/no-overlap/no-duo-images=OK")
end
return M

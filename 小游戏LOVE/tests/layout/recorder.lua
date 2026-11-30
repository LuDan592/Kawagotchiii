-- 观察真实绘制，不替换素材/坐标。帧中每个对象保留绘制顺序、裁剪、透明像素边界。
local Geo=require('tests.layout.geometry')
local R={}; R.__index=R
local screen=Geo.rect(0,0,720,480)
local function scissor()
    local x,y,w,h=love.graphics.getScissor()
    return x and Geo.rect(x,y,w,h)
end
local function classify(path)
    if path:match('^assets/cast/') or path=='assets/shopkeeper.png' or
        path:match('^assets/anim/') or path:match('^assets/outfit/') or
        path:match('^assets/chiikawa') or path:match('^assets/hachiware') or path:match('^assets/usagi') or
        path:match('^assets/rpg/.*_hurt%.png$') or path:match('^assets/rpg/.*_down%.png$') or
        path:match('^assets/contest/crowd_') or path:match('^assets/contest/server_') or
        path:match('^assets/contest/chiikawa') or path:match('^assets/contest/hachiware') or
        path:match('^assets/contest/usagi') or path:match('^assets/contest/kurimanju') or
        path:match('^assets/contest/momonga') or path:match('^assets/contest/rakko') or
        path:match('^assets/minigames/kurimanju_') or path:match('^assets/mon_') or path:match('^assets/toubatsu/rakko_') then return 'character' end
    if path:match('/bg[^/]*%.png$') or path:match('/.*_room%.png$') or
        path:match('/.*_counter%.png$') or path:match('/grill_rest%.png$') then return 'background' end
    return 'image'
end
function R.new()
    return setmetatable({masks={},text_masks={},events={},active=false,counts={},seen_images={}},R)
end
function R:pixels(data)
    local w,h=data:getDimensions()
    local lo,top,hi,bottom=w,h,-1,-1
    local rows,total={},0
    for y=0,h-1 do
        local spans,start={},nil
        for x=0,w-1 do
            local _,_,_,a=data:getPixel(x,y)
            if a>=0.5 then
                lo,top,hi,bottom=math.min(lo,x),math.min(top,y),math.max(hi,x),math.max(bottom,y)
                start=start or x; total=total+1
            elseif start then spans[#spans+1]={start,x}; start=nil end
        end
        if start then spans[#spans+1]={start,w} end
        if #spans>0 then rows[y]=spans end
    end
    data:release()
    return {rows=rows,total=total,box=Geo.rect(lo,top,math.max(0,hi-lo+1),math.max(0,bottom-top+1)),w=w,h=h}
end
function R:mask(img)
    local path=img.path
    if not self.masks[path] then self.masks[path]=self:pixels(love.image.newImageData(path)) end
    return self.masks[path]
end
local function opaque(m,x,y)
    local row=m.rows[math.floor(y)]
    if row then for _,span in ipairs(row) do if x>=span[1] and x<span[2] then return true end end end
    return false
end
local function affine(t)
    local x,y=t:transformPoint(0,0)
    local a,b=t:transformPoint(1,0)
    local c,d=t:transformPoint(0,1)
    return {a-x,b-y,c-x,d-y,x,y}
end
function R:add(e)
    if not self.active then return end
    e.order=#self.events+1
    e.entrance=self.entrance or false
    e.submerged=self.submerged or false
    e.source=e.source or self:source()
    e.assist=self.assist_scope or false
    self.events[#self.events+1]=e
    self.counts[e.kind]=(self.counts[e.kind] or 0)+1
    return e
end
function R:source()
    for i=3,12 do
        local info=debug.getinfo(i,'Sl')
        if not info then break end
        local src=info.short_src
        if src and not src:find('tests/layout',1,true) and not src:match('^%[C%]') and
            src~='ui.lua' and src~='textures.lua' then return src..':'..info.currentline end
    end
    return 'unknown'
end
function R:begin(case,frame)
    self.events={}; self.active=true; self.case=case; self.frame=frame
end
function R:box(kind,x,y,w,h,label)
    if not self.active or w<=0 or h<=0 then return end
    local b=Geo.bounds(Geo.transform(),Geo.rect(x,y,w,h))
    local clip=scissor(); if clip then b=Geo.intersect(b,clip) end
    local _,_,_,alpha=love.graphics.getColor()
    return self:add({kind=kind,box=b,label=label,alpha=alpha,clip=clip})
end
function R:image(img,x,y,r,sx,sy,ox,oy,kx,ky)
    if not self.active or type(img)~='table' or not img.path then return end
    local kind=classify(img.path)
    if kind=='background' then return end
    local _,_,_,alpha=love.graphics.getColor()
    if alpha<0.05 or (sx or 1)==0 or (sy or sx or 1)==0 then return end
    local m=self:mask(img)
    if m.total==0 then
        if kind=='character' then self:add({kind='empty_character',label=img.path,box=Geo.rect(x or 0,y or 0,0,0),alpha=alpha}) end
        return
    end
    local t=Geo.transform()
    t:apply(love.math.newTransform(x or 0,y or 0,r or 0,sx or 1,sy or sx or 1,ox or 0,oy or 0,kx or 0,ky or 0))
    t:scale(img:getWidth()/m.w,img:getHeight()/m.h)
    local clip=scissor()
    self.seen_images[img.path]=true
    local parts={m}
    if img.path:match('/duo_') then
        if not m.parts then
            -- 双人合图左右各一位；分别计数，避免一位被挡 30% 被另一位的像素稀释为 15%。
            m.parts={}
            for half=1,2 do
                local left,right=(half-1)*math.floor(m.w/2),half==1 and math.floor(m.w/2) or m.w
                local part={rows={},total=0,w=m.w,h=m.h}; local x1,y1,x2,y2=m.w,m.h,-1,-1
                for row,spans in pairs(m.rows) do for _,span in ipairs(spans) do
                    local a,b=math.max(left,span[1]),math.min(right,span[2])
                    if b>a then
                        part.rows[row]=part.rows[row] or {}; table.insert(part.rows[row],{a,b})
                        part.total=part.total+b-a; x1,y1,x2,y2=math.min(x1,a),math.min(y1,row),math.max(x2,b),math.max(y2,row+1)
                    end
                end end
                part.box=Geo.rect(x1,y1,x2-x1,y2-y1); m.parts[#m.parts+1]=part
            end
        end
        parts=m.parts
    end
    for part,mask in ipairs(parts) do
        local b=Geo.mask_bounds(t,mask)
        local point=require('weapon_points')[img.path]
        local tip=point and {t:transformPoint(point[1]*m.w/point[3],point[2]*m.h/point[4])}
        self:add({tip=tip,kind=kind,label=img.path..(#parts>1 and (' [member '..part..']') or ''),box=b,visible=clip and Geo.intersect(b,clip) or b,
            mask=mask,transform=t,inverse=t:inverse(),matrix=affine(t),inverse_matrix=affine(t:inverse()),clip=clip,alpha=alpha})
    end
end
function R:text(s,x,y,size,w,align,outline)
    if not self.active or s=='' then return end
    local UI=require('ui'); local font=UI.font[size or 2]
    s=UI.kinsoku(s,size,w)
    local _,lines=font:getWrap(s,w or 720)
    local t,clip=Geo.transform(),scissor()
    local names=require('lang')
    local label=false
    for i=1,6 do if s==names.line(i,'name') then label=true end end
    for index,line in ipairs(lines) do
        if line~='' then
            local width=font:getWidth(line)
            local offset=align=='center' and ((w or 720)-width)/2 or align=='right' and ((w or 720)-width) or 0
            local pad=outline and (size>=4 and 3 or 2) or 0
            local key=tostring(font)..':'..line
            local ink=self.text_masks[key]
            if not ink then
                -- Fusion Pixel 的行高不是可见字高。用相同字体栅格化一次后缓存真实 alpha 边界。
                local cw,ch=math.max(1,math.ceil(width)+8),font:getHeight()+16
                local canvas=love.graphics.newCanvas(cw,ch,{dpiscale=1})
                love.graphics.push('all'); love.graphics.setCanvas(canvas)
                love.graphics.origin(); love.graphics.setScissor(); love.graphics.setShader()
                love.graphics.clear(0,0,0,0); love.graphics.setColor(1,1,1); love.graphics.setFont(font)
                love.graphics.print(line,4,4)
                love.graphics.pop()
                local data=canvas:newImageData(); local left,top,right,bottom=cw,ch,-1,-1
                for py=0,ch-1 do for px=0,cw-1 do
                    local _,_,_,a=data:getPixel(px,py)
                    if a>=.5 then left,top,right,bottom=math.min(left,px),math.min(top,py),math.max(right,px),math.max(bottom,py) end
                end end
                data:release(); canvas:release()
                ink=Geo.rect(left-4,top-4,math.max(0,right-left+1),math.max(0,bottom-top+1))
                self.text_masks[key]=ink
            end
            local b=Geo.bounds(t,Geo.rect(x+offset+ink.x-pad,y+(index-1)*font:getHeight()*font:getLineHeight()+ink.y-pad,ink.w+pad*2,ink.h+pad*2))
            local raw=b
            if clip then b=Geo.intersect(b,clip) end
            if b.w>0 and b.h>0 then self:add({kind='text',label=line,box=b,raw=raw,name_label=label,alpha=1}) end
        end
    end
end
function R:install()
    local UI,T=require('ui'),require('textures')
    local observer=self
    local Art=require('toubatsu_art'); local monster=Art.monster
    Art.monster=function(G,target,stage,x,y,h,options)
        options=options or {}
        local path='assets/'..target.img..(stage==2 and '_phase2' or '')..'.png'
        if observer.active and not love.filesystem.getInfo(path,'file') then
            -- 缺图怪物也检查：用生产后备画法栅格化基准轮廓，再应用真实位置/角度/比例。
            local label='procedural:'..target.id..':'..stage
            local mask=observer.masks[label]
            if not mask then
                observer.active=false
                local canvas=love.graphics.newCanvas(512,512,{dpiscale=1})
                love.graphics.push('all'); love.graphics.setCanvas(canvas); love.graphics.origin()
                love.graphics.setScissor(); love.graphics.setShader(); love.graphics.clear(0,0,0,0)
                monster(G,target,stage,256,256,200,{fallback=true})
                love.graphics.pop(); mask=observer:pixels(canvas:newImageData()); canvas:release()
                observer.masks[label]=mask; observer.active=true
            end
            local t=Geo.transform()
            t:apply(love.math.newTransform(x,y,options.rotation or 0,h/200,h/200,256,256))
            if (options.alpha or 1)>=.05 then
                observer:add({kind='character',label=label,box=Geo.mask_bounds(t,mask),mask=mask,
                    transform=t,inverse=t:inverse(),matrix=affine(t),inverse_matrix=affine(t:inverse()),alpha=options.alpha or 1})
            end
            local old=observer.active; observer.active=false
            monster(G,target,stage,x,y,h,options); observer.active=old
        else return monster(G,target,stage,x,y,h,options) end
    end
    -- 泡澡特写：角色只画到水面（scissor 切下半身）、泡沫盖在水面上——标记为 submerged，见 check
    local Bath=require('bath'); local soak=Bath.draw_soak
    Bath.draw_soak=function(...)
        local old=observer.submerged; observer.submerged=true
        soak(...); observer.submerged=old
    end
    -- 只豁免明确的逃跑出入场，其他战斗帧继续检查主角边界。
    local Hunt=require('toubatsu'); local actor=Hunt.draw_actor
    Hunt.draw_actor=function(s,a,...)
        local old=observer.entrance
        observer.entrance=s.state=='escape'
        actor(s,a,...); observer.entrance=old
    end
    local Cast=require('cast'); local cast_draw=Cast.draw
    Cast.draw=function(id,x,y,w,h,scale)
        observer:add({kind='npc_scale',label=id,box=Geo.rect(x,y,0,0),alpha=0,scale=scale})
        return cast_draw(id,x,y,w,h,scale)
    end
    local textbox=UI.textbox
    UI.textbox=function(s,x,y,w,h,...)
        local first=#observer.events
        local owner=Geo.bounds(Geo.transform(),Geo.rect(x,y,w,h))
        textbox(s,x,y,w,h,...)
        for i=first+1,#observer.events do if observer.events[i].kind=='text' then observer.events[i].owner=owner end end
    end
    local draw_hit=Hunt.draw_hit
    Hunt.draw_hit=function(s,x,y)
        local tx,ty=love.graphics.transformPoint(x,y)
        observer:add({kind='impact',label='weapon impact',box=Geo.rect(tx,ty,0,0),alpha=0})
        return draw_hit(s,x,y)
    end
    local draw=T.draw
    T.draw=function(img,...) observer:image(img,...); return draw(img,...) end
    local text,outlined,panel,notice,front=UI.text,UI.outlined,UI.panel,UI.notice,UI.front
    UI.text=function(s,x,y,size,color,w,align)
        observer:text(s,x,y,size,w,align or 'left'); return text(s,x,y,size,color,w,align)
    end
    UI.outlined=function(s,x,y,size,color,w,align)
        observer:text(s,x,y,size,w,align or 'center',true)
        local old=observer.active; observer.active=false
        local out=outlined(s,x,y,size,color,w,align); observer.active=old; return out
    end
    UI.panel=function(x,y,w,h,alpha)
        local e=observer:box('panel',x,y,w,h); if e then e.alpha=alpha or .82; e.radius=12 end
        local old=observer.in_panel; observer.in_panel=true
        panel(x,y,w,h,alpha); observer.in_panel=old
    end
    UI.notice=function(...)
        local old=observer.in_notice; observer.in_notice=true
        notice(...); observer.in_notice=old
    end
    UI.front=function(bg,rects)
        for _,r in ipairs(rects) do
            local e=observer:box('furniture',unpack(r)); if e then e.alpha=1; e.label=bg and bg.path end
        end
        return front(bg,rects)
    end
    local rectangle=love.graphics.rectangle
    love.graphics.rectangle=function(mode,x,y,w,h,...)
        if mode=='fill' and w>=8 and h>=8 and not observer.in_panel and observer.active then
            local _,_,_,alpha=love.graphics.getColor()
            if alpha>=.5 then
                local e=observer:box(observer.in_notice and 'notice' or 'shape',x,y,w,h)
                if e then e.radius=select(1,...) or 0 end
            end
        end
        return rectangle(mode,x,y,w,h,...)
    end
end
local function hit(e,x,y)
    if not Geo.contains(e.box,x,y) or e.clip and not Geo.contains(e.clip,x,y) then return false end
    if e.radius and e.radius>0 then
        local radius=math.min(e.radius,e.box.w/2,e.box.h/2)
        local cx=math.max(e.box.x+radius,math.min(e.box.x+e.box.w-radius,x))
        local cy=math.max(e.box.y+radius,math.min(e.box.y+e.box.h-radius,y))
        if (x-cx)^2+(y-cy)^2>radius^2 then return false end
    end
    if e.mask then
        local m=e.inverse_matrix or affine(e.inverse)
        local u,v=m[1]*x+m[3]*y+m[5],m[2]*x+m[4]*y+m[6]
        return opaque(e.mask,u,v)
    end
    return true
end
-- 对角色的所有不透明源像素逐点计算并集，交叠的面板不会重复计数。
local function covered(e,overlays)
    local count=0
    local m=e.matrix or affine(e.transform)
    local simple=math.abs(m[2])<.00001 and math.abs(m[3])<.00001
    for _,o in ipairs(overlays) do
        if o.mask and (math.abs(o.matrix[2])>.00001 or math.abs(o.matrix[3])>.00001) then simple=false; break end
    end
    if simple then
        -- 无旋转的角色对矩形前景：逐行求区间并集，仍是精确源像素计数。
        for y,spans in pairs(e.mask.rows) do
            local sy=m[4]*(y+.5)+m[6]; local intervals={}
            local function interval(left,right)
                left,right=(left-m[5])/m[1]-.5,(right-m[5])/m[1]-.5
                if left>right then left,right=right,left end
                intervals[#intervals+1]={math.ceil(left),math.ceil(right)}
            end
            for _,o in ipairs(overlays) do
                local box=o.clip and Geo.intersect(o.box,o.clip) or o.box
                if sy>=box.y and sy<box.y+box.h then
                    if o.mask then
                        local row=o.mask.rows[math.floor((sy-o.matrix[6])/o.matrix[4])]
                        for _,span in ipairs(row or {}) do
                            local a,b=span[1]*o.matrix[1]+o.matrix[5],span[2]*o.matrix[1]+o.matrix[5]
                            if a>b then a,b=b,a end
                            a,b=math.max(a,box.x),math.min(b,box.x+box.w)
                            if b>a then interval(a,b) end
                        end
                    else
                        local inset=0
                        if o.radius and o.radius>0 then
                            local radius=math.min(o.radius,o.box.w/2,o.box.h/2)
                            local dy=math.max(o.box.y+radius-sy,sy-(o.box.y+o.box.h-radius),0)
                            inset=radius-math.sqrt(math.max(0,radius^2-dy^2))
                        end
                        interval(math.max(box.x,o.box.x+inset),math.min(box.x+box.w,o.box.x+o.box.w-inset))
                    end
                end
            end
            table.sort(intervals,function(a,b) return a[1]<b[1] end)
            for _,span in ipairs(spans) do
                local ending=span[1]
                for _,range in ipairs(intervals) do
                    local lo,hi=math.max(ending,range[1]),math.min(span[2],range[2])
                    if hi>lo then count=count+hi-lo; ending=hi end
                end
            end
        end
        return count/e.mask.total
    end
    for y,spans in pairs(e.mask.rows) do
        for _,span in ipairs(spans) do for x=span[1],span[2]-1 do
            local sx,sy=m[1]*(x+.5)+m[3]*(y+.5)+m[5],m[2]*(x+.5)+m[4]*(y+.5)+m[6]
            for _,o in ipairs(overlays) do if hit(o,sx,sy) then count=count+1; break end end
        end end
    end
    return count/e.mask.total
end
function R:check()
    self.active=false
    local failures={}
    local function fail(code,a,b,detail)
        failures[#failures+1]={code=code,object=a.label or a.kind,source=a.source,box=a.box,
            other=b and (b.label or b.kind),other_box=b and b.box,detail=detail}
    end
    local events=self.events
    if self.modal_cut then
        -- 文字专项：全屏遮罩（暂停、结算、颁奖等）之下的内容本来就被盖住，只检查遮罩之上的一层。
        local cut=0
        for i,e in ipairs(events) do
            if (e.kind=='shape' or e.kind=='panel') and (e.alpha or 1)>=.5 and Geo.area(e.box)>=.8*720*480 then cut=i end
        end
        if cut>0 then local kept={}; for i=cut,#events do kept[#kept+1]=events[i] end; events=kept end
        -- 被后画的不透明面板整块盖住的文字（如比赛选择面板盖住座位名）看不见，不算叠字。
        local kept={}
        for i,e in ipairs(events) do
            local hidden=false
            if e.kind=='text' then for j=i+1,#events do
                local o=events[j]
                if (o.kind=='panel' or o.kind=='notice' or o.kind=='shape') and (o.alpha or 1)>=.9 and Geo.inside(e.box,o.box,0) then hidden=true; break end
            end end
            if not hidden then kept[#kept+1]=e end
        end
        events=kept
    end
    for i,e in ipairs(events) do
        if e.kind=='text_issue' then fail(e.code,e,nil,e.detail)
        elseif e.kind=='empty_character' then fail('character_empty',e)
        elseif e.kind=='character' then
            if not Geo.inside(e.box,screen,.5) and not e.entrance then fail('character_offscreen',e) end
            -- 泡澡特写（g2 bath.lua）：身体在水面下故意只画到水面；只允许下边被切，头顶和左右必须完整
            local sub_ok=e.submerged and e.clip and e.box.x>=e.clip.x-.5 and e.box.y>=e.clip.y-.5
                and e.box.x+e.box.w<=e.clip.x+e.clip.w+.5 and e.box.y+e.box.h*.55<=e.clip.y+e.clip.h
            if e.clip and not Geo.inside(e.box,e.clip,.5) and not sub_ok then fail('character_clipped',e) end
            local overlays={}
            for j=i+1,#events do
                local o=events[j]
                if o.kind~='text' and o.kind~='character' and o.alpha>=.5 and Geo.area(Geo.intersect(e.box,o.box))>0 then overlays[#overlays+1]=o end
                if self.case.clear_home_hud and (o.kind=='panel' or o.kind=='notice') and o.box.y<220
                    and Geo.area(Geo.intersect(e.box,o.box))>0 and covered(e,{o})>0 then
                    fail('home_hud_on_character',e,o,'top HUD must leave the character silhouette visible')
                end
            end
            if #overlays>0 then
                local ratio=covered(e,overlays)
                -- 泡澡：身体本来就藏在泡沫下面，只要求头（上 55%）不被盖
                if e.submerged then
                    local head=Geo.rect(e.box.x,e.box.y,e.box.w,e.box.h*.55)
                    for _,o in ipairs(overlays) do
                        if Geo.area(Geo.intersect(head,o.box))>0.25*Geo.area(head) then fail('character_occluded',e,o,'submerged head covered') end
                    end
                elseif ratio>.15 then fail('character_occluded',e,overlays[1],string.format('%.2f%% > 15%%',ratio*100)) end
            end
            -- 保守的头部保护区：上半身（包含耳朵）全部禁止系统提示侵入；不靠自动猜五官。
            local head=Geo.rect(e.box.x,e.box.y,e.box.w,e.box.h*.72)
            for j=i+1,#events do
                local o=events[j]
                if o.kind=='notice' and Geo.area(Geo.intersect(head,o.box))>1 then fail('notice_on_head',e,o) end
            end
        elseif e.kind=='text' then
            if not Geo.inside(e.box,screen,1) then fail('text_offscreen',e) end
            if e.owner and not Geo.inside(e.box,e.owner,1) then
                fail('text_outside_card',e,{box=e.owner,label='text owner'})
            end
            -- 找最近的、包含文字中心的背景框；单行 fit 的 scissor 已折算进最终可见边界。
            local cx,cy=e.box.x+e.box.w/2,e.box.y+e.box.h/2
            for j=i-1,1,-1 do
                local p=events[j]
                if (p.kind=='panel' or p.kind=='notice') and Geo.contains(p.box,cx,cy) then
                    if not Geo.inside(e.box,p.box,1) then fail('text_outside_panel',e,p)
                    -- 面板描边 3px（居中画，往里占 1.5px）：字形压到描边上看着像被切（2026-10-25 吃饭菜单「草莓蛋糕」）。
                    -- 原检查只要求在外框内 1px，压线也算合格；现在要求字形离外框 ≥2px（描边往里占 1.5px）。
                    -- 正在 scissor 里滑入的卡片（比赛排名卡升起）不算。
                    elseif p.kind=='panel' and not (p.clip and not Geo.inside(p.box,Geo.rect(p.clip.x+1,p.clip.y+1,p.clip.w-2,p.clip.h-2),0))
                        and not Geo.inside(e.box,Geo.rect(p.box.x+2,p.box.y+2,p.box.w-4,p.box.h-4),0) then
                        fail('text_on_border',e,p) end
                    break
                end
            end
            for j=i+1,#events do
                local o=events[j]; local overlap=Geo.intersect(e.box,o.box)
                if o.kind=='text' and overlap.w>1 and overlap.h>1 then fail('text_overlap',e,o)
                elseif self.modal_cut and o.kind=='text' and overlap.w>1 and o.label~=e.label and
                    math.max(e.box.y,o.box.y)-math.min(e.box.y+e.box.h,o.box.y+o.box.h)<2 then
                    -- 文字专项：上下两行贴在一起（间隙不到 2px）看起来就是叠字
                    fail('text_cramped',e,o)
                elseif (o.kind=='panel' or o.kind=='notice' or o.kind=='furniture' or o.kind=='shape' or o.kind=='image' or o.kind=='character') and o.alpha>=.5 and Geo.area(overlap)>1 then
                    local amount=Geo.area(overlap)/math.max(1,Geo.area(e.box))
                    -- PNG 的空白不算遮挡：文字行中心网格与真实 alpha 相交。
                    if o.mask then
                        local n,total=0,0
                        for y=e.box.y+1,e.box.y+e.box.h-1,2 do for x=e.box.x+1,e.box.x+e.box.w-1,2 do
                            total=total+1; if hit(o,x,y) then n=n+1 end
                        end end
                        amount=n/math.max(1,total)
                    end
                    if amount>.05 then fail(e.name_label and 'name_obscured' or 'text_obscured',e,o,string.format('%.2f%%',amount*100)) end
                end
            end
        elseif e.kind=='panel' or e.kind=='notice' then
            if not Geo.inside(e.box,screen,1) then fail('panel_offscreen',e) end
        end
    end
    -- Nearby scenes must keep separate silhouettes. Combat only compares helpers to the player;
    -- weapon/monster contact is deliberate, unlike a returning helper walking through the player.
    for i,e in ipairs(events) do if e.kind=='character' then
        for j=i+1,#events do local o=events[j]
            local separate=o.kind=='character' and (self.case.separate_characters or self.case.assist_separation and e.assist~=o.assist
                and (e.label:match('assets/anim/') or e.label:match('assets/toubatsu/') or e.label:match('assets/cast/'))
                and o.label:match('assets/anim/'))
            if separate and o.kind=='character' and Geo.area(Geo.intersect(e.box,o.box))>1 then
                local ratio=math.max(covered(e,{o}),covered(o,{e}))
                if ratio>.15 then fail('character_overlap',e,o,string.format('%.2f%%',ratio*100)) end
            end
        end
    elseif e.kind=='npc_scale' and not e.scale then
        fail('npc_individual_fit',e,nil,'NPC must use the scene character scale, not an individual fit box')
    elseif e.kind=='impact' then
        local distance=math.huge
        for _,o in ipairs(events) do if o.tip then distance=math.min(distance,((o.tip[1]-e.box.x)^2+(o.tip[2]-e.box.y)^2)^.5) end end
        if distance>2 then fail('weapon_impact_detached',e,nil,string.format('distance %.2f px > 2 px',distance)) end
    end end
    return failures
end
function R:relations(scene)
    local failures={}
    if scene.podium_layout and (scene.phase=='podium' or scene.phase=='closed') then
        for i,a in ipairs(scene.podium_layout) do for j=i+1,#scene.podium_layout do local b=scene.podium_layout[j]
            if a.rank==b.rank and (math.abs(a.y-b.y)>.1 or a.medal~=b.medal) then
                failures[#failures+1]={code='tied_podium_mismatch',object='seats '..i..'/'..j,detail='Equal ranks require equal heights and medals'}
            end
        end end
    end
    local rendered={}
    for _,e in ipairs(self.events) do if e.kind=='text' then rendered[#rendered+1]=e.label:gsub('%s','') end end
    local required=self.case.required_text or self.case.require_result and scene.result_key and require('lang')(scene.result_key)
    if required and not table.concat(rendered):find(required:gsub('%s',''),1,true) then
        failures[#failures+1]={code='missing_state_feedback',object=required}
    end
    if require('lang').current=='zh' then
        for _,e in ipairs(self.events) do if e.kind=='text' then
            local text=e.label:gsub('エリアE','') -- 明确标出的原作短引白名单。
            for _,code in require('utf8').codes(text) do if code>=0x3040 and code<=0x30ff then
                failures[#failures+1]={code='untranslated_chinese_ui',object=e.label,box=e.box};break
            end end
        end end
    end
    if scene.kind then
        local bands={grass={380,395},lemon={420,430},rou={380,420},grill={378,390}}
        local band=bands[scene.kind]
        for _,e in ipairs(self.events) do if band and e.kind=='character' then
            local foot=e.box.y+e.box.h
            if foot<band[1]-1 or foot>band[2]+1 then failures[#failures+1]={code='character_off_ground',object=e.label,box=e.box} end
            if scene.kind=='grill' and e.label:match('^assets/[^/]+%.png$') and e.box.x+e.box.w/2<100 then
                failures[#failures+1]={code='character_on_stump',object=e.label,box=e.box}
            end
        end end
    end
    if self.case.name and self.case.name:match('^b1_nearby_map_') then
        local ground=self.case.name:match('map_shop_') and 438 or 353
        for _,e in ipairs(self.events) do if e.kind=='character' and e.label:match('^assets/cast/') then
            if math.abs(e.box.y+e.box.h-ground)>5 then
                failures[#failures+1]={code='visitor_off_ground',object=e.label,box=e.box}
            end
        end end
    end
    if self.case.forbid_text then for _,e in ipairs(self.events) do
        if e.kind=='text' then for _,word in ipairs(self.case.forbid_text) do
            if e.label:find(word,1,true) then failures[#failures+1]={code='stale_state_text',object=e.label,box=e.box} end
        end end
    end end
    if scene.kind=='lemon' and scene.complete then for _,e in ipairs(self.events) do
        if e.label=='assets/minigames/label.png' or e.label=='assets/minigames/label_outline.png' then
            failures[#failures+1]={code='completed_label_overlay',object=e.label,box=e.box}
        end
    end end
    if scene.kind=='grill' then
        local pan=require('minigames').PAN
        for _,e in ipairs(self.events) do if e.label and e.label:match('assets/minigames/mushroom_') and not e.label:match('plated') then
            local b=e.box
            -- 装盘后的香菇沿用 mushroom_cooked 真图画在右侧盘子里（盘心约 625,210），只检查锅里的。
            local on_plate=math.abs(b.x+b.w/2-625)<=50 and math.abs(b.y+b.h/2-205)<=25
            local x=math.max(math.abs(b.x-pan.x),math.abs(b.x+b.w-pan.x))
            local y=math.max(math.abs(b.y-pan.y),math.abs(b.y+b.h-pan.y))
            if not on_plate and (x/pan.rx)^2+(y/pan.ry)^2>1 then
                failures[#failures+1]={code='food_outside_pan',object=e.label,box=b}
            end
        end end
    end
    return failures
end
function R:serialize()
    local out={}
    for _,e in ipairs(self.events) do
        out[#out+1]={kind=e.kind,label=e.label,box=e.box,source=e.source,order=e.order,
            clip=e.clip,owner=e.owner,tip=e.tip,assist=e.assist,scale=e.scale,name_label=e.name_label,entrance=e.entrance,opaque_pixels=e.mask and e.mask.total}
    end
    return out
end
function R:selftest()
    Geo.selftest()
    local path='layout-alpha-fixture.png'
    local data=love.image.newImageData(20,20)
    for y=5,14 do for x=4,13 do data:setPixel(x,y,1,1,1,1) end end
    data:encode('png',path); data:release()
    local img=require('textures').image(path); local mask=self:mask(img)
    assert(mask.total==100 and mask.box.x==4 and mask.box.y==5 and mask.box.w==10 and mask.box.h==10,
        'Transparent canvas padding must not become character bounds')
    love.filesystem.remove(path); self.masks[path]=nil
    local function character()
        local mask={rows={},total=100,box=Geo.rect(0,0,10,10)}
        for y=0,9 do mask.rows[y]={{0,10}} end
        local t=love.math.newTransform(10,10)
        return {kind='character',label='fixture',box=Geo.rect(10,10,10,10),mask=mask,transform=t,inverse=t:inverse(),matrix=affine(t),inverse_matrix=affine(t:inverse()),alpha=1}
    end
    self:begin({},1); self:add(character()); self:add({kind='panel',box=Geo.rect(10,10,2,10),alpha=1})
    assert(self:check()[1].code=='character_occluded','20% solid mask is rejected')
    self:begin({},1); self:add(character()); self:add({kind='panel',box=Geo.rect(10,10,1,10),alpha=1})
    assert(#self:check()==0,'10% solid mask is allowed')
    self:begin({},1); local e=character(); e.box.x=-1; self:add(e)
    assert(self:check()[1].code=='character_offscreen')
    self:begin({},1)
    self:add({kind='text',label='name',name_label=true,box=Geo.rect(10,10,20,10),alpha=1})
    self:add({kind='panel',box=Geo.rect(10,10,20,10),alpha=1})
    assert(self:check()[1].code=='name_obscured')
    self:begin({},1)
    self:add({kind='text',label='a',box=Geo.rect(2,2,20,10),alpha=1})
    self:add({kind='text',label='b',box=Geo.rect(12,2,20,10),alpha=1})
    assert(self:check()[1].code=='text_overlap')
    -- 文字压在面板描边上（离外框 <2px）要报错；离外框 ≥2px 不报
    self:begin({},1)
    self:add({kind='panel',box=Geo.rect(0,0,200,50),alpha=1})
    self:add({kind='text',label='row',box=Geo.rect(20,30,60,19),alpha=1})
    assert(self:check()[1].code=='text_on_border','Text touching the panel border is rejected')
    self:begin({},1)
    self:add({kind='panel',box=Geo.rect(0,0,200,50),alpha=1})
    self:add({kind='text',label='row',box=Geo.rect(20,30,60,17),alpha=1})
    assert(#self:check()==0,'Text 3px inside the border is allowed')
    self:begin({},1); self:add({kind='panel',box=Geo.rect(0,0,20,20),alpha=1})
    self:add({kind='text',label='overflow',box=Geo.rect(10,10,15,8),alpha=1})
    assert(self:check()[1].code=='text_outside_panel')
    self:begin({},1); self:add(character()); self:add({kind='notice',box=Geo.rect(10,10,1,4),alpha=1})
    assert(self:check()[1].code=='notice_on_head')
    self:begin({},1)
    self:add({kind='text',label='card overflow',box=Geo.rect(10,10,40,10),owner=Geo.rect(10,10,20,20),alpha=1})
    assert(self:check()[1].code=='text_outside_card')
    self:begin({},1); self:add({kind='impact',label='test',box=Geo.rect(100,100,0,0),alpha=0})
    assert(self:check()[1].code=='weapon_impact_detached')
    self:begin({separate_characters=true},1); self:add(character()); self:add(character())
    assert(self:check()[1].code=='character_overlap')
    self:begin({},1)
    assert(self:relations({phase='podium',podium_layout={{rank=1,y=200,medal=1},{rank=1,y=230,medal=2}}})[1].code=='tied_podium_mismatch')
    self:begin({required_text='expected controls'},1)
    assert(self:relations({})[1].code=='missing_state_feedback','An empty control bar must not pass')
    self:begin({name='b1_nearby_map_shisa'},1)
    local floating=character();floating.label='assets/cast/shisa.png';self:add(floating)
    assert(self:relations({})[1].code=='visitor_off_ground','Separating a visitor by floating them is rejected')
    self.counts={}
end
return R

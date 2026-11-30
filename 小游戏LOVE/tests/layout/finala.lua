-- 终审 A（2026-10-25）：家里漫游/单人活动/双人合成/吃饭睡觉/菜单/服装/节日的逐帧截图集。
-- 只截图供人工逐张看（CHII_LAYOUT_GALLERY=1 + CHII_LAYOUT_EVERY），检查器照常判违规。
-- 用法：CHII_TEST=layout CHII_LAYOUT_SUITE=finala CHII_FINALA=<组> CHII_DATE=2026-03-15
local A=require('activities')
local Outfits,Festival=require('outfits'),require('festival')
local M={}
local function wear(c,char,id)
    local p=c.family().pets[char]
    p.owned[id]=true; p.wear=id; p.wear_day=Festival.date():gsub('-',''); p.manual_wear_day=c.G.festival.day
end
local function area_show(c,area)
    if area=='map' then c.show('map')
    elseif area~='home' then c.show('place',{place=area}) end
end
function M.build(add,ctx)
    local group=os.getenv('CHII_FINALA') or 'all'
    local function on(g) return group=='all' or group==g end
    local areas={'home','map','work','ramen','shop','home_hachiware','home_usagi','books','rest','toubatsu'}
    if on('roam') then
        -- 家里真实漫游 600 帧（含走、停、活动、双人），三只各当一次照顾对象
        for char=1,3 do add('roam_live_'..char,function() end,{char=char,frames=600,live=true}) end
        -- 走路逐帧左右
        for _,area in ipairs({'home','map'}) do for char=1,3 do for _,dir in ipairs({1,-1}) do
            local clip=ctx.G.chars[char].anim.walk
            add('walk_'..area..'_'..char..(dir<0 and '_left' or '_right'),function(c)
                area_show(c,area)
                local s=c.G.roam.actors[char]
                s.state,s.vx,s.vy,s.tx,s.ty,s.face,s.stride='walk',dir*20,0,s.x+dir*40,s.y,dir,1
                local anim=c.G.anims[char]; anim:play('walk',true); anim:set_facing(dir); anim:update(0.2)
            end,{char=char,frames=#clip.frames,before=function(c,n) c.G.anims[char].index=n end})
        end end end
        -- 睡觉（三只同时睡），idle 逐帧
        add('sleep_all',function(c)
            for i=1,3 do c.family().pets[i].sleeping=true; c.G.anims[i]:play('sleep',true) end
        end,{frames=12,before=function(c,n) for i=1,3 do local a=c.G.anims[i]; a.index=(n-1)%#c.G.chars[i].anim.sleep.frames+1 end end})
        add('idle_all',function() end,{frames=24,before=function(c,n) for i=1,3 do local a=c.G.anims[i]; a.index=(n-1)%#c.G.chars[i].anim.idle.frames+1 end end})
    end
    if on('bare5') then
        -- 2026-11-07：不穿衣服的原版跑步逐帧（吉伊、小八），家里往右跑
        for char=1,2 do
            local clip=ctx.G.chars[char].anim.run
            add('run_home_'..char..'_right',function(c)
                local s=c.G.roam.actors[char]
                s.state,s.vx,s.vy,s.tx,s.ty,s.face,s.stride='run',50,0,s.x+100,s.y,1,1
                local anim=c.G.anims[char]; anim:play('run',true); anim:set_facing(1); anim:update(0.1)
            end,{char=char,frames=#clip.frames,before=function(c,n) c.G.anims[char].index=n end})
        end
    end
    if on('act') then
        for _,area in ipairs(areas) do
            for char,defs in ipairs(A.solo) do for _,def in ipairs(defs) do
                local clip=ctx.G.chars[char].anim['act_'..def.id]
                local edges=area=='home' and {'left','right'} or {'right'}
                for _,edge in ipairs(edges) do
                    add('act_'..area..'_'..char..'_'..def.id..'_'..edge,function(c)
                        area_show(c,area)
                        local r=c.G.roam; r:start(r.actors[char],def)
                        local extreme=r.actors[1]
                        for _,a in ipairs(r.actors) do if (edge=='left' and a.x<extreme.x) or (edge=='right' and a.x>extreme.x) then extreme=a end end
                        r.actors[char].x,extreme.x=extreme.x,r.actors[char].x
                        local lo,hi=r:limits(r.actors[char]); r.actors[char].x=edge=='left' and lo or hi
                        c.G.anims[char]:play('act_'..def.id,true)
                    end,{char=char,frames=area=='home' and #clip.frames or 2,
                        before=function(c,n) c.G.anims[char].index=area=='home' and n or (n==1 and 1 or 5) end})
                end
            end end
        end
        -- 乌萨奇跑着喊：真实时间推进（跑过去再跑回来，查朝向）
        add('camera_live_home',function(c)
            local r=c.G.roam; r:start(r.actors[2],A.find(2,'camera')); r.actors[2].loop=4
        end,{char=2,frames=330,live=true})
        for _,area in ipairs({'home','map'}) do
            add('run_live_'..area,function(c)
                area_show(c,area)
                local r=c.G.roam; r:start(r.actors[3],A.find(3,'run_shout'))
            end,{char=3,frames=300,live=true})
        end
    end
    if on('duo') then
        local duo_areas={'home','map','map_picnic','work','ramen','shop','home_hachiware','home_usagi','books','rest','toubatsu'}
        for _,area in ipairs(duo_areas) do for _,def in ipairs(A.duo) do
            add('duo_'..area..'_'..def.id,function(c)
                if area=='map' then c.show('map',{place='work'})
                elseif area=='map_picnic' then c.show('map',{place='books'})
                elseif area~='home' then c.show('place',{place=area}) end
                local r=c.G.roam; local first,second=def.members[1],def.members[2]
                local third=6-first-second
                local a,b,other=r.actors[first],r.actors[second],r.actors[third]
                a.x=math.max(r.area.x1,r.area.left+a.radius)
                b.x=a.x+a.radius+b.radius+16
                other.x=math.min(r.area.x2,r.area.right-other.radius)
                if not r:try_duo(def) then print('FINALA no duo '..def.id..' '..area); return end
                local d=r.duos[1]; d.state='playing'; d.phase='loop'; d.phase_t=0; d.loop=3
                for _,s in ipairs(d.members) do s.x,s.y,s.vx,s.vy=s.tx,s.ty,0,0; s.state='duo'; s.face=s==d.left and 1 or -1; s.offset=nil end
            end,{frames=8,before=function(c,n)
                local d=c.G.roam.duos[1]; if not d then return end; local def=d.activity
                local age=({0.1,0.3,0.8,1.25,1.5,2.2,3.45,3.65})[n]
                d.age=age
                if age<def.start then d.phase,d.phase_t='start',age
                elseif age<def.start+d.loop then d.phase,d.phase_t='loop',age-def.start
                else d.phase,d.phase_t='finish',age-def.start-d.loop end
            end})
        end end
        -- 家里真实会合 → 双人 → 分开（live），每组一次
        for _,def in ipairs(A.duo) do
            add('duo_live_'..def.id,function(c)
                local r=c.G.roam
                for _,s in ipairs(r.actors) do s.timer=99 end
                local a,b=r.actors[def.members[1]],r.actors[def.members[2]]
                local third=r.actors[6-def.members[1]-def.members[2]]
                third.x=r.area.x2; a.x=r.area.x1+40; b.x=a.x+a.radius+b.radius+120
                assert(r:try_duo(def),'live duo '..def.id)
            end,{frames=480,live=true,before=function(c) for _,s in ipairs(c.G.roam.actors) do if s.state=='idle' and not s.duo then s.timer=99 end end end})
        end
    end
    if on('meal') then
        for char=1,3 do
            for _,food in ipairs(ctx.foods) do
                add('meal_home_'..char..'_'..food.img,function(c) c.meal(food) end,{char=char,frames=200,live=true})
            end
            add('meal_ramenshop_'..char,function(c) c.show('place',{place='ramen'}); c.meal(ctx.foods[2]) end,{char=char,frames=200,live=true})
            add('bath_'..char,function(c) c.show('home',{sel=3}); c.scene():update({a=true}) end,{char=char,frames=30,live=true})
            add('sleep_menu_'..char,function(c) c.show('home',{sel=4}); c.scene():update({a=true}) end,{char=char,frames=40,live=true})
        end
    end
    if on('menu') then
        for char=1,3 do
            for sel=1,6 do add('menu_'..char..'_'..sel,function(c) c.show('home',{sel=sel}) end,{char=char}) end
            for sel=1,#ctx.foods do add('food_'..char..'_'..sel,function(c) c.show('home',{sub='food',fsel=sel}) end,{char=char}) end
            add('status_'..char,function(c) c.show('home',{sub='status'}) end,{char=char})
            add('status_outfit_'..char,function(c)
                local list=Outfits.for_char(char,c.G.chars[char].outfit)
                -- 名字最长的一件
                local best,len=list[1],0
                for _,o in ipairs(list) do local n=#Outfits.name(o,char); if n>len then best,len=o,n end end
                wear(c,char,best.id); c.show('home',{sub='status'})
            end,{char=char})
            add('sleeping_menu_'..char,function(c) c.family().pets[char].sleeping=true; c.show('home',{sel=4}) end,{char=char,frames=4,live=true})
            add('awake_sleepbtn_'..char,function(c) c.show('home',{sel=4}) end,{char=char,frames=4,live=true})
        end
    end
    if on('outfit') then
        for char=1,3 do
            for _,o in ipairs(Outfits.for_char(char,ctx.G.chars[char].outfit)) do
                -- 站/走/坐（发呆）/活动/吃/睡：同一件衣服，三只里只有这只穿
                add('outfit_'..char..'_'..o.id..'_idle',function(c) wear(c,char,o.id) end,{char=char})
                add('outfit_'..char..'_'..o.id..'_walk',function(c)
                    wear(c,char,o.id)
                    local s=c.G.roam.actors[char]
                    s.state,s.vx,s.vy,s.tx,s.ty,s.face,s.stride='walk',-20,0,s.x-40,s.y,-1,1
                    local anim=c.G.anims[char]; anim:play('walk',true); anim:set_facing(-1); anim:update(0.2)
                end,{char=char,frames=8,live=true})
                local sit=char==1 and 'sit_daze' or char==2 and 'daze' or 'proud'
                add('outfit_'..char..'_'..o.id..'_sit',function(c)
                    wear(c,char,o.id); local r=c.G.roam; r:start(r.actors[char],A.find(char,sit))
                end,{char=char,frames=40,live=true})
                local act=char==1 and 'happy_hop' or char==2 and 'stretch' or 'spin'
                if A.allowed(A.find(char,act),true) then
                    add('outfit_'..char..'_'..o.id..'_act',function(c)
                        wear(c,char,o.id); local r=c.G.roam; r:start(r.actors[char],A.find(char,act))
                    end,{char=char,frames=40,live=true})
                end
                if char==3 then add('outfit_3_'..o.id..'_run',function(c)
                    wear(c,char,o.id); local r=c.G.roam; r:start(r.actors[3],A.find(3,'run_shout'))
                end,{char=3,frames=60,live=true}) end
                add('outfit_'..char..'_'..o.id..'_eat',function(c) wear(c,char,o.id); c.meal(ctx.foods[1]) end,{char=char,frames=40,live=true})
                add('outfit_'..char..'_'..o.id..'_sleep',function(c)
                    wear(c,char,o.id); c.family().pets[char].sleeping=true; c.G.anims[char]:play('sleep',true)
                end,{char=char})
                add('outfit_'..char..'_'..o.id..'_map',function(c) wear(c,char,o.id); c.show('map') end,{char=char})
            end
            -- 服装店：每件逐项选中
            for index,o in ipairs(Outfits.for_char(char,ctx.G.chars[char].outfit)) do
                add('shop_'..char..'_'..index,function(c) c.show('place',{place='shop',option=index}) end,{char=char})
            end
            add('shop_'..char..'_none',function(c) c.show('place',{place='shop',option=99}); c.scene().osel=#c.scene().place.opts end,{char=char})
            add('shop_bought_'..char,function(c)
                c.show('place',{place='shop',option=1}); c.scene():update({a=true})
            end,{char=char,frames=20,live=true})
        end
    end
    if on('fest') then
        for _,date in ipairs({'2026-10-31','2026-12-24','2026-01-01','2026-07-07','2026-03-15'}) do
            for _,area in ipairs({'home','map','work','ramen','shop','home_hachiware','home_usagi','books','rest'}) do
                add('fest_'..date..'_'..area,function(c)
                    c.G.festival:sync(c.G.chars,date)
                    for _,p in ipairs(c.family().pets) do p.manual_wear_day=nil end
                    if area=='home' then c.show('home') else c.show(area=='map' and 'map' or 'place',{place=area}) end
                    c.G.festival:sync(c.G.chars,date)
                end,{frames=90,live=true})
            end
        end
    end
end
return M

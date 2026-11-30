-- B2 行为回归与真实 draw 布局用例；不注入完成状态，不改正式素材。
local A,Anim,Roam,Family=require('activities'),require('anim'),require('roam'),require('family')
local Outfits,Life,Visits=require('outfits'),require('life'),require('visits')
local UI,L,Textures=require('ui'),require('lang'),require('textures')
local M={}
function M.audit(G,log)
    local original=Textures.draw
    local outfits,choices,frames=0,0,0
    local ok,err=pcall(function()
        for char,c in ipairs(G.chars) do
            for id,outfit in pairs(c.outfit) do
                outfits=outfits+1
                for _,poor in ipairs({false,true}) do
                    local f=Family.new(0); local p=f.pets[char]
                    if poor then p.hunger,p.energy,p.clean=1,1,1 end
                    for n=0,199 do
                        local d=A.choose(char,p,function() return n/200 end,nil,true)
                        assert(A.allowed(d,true),'Dressed choice must not require hands: '..id..'/'..d.id)
                        choices=choices+1
                    end
                end
                for _,action in ipairs({'idle','walk','eat','ramen','sleep'}) do
                    local anim=Anim.new(c); anim:play(action,true)
                    -- 2026-10-25 作者 的协调者定：有真睡觉图时穿衣睡觉用盖被真图（站着压暗的服装图像睁眼站着睡）
                    local real_sleep=action=='sleep' and c.anim.sleep.real
                    Textures.draw=function(image,...)
                        if real_sleep then
                            local hit=false; for _,f in ipairs(c.anim.sleep.frames) do if image==f then hit=true end end
                            assert(hit,'Dressed sleep uses real sleep frames '..id)
                        else
                            -- 服装动作套（资料/服装动作规范.md）有这一类就画服装真帧，否则服装立绘；都不会露出裸身
                            local ok=image==outfit
                            local set=c.outfit_sets and c.outfit_sets[outfit]
                            for _,clip in pairs(set or {}) do for _,f in ipairs(clip.frames) do if image==f then ok=true end end end
                            -- 吃饭时手里的食物图也算（foods.lua）
                            if not ok and type(image)=='table' and rawget(image,'path') and (image.path:match('^assets/food/') or image.path:match('bigbun') or image.path:match('ramen%.png')) then ok=true end
                            -- 11-06 作者 定：没有服装捧手帧时吃饭换回原版真吃帧（Anim.DRESSED_MEAL='undressed'），吃完穿回
                            local Anim=require('anim')
                            if not ok and Anim.MEAL[action] and Anim.DRESSED_MEAL=='undressed' and c.anim[action] then
                                for _,f in ipairs(c.anim[action].frames or {}) do if image==f then ok=true end end
                            end
                            assert(ok,'Complete outfit retained during '..id..'/'..action)
                        end
                        frames=frames+1
                    end
                    for _=1,math.ceil(Anim.duration(c,action)*60)+2 do
                        anim:draw(360,360,.9,1,outfit); anim:update(1/60)
                    end
                end
            end
        end
        Textures.draw=original
        -- 混装的任一搭档都会拦住全部现有持物/击掌活动；裸身组合仍可正常开始。
        for _,def in ipairs(A.duo) do for _,member in ipairs(def.members) do
            local f=Family.new(0)
            local r=Roam.new(G,f,function() return .99 end); r:set_area('home')
            local x={r.actors[1].x,r.actors[2].x,r.actors[3].x}
            r.actors[def.members[1]].x=x[1]; r.actors[def.members[2]].x=x[2]; r.actors[6-def.members[1]-def.members[2]].x=x[3]
            r.wear=function(i) return i==member and G.chars[i].outfit.pajama end
            -- 睡衣还没有动作套时拦住；有了动作套就按 Activities.allowed 判断（g2 服装动作）
            assert((not r:try_duo(def))==(not A.allowed(def,r:dress_rule2(def.members[1],def.members[2]))),'Mixed outfit rule '..def.id)
            if r.duos[1] then r:end_duo(r.duos[1],false) end
            r.wear=nil
            assert(r:try_duo(def),'Undressed duo remains available '..def.id)
            r.wear=function(i) return i==member and G.chars[i].outfit.pajama end
            r:update(1/60)
            assert(#r.duos==0,'Dressing during meeting cancels both owners')
            for _,s in ipairs(r.actors) do assert(not s.duo,'No stale duo owner') end
        end end
        for char,defs in ipairs(A.solo) do
            local r=Roam.new(G,Family.new(0),function() return .99 end); r:set_area('home')
            r.wear=function(i) return G.chars[i].outfit.pajama end
            for _,def in ipairs(defs) do
                r:start(r.actors[char],def)
                local rule=r:dress_rule(char)
                assert(A.allowed(def,rule) or not r.actors[char].activity,'Forced start obeys outfit rule')
                r:wait(r.actors[char])
                if not A.allowed(def,rule) then
                    r.wear=nil; r:start(r.actors[char],def)
                    r.wear=function(i) return G.chars[i].outfit.pajama end
                    r:update(1/60)
                    assert(not r.actors[char].activity,'Mid-activity outfit change cancels hands')
                end
            end
        end
        local f=Family.new(0); Visits.calendar(f,0)
        local s=Life.new(G,f,f.pets[1],0,function() end,function() end,function() end)
        s:update({a=true}); assert(s.empty)
        s:update({down=true}); assert(not s.empty and not s.needbook)
        s:update({a=true}); assert(s.needbook and not s.empty)
        s:update({down=true}); assert(not s.empty and not s.needbook)
        s:update({a=true}); assert(s.needbook)
        s:update({down=true}); s:update({a=true}); assert(s.child and not s.needbook)
        s:update({b=true}); assert(not s.child and not s.empty and not s.needbook)
        local ui=require('interface').new({family=function() return f end,save=function() end})
        assert(ui:hint('tip.food')); ui:update(5)
        assert(ui.tip_t==0 and ui.tip==nil and f.ui_seen['tip.food'],'Expired hint cleared; seen flag persists')
        ui.old_frame:release()
    end)
    Textures.draw=original
    assert(ok,err)
    log(string.format('B2 outfits=%d choice-samples=%d outfit-draw-call-checks=%d; mixed-duo/forced-start/mid-activity-change/life-feedback=OK',outfits,choices,frames))
end
local function dress(c,char,id)
    local p=c.family().pets[char]
    p.owned[id]=true; p.wear=id; p.wear_day=c.G.festival.day:gsub('-',''); p.manual_wear_day=c.G.festival.day
    assert(c.wear(char)==c.G.chars[char].outfit[id],'Actual worn asset '..id)
end
function M.build(add,ctx)
    for char=1,3 do
        for _,id in ipairs({'pajama','acorn','hakama','whitexmas'}) do
            if ctx.G.chars[char].outfit[id] then
                for _,food in ipairs(ctx.foods) do
                    -- 每种食物有自己的吃法（g2 foods.lua）：时长按实际播放的动作算
                    local ch=ctx.G.chars[char]
                    local count=math.ceil(Anim.duration(ch,require('foods').action(ch,food,ch.outfit[id]))*60)
                    add('b2_meal_'..char..'_'..id..'_'..food.img,function(c)
                        for i=1,3 do dress(c,i,'pajama') end
                        dress(c,char,id); c.meal(food)
                    end,{char=char,frames=count+3,live=true,
                        shots={2,math.floor(count*.5),count-1,count+3},
                        verify=function(c)
                            assert(not c.G.meal_t[char] and c.G.anims[char].last_image==c.wear(char),'Meal ends with same outfit')
                        end})
                end
                add('b2_sleep_'..char..'_'..id,function(c)
                    dress(c,char,id); c.family().pets[char].sleeping=true
                    c.G.anims[char]:play('sleep',true)
                end,{char=char,frames=12,live=true,
                    -- R1-03 原来要求睡觉也画服装立绘；2026-10-25 作者 的协调者改定：站着压暗的服装图像睁眼站着睡，
                    -- 改为穿衣睡觉也用盖被真睡觉图（衣服在被子里），色调和没穿衣睡觉一样；醒来后服装照常显示。
                    before=function(c,n) if n==10 then c.family().pets[char].sleeping=false end end,
                    verify=function(c)
                        local anim,sleep=c.G.anims[char],c.G.chars[char].anim.sleep
                        assert(anim.action=='idle' and anim.last_image==c.wear(char),'Outfit shows again after waking')
                        assert(c.G.b2_slept and c.G.b2_slept[char],'Slept with real sleep frames while dressed')
                    end,
                    after=function(c,n)
                        local anim,sleep=c.G.anims[char],c.G.chars[char].anim.sleep
                        if n<=8 and sleep.real then
                            local ok=false; for _,f in ipairs(sleep.frames) do if anim.last_image==f then ok=true end end
                            if n>1 then assert(ok,'Dressed sleep uses real sleep frame'); c.G.b2_slept=c.G.b2_slept or {}; c.G.b2_slept[char]=true end
                        end
                    end})
                add('b2_activity_'..char..'_'..id,function(c)
                    dress(c,char,id)
                    local r=c.G.roam
                    r:start(r.actors[char],A.find(char,char==1 and 'happy_hop' or char==2 and 'daze' or 'proud'))
                end,{char=char,frames=90,live=true,shots={20,45,70},verify=function(c)
                    for i,s in ipairs(c.G.roam.actors) do
                        if s.activity then assert(A.allowed(s.activity,c.wear(i)~=nil)) end
                    end
                end})
            end
        end
    end
    for _,def in ipairs(A.duo) do
        local allowed
        add('b2_duo_block_'..def.id,function(c)
            assert(not Roam.duos_enabled,'Test defaults must disable random duos')
            for i=1,3 do dress(c,i,'pajama') end
            local r=c.G.roam
            local x={r.actors[1].x,r.actors[2].x,r.actors[3].x};table.sort(x)
            r.actors[def.members[1]].x=x[1];r.actors[def.members[2]].x=x[2]
            r.actors[6-def.members[1]-def.members[2]].x=x[3]
            allowed=A.allowed(def,r:dress_rule2(def.members[1],def.members[2]))
            assert(r:try_duo(def)==allowed,'Outfit duo obeys actual action-set capabilities: '..def.id)
        end,{frames=90,live=true,verify=function(c)
            local ds=c.G.roam.duos
            if allowed then assert(#ds==1 and ds[1].activity==def,'Supported dressed duo stays active')
            else assert(#ds==0,'Unsupported dressed duo stays blocked') end
        end})
    end
    add('b2_life_feedback',function(c) c.life() end,{frames=64,live=true,shots={8,16,24,40,48,56},
        before=function(c,n)
            if n==2 or n==18 or n==50 then c.input({a=true}) end
            if n==10 or n==34 then c.input({down=true}) end
            if n==42 then c.input({up=true}) end
        end,
        after=function(c,n)
            local s=c.scene()
            if n==8 then assert(s.empty and not s.needbook) end
            if n==16 or n==40 or n==48 then assert(not s.empty and not s.needbook,'Choice clears old feedback') end
            if n==24 or n==56 then assert(s.needbook and not s.empty) end
        end})
    -- 同一操作里新产生的结果保留，移动/切菜单/离开场景时旧提示销毁。
    add('b2_notice_scope',function(c)
        local family=c.family()
        assert(require('pantry').buy(family,family.pets[family.current],'ramen','bun'),'Collect food before testing meal feedback')
        c.toast('pet.no_coins')
    end,{frames=54,live=true,shots={1,8,24,44,54},
        before=function(c,n)
            if n==3 then c.input({right=true}) end
            if n==12 then c.toast('pet.bathed'); c.input({b=true}) end -- 生活菜单入口
            if n==30 then c.show('home'); c.toast('pet.bathed'); c.input({a=true}) end -- 食物菜单
            if n==34 then c.input({a=true}) end -- 本次喂食新消息保留
            if n==46 then c.input({right=true}) end
        end,
        after=function(c,n)
            c.ui().fade=nil -- 反馈用例只检查转场后的稳定画面；菜单操作仍经生产主循环。
            if n==8 or n==24 or n==32 or n==54 then assert(c.feedback()==nil,'Old notice cleared across menu/scene/selection') end
            if n==44 then
                assert(c.feedback(),'Fresh meal notice survives menu close')
                assert(require('pantry').count(c.family(),'bun')==0,'Feedback follows an actual stored meal')
            end
        end})
    for _,tip in ipairs({true,false}) do
        add('b2_weeds_'..(tip and 'first_tip' or 'opening_hint'),function(c)
            c.show('weeds'); c.ui().tip='tip.weeds'; c.ui().tip_t=tip and 5 or 0
        end,{frames=3,verify=function(c)
            -- 拦截实际大字绘制，确认任意时刻只有一种教程。
            local outlined=UI.outlined; local count=0
            UI.outlined=function(text,...) if text==L('weeds.hint') then count=count+1 end end
            c.G.tip_on=tip; c.scene():draw(); UI.outlined=outlined
            assert(count==(tip and 0 or 1),'Exactly one weeds instruction')
        end})
    end
    for stage=1,6 do
        add(stage==6 and 'b2_ramen_complete' or 'b2_ramen_stage_'..stage,function(c)
            local s=c.show('mini',{kind='rou'})
            for _=1,stage==6 and 12 or stage-1 do
                for _=1,28 do s:update({}) end
                s.sel=s:expected(); s:update({a=true})
            end
            if stage==6 then assert(s.complete and s.bowls==3)
            else assert(s.stage==(stage==5 and 1 or stage) and s.bowls==(stage==5 and 1 or 0)) end
        end,{verify=function(c)
            local draw=Textures.draw
            local ok,err=pcall(function()
                Textures.draw=function(img,...)
                    assert(img.path~='assets/minigames/garlic.png' and img.path~='assets/minigames/seasoning.png','No container in finished bowl')
                    return draw(img,...)
                end
                c.scene():draw()
            end)
            Textures.draw=draw; assert(ok,err)
        end})
    end
end
return M

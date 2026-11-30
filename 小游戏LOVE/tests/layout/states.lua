local A,Anim=require('activities'),require('anim')
local Outfits,Festival,Visits=require('outfits'),require('festival'),require('visits')
local Toubatsu=require('toubatsu')
local L=require('lang')
local M={}
function M.build(ctx)
    local cases={}
    local function add(name,enter,opt)
        opt=opt or {}; opt.name=name; opt.enter=enter; cases[#cases+1]=opt
    end
    if os.getenv('CHII_LAYOUT_SUITE')=='b2' then require('tests.b2').build(add,ctx); return cases end
    if os.getenv('CHII_LAYOUT_SUITE')=='finala' then
        require('tests.layout.finala').build(add,ctx)
        local filter=os.getenv('CHII_LAYOUT_FILTER')
        if filter then local selected={}; for _,c in ipairs(cases) do if c.name:match(filter) then selected[#selected+1]=c end end; cases=selected end
        return cases
    end
    local function show(kind,opt) return function(c) c.show(kind,opt) end end
    add('title_continue',show('title'))
    add('title_new',show('title',{no_save=true}))
    -- 安卓/iOS 标题页只提示 START（ui.start_hint_mobile）：本用例期间把系统名换成 Android，结束时还原
    do
        local real_os
        add('title_mobile',function(c)
            real_os=real_os or love.system.getOS
            love.system.getOS=function() return 'Android' end
            c.show('title')
        end,{verify=function()
            love.system.getOS=real_os; real_os=nil
        end})
    end
    add('language',show('language'))
    for _,menu in ipairs({'pause','settings'}) do for sel=1,(menu=='settings' and 6 or 4) do
        add(menu..'_'..sel,function(c) c.show('home'); c.ui().menu=menu; c.ui().sel=sel end)
    end end
    for _,value in ipairs({0,10}) do add('settings_values_'..value,function(c)
        c.ui().menu='settings'; c.ui().sel=1
        local f=c.family(); f.bgm_volume,f.sfx_volume,f.voice_volume=value,value,value
        f.contest_hold=value>0; f.settings.tips=value>0
    end) end
    for char=1,3 do
        for sel=1,#ctx.G.home.MENU do add('home_'..char..'_menu_'..sel,show('home',{sel=sel}),{char=char}) end
        for sel=1,#ctx.foods do add('pantry_home_'..char..'_food_'..sel,function(c)
            for _,food in ipairs(c.foods) do assert(require('pantry').add(c.family(),food.id,9999)) end
            c.show('home',{sub='food',fsel=sel})
        end,{char=char}) end
        add('home_'..char..'_status',show('home',{sub='status'}),{char=char,verify=function(c)
            assert(c.G.home.highlight(c.scene())==c.G.home.index('status'),'Status page lights the status button')
        end})
        add('home_'..char..'_food_highlight',show('home',{sub='food',sel=ctx.G.home.index('status')}),{char=char,verify=function(c)
            assert(c.G.home.highlight(c.scene())==1,'Food list lights the eat button')
        end})
        -- 睡觉/起床按钮一次管三只（2026-10-25 作者）：三只都在睡才写「起床」，只要有一只醒着就写「睡觉」
        add('home_'..char..'_sleep_label',function(c)
            c.show('home',{sel=c.G.home.index('sleep')})
            for i=1,3 do c.family().pets[i].sleeping=i~=char end
        end,{char=char,frames=3,live=true,verify=function(c)
            assert(c.G.home.label('sleep')=='menu.sleep','Someone awake: button says Sleep (puts all three to bed)')
            c.family().pets[char].sleeping=true
            assert(c.G.home.label('sleep')=='menu.wake','All three asleep: button says Wake')
            c.family().pets[char].sleeping=false
        end})
        add('home_'..char..'_all_asleep',function(c)
            c.show('home',{sel=c.G.home.index('sleep')})
            for i=1,3 do c.family().pets[i].sleeping=true; c.G.anims[i]:play('sleep',true) end
        end,{char=char,frames=3})
        add('home_'..char..'_sleep',function(c) c.family().pets[char].sleeping=true; c.G.anims[char]:play('sleep',true) end,{char=char,frames=16,
            before=function(c,n) c.G.anims[char].index=(n-1)%#c.G.chars[char].anim.sleep.frames+1 end})
        for _,food in ipairs(ctx.foods) do
            add('home_'..char..'_'..food.img,function(c) c.meal(food) end,{char=char,frames=160,live=true})
        end
        -- 洗澡动画（渐暗→澡盆特写→回家闪光），整段逐帧
        add('home_'..char..'_bath',function(c) c.G.bath=require('bath').new(c.G,char) end,{char=char,frames=360,live=true})
    end
    for _,spec in ipairs({
        {id='goals_long_ears', home='chiikawa', char=3, x=155},
        {id='goals_hachiware', home='hachiware', char=2, x=150, action='act_guitar'},
        {id='food_tip_long_ears', home='hachiware', char=3, x=535, food=true},
        {id='food_tip_tall_outfit', home='hachiware', char=3, x=535, food=true, outfit='pk_dino'},
    }) do
        add('home_hud_audit_'..spec.id,function(c)
            c.show('home',{home=spec.home, sub=spec.food and 'food' or nil})
            if spec.food then
                for _,food in ipairs(c.foods) do assert(require('pantry').add(c.family(),food.id,1)) end
                c.scene().fsel=#c.foods
                c.ui().tip, c.ui().tip_t='tip.food',5
            end
            if spec.outfit then
                local p=c.family().pets[spec.char]
                p.owned[spec.outfit],p.wear,p.manual_wear_day=true,spec.outfit,c.G.festival.day
            end
            local roam=c.G.roam
            local extreme=roam.actors[1]
            for _,actor in ipairs(roam.actors) do
                if (spec.food and actor.x>extreme.x) or (not spec.food and actor.x<extreme.x) then extreme=actor end
            end
            local actor=roam.actors[spec.char]
            extreme.x,actor.x=actor.x,spec.x
            actor.y=roam.area.y1
            c.G.anims[spec.char]:play(spec.action or 'idle',true)
        end,{char=spec.char,clear_home_hud=true,required_text=spec.food and L('tip.food') or L('goal.title')})
    end
    add('home_hud_audit_save_failed',function(c)
        c.show('home',{home='chiikawa'})
        c.toast('home.trio')
        c.G.save_failed=true
    end,{clear_home_hud=true,required_text=L('save.failed'),forbid_text={L('home.trio'),L('home.at.chiikawa')}})
    for _,sub in ipairs({'food','status','wardrobe','pause'}) do
        add('home_hud_audit_save_failed_'..sub,function(c)
            c.show('home',{sub=sub ~= 'pause' and sub or nil})
            if sub == 'pause' then c.ui().menu,c.ui().sel='pause',1 end
            c.G.save_failed=true
        end,{required_text=L('save.failed')})
    end
    add('pantry_empty',show('home',{sub='food'}))
    for _,shop in ipairs({'ramen','cafe'}) do
        for index=1,#require('outings').find(shop).opts do
            add('pantry_entry_'..shop..'_'..index,show('place',{place=shop,option=index}))
        end
        for _,note in ipairs({'help','bought','empty_item','full','unavailable'}) do
            add('pantry_'..shop..'_'..note,function(c)
                c.show('place',{place=shop})
                local outing=c.scene()
                for i,o in ipairs(outing.place.opts) do
                    if o[1]=='pantry.entry.'..shop then outing.osel=i; outing:update({a=true}); break end
                end
                assert(c.scene().id=='food_shop')
                local Pantry,L=require('pantry'),require('lang')
                for _,food in ipairs(Pantry.catalog(shop)) do assert(Pantry.add(c.family(),food.id,9999)) end
                if note~='help' then c.scene().note=L('pantry.'..note,L('food.dorayaki')) end
            end)
        end
    end
    local messages={
        {'home.trio'},{'home.away',72},{'home.hush'},{'home.eating'},{'home.tired'},{'pet.no_coins'},
        {'pet.full'},{'pet.bathed'},{'pet.sleeping'},{'pet.morning'},{'pet.goodnight'},{'buns.home_win',150},
        {'buns.home_lose',0},{'outing.weeds_done',60},{'outing.hunt_win',30},{'outing.hunt_back'},
        {'pet.morning_all'},{'pet.goodnight_all'},
    }
    -- 每种上架食物吃完的提示（g2：7 种食物）
    for _,food in ipairs(ctx.foods) do messages[#messages+1]={food.msg} end
    -- 从翻译表存在的键构建，不制造不存在的系统文案。
    for index,msg in ipairs(messages) do
        add('home_notice_'..index,function(c) c.toast(unpack(msg)) end)
    end
    for _,key in ipairs({'food','outing','contest','weeds','grass','lemon','rou','grill','outdoor'}) do
        add('first_tip_'..key,function(c)
            if key=='food' then c.show('home',{sub='food'})
            elseif key=='outdoor' then c.show('outdoor',{id='acorns'})
            elseif key=='outing' then c.show('map')
            elseif key=='contest' then c.show('contest')
            elseif key=='weeds' then c.show('weeds')
            else c.show('mini',{kind=key}) end
            c.ui().tip='tip.'..key; c.ui().tip_t=5
        end)
    end
    -- 每处包含三位照顾对象、默认站位及漫游走到左右极限的状态。
    for _,place in ipairs({"work","ramen","shop","home_chiikawa","home_hachiware","home_usagi","books","rest","meadow","kitchen","toubatsu"}) do
        if place~='toubatsu' then add('map_'..place,show('map',{place=place})) end
        for char=1,3 do
            add('place_'..place..'_'..char,show('place',{place=place}),{char=char})
            for _,edge in ipairs({'left','right'}) do
                add('place_'..place..'_'..char..'_'..edge,function(c)
                    c.show('place',{place=place})
                    local r=c.G.roam; local s=r.actors[char]; local lo,hi=r:limits(s)
                    local extreme=r.actors[1]
                    for _,a in ipairs(r.actors) do if (edge=='left' and a.x<extreme.x) or (edge=='right' and a.x>extreme.x) then extreme=a end end
                    s.x,extreme.x=extreme.x,s.x
                    lo,hi=r:limits(s)
                    s.x=edge=='left' and lo or hi
                end,{char=char})
            end
        end
        add('place_'..place..'_notice',function(c) c.show('place',{place=place}); c.toast('pet.no_coins') end)
    end
    for _,spec in ipairs({
        {'work','game.locked'},{'work','life.none'},{'toubatsu','outing.hunt_tired'},
        {'ramen','food.ramen.msg'},{'ramen','pet.full'},{'ramen','visit.shisa.work'},{'ramen','visit.shisa.line'},
        {'ramen','mini.reward.food',10,5},{'work','mini.reward.work',3,3},
        {'books','book.bought'},{'books','book.owned'},
        {'rest','rest.ready'},{'rest','rest.owned'},{'rest','mini.reward.food',8,3},
        {'shop','pet.undressed'},{'shop','wardrobe.followed'},
        {'rest','outdoor.picnic.today'},{'meadow','outdoor.night_only'},{'meadow','outdoor.toast',{key='outdoor.acorns.name'},10},
        {'meadow','outing.too_tired'},
    }) do
        add('notice_'..spec[1]..'_'..spec[2]..(type(spec[3])=='table' and '_'..spec[3].key or spec[3] and '_'..tostring(spec[3]) or ''),function(c)
            c.show('place',{place=spec[1]}); c.toast(spec[2],spec[3],spec[4])
        end)
    end
    for char=1,3 do
        for index,outfit in ipairs(Outfits.for_char(char,ctx.G.chars[char].outfit)) do
            add('buy_'..char..'_'..outfit.id,function(c)
                c.show('place',{place='shop',option=index}); c.scene():update({a=true})
                assert(c.family().pets[char].owned[outfit.id],'Actual purchase '..outfit.id)
            end,{char=char,frames=2,before=function(c,n)
                if n==2 then c.scene():update({a=true}); assert(c.family().pets[char].coins==99999-outfit.price,'Wearing is free') end
            end})
            add('wear_home_'..char..'_'..outfit.id,function(c)
                c.family().pets[char].owned[outfit.id]=true
                c.family().pets[char].wear=outfit.id
                c.family().pets[char].wear_day=Festival.date():gsub('-','')
            end,{char=char})
        end
    end
    for _,event in ipairs(Visits.events) do
        local choices=event.id=='pochette' and 3 or (event.id=='momonga' or event.id=='rakko' or event.id=='furuhonya') and 2 or 1
        for sel=1,choices do for _,done in ipairs({false,true}) do
            add('visit_'..event.id..'_'..sel..(done and '_done' or '_choice'),function(c)
                local s=c.show('visit',{id=event.id}); s.sel=sel
                if done then s:update({a=true}) end
            end)
        end end
        add('nearby_'..event.id,function(c)
            c.show(event.area=='home' and 'home' or event.area=='map' and 'map' or 'place',{place=event.area})
            local f=c.family(); local st=Visits.state(f)
            st.pending[event.id]={area=event.area,day=st.day}
        end)
    end
    for sel=1,4 do
        add('life_'..sel,function(c) c.show('life').sel=sel end)
    end
    for _,key in ipairs({'empty','needbook'}) do add('life_'..key,function(c) c.show('life')[key]=true end) end
    for _,kind in ipairs({'exam','cook'}) do add('read_'..kind,show('read',{kind=kind})) end
    add('study_locked',show('study'))
    for step=1,4 do for _,help in ipairs({false,true}) do
        add('study_'..step..(help and '_hint' or ''),function(c)
            local s=c.show('study',{known=true}); s.step=step; s.help=help
        end)
    end end
    for _,known in ipairs({false,true}) do for index,tg in ipairs(Toubatsu.TARGETS) do
        add('catalog_'..tg.id..(known and '_known' or '_locked'),function(c) c.show('catalog',{known=known}).sel=index end)
    end end
    for _,kind in ipairs({'grass','lemon','rou','grill'}) do
        for char=1,3 do
            for _,state in ipairs({'start','help','pause','complete','recall','progress'}) do
                add('mini_'..kind..'_'..char..'_'..state,function(c)
                    local s=c.show('mini',{kind=kind})
                    if state~='start' then s.sample=false end
                    if state=='help' then s.help=true
                    elseif state=='pause' then s.paused=true
                    elseif state=='complete' or state=='recall' then
                        s.complete=true; s.step=7; s.bowls=3; s.plated={true,true,true}; s.flipped={3,3,3}
                        s.recall=state=='recall' and kind=='grass'
                    elseif state=='progress' then
                        s.step=3; s.offset=0; s.flipped={3,1,0}; s.plated={true}; s.stage=3; s.bowls=1
                        s.history={{1,1,1},{1,2,2},{1,3,3}}
                    end
                end,{char=char})
            end
            if kind=='lemon' then add('mini_lemon_'..char..'_rest',function(c) c.show('mini',{kind=kind}).rest=true end,{char=char}) end
        end
    end
    for char=1,3 do
        for slot=1,6 do add('weeds_'..char..'_'..slot,function(c)
            local s=c.show('weeds'); s.cur=slot; s.f=100; s:animate(1)
        end,{char=char}) end
        -- 真实进行中的除草：草冒出来、走格、拔草飞起（final-b：以前只截空坑的静态状态）
        add('weeds_'..char..'_live',function(c) c.show('weeds') end,{char=char,frames=300,live=true,shots={45,90,120,150,200,240,290},
            before=function(c,n)
                if n%12~=0 then return end
                local s=c.scene()
                if s.weeds[s.cur] then c.input({a=true}); return end
                for i in pairs(s.weeds) do
                    local row,crow=i>3,s.cur>3
                    if row~=crow then c.input({up=crow or nil,down=(not crow) or nil})
                    elseif i<s.cur then c.input({left=true}) else c.input({right=true}) end
                    return
                end
            end})
        add('weeds_'..char..'_result',function(c)
            local s=c.show('weeds'); s.f=1800; s.done=true; s.done_f=60; s.pulled=32
        end,{char=char})
        for _,tg in ipairs(Toubatsu.TARGETS) do
            add('hunt_'..char..'_'..tg.id,function(c) c.show('hunt',{id=tg.id}) end,{char=char,frames=3000,live=true,
                before=function(c,n) c.input(require('tests.rpg_driver').input(c.scene())) end,
                complete=function(c) return c.scene().result=='win' and c.scene().result_f>=65 end,
                verify=function(c) assert(c.scene().result=='win' and c.scene().result_f>=65,'Hunt includes completed reward') end})
            add('hunt_'..char..'_'..tg.id..'_retreat',function(c)
                local s=c.show('hunt',{id=tg.id}); s:begin_round(); s.rng=function() return 1 end; s:command(4); require('tests.rpg_driver').tick(s,{},56); s.result_f=75
            end,{char=char})
        end
    end
    require('tests.layout.dodge').add(add)
    -- 每个活动的真实帧全扫，左右边界各一次；不以单张待机代表活动。
    local areas={"home","map","work","ramen","shop","home_hachiware","home_usagi","books","rest","meadow","toubatsu"}
    if require('roam').areas.map_shop then areas[#areas+1]='map_shop' end
    for _,area in ipairs(areas) do
    for char,defs in ipairs(A.solo) do for _,def in ipairs(defs) do
        for _,edge in ipairs({'left','right'}) do
            local clip=ctx.G.chars[char].anim['act_'..def.id]
            add('activity_'..area..'_'..char..'_'..def.id..'_'..edge,function(c)
                if area=='map' then c.show('map')
                elseif area=='map_shop' then c.show('map',{place='shop'})
                elseif area~='home' then c.show('place',{place=area}) end
                if area=='map_shop' then c.G.roam:set_area('map_shop') end
                local r=c.G.roam; r:start(r.actors[char],def)
                local extreme=r.actors[1]
                for _,a in ipairs(r.actors) do if (edge=='left' and a.x<extreme.x) or (edge=='right' and a.x>extreme.x) then extreme=a end end
                r.actors[char].x,extreme.x=extreme.x,r.actors[char].x
                local lo,hi=r:limits(r.actors[char]); r.actors[char].x=edge=='left' and lo or hi
                c.G.anims[char]:play('act_'..def.id,true)
            end,{char=char,frames=#clip.frames,shots={1,3,5,7},before=function(c,n) c.G.anims[char].index=n end})
        end
    end end
    end
    -- 走路真帧逐帧（向右/向左各一遍）：查正面微侧、头中心不横跳、翻转后不倒着走（2026-10-25 小八走路新图）
    for _,area in ipairs({'home','map'}) do for char=1,3 do for _,dir in ipairs({1,-1}) do
        local clip=ctx.G.chars[char].anim.walk
        add('walk_'..area..'_'..char..(dir<0 and '_left' or '_right'),function(c)
            if area=='map' then c.show('map',{place='work'}) end
            local s=c.G.roam.actors[char]
            s.state,s.vx,s.vy,s.tx,s.ty,s.face,s.stride='walk',dir*20,0,s.x+dir*40,s.y,dir,1
            local anim=c.G.anims[char]; anim:play('walk',true); anim:set_facing(dir); anim:update(0.2)
        end,{char=char,frames=#clip.frames,shots={1,3,5,7},before=function(c,n) c.G.anims[char].index=n end})
    end end end
    for _,area in ipairs({'home','map','map_picnic'}) do for _,mirror in ipairs({false,true}) do for _,def in ipairs(A.duo) do
        add('duo_'..area..'_'..def.id..(mirror and '_mirror' or ''),function(c)
            if area~='home' then c.show('map',{place=area=='map_picnic' and 'books' or 'work'}) end
            local r=c.G.roam; local first,second=def.members[1],def.members[2]
            if mirror then first,second=second,first end
            local third=6-first-second
            local a,b,other=r.actors[first],r.actors[second],r.actors[third]
            a.x=math.max(r.area.x1,r.area.left+a.radius)
            b.x=a.x+a.radius+b.radius+16
            other.x=math.min(r.area.x2,r.area.right-other.radius)
            assert(r:try_duo(def),'Start duo '..def.id)
            -- 直接站到会合点（和真实会合后的间距一样），两只各播自己的单人动作
            local d=r.duos[1]; d.state='playing'; d.phase='loop'; d.phase_t=0; d.loop=3
            for _,s in ipairs(d.members) do s.x,s.y,s.vx,s.vy=s.tx,s.ty,0,0; s.state='duo'; s.face=s==d.left and 1 or -1; s.offset=nil end
        end,{frames=8,shots={3,4,5,6},before=function(c,n)
            -- 8 个时间点：起势前半/后半、循环里 4 个（含击掌最高点 1.25s、相机闪光 1.5s）、收势前半/后半
            local d=c.G.roam.duos[1]; local def=d.activity
            local age=({0.1,0.3,0.8,1.25,1.5,2.2,3.45,3.65})[n]
            d.age=age
            if age<def.start then d.phase,d.phase_t='start',age
            elseif age<def.start+d.loop then d.phase,d.phase_t='loop',age-def.start
            else d.phase,d.phase_t='finish',age-def.start-d.loop end
        end})
    end end end
    for char=1,3 do
        add('home_live_'..char,show('home'),{char=char,frames=600,live=true})
    end
    -- 三个家（homes.lua，2026-10-25）：每个家都查漫游、三只一起睡（躺到睡觉位）、各自吃、双人、来客站位、来访画面
    for _,h in ipairs(require('homes').list) do
        local id=h.id
        local function home(c,opt) opt=opt or {}; opt.home=id; return c.show('home',opt) end
        local function check(c)
            if c.G.img[h.bg] then
                assert(c.G.house==h and c.G.img.bg_home==c.G.img[h.bg],'Forced home '..id)
                assert(require('roam').areas.home==h.area,'Home walk band '..id)
            end
        end
        for char=1,3 do
            add('homes_'..id..'_live_'..char,function(c) home(c) end,{char=char,frames=600,live=true,verify=check})
        end
        -- 家里随机角色互动（life2）：每个互动在这个家里完整演一遍（含缺道具图的也强制演，字幕键都要画出来）
        for _,def in ipairs(require('interact').list) do
            add('homes_'..id..'_scene_'..def.id,function(c)
                home(c)
                assert(c.G.roam:scene_demo(def.id),'Start scene '..def.id..' in '..id..': '..tostring(c.G.roam.plan_why))
            end,{frames=math.ceil((def.len+9)*60),live=true,shots={},verify=function(c)
                assert(c.G.roam.scene==nil,'Scene '..def.id..' finished in '..id)
            end})
        end
        add('homes_'..id..'_sleep_all',function(c)
            for _,p in ipairs(c.family().pets) do p.sleeping=true end
            if c.G.roam then c.G.roam.area_key=nil end
            home(c)
        end,{frames=40,live=true,verify=function(c)
            check(c)
            local r=c.G.roam
            for i,s in ipairs(r.actors) do
                assert(s.x>=r.area.x1-0.01 and s.x<=r.area.x2+0.01 and s.y>=r.area.y1-0.01 and s.y<=r.area.y2+0.01,'Sleeper in band '..id..' '..i)
                for j,o in ipairs(r.actors) do if j~=i then
                    assert(math.abs(s.x-o.x)>=s.radius+o.radius+3.9,'Sleepers do not overlap '..id)
                end end
            end
        end})
        for char=1,3 do for _,food in ipairs(ctx.foods) do
            add('homes_'..id..'_meal_'..char..'_'..food.img,function(c) home(c); c.meal(food) end,{char=char,frames=120,live=true})
        end end
        for _,def in ipairs(A.duo) do
            add('homes_'..id..'_duo_'..def.id,function(c)
                home(c)
                local r=c.G.roam; local first,second=def.members[1],def.members[2]
                local a,b,other=r.actors[first],r.actors[second],r.actors[6-first-second]
                a.x=math.max(r.area.x1,r.area.left+a.radius)
                b.x=a.x+a.radius+b.radius+16
                other.x=math.min(r.area.x2,r.area.right-other.radius)
                if not r:try_duo(def) then
                    local t={}
                    for i,s in ipairs(r.actors) do t[#t+1]=string.format('%d:x=%.0f st=%s lk=%s duo=%s dr=%s',i,s.x,s.state,tostring(s.locked),tostring(s.duo),tostring(r:dressed(i))) end
                    error('Start duo '..def.id..' in '..id..' '..table.concat(t,' | '))
                end
                local d=r.duos[1]; d.state='playing'; d.phase='loop'; d.phase_t=0; d.loop=3
                for _,s in ipairs(d.members) do s.x,s.y,s.vx,s.vy=s.tx,s.ty,0,0; s.state='duo'; s.face=s==d.left and 1 or -1; s.offset=nil end
            end,{frames=4,shots={2},before=function(c,n)
                local d=c.G.roam.duos[1]; if d then d.age=d.activity.start+0.4*n; d.phase,d.phase_t='loop',0.4*n end
            end})
        end
        for _,event in ipairs(Visits.events) do if event.area=='home' then
            add('homes_'..id..'_guest_'..event.id,function(c)
                home(c)
                local st=Visits.state(c.family()); st.pending[event.id]={area='home',day=st.day}
            end,{frames=60,live=true})
            add('homes_'..id..'_visit_'..event.id,function(c) home(c); c.show('visit',{id=event.id}) end)
        end end
        add('homes_'..id..'_life',function(c) home(c); c.show('life') end)
        add('homes_'..id..'_pause',function(c) home(c); c.ui().menu='pause'; c.ui().sel=1 end)
    end
    for _,date in ipairs({'2026-10-31','2026-12-24','2026-01-01','2026-07-07','2026-03-15'}) do
        for _,area in ipairs({'home','map','shop','books'}) do
            add('festival_'..date..'_'..area,function(c)
                c.show(area=='home' and 'home' or area=='map' and 'map' or 'place',{place=area})
                c.G.festival:sync(c.G.chars,date)
            end)
        end
    end
    -- 完整三回合：每帧记录 READY/GO、上菜、鼓腮、回合排名、结算、颁奖。
    for index,opponents in ipairs({{2,3},{4,5},{5,6}}) do
        add('contest_'..opponents[1]..'_'..opponents[2],function(c) c.show('contest',{opponents=opponents,dessert=index==3}) end,
            {frames=index==1 and 4800 or 180,live=true,before=function(c,n)
                local s=c.scene()
                if n==2 or s.phase=='playing' and n%10==0 then c.input({a=true}) end
            end,verify=index==1 and function(c)
                local s=c.scene(); assert(s.phase=='podium' and s.phase_f>=180,'Full contest must reach settled podium')
            end or nil})
    end
    for char=1,6 do
        local player=char<=3 and char or 1
        local opponents=char<=3 and {4,5} or {2,char}
        local winner=char<=3 and 2 or 3
        add('podium_winner_'..char,function(c)
            local s=c.show('contest',{opponents=opponents,dessert=true})
            s.racers[winner].score=10000; s:finish(); s.phase='podium'
        end,{char=player,frames=100,before=function(c,n) c.scene().phase_f=n end})
        local clip=ctx.G.contest.chars[char]
        add('contest_poses_'..char,function(c)
            local s=c.show('contest',{opponents=opponents,dessert=true}); s.phase='playing'
        end,{char=player,frames=math.max(1,#clip.frames),before=function(c,n) c.scene().racers[winner].frame=n end})
    end
    -- 户外小活动（2026-10-25 g1）：开场、按 A 推进到完成（真实输入、动画逐帧）、结算面板；穿衣版走静态立绘
    for _,d in ipairs(require('outdoor').ACTIVITIES) do
        add('outdoor_'..d.id..'_start',show('outdoor',{id=d.id}))
        for char=1,3 do
            -- 11-19 看星星只在 19–22 点能完成：夜间活动把时钟拨到 20 点，验完拨回中午
            local function at(hour)
                local t=os.date('*t'); t.hour,t.min,t.sec=hour,0,0; ctx.G.time_offset=os.time(t)-(ctx.G.test_now or os.time())
            end
            add('outdoor_'..d.id..'_live_'..char,function(c) if d.night then at(20) end; return show('outdoor',{id=d.id})(c) end,
                {char=char,frames=260,live=true,shots={1,40,80,140,200,259},
                before=function(c,n) if n%30==0 then c.input({a=true}) end end,
                verify=function(c)
                    local ok=c.scene().complete and c.scene().summary
                    if d.night then at(12) end
                    assert(ok,'Activity completes with real input')
                end})
        end
        add('outdoor_'..d.id..'_dressed',function(c)
            for i,p in ipairs(c.family().pets) do p.owned.pajama=true; p.wear='pajama'; p.wear_day=require('festival').date():gsub('-','') end
            c.show('outdoor',{id=d.id})
        end,{frames=120,live=true,before=function(c,n) if n%30==0 then c.input({a=true}) end end})
    end
    -- 外出偶遇原作朋友（g6）：每位朋友 × 每个会出现的地点 × 每个选项，选前/选后；每位一段真实输入的动画；穿衣版；朋友列表
    local Enc=require('encounters')
    for _,d in ipairs(Enc.FRIENDS) do
        for _,place in ipairs(d.places) do
            for sel=1,#d.choices do for _,done in ipairs({false,true}) do
                add('encounter_'..d.id..'_'..place..'_'..sel..(done and '_done' or '_choice'),function(c)
                    local s=c.show('encounter',{id=d.id,place=place}); s.sel=sel
                    if d.choices[sel].prop=='bun' then require('pantry').add(c.family(),'bun') end
                    if done then s.t=1; s:update({a=true}); if s.greet then s:update({a=true}) end end
                end)
            end end
        end
        add('encounter_'..d.id..'_live',function(c)
            if d.id=='momonga' then require('pantry').add(c.family(),'bun') end
            c.show('encounter',{id=d.id,place=d.places[1]})
        end,{frames=150,live=true,shots={1,30,60,100,149},
            before=function(c,n) if n==20 then c.input({right=true}) elseif n==40 or n==60 then c.input({a=true}) end end,
            verify=function(c) assert(c.scene().done,'Encounter completes with real input') end})
        add('encounter_'..d.id..'_dressed',function(c)
            for _,p in ipairs(c.family().pets) do p.owned.pajama=true; p.wear='pajama'; p.wear_day=require('festival').date():gsub('-','') end
            c.show('encounter',{id=d.id,place=d.places[1]})
        end,{frames=90,live=true,before=function(c,n) if n==20 then c.input({a=true}) end end})
    end
    for sel=1,#Enc.FRIENDS do
        add('friends_locked_'..sel,function(c) c.show('friends').sel=sel end)
        add('friends_known_'..sel,function(c)
            local ids={}; for _,d in ipairs(Enc.FRIENDS) do ids[#ids+1]=d.id end
            c.show('friends',{met=ids}).sel=sel
        end)
    end
    -- 联机比赛（net.lua / mp.lua）：用假会话（不开网络）走完大厅每个界面、每条提示、对局里的离开确认和接管提示。
    local function stub_session(role,me,picks,locks)
        local S={role=role,me=me,state='lobby',choices=6,max=3,members={},count=0,seq=0}
        for slot,pick in pairs(picks) do S.members[slot]={pick=pick,lock=locks and locks[slot] or false,name='',hold=false}; S.count=S.count+1 end
        function S:all_locked() if self.count<2 then return false end for _,m in pairs(self.members) do if not m.lock then return false end end return true end
        function S:update() end
        function S:close() end
        function S:send_input() end
        function S:broadcast() end
        function S:pick() end
        function S:lock() end
        return S
    end
    for sel=1,2 do add('mp_menu_'..sel,function(c) c.show('mp',{mode='menu',sel=sel}) end) end
    add('mp_browse_searching',function(c) c.show('mp',{mode='browse',rooms={}}) end)
    add('mp_browse_rooms',function(c)
        -- 房间名由房主的语言生成，测试里按当前语言准备三条（含一条很长的）
        local lang=require('lang').current
        local names=({zh={'吉伊卡哇 的房间','小八和栗子馒头的长房间名测试','乌萨奇 的房间'},
            ja={'ちいかわの部屋','はちわれとくりまんじゅうの部屋','うさぎの部屋'},
            en={"Chiikawa's room","Hachiware & Kurimanju's room","Usagi's room"}})[lang]
        c.show('mp',{mode='browse',sel=2,rooms={
            {name=names[1],ip='192.168.1.20',port=47801,n=1,max=3},
            {name=names[2],ip='192.168.1.21',port=47801,n=3,max=3},
            {name=names[3],ip='192.168.1.22',port=47801,n=2,max=3}}})
    end)
    for field=1,4 do add('mp_ip_'..field,function(c) local s=c.show('mp',{mode='ip'}); s.ipf=field; s.ip={192,168,255,field==4 and 254 or 0} end) end
    add('mp_connecting',function(c) c.show('mp',{mode='connecting'}) end)
    for _,err in ipairs({'timeout','full','started','version','game','unavailable'}) do
        add('mp_error_'..err,function(c) c.show('mp',{mode='error',err=err}) end)
    end
    add('mp_room_host_pick',function(c) c.show('mp',{mode='room',session=stub_session('host',1,{[1]=1}) }) end)
    add('mp_room_host_wait',function(c) c.show('mp',{mode='room',session=stub_session('host',1,{[1]=1,[2]=2},{[1]=true})}) end)
    add('mp_room_host_start',function(c) c.show('mp',{mode='room',session=stub_session('host',1,{[1]=1,[2]=4,[3]=6},{[1]=true,[2]=true,[3]=true})}) end)
    add('mp_room_client_wait',function(c) c.show('mp',{mode='room',session=stub_session('client',2,{[1]=3,[2]=4,[3]=5})}) end)
    add('mp_room_client_pick',function(c) c.show('mp',{mode='room',session=stub_session('client',3,{[1]=3,[2]=4,[3]=6},{[1]=true})}) end)
    add('mp_room_client_locked',function(c) c.show('mp',{mode='room',session=stub_session('client',2,{[1]=2,[2]=1,[3]=5},{[1]=true,[2]=true})}) end)
    for _,role in ipairs({'host','client'}) do
        local me=role=='host' and 2 or 1
        local function match(c) return c.show('mp_match',{session=stub_session(role,role=='host' and 1 or 2,{[1]=1,[2]=2,[3]=6}),me=me}) end
        add('mp_match_'..role,function(c) match(c) end,{frames=240,live=true})
        add('mp_match_'..role..'_leave',function(c) local s=match(c); s.paused=true end)
        add('mp_match_'..role..'_leave_exit',function(c) local s=match(c); s.paused=true; s.pause_exit=true end)
        add('mp_match_'..role..'_takeover',function(c) local s=match(c); s.notice_t=300 end,{frames=3,live=true})
    end
    add('notice_ramen_mp.host_lost',function(c) c.show('place',{place='ramen'}); c.toast('mp.host_lost') end)
    add('map_meadow_walk',function(c) c.show('map',{place='meadow'}); c.toast('outing.walk',8) end)
    add('contest_pause',function(c) local s=c.show('contest'); s:begin(); s.paused=true end)
    for difficulty=1,3 do
        add('contest_difficulty_'..difficulty,show('contest',{difficulty=difficulty}))
    end
    -- 三语文字：其余能出现在画面上的文案也要走一遍（暂停里的退出项、按住吃、中途退出、烤制中、穿衣状态页、已拥有）。
    add('contest_pause_exit',function(c) local s=c.show('contest'); s:begin(); s.paused=true; s.pause_exit=true end)
    add('contest_hold',function(c) local s=c.show('contest'); s.options.hold_to_eat=true; s:begin() end)
    add('contest_aborted',function(c) local s=c.show('contest'); s:begin(); s:finish(true) end)
    for char=1,3 do
        add('mini_grill_'..char..'_wait',function(c)
            local s=c.show('mini',{kind='grill'}); s.sample=false; s.flipped={1,0,0}; s.sel=1
        end,{char=char})
        add('home_'..char..'_status_outfit',function(c)
            local p=c.family().pets[char]; p.owned.pajama=true; p.wear='pajama'; p.wear_day=require('festival').date():gsub('-','')
            c.family().contest_hold=true
            c.show('home',{sub='status'})
        end,{char=char})
    end
    -- 衣柜（状态页 A）：全部买过 / 一件没买；跟随节日、不穿、每个分类各停一次
    for char=1,3 do
        add('wardrobe_'..char..'_empty',function(c)
            local p=c.family().pets[char]; p.owned={}; p.wear=nil
            c.show('home',{sub='wardrobe'})
        end,{char=char})
        local function own_all(c)
            local p=c.family().pets[char]
            for _,o in ipairs(require('outfits').for_char(char,c.G.chars[char].outfit)) do p.owned[o.id]=true end
            return p
        end
        for _,sel in ipairs({1,2,3,10,20}) do
            add('wardrobe_'..char..'_sel'..sel,function(c)
                local p=own_all(c); p.wear='pajama'; p.manual_wear_day=c.G.festival.day
                c.show('home',{sub='wardrobe',wsel=sel})
            end,{char=char})
        end
    end
    add('notice_shop_pet.owned',function(c) c.show('place',{place='shop'}); c.toast('pet.owned') end)
    add('notice_rest_outing.closed',function(c) c.show('place',{place='rest'}); c.toast('outing.closed') end)
    -- 合并 A1/A3/cx1 后补的两处真实会出现的文案：同一天再次互动（不再给奖励）、存档写入失败提示（A3）
    add('visit_momonga_repeat',function(c)
        local s=c.show('visit',{id='momonga'}); local st=Visits.state(c.family())
        st.rewards['momonga:'..st.active]=true; s:update({a=true})
    end)
    add('audit_save_failed_and_ramen',function(c)
        c.show('place',{place='ramen'}); c.toast('food.ramen.msg'); c.G.save_failed=true
    end,{required_text=L('save.failed')})
    for _,kind in ipairs({'encounter','visit'}) do
        add('audit_empty_bun_'..kind,function(c)
            local s=c.show(kind,{id='momonga',place='meadow'}); s.sel=2; s.t=1; s:update({a=true})
        end,{required_text=L('visit.no_bun')})
    end
    add('audit_ramen_return_hint',function(c)
        local s=c.show('contest'); s:finish(); s.phase,s.phase_f='podium',require('buns').PODIUM_WAIT
    end,{required_text=L('buns.back')})
    add('audit_meal_goal',function(c)
        local f=c.family()
        f.goals={day=os.date('%Y-%m-%d',c.now()),list={{id='meal',base=0}}}
        c.show('home')
    end,{required_text=L('goal.meal',3)})
    add('audit_star_hours',function(c)
        c.show('place',{place='meadow'}); c.toast('outdoor.night_only')
    end,{required_text=L('outdoor.night_only')})
    add('audit_read_with_sleeping_member',function(c)
        c.family().pets[3].sleeping=true; c.show('read')
    end,{required_text=L('life.read')})
    require('tests.b2').build(add,ctx)
    require('tests.layout.b1').build(add,ctx)
    require('tests.layout.cooking').build(add,ctx)
    local filter=os.getenv('CHII_LAYOUT_FILTER')
    if filter then local selected={}; for _,c in ipairs(cases) do if c.name:match(filter) then selected[#selected+1]=c end end; cases=selected end
    if os.getenv('CHII_LAYOUT_STATIC')=='1' then
        local selected={}; for _,c in ipairs(cases) do if not c.live then selected[#selected+1]=c end end; cases=selected
    end
    assert(#cases>0,'Layout coverage must not be empty')
    return cases
end
return M

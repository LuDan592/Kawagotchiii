-- R2 回归：实际生产场景、实际按键；以连续状态复现跨页/结束原因。
local V,L,Anim=require('visits'),require('lang'),require('anim')
local M={}
function M.build(add,ctx)
    for _,spec in ipairs({{'rest','kurimanju'},{'work','rakko'},{'map','momonga'},{'map','shisa'},
        {'home','pochette'},{'home','furuhonya'},{'home','momonga'},{'books','furuhonya'}}) do
        add('b1_nearby_'..spec[1]..'_'..spec[2],function(c)
            c.show(spec[1]=='home' and 'home' or spec[1]=='map' and 'map' or 'place',{place=spec[1]=='map' and 'books' or spec[1]})
            local state=V.calendar(c.family(),c.now());state.pending[spec[2]]={area=spec[1],day=state.day}
        end,{separate_characters=true})
    end
    for _,id in ipairs({'momonga','shisa'}) do
        add('b1_nearby_map_shop_'..id,function(c)
            c.show('map',{place='shop'})
            local state=V.calendar(c.family(),c.now());state.pending[id]={area='map',day=state.day}
        end,{separate_characters=true})
    end
    add('b1_nearby_x',function(c)
        local scene=c.show('place',{place='work'})
        local state=V.calendar(c.family(),c.now());state.pending.rakko={area='work',day=state.day}
        scene:update({x=true});assert(c.scene().id=='rakko','X opens a calendar-initialized visitor')
    end,{required_text=L('visit.rakko')})
    -- 11-03 拜访地点：每个选项按一次，提示文字都要在画面里出现（随机结果用固定值逼出每一种）
    local function visit(name,place,option,rand,setup,want)
        add('b1_visit_'..name,function(c)
            local s=c.show('place',{place=place,option=option})
            local pet=c.family().pets[c.family().current]; pet.coins=50; pet.hunger=40; pet.sleeping=false
            if setup then setup(pet,c.family()) end
            local keep=math.random
            if rand then math.random=function(n) return n and math.min(n,rand) or rand end end
            local ok,err=pcall(function() s:update({a=true}) end)
            math.random=keep; assert(ok,err)
        end,{required_text=want and L(want) or nil})
    end
    local today=function(key) return function(pet) pet.stats['day_'..key]=os.date('%Y-%m-%d',os.time()) end end
    visit('cafe_dessert','cafe',1)
    for k=1,3 do visit('cafe_advice_'..k,'cafe',2,k,function(pet) pet.stats.day_cafe_advice=nil end,'cafe.advice.'..k) end
    visit('cafe_advice_done','cafe',2,nil,today('cafe_advice'),'cafe.advice.done')
    visit('rice_ok','rice',1,0.9,function(pet) pet.stats.day_rice=nil end)
    visit('rice_momonga','rice',1,0.1,function(pet) pet.stats.day_rice=nil end,'rice.momonga')
    -- 11-19 饭团是全家一起做：三只都做过才提示今天做过了
    visit('rice_done','rice',1,nil,function(_,f) for _,q in ipairs(f.pets) do today('rice')(q) end end,'rice.done')
    visit('sento_bath','sento',1,nil,nil,'sento.done')
    visit('sento_milk','sento',2,nil,nil,'sento.milk.done')
    -- 11-09 离开期间汇总卡片：离开 48 小时（饿/睡、补算上限、等着的友情）与离开 5 小时（都没事）两种
    local function away_case(name,hours,setup,want)
        add('b1_away_'..name,function(c)
            local Away,f=require('away'),c.family()
            for _,p in ipairs(f.pets) do p.hunger,p.clean,p.happy,p.energy,p.sleeping=90,90,90,90,false end
            local before=Away.snapshot(f)
            if setup then setup(f) end
            c.set_scene(Away.new(c.G,f,before,hours*3600,function() end))
        end,{frames=70,required_text=want})
    end
    away_case('long',48,function(f)
        for _,p in ipairs(f.pets) do p.hunger,p.clean,p.happy,p.energy=5,10,20,60 end
        f.pets[3].sleeping=true
        f.pets[1].stats.meals=60; require('affinity').state(f).news={{cast='ode',tier=1}}
    end,L('home.away',48))
    away_case('short',5,nil,L('away.fine'))
    -- 11-04 每日小目标：面板里「做一道菜」「完成」两种字，回家结算时的提示条
    add('b1_goals_panel',function(c)
        local Goals,day=require('goals'),os.date('%Y-%m-%d',c.now())
        local f=c.family(); Goals.today(f,day)
        f.goals.list={{id='cook',base=0,paid=false},{id='meal',base=0,paid=false},{id='bath',base=0,paid=false}}
        for _,p in ipairs(f.pets) do p.stats.meals=(p.stats.meals or 0)+5; p.stats.cook=0; p.stats.baths=0 end
        f.goals.list[2].base=0
        c.show('home')
    end,{required_text=L('goal.cook')})
    -- 11-06 两行小面板：每种目标当「下一个」时各显示一次（文字覆盖），三个都完成显示「完成」
    for _,d in ipairs(require('goals').POOL) do
        add('b1_goals_next_'..d.id,function(c)
            local Goals,day=require('goals'),os.date('%Y-%m-%d',c.now())
            local f=c.family(); Goals.today(f,day); f.goals.list={{id=d.id,base=0,paid=false}}
            for _,p in ipairs(f.pets) do p.stats[d.stat]=0 end
            c.show('home')
        end,{required_text=L('goal.'..d.id,d.n)})
    end
    add('b1_goals_all_done',function(c)
        local Goals,day=require('goals'),os.date('%Y-%m-%d',c.now())
        local f=c.family(); Goals.today(f,day); f.goals.list={{id='meal',base=0,paid=true}}
        for _,p in ipairs(f.pets) do p.stats.meals=10 end
        c.show('home')
    end,{required_text=L('goal.ok')})
    add('b1_goals_status',function(c)
        local f=c.family()
        f.goals={day=os.date('%Y-%m-%d',c.now()),list={{id='cook',base=0},{id='meal',base=0},{id='bath',base=0}}}
        for _,p in ipairs(f.pets) do p.stats.cook,p.stats.meals,p.stats.baths=0,0,0 end
        f.pets[1].stats.cook,f.pets[1].stats.meals=1,2
        c.show('home',{sub='status'})
    end,{required_text=L('goal.title')..L('goal.cook')..'1/1'..L('goal.meal',3)..'2/3'..L('goal.bath',2)..'0/2'})
    -- 11-06 朋友亲密度：8 位朋友 × 4 档升档场景（台词、回礼）、朋友列表（心形格子、翻台词）、升档提示条
    local Aff=require('affinity')
    for _,cast in ipairs(Aff.FRIENDS) do
        for tier=1,#Aff.TIERS do
            add('b1_aff_up_'..cast..'_'..tier,function(c)
                c.set_scene(Aff.show(c.G,cast,tier,function() end))
            end,{frames=40,required_text=L(Aff.line_key(cast,tier))})
        end
        add('b1_aff_friends_'..cast,function(c)
            local f=c.family(); local s=Aff.state(f)
            s.pts[cast]=Aff.TIERS[#Aff.TIERS]; s.got[cast]=#Aff.TIERS
            for i,id in ipairs(Aff.FRIENDS) do if id~=cast then s.pts[id]=Aff.TIERS[(i%4)+1]-1 end end
            local list=require('encounters').catalog_list()
            local sc=c.show('friends'); for i,d in ipairs(list) do if d.cast==cast then sc.sel=i end end
        end,{required_text=L('friends.aff_max')})
    end
    add('b1_aff_friends_mid',function(c)
        local f=c.family(); local s=Aff.state(f); s.pts.ode=20; s.got.ode=2
        local list=require('encounters').catalog_list()
        local sc=c.show('friends'); for i,d in ipairs(list) do if d.cast=='ode' then sc.sel=i end end
        sc:update({left=true})
    end,{required_text=L('friends.line',1,2,L(Aff.line_key('ode',1)))})
    add('b1_aff_friends_none',function(c)
        local f=c.family(); Aff.state(f).pts.kurimanju=2
        local sc=c.show('friends'); sc.sel=4
    end,{required_text=L('friends.noline')})
    add('b1_aff_friends_visit_only',function(c) c.show('friends'); local f=c.family(); Aff.state(f).pts.shisa=3; c.scene().sel=#require('encounters').catalog_list()-1 end,
        {required_text=L('friends.visit_only')})
    add('b1_aff_up_toast',function(c)
        c.show('home'); c.toast('aff.up',L('cast.roudou_yoroi'))
    end,{required_text=L('aff.up',L('cast.roudou_yoroi'))})
    -- 季节变化：四季名字（HUD）+ 四季家里/外出的粒子与色调，用 G.test_now 固定日期；最后一个用例把日期还原，不影响后面的用例
    local keep_now
    local function at(c,month)
        keep_now=keep_now or {c.G.test_now,c.G.time_offset}
        c.G.test_now=os.time({year=2026,month=month,day=15,hour=12}); c.G.time_offset=0
    end
    for _,sp in ipairs({{'spring',3},{'summer',7},{'autumn',10},{'winter',1}}) do
        add('b1_season_home_'..sp[1],function(c) at(c,sp[2]); c.show('home') end,{required_text=L('season.'..sp[1])})
        add('b1_season_out_'..sp[1],function(c) at(c,sp[2]); c.show('outdoor',{id='acorns'}) end,{frames=60})
    end
    add('b1_season_restore',function(c)
        if keep_now then c.G.test_now,c.G.time_offset=keep_now[1],keep_now[2] or 0; keep_now=nil end
        c.show('home')
    end)
    -- 11-07：飞鼠偶遇的「分包子」选项结果、同一天再次来访（奖励已领）
    add('b1_enc_momonga_snack',function(c)
        require('pantry').add(c.family(),'bun')
        local s=c.show('encounter',{id='momonga',place='meadow'});s.t=1;s.sel=2;s:update({a=true});s.t=2;s:update({a=true})
    end,{frames=60,required_text=L('enc.momonga.r2')})
    add('b1_visit_repeat',function(c)
        require('pantry').add(c.family(),'bun')
        local s=c.show('visit',{id='momonga'});s.sel=2;s:update({a=true})
        local s2=c.show('visit',{id='momonga'});s2.sel=2;s2:update({a=true})
    end,{required_text=L('visit.result.repeat')})
    add('b1_goal_done_toast',function(c)
        c.show('home'); c.toast('goal.done',L('goal.meal',3),5)
    end,{required_text=L('goal.done',L('goal.meal',3),5)})
    for _,dest in ipairs({3,4}) do
        add('b1_books_failed_purchase_to_'..dest,function(c)
            local s=c.show('place',{place='books',option=2});c.family().pets[c.family().current].coins=0
            s:update({a=true});s.osel=dest;s:update({a=true})
        end,{required_text=L(dest==3 and 'life.read' or 'study.title'),forbid_text={L('pet.no_coins')}})
    end
    for _,e in ipairs(V.events) do
        local choices=e.id=='pochette' and 3 or (e.id=='momonga' or e.id=='furuhonya') and 2 or 1
        for sel=1,choices do
            add('b1_visit_'..e.id..'_'..sel,function(c)
                if e.id=='momonga' and sel==2 then require('pantry').add(c.family(),'bun') end
                local s=c.show('visit',{id=e.id});s.sel=sel;s:update({a=true})
                if s.greet then s:update({a=true}) end
                assert(s.done and s.result_key and L(s.result_key)~=s.result_key,'Visible localized interaction result')
            end,{require_result=true})
        end
    end
    -- 「打招呼」：来访（飞鼠／乐啦／栗子馒头）和偶遇（5 位朋友）各自的回复选项、三个回复的回应
    for _,id in ipairs({'momonga','rakko','kurimanju'}) do
        add('b1_greet_visit_'..id..'_choices',function(c)
            local s=c.show('visit',{id=id});s.sel=1;s:update({a=true});assert(s.greet)
        end,{required_text=L('greet.'..id..'.say')})
        for reply=1,3 do
            add('b1_greet_visit_'..id..'_reply_'..reply,function(c)
                local s=c.show('visit',{id=id});s.sel=1;s:update({a=true});s.greet.sel=reply;s:update({a=true})
                assert(s.done and s.result_key=='greet.'..id..'.r'..reply)
            end)
        end
    end
    for _,id in ipairs({'momonga','rakko','roudou','kurimanju','ode'}) do
        local place=require('encounters').find(id).places[1]
        add('b1_greet_enc_'..id..'_choices',function(c)
            local s=c.show('encounter',{id=id,place=place});s.t=1;s:update({a=true});assert(s.greet)
        end,{required_text=L('greet.'..id..'.say')})
        for reply=1,3 do
            add('b1_greet_enc_'..id..'_reply_'..reply,function(c)
                local s=c.show('encounter',{id=id,place=place});s.t=1;s:update({a=true});s.greet.sel=reply;s.t=2;s:update({a=true})
                assert(s.done and s.result_key=='greet.'..id..'.r'..reply)
            end)
        end
    end
    for _,phase in ipairs({'ready','go','timeup','intermission'}) do
        add('b1_contest_'..phase,function(c)
            local s=c.show('contest');s:begin();s.phase=phase
            if phase=='timeup' then s.round_elapsed=require('buns').DURATION;s:finish() end
        end,{frames=32,before=function(c,n) c.scene().phase_f=n end})
    end
    add('b1_contest_round2',function(c) local s=c.show('contest');s:begin();s.round=2;s:start_round() end)
    add('b1_contest_withdrawal',function(c)
        local s=c.show('contest');s:begin();s.phase='playing';s.round_elapsed=300
        s:update({b=true});s:update({down=true});s:update({a=true})
        assert(s.result.aborted and s.round_elapsed==300 and s.phase=='timeup')
    end,{required_text=L('buns.aborted'),forbid_text={L('buns.timeup')}})
    for _,scores in ipairs({{3000,2000,1000},{3000,3000,1000},{3000,1000,1000},{2000,2000,2000}}) do
        add('b1_podium_'..table.concat(scores,'_'),function(c)
            local s=c.show('contest',{opponents={5,6},dessert=true})
            for i,v in ipairs(scores) do s.racers[i].score=v end
            s:finish();s.phase='podium'
        end,{frames=100,before=function(c,n) c.scene().phase_f=n end})
    end
    for char=1,3 do
        for _,id in ipairs({'bird','pink_bug'}) do
            add('b1_hit_'..char..'_'..id,function(c)
                local s=c.show('hunt',{id=id});s:begin_round()
                for _,a in ipairs(s.party) do if a.char==char then s.actor=a end end
                s.state='choose';s:command(2)
            end,{char=char,frames=42,live=true})
        end
        for _,kind in ipairs({'grass','lemon','rou','grill'}) do
            for _,state in ipairs({'start','progress','paused','complete','recall'}) do
                local controls=state=='paused' and 'mini.pause' or
                    (state=='complete' or state=='recall') and (kind=='grass' and
                        (state=='recall' and 'mini.grass.recall_done' or 'mini.grass.recall') or 'mini.done') or
                    state=='start' and kind=='grass' and 'mini.controls.sample' or 'mini.controls.'..kind
                add('b1_mini_'..kind..'_'..char..'_'..state,function(c)
                    local s=c.show('mini',{kind=kind})
                    if state=='progress' then
                        s.sample=false;s.step=3;s.offset=0;s.stage=2;s.sel=2;s.flipped={3,2,1}
                    elseif state=='paused' then s.paused=true
                    elseif state=='complete' or state=='recall' then
                        s.sample=false;s.complete=true;s.step=7;s.bowls=3;s.flipped={3,3,3};s.plated={true,true,true}
                        s.recall=state=='recall' and kind=='grass'
                    end
                end,{char=char,separate_characters=true,required_text=L(controls),forbid_text=(state=='complete' or state=='recall' or state=='paused') and
                    {L('mini.controls'),L('mini.controls.'..kind)} or nil})
            end
        end
    end
end
return M

local C=require('tests.daily_common')
local V,Study,Family,Life,Cast=require('visits'),require('study'),require('family'),require('life'),require('cast')
local M={prepare=C.prepare}
local function time(day,hour) return os.time({year=2026,month=10,day=day,hour=hour or 12,min=0,sec=0}) end
local function audit(ctx)
    love.filesystem.createDirectory('cast_test_tmp')
    love.filesystem.write('cast_test_tmp/momonga.png','invalid PNG')
    Cast.load('cast_test_tmp'); assert(not Cast.images.momonga and not Cast.images.rakko)
    love.filesystem.remove('cast_test_tmp/momonga.png'); love.filesystem.remove('cast_test_tmp'); Cast.load()
    local Aff=require('affinity')
    -- 朋友要亲密度 2 档（16 点）才会来家里（V.HOME_MIN_TIER）；外出地点的来访不受限
    local function close_friends(g) for _,c in ipairs({'pochette','momonga','furuhonya'}) do Aff.state(g).pts[c]=16 end end
    local f=Family.new(time(21)); local p=f.pets[1]; local s=V.calendar(f,time(21))
    do
        local g=Family.new(time(21)); g.pets[1].owned.pajama=true; V.calendar(g,time(21))
        local ev; for _,v in ipairs(V.events) do if v.id=='pochette' then ev=v end end
        assert(V.HOME_MIN_TIER==2)
        Aff.state(g).pts.pochette=15; assert(Aff.tier(g,'pochette')==1 and not V.eligible(g,ev,'home',12),'Tier 1 friend does not come home')
        Aff.state(g).pts.pochette=16; assert(Aff.tier(g,'pochette')==2 and V.eligible(g,ev,'home',12),'Tier 2 friend comes home')
        Aff.state(g).pts.pochette=50; assert(V.eligible(g,ev,'home',12),'Old saves above tier 2 unchanged')
        local rk; for _,v in ipairs(V.events) do if v.id=='rakko' then rk=v end end
        for _,q in ipairs(g.pets) do q.stats.toubatsu=3 end
        assert(Aff.tier(g,'rakko')==0 and V.eligible(g,rk,'work',12),'Outside visits are not gated by affinity')
        -- 出门：家里挂着的来访作废；离开地点：那里的作废
        local s2=V.state(g); s2.pending.pochette={day=s2.day,area='home'}; s2.pending.rakko={day=s2.day,area='work'}
        V.clear_area(g,'home'); assert(not s2.pending.pochette and s2.pending.rakko,'Leaving home clears home visits only')
        V.clear_area(g,'work'); assert(not s2.pending.rakko)
        s2.pending.pochette={day=s2.day,area='home'}
        V.poll(g,'map',time(21),function(n) return n and 1 or 0.99 end)
        assert(V.available(g,'home')==nil and not s2.pending.pochette,'Out and about: no home visit pops or lingers')
        assert(not s2.seen.momonga_outside,'Momonga is no longer triggered by an outing popup')
    end
    close_friends(f)
    local function e(id) for _,v in ipairs(V.events) do if v.id==id then return v end end end
    assert(#V.events==7)
    for _,event in ipairs(V.events) do
        assert(event.cast~='ode' and event.cast~='goblin' and event.cast~='chiikabu')
        assert(event.area=='home' or event.area=='work' or event.area=='rest' or event.area=='map')
        assert(not V.eligible(f,event,'wrong',12))
    end
    assert(not V.eligible(f,e('pochette'),'home',12)); p.owned.pajama=true
    assert(V.eligible(f,e('pochette'),'home',9) and not V.eligible(f,e('pochette'),'home',18))
    local wallet=p.coins
    assert(V.finish(f,p,'pochette',1)); assert(p.coins==wallet)
    assert(not V.finish(f,p,'pochette',1) and not V.eligible(f,e('gift'),'home',12))
    V.calendar(f,time(22)); assert(V.eligible(f,e('gift'),'home',12))
    assert(V.finish(f,p,'gift',1)); assert(not V.finish(f,p,'gift',1))
    -- 飞鼠「打招呼」三个回复：开心 3+{3,1,0}，亲密度 {4,3,2}（每个回复用新存档，避免同日上限和同一次来访只结算一次）
    local Aff=require('affinity')
    for reply,want in ipairs({{6,4},{4,3},{3,2}}) do
        local g=Family.new(time(21)); local gp=g.pets[1]; V.calendar(g,time(21)); gp.happy=40
        assert(V.finish(g,gp,'momonga',1,reply))
        assert(gp.happy==40+want[1],'Greet reply '..reply..' happy: '..gp.happy)
        assert(Aff.points(g,'momonga')==want[2],'Greet reply '..reply..' affinity: '..Aff.points(g,'momonga'))
    end
    ctx.log('Momonga greet replies: happy +6/+4/+3, affinity +4/+3/+2')
    for _,id in ipairs({'rakko','kurimanju'}) do
        for reply,want in ipairs({{6,4},{4,3},{3,2}}) do
            local g=Family.new(time(21)); local gp=g.pets[1]; local gs=V.calendar(g,time(21)); gp.happy=40; gp.hunger=40; gs.items.mushroom=1
            assert(V.finish(g,gp,id,1,reply))
            local happy=id=='kurimanju' and reply==1 and V.MUSHROOM_REWARD.happy or want[1]
            assert(gp.happy==40+happy,id..' reply '..reply..' happy '..gp.happy)
            assert(Aff.points(g,id)==want[2],id..' reply '..reply..' affinity')
            if id=='kurimanju' then assert((gp.hunger>40)==(reply==1) and gs.items.mushroom==(reply==1 and 0 or 1),'Only sharing mushrooms uses one') end
            if id=='rakko' then assert((gs.training==true)==(reply==1)) end
        end
    end
    ctx.log('Rakko/Kurimanju greet replies and shared mushrooms=OK')
    assert(not V.eligible(f,e('momonga'),'home',12))
    s.seen.momonga_outside=true   -- 第一次见面现在来自外出偶遇（encounters.lua）
    assert(require('pantry').add(f,'bun'))
    assert(V.finish(f,p,'momonga',2)); local mood=p.happy
    assert(not V.finish(f,p,'momonga',2) and p.happy==mood and p.coins==wallet)
    V.calendar(f,time(23)); assert(not V.eligible(f,e('momonga'),'home',12))
    V.calendar(f,time(24)); V.calendar(f,time(25)); assert(V.eligible(f,e('momonga'),'home',12))
    assert(not V.eligible(f,e('kurimanju'),'rest',18)); s.items.mushroom=1
    assert(V.eligible(f,e('kurimanju'),'rest',17) and not V.eligible(f,e('kurimanju'),'rest',21))
    -- 吃完一起烤的香菇要扣掉那一份，否则栗子馒头天天来、休息点一直说已经有了（a5）
    assert(V.finish(f,p,'kurimanju',1) and s.items.mushroom==0 and not V.eligible(f,e('kurimanju'),'rest',17))
    assert(not V.eligible(f,e('rakko'),'work',12)); p.stats.toubatsu=3
    assert(V.eligible(f,e('rakko'),'work',12) and not V.eligible(f,e('rakko'),'work',18))
    assert(not V.eligible(f,e('shisa'),'map',12)); s.seen.rou=true
    assert(V.eligible(f,e('shisa'),'map',10) and not V.eligible(f,e('shisa'),'map',18))
    assert(not V.eligible(f,e('furuhonya'),'home',12)); s.books.exam=true
    assert(V.eligible(f,e('furuhonya'),'home',12))
    V.finish(f,p,'furuhonya',1)
    assert(not V.eligible(f,e('furuhonya'),'home',12))
    s.pending.kurimanju={day=s.day,area='rest'}
    V.calendar(f,time(25,21)); assert(not V.available(f,'rest'))
    local active=s.active; V.calendar(f,time(31)); assert(s.active==active+1,'Active days, not offline days')
    s.pending.momonga={day=s.day,area='home'}
    V.calendar(f,os.time({year=2026,month=11,day=1,hour=0})); assert(not V.available(f,'home'))
    local fresh=Family.new(time(21)); fresh.pets[1].owned.pajama=true; close_friends(fresh)
    local id,auto=V.poll(fresh,'home',time(21),function(n) return n and 1 or 0 end)
    assert(id=='pochette' and auto)
    id,auto=V.poll(fresh,'home',time(21),function(n) return n and 1 or 0 end); assert(id and not auto)
    local re=Family.migrate(fresh,time(21)); assert(re.life.auto_day==fresh.life.auto_day)
    re.pets[2].sleeping=true
    assert(V.poll(re,'home',time(22))==nil,'Sleep blocks visits')
    assert(Life.buy(f,'exam')=='book.owned'); p.coins=20
    assert(Life.buy(f,'cook')=='book.bought' and p.coins==14)
    assert(Life.buy(f,'cook')=='book.owned' and p.coins==14)
    p.coins=0; s.books.exam=nil
    assert(Life.buy(f,'exam')=='pet.no_coins' and not s.books.exam)
    s.books.exam=true; p.happy=20
    assert(Study.read(f,p,'exam','2026-10-21')); local h=p.happy
    assert(Study.read(f,p,'exam','2026-10-21') and p.happy==h,'Daily reading reward capped')
    assert(Study.read(f,p,'exam','2026-10-22') and p.happy==h+3)
    local loaded=Family.migrate(f,time(22))
    assert(loaded.life.books.exam and Study.state(loaded.pets[1]).reads==Study.state(p).reads)
    local legacy=Family.migrate({char=2,coins=17,stats={weeds=100}},time(21))
    assert(legacy.coins==nil and legacy.pets[1].coins+legacy.pets[2].coins+legacy.pets[3].coins==17 and legacy.current==2 and V.state(legacy).active==0)
    assert(Study.state(legacy.pets[2]).weeds==0,'Pulled blades are not completed jobs')
    assert(Study.grades[1]==5 and Study.grades[2]==5 and Study.grades[3]==2)
    for i=1,3 do
        local member=f.pets[i]; member.happy=20
        for _,key in ipairs(Study.notes) do Study.record(member,key) end
        assert(Study.count(member)==12 and Study.state(member).sticker)
        local value=member.happy; Study.record(member,'rest'); assert(member.happy==value)
    end
    ctx.log('Missing/corrupt PNG fallback=OK')
    ctx.log('Visit conditions/time boundaries/active days/cooldowns/one popup/day/sleep/expiry/rewards/spoiler pool=OK')
    ctx.log('Books purchase/duplicate/insufficient coins/repeated reading/current 5-5-2 qualifications/12 notes/sticker/legacy reload=OK')
end
function M.new(ctx)
    audit(ctx)
    local f=ctx.family; local state=V.calendar(f,time(21))
    f.pets[1].coins=50; f.pets[1].owned.pajama=true
    local steps={
        {act=function() ctx.home(); ctx.press('b') end,shot='v01_home_menu',verify=function() assert(ctx.scene().sel==1) end},
        {act=function() ctx.press('b') end},
        {act=function() ctx.place('books') end,shot='v02_bookstall'},
        {act=function() ctx.press('a') end,shot='v03_buy',verify=function() assert(state.books.exam and f.pets[1].coins==42) end},
        {act=function() ctx.option(3); ctx.press('a') end,shot='v04_read'},
        {act=function() ctx.press('b') end},
        {act=function() ctx.home(); ctx.status(); ctx.press('up') end,shot='v05_study'},
        {act=function() ctx.press('b') end},
        {act=function() ctx.place('ramen') end,shot='v06_rou_shisa'},
        {act=function() ctx.place('rest'); ctx.option(1); ctx.press('a') end,shot='v07_rest',verify=function() assert(state.items.mushroom==1) end},
    }
    for _,event in ipairs(V.events) do
        local id=event.id
        steps[#steps+1]={act=function()
            V.calendar(f,time(21,event.id=='kurimanju' and 18 or 12))
            state.pending[id]={day=state.day,area=event.area}
            ctx.home(); ctx.visit(id)
        end,shot='v_'..id}
        if V.greets(id,1) then   -- 打招呼：先说一句，A 之后选回复（默认第一个）
            steps[#steps+1]={act=function() ctx.press('a') end,shot='v_'..id..'_greet',verify=function()
                assert(ctx.scene().greet and not ctx.scene().done,'Greeting opens reply choices')
            end}
            steps[#steps+1]={act=function() ctx.press('down') end,shot='v_'..id..'_greet_sel2',verify=function() assert(ctx.scene().greet.sel==2) end}
            steps[#steps+1]={act=function() ctx.press('b') end,verify=function() assert(not ctx.scene().greet and not ctx.scene().done,'B goes back') end}
            steps[#steps+1]={act=function() ctx.press('a') end}
        end
        steps[#steps+1]={act=function() ctx.press('a') end,shot='v_'..id..'_reply',verify=function()
            assert(state.seen[id])
            if id=='gift' or id=='pochette' then assert(ctx.scene().reply_char==2,'Hachiware expresses thanks') end
        end}
        steps[#steps+1]={act=function() ctx.press('b') end}
    end
    steps[#steps+1]={act=function()
        Cast.images.momonga=nil; ctx.visit('momonga')
    end,shot='v_missing_cast'}
    steps[#steps+1]={act=function()
        local re=ctx.reload()
        assert(re.life.books.exam and re.life.seen.gift and re.life.cards.rakko)
        assert(Study.state(re.pets[1]).reads>0)
        ctx.log('Real home/outing/book purchase/read/qualifications/seven interactions/PNG placeholder/save reload=OK')
    end}
    return C.sequence(ctx,steps)
end
return M

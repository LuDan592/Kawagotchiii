-- 外出偶遇（g6）：抽签确定性、概率、每天上限、轮换、时段、和来访同日不重复（双向）、奖励只结一次、存档；
-- 然后走真实流程（地图 → 进地点 → 偶遇场景 → 选项 → 回地点）把每位朋友的每个选项都做完并截图。
local C=require('tests.daily_common')
local E,V,Family=require('encounters'),require('visits'),require('family')
local M={prepare=C.prepare}
local function time(day,hour) return os.time({year=2026,month=10,day=day,hour=hour or 12,min=0,sec=0}) end
local PLACES={'work','books','rest','meadow'}
local function sweep(seed,days)
    local f=Family.new(time(1)); E.state(f).seed=seed
    local out={}
    for d=1,days do
        for _,hour in ipairs({10,15,18}) do
            for _,place in ipairs(PLACES) do
                local t=os.time({year=2026,month=1,day=d,hour=hour})
                out[#out+1]=tostring((E.roll(f,place,t)))
                assert(E.roll(f,place,t)==(E.roll(f,place,t)),'stable within the day')
            end
        end
    end
    return table.concat(out,','),f
end
local function audit(ctx)
    -- 飞鼠「打招呼」三个回复：开心 9/6/3，亲密度 4/3/2
    for reply,want in ipairs({{9,4},{6,3},{3,2}}) do
        local g=Family.new(time(3)); local gs=E.state(g,time(3,12))
        for _,p in ipairs(g.pets) do p.sleeping=false; p.happy=40 end
        assert(E.finish(g,'momonga',1,nil,time(3,12),reply).happy==want[1])
        assert(g.pets[1].happy==40+want[1],'Encounter greet reply '..reply..' happy')
        assert(require('affinity').points(g,'momonga')==want[2],'Encounter greet reply '..reply..' affinity')
    end
    ctx.log('Momonga encounter greet replies: happy +9/+6/+3, affinity +4/+3/+2')
    -- 确定性：同一种子同样结果；换种子不同
    local a=sweep(12345,40); local b=sweep(12345,40); local c=sweep(999,40)
    assert(a==b,'Deterministic per seed/day'); assert(a~=c,'Seed changes the rolls')
    -- 概率：原始抽签约 35%
    local hit,n=0,0
    for d=1,400 do for _,p in ipairs(PLACES) do
        n=n+1; if E.rand(777,'2026-01-'..d,p..':pm','chance')<E.CHANCE then hit=hit+1 end
    end end
    assert(hit/n>0.45 and hit/n<0.55,'Chance about 50%: '..hit/n)
    -- 每天最多 DAILY_MAX 位、同一位一天一次；整体遇见率不稀有也不泛滥
    local f=Family.new(time(1)); E.state(f).seed=4242
    local total,days_with=0,0
    for d=1,60 do
        local seen,count={},0
        for _,hour in ipairs({10,15,18}) do for _,place in ipairs(PLACES) do
            local id=E.roll(f,place,time(d%28+1,hour)+math.floor(d/28)*86400*31)
            if id and not seen[id] then seen[id]=true; count=count+1 end
        end end
        assert(count<=E.DAILY_MAX,'Daily cap')
        total=total+count; if count>0 then days_with=days_with+1 end
    end
    assert(days_with>=30,'Most days that visit every place meet someone: '..days_with)
    ctx.log(string.format('chance=%.3f days_with_friend=%d/60 friends=%d',hit/n,days_with,total))
    -- 时段：奥德 10–17、栗子馒头 15–22
    f=Family.new(time(2)); local s=E.state(f,time(2,12))
    local function has(list,id) for _,d in ipairs(list) do if d.id==id then return true end end end
    assert(has(E.candidates(f,'meadow',time(2,12)),'ode') and not has(E.candidates(f,'meadow',time(2,18)),'ode'))
    assert(not has(E.candidates(f,'rest',time(2,12)),'kurimanju') and has(E.candidates(f,'rest',time(2,18)),'kurimanju'))
    -- 轮换：最近遇过的两位先让给别人；全都遇过时不至于没人
    s.recent={'momonga','ode'}
    local list=E.candidates(f,'meadow',time(2,16))
    assert(#list==2 and not has(list,'momonga') and not has(list,'ode'),'Rotation prefers someone new')
    s.recent={'momonga','kurimanju'}
    list=E.candidates(f,'rest',time(2,16)); assert(#list==2,'Rotation falls back when everyone is recent')
    s.recent={}
    -- 和来访不重复：今天有海獭来访等着 → 告示板不抽海獭；今天栗子馒头来访过 → 不抽栗子馒头
    local life=V.calendar(f,time(3,12)); E.state(f,time(3,12))
    life.pending.rakko={area='work',day=life.day}
    assert(not has(E.candidates(f,'work',time(3,12)),'rakko'),'Pending visit blocks same-day encounter')
    life.pending.rakko=nil; life.last.kurimanju=life.active
    assert(not has(E.candidates(f,'rest',time(3,18)),'kurimanju'),'Finished visit blocks same-day encounter')
    -- 反过来：今天偶遇了飞鼠 → 家里的飞鼠来访今天不来，过了冷却的其他日子照常
    local g=Family.new(time(4)); local gl=V.calendar(g,time(4)); gl.seen.momonga_outside=true; require('affinity').state(g).pts.momonga=16
    local ev; for _,e in ipairs(V.events) do if e.id=='momonga' then ev=e end end
    assert(V.eligible(g,ev,'home',12))
    local gs=E.state(g,time(4)); gs.rolls['books:am']='momonga'; gs.today.momonga=true
    assert(not V.eligible(g,ev,'home',12),'Same-day encounter blocks the home visit')
    V.calendar(g,time(5)); E.state(g,time(5)); assert(V.eligible(g,ev,'home',12),'Next day the visit is back')
    -- 5 位朋友的「打招呼」：每位 3 个回复，亲密度 4/3/2、第 1 个回复开心最多；飞鼠第一次偶遇记下 seen.momonga_outside
    local Aff=require('affinity')
    for _,d in ipairs(E.FRIENDS) do
        local hello=d.choices[1]; assert(hello.greet and #hello.greet==3,'Greeting with 3 replies: '..d.id)
        for reply,want in ipairs({4,3,2}) do
            local g2=Family.new(time(3)); for _,p in ipairs(g2.pets) do p.sleeping=false; p.happy=40 end
            E.finish(g2,d.id,1,nil,time(3,12),reply)
            assert(Aff.points(g2,d.cast)==want,d.id..' reply '..reply..' affinity '..Aff.points(g2,d.cast))
            assert(g2.pets[1].happy==40+hello.greet[reply].reward.happy)
        end
        assert(hello.greet[1].reward.happy>=hello.greet[3].reward.happy,d.id..' best reply >= weakest reply')
        ctx.log('greet '..d.id..': affinity +4/+3/+2, happy +'..hello.greet[1].reward.happy..'/+'..hello.greet[2].reward.happy..'/+'..hello.greet[3].reward.happy)
    end
    do
        local g2=Family.new(time(3)); assert(not V.state(g2).seen.momonga_outside)
        E.finish(g2,'momonga',1,nil,time(3,12),1); assert(V.state(g2).seen.momonga_outside==true,'First meeting happens outside')
        local g3=Family.new(time(3)); E.dismiss(g3,'momonga','books:am',time(3,12)); assert(V.state(g3).seen.momonga_outside==true)
    end
    -- 一周模拟：每天早/午/晚 × 4 个地点各走一遍，看遇到谁。至少 4 位不同的朋友、飞鼠占比 ≤ 40%、外出时不弹家里的来访
    do
        local g2=Family.new(time(1)); E.state(g2).seed=2026
        local count,total,kinds={},0,{}
        for day=1,7 do for _,hour in ipairs({9,12,16,19}) do for _,place in ipairs(PLACES) do
            local t=time(day,hour)
            V.calendar(g2,t)
            local id=E.roll(g2,place,t)
            if id then count[id]=(count[id] or 0)+1; total=total+1; kinds[id]=true; E.finish(g2,id,1,nil,t,1) end
            V.poll(g2,place,t,function(n) return n and 1 or 0.01 end)
            for vid,pend in pairs(V.state(g2).pending) do assert(pend.area~='home','No home visit while out: '..vid) end
        end end end
        local nk=0; for _ in pairs(kinds) do nk=nk+1 end
        local dist={}; for id,n in pairs(count) do dist[#dist+1]=id..'='..n end; table.sort(dist)
        ctx.log('Week encounter distribution (total '..total..'): '..table.concat(dist,' '))
        assert(nk>=4,'At least 4 different friends in a week: '..table.concat(dist,' '))
        assert((count.momonga or 0)/total<=0.40,'Momonga share <= 40%: '..table.concat(dist,' '))
    end
    -- 奖励：每位朋友每个选项都能完成；同一次只结一次
    for _,d in ipairs(E.FRIENDS) do
        for ci,ch in ipairs(d.choices) do
            local h=Family.new(time(6)); h.pets[3].sleeping=true
            for _,p in ipairs(h.pets) do p.happy,p.hunger,p.energy=50,50,50 end
            local coins=require('economy').total(h)
            if ch.prop=='bun' then assert(require('pantry').add(h,'bun')) end
            local r=assert(E.finish(h,d.id,ci,'x:pm',time(6,12)),'finish '..d.id)
            assert(r.party==2 and h.pets[1].happy==50+(ch.reward.happy or 0) and h.pets[3].happy==50,'Awake party rewarded only')
            assert(require('economy').total(h)==coins+(ch.reward.coins or 0) and h.pets[3].coins==0,'Gift is split among the awake party only')
            for k,v in pairs(ch.item or {}) do assert(V.state(h).items[k]==v) end
            assert(E.finish(h,d.id,ci,'x:pm',time(6,12))==nil and h.pets[1].happy==50+(ch.reward.happy or 0),'Rewarded once')
            assert(E.state(h).met[d.id]==1)
            assert(E.reward_text(r)~='')
        end
    end
    -- cx_bug：偶遇画面跨午夜，第二天才回应/道别，也算第二天见过，不能马上再抽到。
    for _,finish in ipairs({E.finish,E.dismiss}) do
        local h=Family.new(time(6,23)); local hs=E.state(h,time(6,23))
        hs.today.momonga=true; hs.rolls['meadow:eve']='momonga'
        if finish==E.finish then finish(h,'momonga',1,'meadow:eve',time(7,12))
        else finish(h,'momonga','meadow:eve',time(7,12)) end
        assert(E.met_today(h,'momonga','2026-10-07'),'Midnight encounter counts on the response day')
        assert(not has(E.candidates(h,'meadow',time(7,12)),'momonga'),'Midnight friend cannot appear twice today')
    end
    -- 存档往返
    local saved=Family.migrate(f,time(3)); assert(E.state(saved).seed==E.state(f).seed)
    ctx.log('Encounter determinism/chance/daily cap/hours/rotation/visit de-dup both ways/rewards once/save=OK')
end
function M.new(ctx)
    audit(ctx)
    local f=ctx.family
    local steps={}
    -- 换测试时钟时把每只的 last 一起挪过去，免得被当成离线几天、数值掉光
    local function at(t) ctx.G.test_now,ctx.G.time_offset=t,0; for _,p in ipairs(f.pets) do p.last=t end end
    local function add(st) steps[#steps+1]=st end
    for _,d in ipairs(E.FRIENDS) do
        local place=d.places[#d.places]
        local hour=d.hours[1]+1
        for ci=1,#d.choices do
            local key=place..':'..E.slot(hour)
            add({act=function()
                at(time(20,hour))
                for _,p in ipairs(f.pets) do p.sleeping=false; p.happy,p.hunger,p.energy=40,40,60 end
                V.calendar(f,ctx.now())
                local s=E.state(f,ctx.now()); s.rolls[key]=d.id; s.done[key]=nil; s.today[d.cast]=true
                if d.choices[ci].prop=='bun' then assert(require('pantry').add(f,'bun')) end
                ctx.place(place)
            end,shot='e_'..d.id..'_'..ci,verify=function()
                local s=ctx.scene(); assert(s.id=='encounter' and s.friend.id==d.id,'Encounter opens on arrival: '..d.id)
            end})
            if ci>1 then add({act=function() ctx.press('right') end,verify=function() assert(ctx.scene().sel==ci) end}) end
            if d.choices[ci].greet then
                add({act=function() ctx.press('a') end,shot='e_'..d.id..'_greet',verify=function()
                    assert(ctx.scene().greet and not ctx.scene().done,'Greeting opens reply choices')
                end})
                add({act=function() ctx.press('down') end,verify=function() assert(ctx.scene().greet.sel==2) end})
                add({act=function() ctx.press('up') end,verify=function() assert(ctx.scene().greet.sel==1) end})
            end
            add({act=function() ctx.press('a') end,shot='e_'..d.id..'_'..ci..'_done',verify=function()
                local s=ctx.scene(); assert(s.done and s.sel==ci)
                assert(f.pets[1].happy==40+(d.choices[ci].reward.happy or 0),'Reward applied')
            end})
            add({act=function() ctx.press('a') end,verify=function()
                local s=ctx.scene(); assert(s.id=='outing' and s.place and s.place.id==place,'Back at the place')
                assert(E.roll(f,place,ctx.now())==nil,'Friend has left after the encounter')
            end})
        end
    end
    -- B 道别：记进朋友列表，没有奖励
    add({act=function()
        at(time(27,12))
        V.calendar(f,ctx.now()); local s=E.state(f,ctx.now()); s.rolls['books:pm']='momonga'; s.today.momonga=true
        for _,p in ipairs(f.pets) do p.happy=40 end
        ctx.place('books')
    end,verify=function() assert(ctx.scene().id=='encounter') end})
    add({act=function() ctx.press('b') end,verify=function()
        assert(ctx.scene().id=='outing' and f.pets[1].happy==40,'Bye: no reward')
    end})
    -- 状态页 L1 → 遇见过的朋友
    add({act=function() ctx.home(); ctx.status(); ctx.press('l1') end,shot='e_friends',verify=function()
        assert(ctx.scene().id=='friends' and E.known(f)==#E.FRIENDS)
    end})
    add({act=function() ctx.press('down'); ctx.press('down') end})
    add({act=function() ctx.press('b') end,verify=function() assert(ctx.scene().sub=='status','Back to status') end})
    -- 来访等着的地方不抽偶遇
    add({act=function()
        at(time(28,12))
        local life=V.calendar(f,ctx.now()); local s=E.state(f,ctx.now())
        s.rolls['work:pm']='roudou'; s.today.roudou_yoroi=true
        life.pending.rakko={area='work',day=life.day}
        ctx.place('work')
    end,verify=function() assert(ctx.scene().id=='outing','Pending visit wins over an encounter') end})
    add({act=function()
        local re=ctx.reload(); assert(E.state(re).met.ode>=1 and E.state(re).met.momonga>=3)
        ctx.log('Real flow: every friend x choice completable, bye, status friends list, visit priority, reload=OK')
    end})
    return C.sequence(ctx,steps)
end
return M

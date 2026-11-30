-- CHII_TEST=cooking：野外厨房（g4）。先测判定规则和状态机（纯逻辑），再经真实外出菜单 + 主循环按键走完整流程并截图。
local Dc=require('tests.daily_common')
local Cooking,Family=require('cooking'),require('family')
local M={prepare=Dc.prepare}

local function set(list) local t={}; for _,v in ipairs(list) do t[v]=true end; return t end
local function resolver()
    local R=Cooking.resolve
    local core=R({'rice','soy','egg'})
    assert(core.dish.id=='friedrice' and core.extra==0 and core.bad==0,'cores only → fried rice')
    local rich=R({'rice','soy','egg','sausage','carrot','scallion'})
    assert(rich.dish.id=='friedrice' and rich.extra==3,'cores + compatible extras → fried rice')
    assert(Cooking.ingredient_bonus(rich)>Cooking.ingredient_bonus(core),'extras raise quality')
    assert(Cooking.stars(rich,{1,1,1})>Cooking.stars(core,{1,1,1}),'extras raise stars for the same play')
    local one=R({'rice','soy','egg','strawberry'})
    assert(one.dish.id=='friedrice' and one.bad==1,'one unsuitable is tolerated')
    assert(R({'rice','soy','egg','strawberry','honey'}).dish.id=='dark','two unsuitable → dark dish')
    assert(R({'rice','soy','egg','strawberry','honey','sausage'}).dish.id=='dark','extras do not cancel unsuitable')
    for _,picks in ipairs({{'strawberry','patty','soy'},{'cheese','honey'},{'egg','ketchup','cream','potato'},{'lettuce','mushroom','rice'}}) do
        assert(R(picks).dish.id=='dark','random picks → dark dish')
    end
    assert(R({'bun','patty'}).dish.id=='burger' and R({'pasta','ketchup','sausage'}).dish.id=='pasta')
    assert(R({'egg','flour','milk','sugar'}).dish.id=='hotcake','hotcake beats pudding (flour unsuitable for pudding)')
    assert(R({'egg','flour','sugar','cream','strawberry'}).dish.id=='cake')
    assert(R({'egg','milk','sugar','cream'}).dish.id=='pudding')
    assert(R({'flour','tomato','cheese','sausage'}).dish.id=='pizza')
    assert(R({'milk','crust','potato','carrot'}).dish.id=='piestew')
    -- 完整穷举食材架所有合法 2–8 样组合；独立位掩码实现与实际 resolve 对照。
    -- 食材超过 32 种：独立判定使用 24+11 双掩码，防止 LuaJIT bit 截断高位。
    local bit=require('bit')
    local band,bor=bit.band,bit.bor
    local bits,counts={}, {[0]=0}
    for i,id in ipairs(Cooking.INGREDIENTS) do bits[id]=i<=24 and {2^(i-1),0} or {0,2^(i-25)} end
    for i=1,32767 do counts[i]=counts[math.floor(i/2)]+i%2 end
    local function count(mask) return counts[band(mask,32767)]+counts[bit.rshift(mask,15)] end
    local recipes={}
    for _,d in ipairs(Cooking.DISHES) do
        local core,extra,corehi,extrahi=0,0,0,0
        for _,id in ipairs(d.core) do core=bor(core,bits[id][1]); corehi=bor(corehi,bits[id][2]) end
        for _,id in ipairs(d.extra) do extra=bor(extra,bits[id][1]); extrahi=bor(extrahi,bits[id][2]) end
        assert(band(core,extra)==0 and band(corehi,extrahi)==0,'core/extra disjoint '..d.id)
        for _,r in ipairs(recipes) do assert(core~=r.core or corehi~=r.corehi,'distinct cores '..d.id) end
        recipes[#recipes+1]={dish=d,core=core,extra=extra,corehi=corehi,extrahi=extrahi,n=#d.core}
    end
    local combos,ties,darks=0,0,0
    local ids,n,picks=Cooking.INGREDIENTS,#Cooking.INGREDIENTS,{}
    local function check(mask,hi,size)
        combos=combos+1
        local want,score,nbad,ncore,tie=Cooking.DARK,-math.huge,99,0,false
        for _,r in ipairs(recipes) do
            if band(mask,r.core)==r.core and band(hi,r.corehi)==r.corehi then
                local extras=count(band(mask,r.extra))+count(band(hi,r.extrahi))
                local bad=size-r.n-extras
                if bad<Cooking.BAD_LIMIT and bad<=r.n then
                    local value=10*r.n+3*extras-6*bad
                    if value>score or value==score and (bad<nbad or bad==nbad and r.n>ncore) then
                        want,score,nbad,ncore,tie=r.dish,value,bad,r.n,false
                    elseif value==score then tie=true end
                end
            end
        end
        local got=R(picks)
        if got.dish~=want then error('full combination mismatch '..table.concat(picks,',')) end
        assert(want==Cooking.DARK or got.score==score and got.bad==nbad,'score mismatch')
        if tie then ties=ties+1 end
        if want==Cooking.DARK then darks=darks+1 end
        -- 定期倒序 + 重复放入，额外验证集合语义；所有组均对照独立判定。
        if combos%997==0 then
            local rev={}; for i=#picks,1,-1 do rev[#rev+1]=picks[i] end
            rev[#rev+1]=picks[1]
            assert(R(rev).dish==want,'permutation/dedup invariant')
        end
    end
    local function visit(at,mask,hi,size)
        if size>=2 then check(mask,hi,size) end
        if size==Cooking.MAX_PICK then return end
        for i=at,n do
            picks[size+1]=ids[i]
            visit(i+1,bor(mask,bits[ids[i]][1]),bor(hi,bits[ids[i]][2]),size+1)
            picks[size+1]=nil
        end
    end
    visit(1,0,0,0)
    assert(combos==32267632,'all 35-ingredient 2–8 combinations checked')
    -- 人为构造平分：两道分数、不合适数、核心数都一样的菜 → 取表里排前面的；放入顺序不影响
    local saved=Cooking.DISHES
    local A={id='ta',core={'egg','milk'},extra={'sugar'},order=1}
    local B={id='tb',core={'egg','sugar'},extra={'milk'},order=2}
    Cooking.DISHES={A,B}
    assert(R({'egg','milk','sugar'}).dish==A and R({'sugar','milk','egg'}).dish==A,'equal score → table order')
    local C2={id='tc',core={'egg','milk','sugar'},extra={},order=3}
    Cooking.DISHES={A,B,C2}
    -- A: 20+3=23；C2: 30 → 分数高者
    assert(R({'egg','milk','sugar'}).dish==C2,'higher score wins')
    -- 同一次判定里食材总数相同：分数 = 16×核心 + 9×兼容 − 6×总数，分数相同 ⇔ 核心/兼容/不合适都相同，所以平分只看表顺序。
    Cooking.DISHES=saved
    -- 每道菜核心 + 任意兼容配料子集都必须仍为该菜（新旧菜互不抢合法食谱）。
    local valid=0
    for _,d in ipairs(Cooking.DISHES) do
        for subset=0,2^#d.extra-1 do
            local picks={}; for _,id in ipairs(d.core) do picks[#picks+1]=id end
            for i,id in ipairs(d.extra) do if band(subset,2^(i-1))~=0 then picks[#picks+1]=id end end
            if #picks<=Cooking.MAX_PICK then
                assert(R(picks).dish==d,'compatible subset makes '..d.id..': '..table.concat(picks,','))
                valid=valid+1
            end
        end
        for _,id in ipairs(d.core) do assert(set(Cooking.INGREDIENTS)[id],'core on shelf '..id) end
        for _,id in ipairs(d.extra) do assert(set(Cooking.INGREDIENTS)[id],'extra on shelf '..id) end
    end
    assert(#Cooking.DISHES==20 and #Cooking.INGREDIENTS==35,'20 dishes, 5 new ordinary and 6 RPG ingredients')
    return combos,ties,darks
end

-- 自动玩一整道菜：mode great/fail_retry/fail_continue；返回场景
local function cook(G,f,p,picks,how)
    local loot=require('rpg').loot_state(f)
    for _,id in ipairs(picks) do
        if require('rpg').MATERIALS[id] then loot.stock[id]=math.max(1,loot.stock[id]) end
        if require('rpg').ALIASES[id] then loot.unlocked[id]=true end
    end
    local closed
    local s=Cooking.new(G,f,p,'shelf',function(r) closed=r end,{})
    for _,id in ipairs(picks) do
        -- 经方向键走到这格（先回左上角，再按行列移动）
        while s.cur~=1 do if s.cur>Cooking.COLS then s:update({up=true}) else s:update({left=true}) end end
        local at; for i,v in ipairs(Cooking.INGREDIENTS) do if v==id then at=i end end
        for _=1,math.floor((at-1)/Cooking.COLS) do s:update({down=true}) end
        for _=1,(at-1)%Cooking.COLS do s:update({right=true}) end
        assert(Cooking.INGREDIENTS[s.cur]==id,'navigate to '..id)
        s:update({a=true})
    end
    assert(#s.picks==#picks,'picked via shelf')
    for _=1,10 do s:update({down=true}) end
    assert(s.cur>#Cooking.INGREDIENTS,'down reaches start button')
    s:update({a=true})
    local failed={}
    for _=1,20000 do
        if s.phase=='wall' or s.closed then break end
        if s.phase=='step' then
            if s.sub=='ready' then s:update({a=true})
            elseif s.sub=='play' then
                if how~='great' and not failed[s.si] then
                    -- 故意失败：timing/needle 在区外按；mash/stir 不按等超时；hold 倒满；rhythm 不按
                    local g=s.game; local k=g.kind
                    if (k=='timing' or k=='needle') and g.t>2 and (g.pos or 0)<0.1 then s:update({a=true})
                    elseif k=='hold' then s:update(g.pouring and {a_down=true} or {a=true,a_down=true})
                    else s:update({}) end
                else s:update(s.game:solve()) end
            elseif s.sub=='result' then
                if s.wait>0 then s:update({})
                elseif s.outcome=='fail' then
                    assert(how~='great','great run never fails')
                    failed[s.si]=true
                    s:update(how=='fail_retry' and {a=true} or {b=true})
                else
                    assert(how=='great' and s.outcome=='great' or how~='great','solver gets great')
                    s:update({a=true})
                end
            end
        else s:update({}); if s.phase=='plate' and s.t>25 then s:update({a=true}) end end
    end
    assert(s.phase=='wall','reached ending wallpaper ('..s.phase..')')
    return s,function() return closed end
end

-- 观察真实图鉴绘制调用：三语逐条查菜名/食材/出处/成品图，连黑暗料理也保密。
local function book_privacy(ctx)
    local L,Textures=require('lang'),require('textures')
    local get,draw=L.get,Textures.draw
    local list={}; for _,d in ipairs(Cooking.DISHES) do list[#list+1]=d end; list[#list+1]=Cooking.DARK
    local keys,images={},{}
    L.get=function(key,...) keys[key]=true; return get(key,...) end
    Textures.draw=function(img,...) images[img]=true; return draw(img,...) end
    local ok,err=pcall(function()
        for _,lang in ipairs({'zh','ja','en'}) do
            local previous=L.current; L.set(lang)
            for sel,d in ipairs(list) do
                local f=Family.new(0)
                local s=Cooking.new(ctx.G,f,f.pets[1],'book',function() end,{})
                s.book_sel=sel
                keys,images={},{}; s:draw_book()
                assert(keys['cook.book.unknown'],'locked label '..lang..'/'..d.id)
                for key in pairs(keys) do
                    assert(not key:match('^cook%.dish%.') and not key:match('^cook%.ing%.') and not key:match('^cook%.src%.')
                        and key~='cook.book.core' and key~='cook.book.extra' and key~='cook.book.dark_note','locked text leak '..lang..'/'..key)
                end
                for name,img in pairs(Cooking.art) do
                    assert(not images[img] or not name:match('^[ids]_'),'locked art leak '..lang..'/'..name)
                end
                -- 旧菜也做过，只让当前菜保持锁定；其详情仍不能读取。
                for _,other in ipairs(list) do if other~=d then Cooking.record(f,other.id,other~=Cooking.DARK and 2 or nil) end end
                keys,images={},{}; s:draw_book()
                assert(not keys['cook.src.'..d.id] and not keys['cook.book.core'] and not keys['cook.book.dark_note'],'mixed book locks details')
                assert(not Cooking.art['d_'..d.id] or not images[Cooking.art['d_'..d.id]],'mixed book locks dish image')
                -- 第一次做完 → 保存/重载 → 显示完整详情；无星级的黑暗料理同样解锁。
                Cooking.record(f,d.id,d~=Cooking.DARK and 3 or nil)
                s.f=Family.migrate(loadstring('return '..require('persistence').encode(f))(),0)
                keys,images={},{}; s:draw_book()
                assert(keys['cook.dish.'..d.id],'unlocked dish name '..lang..'/'..d.id)
                if d==Cooking.DARK then assert(keys['cook.book.dark_note'],'dark note unlocked')
                else assert(keys['cook.book.core'] and keys['cook.book.extra'] and keys['cook.src.'..d.id],'full details unlocked '..d.id) end
            end
            L.set(previous)
        end
    end)
    L.get,Textures.draw=get,draw
    assert(ok,err)
    ctx.log('book privacy: 21 entries × zh/ja/en; locked/mixed/first cook+reload text and art=OK')
end

local function audit(ctx)
    local combos,ties,darks=resolver()
    for dish,id in pairs({curry='forest_shroom',hamburg='wild_herb',tamagoyaki='net_seed',sundae='sweet_crystal'}) do
        local d=Cooking.BY_ID[dish]; local picks={}
        for _,v in ipairs(d.core) do if v~=id then picks[#picks+1]=v end end
        assert(Cooking.resolve(picks).dish~=d,'RPG material cannot be replaced: '..dish)
        picks[#picks+1]=id; assert(Cooking.resolve(picks).dish==d,'RPG core resolves '..dish)
    end
    ctx.log(string.format('resolver: %d combos checked (ties resolved deterministically: %d, dark: %d)',combos,ties,darks))
    local G=ctx.G
    book_privacy(ctx)
    -- 末行不足六格时左右不落到空位，开始按钮向上返回有效食材。
    do
        local f=Family.new(0)
        local s=Cooking.new(G,f,f.pets[1],'shelf',function() end,{})
        local n=#Cooking.INGREDIENTS
        s.cur=n; s:update({right=true}); assert(s.cur==math.floor((n-1)/Cooking.COLS)*Cooking.COLS+1,'ragged row wraps right')
        s:update({left=true}); assert(s.cur==n,'ragged row wraps left')
        s.cur=(math.ceil(n/Cooking.COLS)-1)*Cooking.COLS; s:update({down=true}); assert(s.cur==n,'down clamps last row')
        s:update({down=true}); assert(s.cur==n+1,'last row to start')
        s:update({up=true}); assert(s.cur==n,'start up preserves valid column')
        s:update({r1=true}); assert(s.phase=='book')
        for sel=1,#Cooking.DISHES+1 do
            local first,last=Cooking.book_range(sel,#Cooking.DISHES+1)
            assert(first<=sel and last>=sel and last-first+1<=Cooking.BOOK_ROWS,'selection visible')
        end
        s.book_sel=1; s:update({right=true}); assert(s.book_sel==9,'page right')
        s:update({left=true}); assert(s.book_sel==1,'page left')
        s:update({up=true}); assert(s.book_sel==#Cooking.DISHES+1,'wrap to dark entry')
    end
    for _,d in ipairs(Cooking.DISHES) do
        local f=Family.new(0); local p=f.pets[1]
        for _,q in ipairs(f.pets) do q.happy,q.hunger=40,40 end
        f.pets[3].sleeping=true
        local picks={}; for _,id in ipairs(d.core) do picks[#picks+1]=id end
        for i=1,math.min(2,#d.extra) do picks[#picks+1]=d.extra[i] end
        local s,closed=cook(G,f,p,picks,'great')
        assert(s.dish==d and s.stars==3 and not s.burnt,'perfect '..d.id)
        assert(#s.scores==#d.steps and #d.steps>=3 and #d.steps<=4,'3–4 steps '..d.id)
        local e={happy=Cooking.EFFECT[3].happy+Cooking.GUEST_BONUS,hunger=Cooking.EFFECT[3].hunger}   -- 每道菜都有 2–4 位朋友来
        assert(f.pets[1].happy==40+e.happy and f.pets[2].happy==40+e.happy and f.pets[1].hunger==40+e.hunger,'mood for everyone awake')
        assert(f.pets[3].happy==40 and f.pets[3].hunger==40,'sleeping member skipped')
        assert(f.cook.made[d.id]==1 and f.cook.best[d.id]==3,'recorded')
        for _=1,31 do s:update({}) end
        s:update({a=true}); assert(s.closed and closed().dish==d.id and closed().happy==e.happy,'single close')
        s:update({a=true}); s:apply(); assert(f.pets[1].happy==40+e.happy,'mood applied once')
    end
    -- 失败：重试 / 带焦继续
    do
        local f=Family.new(0); local p=f.pets[1]
        local s=cook(G,f,p,{'egg','flour','milk'},'fail_retry')
        assert(s.dish.id=='hotcake' and not s.burnt and s.stars>=2,'retry recovers')
        local f2=Family.new(0)
        local s2=cook(G,f2,f2.pets[1],{'egg','flour','milk'},'fail_continue')
        assert(s2.burnt and s2.stars==1,'carry on → burnt, lower quality, still edible')
        assert(f2.cook.best.hotcake==1 and f2.pets[1].happy>80,'burnt still lifts mood')
    end
    -- 黑暗料理：跳过步骤直接冒烟，心情小降、饱腹小升；图鉴记录
    do
        local f=Family.new(0); for _,q in ipairs(f.pets) do q.happy,q.hunger=50,50 end
        local s=cook(G,f,f.pets[2],{'strawberry','patty','soy'},'great')
        assert(s.dish==Cooking.DARK and #s.scores==0 and s.stars==nil,'dark dish skips steps '..tostring(s.dish.id)..' '..#s.scores..' '..tostring(s.stars)..' '..table.concat(s.picks,','))
        for _,q in ipairs(f.pets) do assert(q.happy==46 and q.hunger==56,'dark effect') end
        assert(f.cook.made.dark==1 and s.queasy,'dark recorded, one queasy')
        local re=Family.migrate(f,0)
        assert(re.cook.made.dark==1,'record survives reload')
    end
    -- 离开：架子上 B / 步骤中 B→B，不结算不记录
    do
        local f=Family.new(0); local got='none'
        local s=Cooking.new(G,f,f.pets[1],'shelf',function(r) got=r end,{})
        s.picks={'bun','patty'}; s.cur=#Cooking.INGREDIENTS+1
        local energy=f.pets[1].energy
        s:update({a=true,b=true})
        assert(s.closed and got==nil and f.pets[1].energy==energy and not f.pets[1].stats.cook,
            'A+B at cook button cancels without starting or spending energy')
        s=Cooking.new(G,f,f.pets[1],'shelf',function(r) got=r end,{})
        s:update({b=true}); assert(s.closed and got==nil,'leave shelf')
        s=Cooking.new(G,f,f.pets[1],'shelf',function(r) got=r end,{})
        s.picks={'bun','patty'}; s.cur=#Cooking.INGREDIENTS+1; s:update({a=true})
        assert(s.phase=='step'); s:update({b=true}); assert(s.confirm); s:update({a=true}); assert(not s.confirm)
        s:update({a=true}); assert(s.sub=='play'); s:update({b=true}); s:update({b=true})
        assert(s.closed and got==nil and not f.cook.made.burger,'leave mid-cooking costs nothing')
        s=Cooking.new(G,f,f.pets[1],'shelf',function(r) got=r end,{})
        s.picks={'bun','patty'}; s.cur=#Cooking.INGREDIENTS+1; s:update({a=true})
        s:update({a=true,b=true}); assert(s.confirm,'A+B opens cancellation before a step starts')
        s:update({a=true,b=true}); assert(s.closed,'A+B confirms cancellation instead of resuming')
        s=Cooking.new(G,f,f.pets[1],'shelf',function() end,{})
        s.picks={'bun','patty'}; s.cur=#Cooking.INGREDIENTS+1; s:update({a=true})
        s.sub,s.outcome,s.wait='result','fail',0
        s:update({a=true,b=true})
        assert(s.si==2 and s.scores[1]==0,'A+B on failed step continues instead of retrying')
        -- 少于 2 样不开始；最多 8 样
        s=Cooking.new(G,f,f.pets[1],'shelf',function() end,{})
        s:update({a=true}); s.cur=#Cooking.INGREDIENTS+1; s:update({a=true}); assert(s.phase=='shelf' and s.note=='cook.need_two')
        s.cur=1
        for i=1,10 do s.cur=i; s:update({a=true}) end
        assert(#s.picks==Cooking.MAX_PICK and s.note=='cook.full','max picks')
        s.cur=2; s:update({a=true}); assert(#s.picks==Cooking.MAX_PICK-1,'A again removes')
        -- 图鉴：R1 打开、B 回架子
        s:update({r1=true}); assert(s.phase=='book'); s:update({down=true}); s:update({b=true}); assert(s.phase=='shelf')
    end
    -- 「按住」只有按下没有按住信号（触屏/某些手柄）时：第二次按 A 也能停
    do
        local g=Cooking.game('hold','pour'); local T=Cooking.TUNE.hold
        g:update({a=true})
        local r
        for _=1,1000 do
            if g.gauge>=(T.glo+T.ghi)/2 then r=g:update({a=true}) else r=g:update({}) end
            if r then break end
        end
        assert(r=='great','tap-to-stop pouring')
    end
    -- 朋友：确定性、不重复、2–4 位、轮流都会来；每种组合（成功/黑暗）站位都在画面内、脸不互相压
    do
        local f=Family.new(0); local seen={}
        local g=ctx.G
        for round=1,9 do
            local c=Cooking.state(f); local before=c.guest_i
            local copy=Family.migrate(loadstring('return '..require('persistence').encode(f))(),0)   -- 深拷贝（存读档一遍）
            local list=Cooking.pick_guests(f)
            local again=Cooking.pick_guests(copy)
            assert(table.concat(list,',')==table.concat(again,','),'guest pick deterministic')
            assert(#list>=2 and #list<=4,'2-4 guests')
            local dup={}; for _,id in ipairs(list) do assert(not dup[id],'no duplicate guest'); dup[id]=true; seen[id]=true end
            Cooking.record(f,'hotcake',2)
        end
        for _,id in ipairs(Cooking.GUESTS) do assert(seen[id],'every guest comes over time '..id) end
        local Cast=require('cast')
        local function rects(guests,dark)
            local lay=Cooking.wall_layout(guests,dark); local sc=Cooking.WALL_SCALE_GUESTS; local out={}
            local function add(x,feet,img,name)
                local w,h=img:getWidth()*sc,img:getHeight()*sc
                assert(x-w/2>=0 and x+w/2<=720 and feet-h>=136 and feet<=436,'inside frame '..name..' '..x..','..feet)
                out[#out+1]={name=name,x0=x-w*.4,x1=x+w*.4,y0=feet-h,y1=feet-h*.35}
            end
            for _,gst in ipairs(lay.back) do add(gst.x,gst.feet,Cast.images[gst.id],gst.id) end
            for _,gst in ipairs(lay.front) do add(gst.x,gst.feet,Cast.images[gst.id],gst.id) end
            for k=1,3 do add(lay.trio[k][1],lay.trio[k][2],g.chars[k].anim.idle.frames[1],'trio'..k) end
            for i=1,#out do for j=i+1,#out do
                local a,b=out[i],out[j]
                local ix=math.min(a.x1,b.x1)-math.max(a.x0,b.x0); local iy=math.min(a.y1,b.y1)-math.max(a.y0,b.y0)
                assert(not (ix>4 and iy>4),'faces overlap '..a.name..'/'..b.name..' '..table.concat(guests,','))
            end end
        end
        local G6=Cooking.GUESTS
        local combos=0
        for a=1,6 do for b=a+1,6 do
            for _,dark in ipairs({false,true}) do rects({G6[a],G6[b]},dark); combos=combos+1 end
            for c=b+1,6 do
                for _,dark in ipairs({false,true}) do rects({G6[a],G6[b],G6[c]},dark); combos=combos+1 end
                for d=c+1,6 do for _,dark in ipairs({false,true}) do rects({G6[a],G6[b],G6[c],G6[d]},dark); combos=combos+1 end end
            end
        end end
        ctx.log('guests: deterministic/no-dup/rotation over 9 cooks; '..combos..' layouts inside frame, no face overlap=OK')
    end
    ctx.log('cooking: 20 dishes perfect run / retry / burnt carry-on / dark dish / mood (awake only, once) / records + reload / leave paths / pick limits / tap-mode pour=OK')
end

function M.new(ctx)
    for _,id in ipairs(require('rpg').MATERIAL_ORDER) do require('rpg').loot_state(ctx.family).stock[id]=99 end
    for _,id in ipairs(require('rpg').RARES) do require('rpg').loot_state(ctx.family).unlocked[id]=true end
    audit(ctx)
    local f=ctx.family
    for _,q in ipairs(f.pets) do q.happy,q.hunger,q.energy=50,50,90 end
    local steps={}
    local function add(t) steps[#steps+1]=t end
    local function shelf_pick(list)
        for _,id in ipairs(list) do
            add({act=function()
                local s=ctx.scene()
                for i,v in ipairs(Cooking.INGREDIENTS) do if v==id then s.cur=i end end
                ctx.press('a')
            end})
        end
    end
    add({act=function() ctx.place('kitchen') end,shot='k_place',verify=function() assert(ctx.scene().place and ctx.scene().place.name=='place.kitchen') end})
    add({act=function() ctx.option(1); ctx.press('a') end,shot='k_shelf',verify=function() assert(ctx.scene().id=='cooking' and ctx.scene().phase=='shelf') end})
    shelf_pick({'egg','flour','milk','butter','honey'})
    add({shot='k_shelf_picked',verify=function() assert(#ctx.scene().picks==5) end})
    add({act=function() ctx.scene().cur=#Cooking.INGREDIENTS+1 end,shot='k_shelf_button'})
    add({act=function() ctx.press('a') end,shot='k_step1_ready',verify=function() assert(ctx.scene().dish.id=='hotcake') end})
    -- 每步：开始 → 自动按 → 结果 → 下一步（结果和过程各截一张）
    for si=1,3 do
        add({act=function() ctx.press('a') end,shot='k_step'..si..'_play'})
        add({act=function()
            -- 这一步的小游戏在一次里按解法走完（主循环空帧会打断「按住」），按键仍经场景 update
            local s=ctx.scene()
            for _=1,3000 do if s.sub~='play' then break end; s:update(s.game:solve()) end
        end})
        add({shot='k_step'..si..'_result',verify=function() assert(ctx.scene().sub=='result' and ctx.scene().outcome=='great') end})
        add({}); add({})   -- 结果至少停 24 帧才收 A
        add({act=function() ctx.press('a') end})
    end
    add({shot='k_plate',verify=function() assert(ctx.scene().phase=='plate') end})
    add({}); add({})
    add({act=function() ctx.press('a') end})
    add({}); add({})
    add({shot='k_wall_happy',verify=function()
        local s=ctx.scene(); assert(s.phase=='wall' and s.stars==3)
        assert(math.abs(f.pets[1].happy-(50+Cooking.EFFECT[3].happy+Cooking.GUEST_BONUS))<1,'mood through main loop '..f.pets[1].happy)
    end})
    for _=1,6 do add({}) end
    add({shot='k_wall_happy_2'})
    add({act=function() ctx.press('a') end,shot='k_back',verify=function() assert(ctx.scene().place and ctx.scene().place.name=='place.kitchen') end})
    -- 黑暗料理：连做 3 次，想吐的那只依次轮到吉伊、小八、乌萨奇（2026-10-26 三只都有想吐图）
    local queasy_seen={}
    for round=1,3 do
        add({act=function() ctx.option(1); ctx.press('a') end})
        shelf_pick({'strawberry','patty','soy','honey'})
        add({act=function() ctx.scene().cur=#Cooking.INGREDIENTS+1; ctx.press('a') end})
        add({act=function() ctx.press('a') end,shot=round==1 and 'k_smoke' or nil})
        for _=1,14 do add({}) end
        add({shot=round==1 and 'k_dark_plate' or nil,verify=function() assert(ctx.scene().phase=='plate' and ctx.scene().dish.id=='dark') end})
        add({}); add({})
        add({act=function() ctx.press('a') end})
        for _=1,4 do add({}) end
        add({shot=round==1 and 'k_wall_dark' or ('k_wall_dark_'..round),verify=function()
            local q=ctx.scene().queasy; assert(q and not queasy_seen[q],'queasy rotates'); queasy_seen[q]=true
        end})
        if round==3 then
            -- 11-07 作者：宴会画面穿着玩家选的衣服（黑暗料理也不脱衣服换晕眩图）
            add({act=function()
                local G=ctx.G; ctx.scene().opts.wear=function(i) local c=G.chars[i]; local id=next(c.outfit or {}); return id and c.outfit[id] or nil end
            end})
            add({shot='k_wall_dark_dressed',verify=function()
                local s=ctx.scene(); local img,_,dressed=s:member_image(1)
                assert(dressed and img==s.opts.wear(1),'dark feast keeps the chosen outfit')
            end})
        end
        add({act=function() ctx.press('a') end})
    end
    add({verify=function() assert(queasy_seen[1] and queasy_seen[2] and queasy_seen[3],'all three get a turn being queasy') end})
    -- 新菜：主循环中逐道完成并截图、保存，保证 12 条都进入图鉴。
    for i=9,#Cooking.DISHES do
        local d=Cooking.DISHES[i]
        add({act=function() ctx.option(1); ctx.press('a') end})
        add({act=function()
            local s=ctx.scene(); s.picks={}
            for _,id in ipairs(d.core) do s.picks[#s.picks+1]=id end
            s:start_cooking()
            for _=1,20000 do
                if s.phase~='step' then break end
                if s.sub=='ready' then s:update({a=true})
                elseif s.sub=='play' then s:update(s.game:solve())
                elseif s.wait>0 then s:update({}) else s:update({a=true}) end
            end
        end,shot='k_new_'..d.id,verify=function() assert(ctx.scene().phase=='plate' and ctx.scene().dish==d) end})
        add({act=function()
            local s=ctx.scene()
            for _=1,31 do s:update({}) end; s:update({a=true})
            for _=1,31 do s:update({}) end; s:update({a=true})
        end})
    end
    -- 图鉴
    add({act=function() ctx.option(2); ctx.press('a') end,shot='k_book_1',verify=function() assert(ctx.scene().phase=='book') end})
    add({act=function() ctx.scene().book_sel=2 end,shot='k_book_hotcake'})
    add({act=function() ctx.scene().book_sel=9 end,shot='k_book_omurice'})
    add({act=function() ctx.scene().book_sel=#Cooking.DISHES+1 end,shot='k_book_dark'})
    add({act=function() ctx.press('b') end})
    add({act=function()
        local loaded=ctx.reload()
        assert(loaded.cook.made.hotcake==1 and loaded.cook.made.dark==3 and loaded.cook.best.hotcake==3)
        for i=9,#Cooking.DISHES do assert(loaded.cook.made[Cooking.DISHES[i].id]==1,'new dish persists') end
        ctx.log('real outing menu → shelf → 3 hotcake steps → plate → wallpaper → dark dish → book → save reload=OK')
    end})
    return Dc.sequence(ctx,steps)
end
return M

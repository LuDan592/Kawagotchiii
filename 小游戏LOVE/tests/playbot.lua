-- 可重放的真实输入机器人：每次输入经 love.keypressed / keyreleased，绝不直接完成小游戏。
local M={}
local L,Pet,Mini,Buns,T,Weeds,Festival,Visits,Save,Anim,Sfx=
    require('lang'),require('pet'),require('minigames'),require('buns'),require('toubatsu'),require('weeds'),
    require('festival'),require('visits'),require('persistence'),require('anim'),require('sfx')
local keys={a='z',b='x',left='left',right='right',up='up',down='down',l1='q',r1='e',x='c',start='escape'}
local function label(s)
    if s.kind then return 'mini.'..s.kind end
    if getmetatable(s)==Buns then return 'contest.'..s.phase end
    if getmetatable(s)==T then return 'hunt.'..s.tg.id end
    if getmetatable(s)==Weeds then return 'weeds' end
    return s.id or 'unknown'
end
function M.new(ctx)
    -- 每一次真实绘图/预读都必须能解码纹理；静默 fallback 不能把空图藏成通过。
    local Textures=require('textures')
    local resolve=Textures.resolve
    Textures.resolve=function(im)
        local image=resolve(im)
        assert(image,'playbot texture unavailable: '..tostring(im and im.path))
        return image
    end
    local seed=tonumber(os.getenv('CHII_PLAYBOT_SEED')) or 20261024
    love.math.setRandomSeed(seed)
    local rng=love.math.newRandomGenerator(seed+91)
    local s={ticks=0,coverage={},trace={},rates={},draws=0,animations=setmetatable({},{__mode='k'}),stage='boot',max_audio=0,active_ticks=0}
    local target=math.max(60,tonumber(os.getenv('CHII_PLAYBOT_SECONDS')) or 120)
    local phase=os.getenv('CHII_PLAYBOT_PHASE') or 'standalone'
    local function scene() local a=ctx.scene(); return a.child or a end
    local function mark(k) s.coverage[k]=true end
    -- 三只原声计数（2026-10-25 E10：作者 只听到乌萨奇）：包住 Voice.play，只数真正开播的片段，
    -- 每条写进 voices.csv（tick、阶段、场景、角色、key、文件），结尾按角色/场景汇总并断言下限。
    local Voice=require('voice')
    -- 机器人每次 update 跑 12 个逻辑步；Source:isPlaying() 走真实音频时间。
    -- 用片段真实时长配合机器人时钟判占用，避免同一种子因机器速度不同少播。
    -- 每次开播仍调用真实 Voice.play；实际音频占用/解码另由 tests.voice 检查。
    local voice_until,voice_paused={},nil
    local raw_stop,raw_pause,raw_resume=Voice.stop,Voice.pause,Voice.resume
    Voice.stop=function(char)
        if char then voice_until[char]=nil else voice_until,voice_paused={},nil end
        raw_stop(char)
    end
    Voice.busy=function(char)
        if not char then
            for id in pairs(voice_until) do if Voice.busy(id) then return true end end
            return false
        end
        local ending=voice_until[char]
        if not ending then return false end
        if (voice_paused or s.ticks)<ending then return true end
        Voice.stop(char)
        return false
    end
    Voice.pause=function()
        voice_paused=voice_paused or s.ticks
        raw_pause()
    end
    Voice.resume=function()
        if voice_paused then
            for char,ending in pairs(voice_until) do voice_until[char]=ending+s.ticks-voice_paused end
            voice_paused=nil
        end
        raw_resume()
    end
    s.voices,s.voice_where={chiikawa=0,hachiware=0,usagi=0},{}
    local voice_log=assert(io.open(ctx.shots..'/voices.csv',phase=='resume' and 'a' or 'w'))
    if phase~='resume' then voice_log:write('tick,stage,scene,char,key,file\n') end
    local raw_play=Voice.play
    Voice.play=function(char,key,interrupt)
        local ok,duration,file=raw_play(char,key,interrupt)
        if ok then voice_until[char]=s.ticks+math.ceil(duration*60) end
        if ok and s.voices[char] then
            local where=label(scene()):match('^[^.]+')
            s.voices[char]=s.voices[char]+1
            local w=s.voice_where[char] or {}; w[where]=(w[where] or 0)+1; s.voice_where[char]=w
            voice_log:write(string.format('%d,"%s",%s,%s,%s,%s\n',s.ticks,s.stage,label(scene()),char,key,file)); voice_log:flush()
        end
        return ok,duration,file
    end
    local function check(ok,msg) assert(ok,'playbot ['..s.stage..'] '..msg) end
    local function wait(n) for _=1,n do coroutine.yield() end end
    local function ready()
        local deadline=s.ticks+15*60
        while ctx.ui:busy() or (ctx.G.bath and ctx.G.bath:blocking()) do
            check(s.ticks<deadline,'transition/bath never finished')
            coroutine.yield()
        end
    end
    local function press(k)
        ready()
        local entry=string.format('%d %s %s',s.ticks,label(scene()),k)
        s.trace[#s.trace+1]=entry; if #s.trace>80 then table.remove(s.trace,1) end
        love.keypressed(keys[k],keys[k],false); coroutine.yield(); love.keyreleased(keys[k]); wait(5)
    end
    local function until_(predicate,drive,seconds)
        local deadline=s.ticks+(seconds or 15)*60
        while not predicate() do
            check(s.ticks<deadline,'操作超时 / softlock at '..label(scene()))
            if drive then drive() else wait(1) end
        end
    end
    local function choose(field,n,positive,negative)
        until_(function() return scene()[field]==n end,function()
            press((scene()[field] or 1)<n and (positive or 'down') or (negative or 'up'))
        end)
    end
    -- 主页按钮按名字找（2026-10-25 去掉「玩耍」后序号变了）：food/bath/sleep/outing/status
    local function menu(n)
        if type(n)=='string' then n=ctx.menu_index(n) end
        check(scene().id=='home' and not scene().sub,'home menu required')
        choose('sel',n,'right','left'); mark('menu.home.'..n); press('a')
    end
    local function out()
        if ctx.ui.menu then press('start') end
        until_(function() return scene().id=='home' and not scene().sub end,function()
            local a=scene()
            if a.kind then if a.complete or a.paused then press('b') else press('down'); press('b') end
            elseif getmetatable(a)==Buns then
                if a.phase=='select' then press('b')
                elseif a.phase=='playing' then
                    if not a.paused then press('b') end
                    press('down'); press('a')
                elseif a.phase=='podium' then press('a') else wait(6) end
            elseif getmetatable(a)==T then if a.state=='choose' then press('down') elseif a.result then press('a') else wait(1) end
            elseif getmetatable(a)==Weeds then press('a')
            elseif a.id=='title' or a.id=='language' then press('a')
            else press('b') end
        end,40)
    end
    local function place(n)
        if type(n)=='string' then n=ctx.place_index(n) end
        out(); menu('outing'); choose('sel',n); press('a')
        if scene().id=='encounter' then
            local a=scene(); mark('encounter.'..a.friend.id)
            wait(45); press(rng:random(2)==1 and 'left' or 'right'); press('a')
            if scene().greet then press(rng:random(2)==1 and 'down' or 'up'); press('a') end   -- 打招呼：再选一个回复
            -- 11-19 家里没包子时「给现有包子」会提示并留在原画面：像玩家一样换下一个选项再回应
            for _=1,4 do
                if scene().id~='encounter' or not scene().error then break end
                press('right'); press('a')
                if scene().greet then press('up'); press('a') end
            end
            wait(45); press('a')
        end
        check(scene().place==ctx.places[n],'place entry response '..n)
        mark('place.'..n)
    end
    local function option(n)
        choose('osel',n); local a=scene()
        mark(a.place.name..'.option.'..n); press('a')
    end
    -- 经真实外带柜台补货，正常游玩不再依赖家中无限免费食物。
    local function takehome(id)
        local Pantry=require('pantry')
        local shop
        for key,ids in pairs(Pantry.SHOPS) do for _,v in ipairs(ids) do if v==id then shop=key end end end
        check(shop,'food has a shop '..id)
        place(shop)
        local row
        for i,o in ipairs(scene().place.opts) do if o[1]=='pantry.entry.'..shop then row=i end end
        check(row,'takeaway entrance'); option(row)
        check(scene().id=='food_shop','takeaway counter opens')
        local item
        for i,food in ipairs(scene().list) do if food.id==id then item=i end end
        choose('sel',assert(item)); local before=Pantry.count(ctx.family(),id)
        press('a'); check(Pantry.count(ctx.family(),id)==before+1,'takeaway purchase '..id)
        mark('pantry.buy.'..id); out()
    end
    local function food_menu()
        if require('pantry').count(ctx.family(),'bun')==0 then takehome('bun') end
        menu('food')
    end
    local function paid(name,drive,timeout)
        local coins=require('economy').total(ctx.family()); local tick=s.ticks   -- 各自钱包合计：谁挣的都算（单人活动只进一只，共同活动平分后合计不变）
        local current=scene()
        -- 11-19 每日目标改成达成当场发钱：活动期间刚好完成的目标奖金不算这个活动的收入
        local Goals=require('goals'); local unpaid={}
        local day=os.date('%Y-%m-%d',ctx.now())
        for _,g in ipairs(Goals.progress(ctx.family(),day)) do if not g.entry.paid then unpaid[g.entry]=g.coins end end
        until_(function() return scene()~=current end,drive,timeout)
        local bonus=0; for e,c in pairs(unpaid) do if e.paid then bonus=bonus+c end end
        local delta=require('economy').total(ctx.family())-coins-bonus
        check(delta>=0,'negative reward '..name)
        s.rates[#s.rates+1]={name=name,coins=delta,seconds=(s.ticks-tick)/60}
        ctx.log(string.format('measured %s coins=%d seconds=%.2f',name,delta,(s.ticks-tick)/60))
        mark('complete.'..name)
    end
    local function weed()
        local a=scene()
        if a.done then press('a'); return end
        local target_slot
        for i=1,6 do if a.weeds[i] then target_slot=i; break end end
        if not target_slot then wait(6); return end
        if a.cur==target_slot then press('a')
        elseif (a.cur-1)%3<(target_slot-1)%3 then press('right')
        elseif (a.cur-1)%3>(target_slot-1)%3 then press('left')
        else press(a.cur<target_slot and 'down' or 'up') end
    end
    local function mini()
        local a=scene()
        if a.complete or a.sample or a.rest or a.paused then press('a')
        elseif a.kind=='grass' then press(a.sel==a.cards[a.step] and 'a' or 'right')
        elseif a.kind=='lemon' then press(math.abs(a.offset)<=30 and 'a' or a.offset<0 and 'right' or 'left')
        elseif a.kind=='rou' then press(a.sel==a:expected() and 'a' or 'right')
        elseif a.plated[a.sel] then press('right')
        elseif a.flipped[a.sel]==0 or a.flipped[a.sel]>=3 then press('a') else wait(6) end
    end
    -- 户外小活动：每次 A 之间留 0.4 秒，按一下等一会儿
    local function outdoor()
        local a=scene()
        if a.id=='outdoor' then press('a'); wait(20) else wait(6) end
    end
    local function hunt()
        local a=scene()
        if a.result then press('a')
        elseif a.state=='choose' then
            local want=a.actor.focus>0 and 2 or 1
            if a.sel==want then press('a') else press('right') end
        elseif a.state=='enemy' then
            local left=a.rhythm.at-a.rhythm.clock
            if left>0 and left<=6 then wait(left-1);press('b') else wait(1) end
        else wait(1) end
    end
    local function all_asleep(want)
        for _,p in ipairs(ctx.family().pets) do if p.sleeping~=want then return false end end
        return true
    end
    local function contest()
        local a=scene()
        if a.paused then press('b')
        elseif a.phase=='select' or a.phase=='podium' then press('a')
        elseif a.phase=='playing' then press('a'); wait(14)
        else wait(6) end
    end
    local function save_roundtrip()
        ctx.save()
        local f=ctx.family(); local data=Save.encode(f)
        check(Save.encode(ctx.reload())==data,'save/reload lost state')
        -- 不修改正在玩的家庭；坏主档、残留临时档必须恢复到完整备份。
        ctx.save()
        love.filesystem.write('save.lua.tmp','return { coins =')
        love.filesystem.write('save.lua','return {')
        check(Save.encode(ctx.reload())==data,'truncated primary did not recover backup')
        ctx.save()
        check(Save.encode(ctx.reload())==data,'repair lost state')
        -- 新档已写完并校验、改名前断电，同时主档损坏：用比备份更新的临时档。
        local live=ctx.family(); local keep=live.pets[2].coins
        live.pets[2].coins=keep+1; love.filesystem.write('save.lua.tmp','return '..Save.encode(live)..'\n'); live.pets[2].coins=keep
        love.filesystem.write('save.lua','return {')
        check(ctx.reload().pets[2].coins==keep+1,'verified temp save preferred over older backup')
        ctx.save(); check(Save.encode(ctx.reload())==data,'repair after temp recovery')
        check(not love.filesystem.getInfo('save.lua.tmp'),'no temp file left after a normal save')
        mark('save.roundtrip'); mark('save.truncated'); mark('save.abandoned_temp'); mark('save.verified_temp')
    end
    local function state_edges()
        local zero_time=os.time({year=2026,month=3,day=15,hour=10})
        local p=Pet.new(1,1000)
        Pet.advance(p,500); check(p.last==1000,'clock rollback must not move last backwards')
        Pet.advance(p,1000); check(p.hunger==80,'clock rollback double-counted decay')
        p.last=zero_time
        p.energy,p.hunger,p.happy,p.clean=0,0,0,0
        p.sleeping=false -- Unix 1000 在部分时区属睡眠时段，前面的回拨检查可能自动入睡。
        Pet.toggle_sleep(p); Pet.advance(p,zero_time+6*3600)
        check(p.energy>99.99,'sleep must recover energy from zero')
        if p.sleeping then Pet.toggle_sleep(p) end; Pet.feed(p,{hunger=30,happy=5,msg='food.bun.msg'}); Pet.bath(p)
        check(p.hunger==30 and p.clean==100 and p.happy>0,'zero stats can recover')
        Pet.advance(p,1000+365*86400)
        for _,key in ipairs({'hunger','happy','clean','energy'}) do check(p[key]>=0 and p[key]<=100,'offline cap') end
        local old={char=2,coins=23,hunger=55,energy=66,clean=77,happy=88,born=1,last=1,stats={meals=7}}
        local migrated=Save.decode('return '..Save.encode(old),1000)
        check(migrated and migrated.current==2 and migrated.pets[2].stats.meals==7,'legacy save migration')
        check(migrated.pets[1].coins==9 and migrated.pets[2].coins==7 and migrated.pets[3].coins==7 and migrated.version==3,'legacy shared coins 23 split 9/7/7, remainder to Chiikawa')
        local valid='return '..Save.encode(require('family').new(1000))
        check(Save.decode(valid,1000),'valid schema control')
        for _,replacement in ipairs({{'coins',0,'1/0'},{'coins',0,'1.5'},
            {'hunger',80,'0/0'},{'energy',80,'101'},{'meals',0,'"bad"'}}) do
            local pattern='%["'..replacement[1]..'"%]='..replacement[2]
            local data,n=valid:gsub(pattern,'["'..replacement[1]..'"]='..replacement[3],1)
            check(n==1 and not Save.decode(data,1000),'invalid value accepted: '..replacement[1])
        end
        check(not Save.decode('return {pets={[1]={}}}',1000),'partial family accepted')
        p.wear='pajama'; check(Festival.new():wear_id(p)=='pajama','unsynced calendar hides ordinary outfit')
        -- RTC 掉电/改错日期：回拨超过一天从当前时间重新起算，不再冻结状态、天数不为负。
        local q=Pet.new(1,10*86400); Pet.advance(q,86400)
        check(q.last==86400 and q.born==86400,'large clock rollback rebases clock')
        Pet.advance(q,86400+3600); check(q.hunger<80,'decay resumes after RTC reset')
        -- 缺字段的早期存档：补默认值后能读
        local sparse=Save.decode('return {coins=5,current=2,pets={{char=1},{char=2},{char=3}}}',1000)
        check(sparse and sparse.pets[1].coins==3 and sparse.pets[2].coins==1 and sparse.pets[3].coins==1 and sparse.coins==nil and sparse.current==2 and sparse.pets[2].hunger==80
            and sparse.settings and sparse.life and sparse.bgm_volume==7 and sparse.pets[3].stats.meals==0,'sparse legacy save fills defaults')
        check(not Save.decode('return {coins=5,pets={{char=1},{char=2},"x"}}',1000),'wrong pet type rejected')
        check(not Save.decode('',1000) and not Save.decode('return nil',1000) and not Save.decode('error("x")',1000),'empty/garbage save rejected')
        mark('state.rtc_reset'); mark('save.sparse')
        mark('state.clock_rollback'); mark('state.zero_recovery'); mark('state.offline_cap'); mark('save.legacy'); mark('save.invalid')
    end
    local function directed()
        s.stage='40-day RPG balance simulation'
        require('tests.rpg_balance').run(ctx)
        s.stage='title/settings/language'
        check(scene().id=='title','start at title')
        press('start'); check(ctx.ui.menu=='pause','Esc opens pause')
        press('down'); press('a'); check(ctx.ui.menu=='settings','settings open')
        for i=1,6 do
            check(ctx.ui.sel==i,'settings selection')
            press('right'); press('left'); mark('settings.'..i)
            if i<6 then press('down') end
        end
        press('b'); press('b'); press('a'); check(scene().id=='language','new save language')
        press('right'); press('left'); press('a'); check(L.current==(os.getenv('CHII_LANG') or 'zh'),'selected language')
        s.stage='care and status'
        for i=1,3 do
            check(ctx.family().current==i,'character switch')
            food_menu(); press('a'); menu('bath')
            local p=ctx.family().pets[i]; check(p.hunger>95 and p.clean>99,'care raises stats')
            -- 睡觉/起床一次管三只
            menu('sleep'); check(all_asleep(true),'sleep puts all three to bed')
            press('a'); check(all_asleep(false),'wake gets all three up')
            menu('status'); press('right'); press('left'); press('down'); press('down')
            press('a'); check(scene().sub=='wardrobe','wardrobe entry'); press('down'); press('a'); press('b'); check(scene().sub=='status','wardrobe exit')
            press('up'); check(scene().id=='study','study entry'); press('b')
            press('r1'); check(scene().id=='bestiary','bestiary entry')
            for _=1,#T.TARGETS do press('down') end
            press('b'); press('b')
            if i<3 then press('r1') end
        end
        press('r1')
        s.stage='weeds and locked menu'
        place(1); option(3); check(scene().id=='outing','grass is locked before three jobs')
        for i=1,3 do
            out(); until_(function() return ctx.family().current==i end,function() press('r1') end)
            place(1); option(1); paid('weeds.'..i,weed,40)
        end
        check(Mini.jobs(ctx.family())==3,'three jobs unlock grass')
        s.stage='all relaxed minigames, help, undo and exit'
        for _,entry in ipairs({{1,3,'grass'},{1,4,'lemon'},{2,3,'rou'},{'rest',2,'grill'}}) do
            place(entry[1])
            local index=entry[2]
            if entry[3]=='rou' then for i,o in ipairs(scene().place.opts) do if o[1]=='option.order' then index=i end end end
            option(index); check(scene().kind==entry[3],'mini entry')
            press('down'); check(scene().paused,'mini pauses'); press('a')
            if scene().sample then press('a') end
            press('a'); press('b'); mark('mini.help.'..entry[3])
            paid('mini.'..entry[3],mini,40)
            place(entry[1]); option(entry[2]); press('down'); press('b')
            check(scene().id=='outing','unfinished mini exit'); mark('exit.'..entry[3])
        end
        s.stage='contests (ramen shop Rou): three difficulties and both opponent pools'
        for difficulty=1,3 do
            place('ramen'); option(2); check(getmetatable(scene())==Buns,'contest entry from the ramen shop')
            until_(function() return ctx.family().contest_difficulty==difficulty end,function() press('right') end)
            if difficulty==2 then press('down'); mark('contest.dessert') else mark('contest.normal') end
            press('a')
            until_(function() return scene().phase=='playing' end,nil,8)
            press('b'); check(scene().paused,'contest pause'); press('b')
            paid('contest.'..difficulty,contest,85)
        end
        -- 提前离场也必须完成结算，不能重复领钱。取消/结束都回到拉面店。
        place('ramen'); option(2); press('b'); check(scene().place and scene().place.name=='place.ramen','cancel contest selection')
        option(2); press('a'); until_(function() return scene().phase=='playing' end,nil,8)
        press('a'); press('b'); press('down'); press('a')
        paid('contest.aborted',contest,12)
        s.stage='every hunt target and retreat'
        for i,tg in ipairs(T.TARGETS) do
            out()
            local wanted=(i-1)%3+1
            until_(function() return ctx.family().current==wanted end,function() press('r1') end)
            require('tests.rpg_driver').level(ctx.family(),require('rpg').RECOMMENDED[tg.id])
            place(1); option(2); option(i)
            check(getmetatable(scene())==T,'hunt entry '..tg.id)
            paid('hunt.'..tg.id,hunt,90)
            check(T.seen(ctx.family(),tg.id),'encounter registered '..tg.id)
        end
        out(); press('r1'); place(1); option(2); option(1)
        paid('hunt.retreat',function() local a=scene();if a.result then press('a') elseif a.state=='choose' then press('down') else wait(1) end end,30)
        s.stage='shops, places and books'
        -- 11-03 拜访地点：咖啡店吃甜点、白米涌出处捏饭团、澡堂泡澡（背景图在才有）
        for _,id in ipairs({'cafe','rice','sento'}) do
            if ctx.place_index(id) then place(id); option(1); wait(30); out() end
        end
        for char=1,3 do
            out(); until_(function() return ctx.family().current==char end,function() press('r1') end)
            -- 钱包各自一份：前面的打工/讨伐只进做事那只，这里保证每只买得起第一件（测的是买卖机制，不是赚钱速度）
            do local mine=ctx.family().pets[char]; if mine.coins<100 then mine.coins=100 end end
            place(3)
            local opts=scene().place.opts
            local id=opts[1].outfit; local mine=ctx.family().pets[char]; local old=mine.coins
            local others={}; for k=1,3 do others[k]=ctx.family().pets[k].coins end
            check(id~=nil,'real outfit available')
            option(1); check(ctx.family().pets[char].owned[id],'purchase recorded')
            local after=mine.coins; check(after<old,'purchase charges this pet')
            for k=1,3 do if k~=char then check(ctx.family().pets[k].coins==others[k],'other wallets untouched') end end
            option(1); check(mine.coins==after,'wear must not charge again')
            for _=1,#opts do press('down') end
            mark('shop.scroll.'..char)
            option(#opts); check(ctx.family().pets[char].wear==nil,'remove outfit')
            out(); check(ctx.family().pets[char].wear==nil,'undressed choice survives going home')
            place(3); option(1); mark('shop.buy.'..char)
        end
        place(2); option(1)
        for i,o in ipairs(scene().place.opts) do if o[1]=='option.shisa' then option(i) end end   -- 联机比赛一行插在中间，按文字键找
        place('books'); option(1); option(2); option(1)
        check(ctx.family().life.books.exam and ctx.family().life.books.cook,'books purchased')
        option(3); check(scene().id=='reading','borrowed reading'); press('b')
        option(4); check(scene().id=='study','bookstall study'); press('b')
        place('rest'); option(1); option(1); option(4)
        s.stage='outdoor activities: picnic, acorns, flowers, stars (night only)'
        local function activity(where,n,id)
            place(where); option(n)
            check(scene().id=='outdoor' and scene().def.id==id,'activity entry '..id)
            local before=ctx.family().pets[ctx.family().current].happy
            paid('outdoor.'..id,outdoor,30)
            check(ctx.family().pets[ctx.family().current].happy>before or before>=99,'activity raises mood '..id)
        end
        activity('rest',3,'picnic')
        place('rest'); option(3); check(scene().id=='outing','picnic only once a day')
        activity('meadow',1,'acorns'); activity('meadow',2,'flowers')
        local hour=os.date('*t',ctx.now()).hour
        place('meadow'); option(3)
        if hour>=19 or hour<5 then paid('outdoor.stars',outdoor,30) else check(scene().id=='outing','stars only at night') end
        s.stage='g4 kitchen: recipe book, cook a burger with real keys'
        place('kitchen'); option(2); check(scene().id=='cooking' and scene().phase=='book','recipe book entry')
        press('down'); press('b'); check(scene().id=='outing','book closes back to kitchen')
        option(1); check(scene().id=='cooking' and scene().phase=='shelf','shelf entry')
        press('down'); press('a'); press('right'); press('a')          -- 汉堡面包、牛肉饼
        local Cooking=require('cooking')
        check(#scene().picks==2 and scene():picked('bun') and scene():picked('patty'),'burger ingredients selected with real keys')
        -- 货架行数随食材扩充；按真实光标走到开始按钮，不假定只有四行。
        until_(function() return scene().cur>#Cooking.INGREDIENTS end,function() press('down') end,5)
        press('a')
        check(scene().phase=='step' and scene().dish.id=='burger','burger resolved from shelf')
        local happy=ctx.family().pets[ctx.family().current].happy
        until_(function() return scene().id~='cooking' end,function()
            local a=scene()
            if a.phase=='step' then
                if a.sub=='result' then if a.wait>0 then wait(6) else press(a.outcome=='fail' and 'b' or 'a') end
                elseif a.sub=='play' and a.game.kind=='stir' then press(a.game.count%2==0 and 'left' or 'right')
                else press('a') end
            elseif a.phase=='plate' or a.phase=='wall' then if a.t>35 then press('a') else wait(6) end
            else wait(6) end
        end,90)
        check(scene().id=='outing' and ctx.family().cook.made.burger==1,'burger cooked and recorded')
        check(ctx.family().pets[ctx.family().current].happy>happy or happy>=99,'cooking raises mood')
        mark('complete.cook')
        out(); wait(90); press('b'); check(scene().id=='life','life menu')
        for n=1,4 do
            choose('sel',n); press('a'); mark('menu.life.'..n)
            if scene().id~='life' then press('b') end
        end
        out()
        s.stage='visitors: date/eligibility fixtures, UI interactions'
        -- 日程条件专用夹具只排队访客；互动、记录和退出均经真实按键。
        local normal_clock=ctx.G.test_now
        for _,event in ipairs(Visits.events) do
            out()
            local previous=ctx.now()
            ctx.G.test_now=os.time({year=2026,month=3,day=15,hour=math.max(6,event.first), min=30})
            for _,p in ipairs(ctx.family().pets) do p.last=p.last+ctx.now()-previous end
            local f=ctx.family(); local st=Visits.calendar(f,ctx.now()); st.pending={}
            st.pending[event.id]={area='home',day=st.day}
            press('b'); press('a'); check(scene().event and scene().event.id==event.id,'visit '..event.id)
            press('right'); press('left'); press('a'); if scene().greet then press('a') end; press('a')
            mark('visit.'..event.id); out()
        end
        local previous=ctx.now(); ctx.G.test_now=normal_clock
        for _,p in ipairs(ctx.family().pets) do p.last=p.last+ctx.now()-previous end
        s.stage='festival boundaries and midnight'
        local original_date=Festival.date
        for _,event in ipairs(Festival.events) do
            for _,day in ipairs({event.first-1,event.first,event.last,event.last+1}) do
                local stamp=os.time({year=2026,month=event.month,day=day,hour=12})
                local date=os.date('%Y-%m-%d',stamp)
                Festival.date=function() return date end
                wait(30); check(ctx.G.festival.day==date,'calendar refresh '..date)
                local expected=day>=event.first and day<=event.last
                check((ctx.G.festival.event~=nil)==expected,'festival boundary '..date)
                mark('date.'..date)
                local again=Festival.new(); again:sync(ctx.G.chars,date)
                check(Save.encode(again.wear)==Save.encode(ctx.G.festival.wear),'restart rerolled festival outfit')
                if day==event.first then
                    place(3); option(1)
                    local p=ctx.family().pets[ctx.family().current]
                    check(ctx.G.festival:wear_id(p)==p.wear,'manual outfit hidden by festival')
                    option(#scene().place.opts); out()
                    check(ctx.G.festival:wear_id(p)==nil,'festival must respect undress choice')
                    ctx.save(); local loaded=ctx.reload()
                    check(again:wear_id(loaded.pets[loaded.current])==nil,'manual holiday choice lost on reload')
                    mark('festival.manual.'..event.id)
                end
            end
        end
        Festival.date=original_date; wait(30); save_roundtrip()
        s.stage='return to title and continue'
        press('start'); press('down'); press('down'); press('a')
        check(scene().id=='title','return to title'); press('a'); check(scene().id=='home','continue')
        mark('title.continue')
    end
    -- 多个游戏日：时钟按真实流程前跳（夜里睡觉、早上起床、偶尔离线三天），日历/节日/来访/穿衣跟着走。
    -- 只改时钟和节日日期源；所有照顾、打工、来访都经真实按键，不注入金币或状态。
    local function days()
        s.stage='many game days: clock jumps, midnight, festivals, visitors, offline gaps'
        out()
        local G=ctx.G
        local Outfits=require('outfits')
        local price={}; for _,o in ipairs(Outfits) do price[o.id]=o.price end
        local original_date=Festival.date
        Festival.date=function() return os.date('%Y-%m-%d',ctx.now()) end
        local function jump(seconds) G.test_now=G.test_now+seconds end
        local function next_at(hour,min)
            local t=ctx.now(); local d=os.date('*t',t)
            local target=os.time({year=d.year,month=d.month,day=d.day,hour=hour,min=min or 0,sec=0})
            if target<=t then target=os.time({year=d.year,month=d.month,day=d.day+1,hour=hour,min=min or 0,sec=0}) end
            jump(target-t); wait(30)
        end
        local function today() return os.date('%Y-%m-%d',ctx.now()) end
        local function pending_valid()
            local st=Visits.state(ctx.family()); local hour=os.date('*t',ctx.now()).hour
            for _,e in ipairs(Visits.events) do
                local p=st.pending[e.id]
                if p and p.day==st.day then check(hour>=e.first and hour<e.last,'visitor outside its hours '..e.id..' '..hour) end
            end
        end
        local popups={}
        local function interact()
            local a=scene()
            check(a.event~=nil,'visit scene')
            local id=a.event.id
            local mushrooms=Visits.state(ctx.family()).items.mushroom or 0
            press('right'); press('a'); if scene().greet then press('a') end
            -- 11-19 家里没包子时飞鼠「给现有包子」会提示并留在原画面：换另一项
            if scene().error then press('right'); press('a'); if scene().greet then press('a') end end
            check(scene().done,'visit interaction '..id); press('a')
            if id=='kurimanju' then
                check(Visits.state(ctx.family()).items.mushroom==math.max(0,mushrooms-1),'sharing consumes exactly one mushroom')
            end
            mark('days.visit.'..id)
            return id
        end
        -- 不按键，让游戏自己的 45 秒抽签决定来访；弹出的来访经真实按键互动。
        local function idle(seconds)
            for _=1,seconds*60 do
                coroutine.yield()
                if scene().event then
                    local d=today(); popups[d]=(popups[d] or 0)+1
                    check(popups[d]<=1,'more than one automatic visitor popup on '..d)
                    mark('days.popup'); return interact()
                end
            end
        end
        local function select_char(i) until_(function() return ctx.family().current==i end,function() press('r1') end) end
        -- 起床/睡觉按钮一次管三只（2026-10-25）
        local function wake_all()
            out()
            if all_asleep(false) then return end
            for i,p in ipairs(ctx.family().pets) do
                if p.sleeping then
                    check(p.energy>99,'overnight sleep restores energy '..i..' '..p.energy..' now='..os.date('%Y-%m-%d %H:%M',ctx.now())..' last='..os.date('%Y-%m-%d %H:%M',p.last)..' slept='..tostring(s.slept_at and os.date('%Y-%m-%d %H:%M',s.slept_at)))
                end
            end
            menu('sleep'); check(all_asleep(false),'one press wakes all three')
        end
        local function sleep_all()
            out()
            if not all_asleep(true) then menu('sleep'); check(all_asleep(true),'one press puts all three to bed') end
            s.slept_at=ctx.now()
            check(not Visits.awake(ctx.family()),'nobody visits while the family sleeps')
        end
        local function finish_meal() until_(function() return not next(G.meal_t) end,nil,20) end
        local function leave(drive,timeout)
            local current=scene(); until_(function() return scene()~=current end,drive,timeout)
        end
        local DAYS=math.max(41,tonumber(os.getenv('CHII_PLAYBOT_DAYS')) or 45)
        -- 12/10 起：圣诞开始/结束、跨年、新年结束都在流程里自然经过。
        local start=os.time({year=2026,month=12,day=10,hour=21})
        if start>ctx.now() then jump(start-ctx.now()); wait(30) end
        local first_active=Visits.state(ctx.family()).active
        local festival_days,coins_low,coins_high={},math.huge,0
        local moods={}
        sleep_all()
        for day=1,DAYS do
            next_at(7+rng:random(0,3),rng:random(0,59))
            if day%13==0 then
                -- 离线三天：超过 48 小时补算上限，三项会掉得很低，起床后必须能救回来。
                jump(3*86400); wait(30); mark('days.offline_gap')
            end
            local f=ctx.family(); local d=today()
            check(G.festival.day==d,'festival calendar follows clock '..d)
            local ev=Festival.for_date(d)
            check((G.festival.event and G.festival.event.id)==(ev and ev.id),'festival event '..d)
            if ev then festival_days[ev.id]=(festival_days[ev.id] or 0)+1 end
            check(Visits.state(f).day==d,'visitor calendar day '..d)
            pending_valid()
            wake_all()
            mark('home.'..G.house.id)
            local compact=d:gsub('-','')
            for i,p in ipairs(f.pets) do
                if not G.festival.wear[i] or p.manual_wear_day==G.festival.day then
                    check(p.wear_day==compact,'daily outfit decided for '..d..' char '..i)
                end
                check(p.wear==nil or p.owned[p.wear],'only owned outfits are worn')
            end
            -- 照顾当前这只：喂包子、洗澡（零状态也必须能恢复）
            local p=f.pets[f.current]; local meals=p.stats.meals
            if p.hunger<95 then food_menu(); press('a'); check(p.stats.meals==meals+1,'feed day '..day); finish_meal() end
            menu('bath'); check(p.clean>99,'bath day '..day)
            local kind=day%5
            if kind==0 then
                place(1); option(1); check(getmetatable(scene())==Weeds,'weeds day')
                local w=scene()
                if day%10==0 then
                    wait(90); press('b'); check(w.done,'B finishes weeding early'); mark('weeds.b_finish')
                end
                leave(weed,40)
            elseif kind==1 then
                place(1); option(4); check(scene().kind=='lemon','lemon day'); leave(mini,40)
            elseif kind==2 and p.energy>=20 then
                local k=1
                for i,tg in ipairs(T.TARGETS) do if require('rpg').RECOMMENDED[tg.id]<=require('rpg').state(p).level then k=i end end
                place(1); option(2); option(k); check(getmetatable(scene())==T,'hunt day')
                leave(hunt,90)
            elseif kind==3 and p.coins>=10 and p.hunger<95 then
                place(2); local coins=p.coins
                -- 11-19 每日目标改成达成当场发钱：吃完这碗刚好完成的目标奖金同时到账
                local Goals,bonus=require('goals'),0
                local today=os.date('%Y-%m-%d',ctx.now())
                local unpaid={}; for _,g in ipairs(Goals.progress(ctx.family(),today)) do if not g.entry.paid then unpaid[g.entry]=g.coins end end
                option(1)
                for e,c in pairs(unpaid) do if e.paid then bonus=bonus+c end end
                check(p.coins==coins-10+bonus,'ramen charges 10'); out(); finish_meal()
            elseif kind==4 then
                place(3)
                for i,o in ipairs(scene().place.opts) do
                    if o.outfit and not p.owned[o.outfit] and price[o.outfit]<=p.coins then
                        local coins=p.coins; option(i)
                        check(p.owned[o.outfit] and p.coins==coins-price[o.outfit],'shop purchase day '..day)
                        mark('days.shop'); break
                    end
                end
            end
            if day==5 or day==25 then
                if p.energy>=10 then place('ramen'); option(2); press('a'); leave(contest,90); mark('days.contest') end
            end
            -- 下午在家里闲着：来访会自己弹出；错过弹窗、但人还在时经 B → 来访 进入
            out(); next_at(13,rng:random(0,59)); pending_valid()
            -- 中午：像正常玩家一样给三只都喂个包子（饿了开心掉得快一倍），再一起出去玩一次
            local orig=f.current
            for i=1,3 do
                if f.pets[i].hunger<70 then select_char(i); food_menu(); press('a'); finish_meal() end
            end
            select_char(orig)
            if p.energy>=15 and not p.needs_rest and not p.sleeping then
                local noon=({{'meadow',2,'flowers'},{'rest',3,'picnic'},{'meadow',1,'acorns'}})[day%3+1]
                place(noon[1]); option(noon[2])
                if scene().id=='outdoor' then leave(outdoor,30) end
                out()
            end
            idle(46)
            out()
            if Visits.available(f,'home') then press('b'); check(scene().id=='life','life menu'); press('a'); interact(); out(); mark('days.life_visit') end
            -- 傍晚去休息处：准备香菇，栗子馒头可能来（R1 见面）
            if day%2==0 then
                next_at(17,30)
                if p.energy>=10 and not p.needs_rest and not p.sleeping then
                place('rest')
                local st=Visits.state(f)
                if (tonumber(st.items.mushroom) or 0)==0 then option(1); check(st.items.mushroom==1,'prepare mushroom') end
                local popped=idle(46)
                if not popped and Visits.available(f,'rest') then press('x'); popped=interact(); mark('days.r1_visit') end
                if popped=='kurimanju' then mark('days.kurimanju') end
                out()
                end
            end
            -- 每 6 天在家自动入睡并跨过午夜：日历日、活跃天数、当日来访全部翻页
            if day%6==0 then
                out(); next_at(23,59)
                local st=Visits.state(f); local before,old=st.active,st.day
                wait(75*60)
                check(st.day~=old and st.day==today() and G.festival.day==today(),'midnight rollover '..old)
                check(st.active==before+1,'active day count at midnight')
                for id,pending in pairs(st.pending) do check(pending.day==st.day,'stale visitor after midnight '..id) end
                mark('days.midnight')
            end
            -- 户外活动（开心主要从外出来）：傍晚轮流野餐/捡橡果/赏花，每 4 天晚上去看星星
            local acts={{'rest',3,'picnic'},{'meadow',1,'acorns'},{'meadow',2,'flowers'}}
            local act=acts[day%3+1]
            if p.energy>=15 and not p.needs_rest and not p.sleeping then
                next_at(18,rng:random(0,59))
                if p.energy>=10 and not p.needs_rest and not p.sleeping then place(act[1]); option(act[2]) end
                if scene().id=='outdoor' then leave(outdoor,30); mark('days.outdoor.'..act[3]) end
            end
            if day%4==0 then
                out()
                if require('daytime').bedtime(ctx.now()) then next_at(18,0) end
                if not all_asleep(true) then menu('sleep') end
                jump(2*3600);wait(30)
                if all_asleep(true) and not require('daytime').bedtime(ctx.now()) then menu('sleep') end
                next_at(21,59) -- 先午睡再看星星，精力恢复走真实睡眠逻辑。
            else next_at(21,rng:random(0,59)) end
            pending_valid()
            if day%4==0 and f.pets[f.current].energy>=10 and not f.pets[f.current].needs_rest and not f.pets[f.current].sleeping then
                place('meadow'); option(3); check(scene().id=='outdoor','stars at night day '..day)
                leave(outdoor,30); mark('days.outdoor.stars')
            end
            local happy=0; for _,q in ipairs(f.pets) do happy=happy+q.happy/3 end
            moods[#moods+1]=happy
            sleep_all()
            coins_low,coins_high=math.min(coins_low,p.coins),math.max(coins_high,p.coins)
            for _,q in ipairs(f.pets) do
                for _,key in ipairs({'hunger','happy','clean','energy'}) do check(q[key]>=0 and q[key]<=100,'day stat bounds') end
            end
        end
        next_at(8,0); wake_all()
        local f=ctx.family(); local st=Visits.state(f)
        local n=0; for _ in pairs(st.days) do n=n+1 end
        check(n==st.active,'active days equals distinct calendar days')
        -- 心情一天下来要平衡：睡前三只平均开心不长期见底、也不一直满格
        local sum,low,high=0,100,0
        for _,m in ipairs(moods) do sum,low,high=sum+m,math.min(low,m),math.max(high,m) end
        local mean=sum/#moods
        ctx.log(string.format('bedtime mood (3-pet mean) avg=%.1f min=%.1f max=%.1f over %d days',mean,low,high,#moods))
        -- 机器人只按覆盖需要照顾（多数时候只喂当前这只、8 点洗一次），饱腹/干净傍晚见底会让开心掉得快一倍，
        -- 所以这里只记录；心情平衡由 CHII_TEST=outing 按「正常照顾 + 每天出门 2 次」跑一周断言。
        check(low>=0 and high<=100,'bedtime mood bounds')
        check(st.active-first_active>=DAYS,'every played day counted once')
        for _,id in ipairs({'christmas','newyear'}) do check((festival_days[id] or 0)>0,'festival reached '..id) end
        local size=#Save.encode(f)
        check(size<64*1024,'save size stays small: '..size)
        ctx.log(string.format('days=%d active=%d coins=%d..%d save_bytes=%d christmas_days=%d newyear_days=%d popups=%d',
            DAYS,st.active,coins_low,coins_high,size,festival_days.christmas or 0,festival_days.newyear or 0,
            (function() local c=0; for _,v in pairs(popups) do c=c+v end; return c end)()))
        Festival.date=original_date; wait(30)
        save_roundtrip()
        mark('days.done')
    end
    -- E10（2026-10-25）：正常玩 10 分钟——平日 5 分钟 + 万圣节（全员换装）5 分钟。
    -- 大多时间在家看三只自己活动，每分钟换一次角色（call），隔分钟喂一次（meal），每半段比一场赛（call/meal/win/lose）。
    -- 断言每只每半段在家（不算比赛）至少 VOICE_MIN 次真正开播的原声：改前万圣节 5 分钟小八在家只出声 1 次
    -- （换装后只能发呆、发呆没声音），比赛里当玩家每吃完一份都喊会把这个问题盖住，所以只数家里。
    local VOICE_MIN=8
    local function normal_play()
        s.stage='normal play 10 min: watch, switch, meals, contest'
        out()
        for i=1,3 do
            if ctx.family().pets[i].sleeping then
                menu('sleep'); out()
            end
        end
        local original_date=Festival.date
        local halves={}
        for half,date in ipairs({'2026-03-15','2026-10-31'}) do
            Festival.date=function() return date end
            wait(30)
            -- 前面的 45 天压力照顾只洗当天选中的一只，结束时三只可能都已脏到 0。
            -- 普通游玩频率只测正常照顾后的状态：经真实菜单洗澡、按需买饭，不改属性或发金币。
            for char=1,3 do
                out(); until_(function() return ctx.family().current==char end,function() press('r1') end)
                menu('bath'); ready(); out()
                local p=ctx.family().pets[char]
                if p.hunger<60 then
                    while p.hunger<60 do
                        food_menu()
                        local before=p.hunger
                        press('a'); wait(900)
                        check(p.hunger>before,'normal-play meal did not feed '..char)
                        out()
                    end
                end
                check(not require('activities').poor(p),'normal-play care baseline '..char)
                ctx.log(string.format('normal play care half=%d char=%d hunger=%.1f clean=%.1f energy=%.1f',
                    half,char,p.hunger,p.clean,p.energy))
            end
            local function home(char) return (s.voice_where[char] or {}).home or 0 end
            local start,start_home={},{}
            for _,char in ipairs(L.characters) do start[char],start_home[char]=s.voices[char],home(char) end
            local t0=s.ticks
            for minute=1,5 do
                local minute_end=t0+minute*60*60
                out(); press('r1')
                if minute%2==0 then out(); food_menu(); press('a') end
                if minute==3 and ctx.family().pets[ctx.family().current].energy>=10 then
                    place('ramen'); option(2); press('a')
                    until_(function() return getmetatable(scene())~=Buns end,contest,240)
                    out()
                end
                while s.ticks<minute_end do
                    if scene().event then press('right'); press('a'); press('a')
                    elseif scene().id~='home' or scene().sub then out()
                    else wait(30) end
                end
            end
            local got,all={},{}
            for _,char in ipairs(L.characters) do got[char],all[char]=home(char)-start_home[char],s.voices[char]-start[char] end
            halves[half]=got
            ctx.log(string.format('normal play %s (%s, %.0fs) voices at home: chiikawa=%d hachiware=%d usagi=%d; incl. contest: %d/%d/%d',
                half==1 and 'ordinary day' or 'halloween, dressed',date,(s.ticks-t0)/60,got.chiikawa,got.hachiware,got.usagi,
                all.chiikawa,all.hachiware,all.usagi))
        end
        Festival.date=original_date; wait(30)
        for half,got in ipairs(halves) do
            for _,char in ipairs(L.characters) do
                check(got[char]>=VOICE_MIN,string.format('%s voice played %d times at home in normal-play half %d (min %d)',char,got[char],half,VOICE_MIN))
            end
        end
        mark('normal_play.voices')
    end
    local function fuzz()
        s.stage='seeded random input and guided recovery'
        local since=s.ticks
        local minimum=since+20*60
        while s.active_ticks<target*60 or s.ticks<minimum do
            local a=scene()
            if L.current~=(os.getenv('CHII_LANG') or 'zh') and a.id=='home' and a.sub=='status' then
                press('right') -- 语言切换本身受测，随后回到本轮语言，保证有效试玩时间。
            elseif ctx.ui.menu then
                -- 退出程序留给末尾独立进程测试；随机阶段只取消该项。
                if ctx.ui.menu=='pause' and ctx.ui.sel==4 then press('b')
                else press(({'up','down','left','right','b','start'})[rng:random(6)]) end
            elseif getmetatable(a)==Weeds then weed()
            elseif getmetatable(a)==T then press(rng:random()<.1 and 'b' or 'a')
            elseif getmetatable(a)==Buns then contest()
            elseif a.kind then
                if rng:random()<.25 then press(({'left','right','b','down'})[rng:random(4)]) else mini() end
            elseif a.id=='title' or a.id=='language' then press('a')
            else
                press(({'up','down','left','right','a','b','r1','start'})[rng:random(8)])
            end
            if s.ticks-since>60*60 then
                out(); mark('random.recovered'); since=s.ticks
                -- 不延长总时长：每分钟尝试通过正常退出路径回家。
                if s.active_ticks>=target*60 then break end
            end
        end
        out()
    end
    local function finish_report()
        for _,id in ipairs({'stress.done','cook.dark'}) do check(s.coverage[id],'stress coverage '..id) end
        for _,home in ipairs(require('homes').list) do check(s.coverage['care.home.'..home.id],'home care coverage') end
        for _,friend in ipairs(require('encounters').FRIENDS) do check(s.coverage['encounter.'..friend.id],'natural encounter coverage '..friend.id) end
        for _,food in ipairs(require('foods').available()) do check(s.coverage['food.'..food.id],'food coverage') end
        for _,o in ipairs(require('outfits_ltd')) do
            for _,char in ipairs(o.chars) do
                if ctx.G.chars[char].outfit[o.id] then check(s.coverage['limited.'..char..'.'..o.id],'limited outfit coverage') end
            end
        end
        for _,name in ipairs({'save.roundtrip','save.truncated','save.verified_temp','save.sparse','state.rtc_reset','title.continue','contest.normal','contest.dessert',
            'days.done','normal_play.voices','days.midnight','days.offline_gap','days.popup','weeds.b_finish','days.kurimanju','days.shop'}) do check(s.coverage[name],'coverage missing '..name) end
        for i=1,3 do
            check(s.coverage['complete.contest.'..i],'difficulty coverage')
            check(s.coverage['shop.buy.'..i] and s.coverage['shop.scroll.'..i],'clothes coverage')
        end
        for i=1,#ctx.places do check(s.coverage['place.'..i],'place coverage '..i) end
        check(s.coverage['complete.cook'],'cooking coverage')
        for i=1,ctx.menu_count do check(s.coverage['menu.home.'..i],'home menu coverage '..i) end
        for _,id in ipairs({'picnic','acorns','flowers'}) do check(s.coverage['complete.outdoor.'..id] and s.coverage['days.outdoor.'..id],'outdoor coverage '..id) end
        check(s.coverage['days.outdoor.stars'],'stargazing at night coverage')
        for _,kind in ipairs({'grass','lemon','rou','grill'}) do check(s.coverage['complete.mini.'..kind] and s.coverage['exit.'..kind],'mini coverage') end
        for _,event in ipairs(Visits.events) do check(s.coverage['visit.'..event.id],'visitor coverage') end
        for _,tg in ipairs(T.TARGETS) do check(s.coverage['complete.hunt.'..tg.id],'monster coverage') end
        for _,char in ipairs(L.characters) do
            local parts={}
            for where,n in pairs(s.voice_where[char] or {}) do parts[#parts+1]=where..'='..n end
            table.sort(parts)
            ctx.log(string.format('voices %s=%d (%s)',char,s.voices[char],table.concat(parts,' ')))
        end
        local coverage={}; for k in pairs(s.coverage) do coverage[#coverage+1]=k end; table.sort(coverage)
        ctx.log('coverage='..table.concat(coverage,','))
        for _,r in ipairs(s.rates) do ctx.log(string.format('reward %s coins=%d seconds=%.2f coins_per_minute=%.2f',r.name,r.coins,r.seconds,r.coins*60/r.seconds)) end
        ctx.log(string.format('playbot language=%s seed=%d game_seconds=%.2f ticks=%d draws=%d coverage=%d max_audio=%d active_seconds=%.2f',
            os.getenv('CHII_LANG') or 'zh',seed,s.ticks/60,s.ticks,s.draws,#coverage,s.max_audio,s.active_ticks/60))
        -- 原小游戏仍守90币/分钟和4倍差；成长讨伐单列（等级门槛不同），上限120币/分钟。
        local low,high=math.huge,0
        for _,r in ipairs(s.rates) do
            if r.coins>0 then
                local rate=r.coins*60/r.seconds
                if r.name:match('^hunt%.') then
                    check(rate<=120,'RPG reward ceiling '..r.name..': '..rate)
                else low=math.min(low,rate);high=math.max(high,rate) end
            end
        end
        check(high<=90 and high/low<4,'reward balance '..low..'..'..high)
        ctx.log(string.format('reward balance min=%.2f max=%.2f ratio=%.2f PASS',low,high,high/low))
        ctx.log('PASS numeric bounds / input responses / bounded exits / animations / save roundtrip and recovery')
        local f=assert(io.open(ctx.shots..'/coverage.txt','w')); f:write(table.concat(coverage,'\n')); f:close()
    end
    local function run()
        if phase=='resume' then
            s.stage='cold restart after SIGKILL'
            local expected=assert(love.filesystem.read('playbot.expected'))
            local actual=Save.encode(ctx.family())
            if actual~=expected then
                for name,data in pairs({expected=expected,actual=actual}) do
                    local file=assert(io.open(ctx.shots..'/restart_'..name..'.lua','w'))
                    file:write('return '..data..'\n'); file:close()
                end
            end
            check(actual==expected,'cold restart state mismatch')
            press('a'); check(scene().id=='home','cold restart continue')
            ctx.log('PASS SIGKILL restart: wallet, pets, stats, books, outfits, language, settings restored')
            ctx.save()
            press('start'); press('down'); press('down'); press('down')
            check(ctx.ui.menu=='pause' and ctx.ui.sel==4,'save and quit selection')
            ctx.log('PASS pause menu save-and-quit reached; runner requires normal exit code')
            ctx.report(); press('a'); return
        end
        state_edges(); directed(); days(); normal_play()
        require('tests.playbot_stress').run({ctx=ctx,s=s,scene=scene,check=check,wait=wait,ready=ready,
            press=press,until_=until_,choose=choose,menu=menu,out=out,place=place,option=option,takehome=takehome,food_menu=food_menu,
            weed=weed,mini=mini,contest=contest,mark=mark,save_roundtrip=save_roundtrip,rng=rng,keys=keys})
        fuzz(); save_roundtrip(); finish_report()
        ctx.save(); ctx.save()
        assert(love.filesystem.write('playbot.expected',Save.encode(ctx.family())))
        -- 模拟下一次写入中途被断电；外部运行器 SIGKILL，无 love.quit 保存机会。
        if phase=='run' then
            love.filesystem.write('save.lua.tmp','return { coins =')
            s.checkpoint_expected=Save.encode(ctx.family())
            s.checkpoint=true
            while true do coroutine.yield() end
        else ctx.finish(0) end
    end
    s.thread=coroutine.create(run)
    function s:before()
        if self.checkpoint then
            -- 至少跨 60 次 update 核对快照，防止等待强杀时继续衰减或自动存档的竞态。
            check(Save.encode(ctx.family())==self.checkpoint_expected,'checkpoint state changed while waiting for SIGKILL')
            check(love.filesystem.read('save.lua')=='return '..self.checkpoint_expected..'\n','checkpoint save overwritten while waiting for SIGKILL')
            self.checkpoint_wait=(self.checkpoint_wait or 0)+1
            if self.checkpoint_wait==60 then
                ctx.log('PASS checkpoint state and save frozen for 60 update calls')
                ctx.report()
                local file=assert(io.open(ctx.shots..'/checkpoint.ready','w')); file:write('ready'); file:close()
            end
            return
        end
        self.ticks=self.ticks+1; ctx.clock(self.ticks/60)
        if self.ticks%600==1 then
            local f=assert(io.open(ctx.shots..'/heartbeat.txt','w'))
            f:write(string.format('tick=%d stage=%s scene=%s\n',self.ticks,self.stage,label(scene()))); f:close()
        end
        if coroutine.status(self.thread)=='dead' then return end
        local ok,err=coroutine.resume(self.thread)
        if not ok then
            ctx.log('seed='..seed..' stage='..self.stage..' recent inputs:\n'..table.concat(self.trace,'\n'))
            error(debug.traceback(self.thread,err))
        end
    end
    function s:after()
        if self.checkpoint then return end
        local f=ctx.family()
        if f then check(Save.valid(f),'invalid numeric/state invariant') end
        if ctx.G.roam and ctx.G.roam.area and ctx.G.roam.area_key then require('tests.roam').bounds(ctx.G.roam) end
        local a=scene(); mark(label(a));
        if not ctx.ui.menu and not ctx.ui:busy() and not a.paused and a.id~='title' and a.id~='language' and L.current==(os.getenv('CHII_LANG') or 'zh') then self.active_ticks=self.active_ticks+1 end
        if a.sub then mark('submenu.'..a.sub) end
        if ctx.ui.menu then mark('overlay.'..ctx.ui.menu) end
        local ai=Sfx.inspect(); self.max_audio=math.max(self.max_audio,ai.active)
        check(ai.active<=Sfx.MAX_VOICES,'audio voice overflow')
        check(ai.peak_bound<=1,'SFX peak sum clips')
        if self.ticks%60==0 then check(#require('bgm').inspect().sources<=2,'music source accumulation') end
        for event,count in pairs(ai.events) do check(count<=1,'overlapping SFX '..event) end
        if getmetatable(a)==Buns then
            check(#a.particles<=180,'contest particle accumulation')
            for _,r in ipairs(a.racers) do
                check(r.score>=0 and r.score<1e12 and r.servings>=0,'contest numeric bounds')
                if r.frame_count then check(r.frame>=1 and math.floor(r.frame)<=r.frame_count,'contest frame bounds') end
                local previous=self.animations[r]
                if previous and not ctx.ui.menu and not ctx.ui:busy() and not a.paused and r.age<24 and previous.index==r.frame then
                    previous.still=previous.still+1; check(previous.still<60,'contest animation stuck')
                else self.animations[r]={index=r.frame,still=0} end
            end
        elseif getmetatable(a)==T then check(a.hp>=0 and a.hp<=a.maxhp,'monster HP bounds') end
        local animations={}
        for _,animation in ipairs(ctx.G.anims) do animations[#animations+1]=animation end
        if a.anim then animations[#animations+1]=a.anim end
        if a.id=='title' then animations=a.idle end
        for _,animation in ipairs(animations) do
            local clip=animation.c.anim[animation.action]
            check(animation.index>=1 and animation.index<=#clip.frames,'animation frame bounds')
            local previous=self.animations[animation]
            local active=not ctx.ui.menu and not ctx.ui:busy() and not animation.controlled
            if previous and active and previous.action==animation.action and previous.index==animation.index then
                previous.still=previous.still+1
                check(#clip.frames<=1 or previous.still<180,'animation stuck '..animation.action)
            else self.animations[animation]={action=animation.action,index=animation.index,still=0} end
        end
    end
    function s:diagnostics()
        return 'seed='..seed..' tick='..self.ticks..' stage='..self.stage..' recent inputs:\n'..table.concat(self.trace,'\n')
    end
    function s:after_draw()
        self.draws=self.draws+1
        if self.pending_shot then ctx.shot(self.pending_shot); self.pending_shot=nil end
    end
    ctx.log('playbot seed='..seed..' requested_seconds='..target..' phase='..phase)
    return s
end
return M

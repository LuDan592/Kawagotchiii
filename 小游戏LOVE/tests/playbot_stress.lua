-- cx_bug：经真实输入回调的长时间压力测试。固定种子、最近 80 次输入和心跳可复现失败。
-- 只快进时钟；不注入金币/购买记录，不直接改场景或结算小游戏。
local M={}
function M.next_morning(now)
    local nextday=os.date('*t',now); nextday.day=nextday.day+1
    nextday.hour,nextday.min,nextday.sec=6,0,0
    nextday.isdst=nil -- 重新推断目标日期，跨夏令时结束不能误跳到05:00。
    return os.time(nextday)
end
function M.run(h)
    local ctx,s=h.ctx,h.s
    local scene,press,wait,check=h.scene,h.press,h.wait,h.check
    local C,Foods,Family,L=require('cooking'),require('foods'),require('family'),require('lang')
    local function shot(name)
        h.ready(); s.pending_shot='stress_'..name
        while s.pending_shot do wait(1) end
    end
    local function wake()
        h.out()
        if Family.all_asleep(ctx.family()) then h.menu('sleep') end
    end
    local function rest()
        h.out()
        if not Family.all_asleep(ctx.family()) then h.menu('sleep') end
        ctx.G.test_now=ctx.G.test_now+M.next_morning(ctx.now())-ctx.now(); wait(60)
        check(not Family.all_asleep(ctx.family()),'06:00 automatic wake after rest')
        h.out()
    end
    local function funds(price)
        local deadline=s.ticks+240*60
        while ctx.family().pets[ctx.family().current].coins<price do
            check(s.ticks<deadline,'cannot earn shop budget')
            rest(); h.place('work'); h.option(1)
            local game=scene()
            h.until_(function() return scene()~=game end,h.weed,45)
        end
    end
    local function ingredient(id)
        local at; for i,v in ipairs(C.INGREDIENTS) do if id==v then at=i end end
        check(at,'ingredient exists '..id)
        h.until_(function() return scene().cur==at end,function()
            local cur=scene().cur
            if cur>#C.INGREDIENTS then press('up')
            elseif math.floor((cur-1)/C.COLS)<math.floor((at-1)/C.COLS) then press('down')
            elseif math.floor((cur-1)/C.COLS)>math.floor((at-1)/C.COLS) then press('up')
            else press('right') end
        end)
        press('a')
    end
    local function kitchen(picks)
        wake(); h.place('kitchen'); h.option(1)
        for _,id in ipairs(picks) do ingredient(id) end
        h.until_(function() return scene().cur>#C.INGREDIENTS end,function() press('down') end)
        press('a')
    end
    s.stage='stress: limited outfits / all foods / dark cooking'
    wake()
    for char=1,3 do
        h.out(); h.until_(function() return ctx.family().current==char end,function() press('r1') end)
        for _,o in ipairs(require('outfits_ltd')) do
            local present=false; for _,i in ipairs(o.chars) do if i==char then present=true end end
            if present then
                check(ctx.G.chars[char].outfit[o.id],'listed limited outfit has art '..char..'.'..o.id)
                rest(); funds(o.price); h.place('shop')
                local row; for i,opt in ipairs(scene().place.opts) do if opt.outfit==o.id then row=i end end
                check(row,'limited outfit on shelf '..o.id)
                local f=ctx.family(); local p=f.pets[char]; local old=p.coins; local owned=p.owned[o.id]
                h.option(row)
                check(p.owned[o.id] and p.wear==o.id,'limited outfit worn '..o.id)
                check(p.coins==old-(owned and 0 or o.price),'limited outfit price')
                h.option(row); check(p.coins==old-(owned and 0 or o.price),'wear charged twice')
                shot('limited_'..char..'_'..o.id); h.out(); wait(120)
                local meals=p.stats.meals
                h.food_menu(); press('a'); check(p.stats.meals==meals+1,'limited outfit meal '..o.id)
                wait(60); shot('meal_'..char..'_'..o.id)
                -- 南瓜装的捧手帧已在美术复审撤下。吃时用乌萨奇原版，衣柜选择一直保留。
                local pumpkin = char == 3 and o.id == 'pumpkin' and require('anim').DRESSED_MEAL == 'undressed'
                if pumpkin then
                    local anim = ctx.G.anims[char]
                    local path = anim.last_image and anim.last_image.path
                    check(ctx.G.festival:wear_id(p) == o.id and ctx.G.meal_t[char], 'pumpkin selected during meal')
                    check(anim.action == 'hold' and path and path:match('^assets/anim/usagi_hold_%d+%.png$'),
                        'pumpkin meal uses original Usagi hold frames')
                end
                wait(900)
                if pumpkin then
                    shot('after_meal_'..char..'_'..o.id)
                    local image = ctx.G.anims[char].last_image
                    local path = image and image.path
                    check(not ctx.G.meal_t[char] and ctx.G.festival:wear_id(p) == o.id and
                        (image == ctx.G.chars[char].outfit[o.id] or (path and path:match('^assets/anim/outfit/usagi_pumpkin_'))),
                        'pumpkin costume is shown again after the meal')
                    ctx.log('pumpkin meal: original Usagi hold frames during meal; outfit restored after meal=OK')
                end
                h.save_roundtrip(); h.mark('limited.'..char..'.'..o.id)
            end
        end
    end
    funds(60)
    for i,food in ipairs(Foods.available()) do
        rest(); h.takehome(food.id); h.menu('food')
        local target
        for k,item in ipairs(require('pantry').owned(ctx.family())) do if item.id==food.id then target=k end end
        h.until_(function() return scene().fsel==target end,function()
            local cur=scene().fsel
            if (cur-1)%2~=(target-1)%2 then press('right') else press(cur<target and 'down' or 'up') end
        end)
        local p=ctx.family().pets[ctx.family().current]; local meals=p.stats.meals
        press('a'); check(p.stats.meals==meals+1,'ate '..food.id)
        wait(60); shot('food_'..food.id); wait(900); h.mark('food.'..food.id)
    end
    kitchen({'cheese','honey'})
    check(scene().dish.id=='dark','dark recipe via shelf')
    -- 11-19 黑暗料理也先到准备页，按 A 真正开做才扣材料
    h.until_(function() return scene().phase=='plate' end,function() if scene().sub=='ready' and scene().phase=='step' then press('a') else wait(1) end end,10)
    -- 成品展示前 20 帧不接收确认；等待逻辑状态，不能把截图耗时当成展示时间。
    h.until_(function() return scene().t>30 end,nil,3)
    shot('dark_plate'); press('a'); wait(60)
    check(scene().phase=='wall' and scene().applied,'dark meal applied')
    shot('dark_wall'); press('a'); check(scene().id=='outing','dark meal exits')
    h.mark('cook.dark'); h.save_roundtrip()

    -- 覆盖每个节日的每一天（不是只抽开始/结束），并在实际三个家里各完成吃/洗/睡。
    local Festival=require('festival'); local original_date=Festival.date
    local houses={}
    for _,event in ipairs(Festival.events) do
        for day=event.first,event.last do
            local date=string.format('2026-%02d-%02d',event.month,day)
            Festival.date=function() return date end
            h.out(); wait(60)
            check(ctx.G.festival.event.id==event.id,'holiday day '..date)
            local id=ctx.G.house.id
            if not houses[id] then
                houses[id]=true; rest()
                local p=ctx.family().pets[ctx.family().current]; local meals=p.stats.meals
                h.food_menu(); press('a'); check(p.stats.meals==meals+1,'home meal '..id); wait(900)
                h.menu('bath'); wait(60); s.pending_shot='stress_bath_'..id
                while s.pending_shot do wait(1) end
                h.ready()
                h.menu('sleep'); shot('sleep_'..id); press('a'); shot('home_'..id)
                h.mark('care.home.'..id)
            end
            if day==event.first then shot('holiday_'..event.id) end
            h.mark('holiday.'..date)
        end
    end
    Festival.date=original_date; wait(60)
    for _,home in ipairs(require('homes').list) do check(houses[home.id],'three homes care '..home.id) end

    -- 每轮先正常走到指定场景，再用独立 PRNG 发随机输入。A+B、相反方向、按住 A、暂停、失焦都走事件回调。
    -- 每 30 秒必须经正常退出路径回家（40 秒上限），卡住不会被强制切场景掩盖。
    local rng=love.math.newRandomGenerator((tonumber(os.getenv('CHII_PLAYBOT_SEED')) or 20261024)+7001)
    local seconds=math.max(600,tonumber(os.getenv('CHII_STRESS_SECONDS')) or 900)
    local keys={'a','b','up','down','left','right','r1','l1','start'}
    local setups={
        function() h.menu('status') end,
        function() h.menu('outing') end,
        function() h.place('shop') end,
        function() h.place('kitchen'); h.option(1) end,
        function() kitchen({'bun','patty'}) end,
        function() h.place('work'); h.option(4) end,
        function() h.place('work'); h.option(2); h.option(1) end,
        function() h.place('ramen'); h.option(2); press('a') end,
        function() press('b') end,
        function() h.menu('food') end,
        function() h.place('work'); h.option(3) end,
        function() h.place('ramen'); h.option(3) end,
        function() h.place('rest'); h.option(2) end,
        function() h.place('meadow'); h.option(1) end,
        function() kitchen({'cheese','honey'}) end,
    }
    local inputlog=assert(io.open(ctx.shots..'/random_inputs.csv','w'))
    inputlog:write('tick,round,scene,keys,held_frames,focus_loss\n')
    local batches,chords,holds,focus,ab=0,0,0,0,0
    for round=1,math.ceil(seconds/30) do
        rest(); h.out(); setups[(round-1)%#setups+1]()
        s.stage='stress random round '..round
        local stop=s.ticks+30*60
        while s.ticks<stop do
            local ki=rng:random(#keys); local combo={keys[ki]}
            if rng:random()<.25 then combo[#combo+1]=keys[(ki+rng:random(#keys-1)-1)%#keys+1] end
            -- 程序退出已在冷重启测试独立验证，随机阶段不确认「保存并退出」。
            if ctx.ui.menu then combo={'b'} end
            if #combo>1 then
                chords=chords+1
                if (combo[1]=='a' and combo[2]=='b') or (combo[1]=='b' and combo[2]=='a') then ab=ab+1 end
            end
            local frames=rng:random()<.18 and rng:random(15,90) or rng:random(1,5)
            if frames>=15 then holds=holds+1 end
            local unfocus=rng:random()<.03
            local current=scene(); local name=(current.id or current.kind or 'game')..'/'..(current.phase or current.sub or '')
            local line=string.format('%d,%d,%s,%s,%d,%s',s.ticks,round,name,table.concat(combo,'+'),frames,tostring(unfocus))
            inputlog:write(line..'\n'); inputlog:flush()
            s.trace[#s.trace+1]=line; if #s.trace>80 then table.remove(s.trace,1) end
            for _,key in ipairs(combo) do love.keypressed(h.keys[key],h.keys[key],false) end
            wait(frames)
            if unfocus then love.focus(false); wait(2); love.focus(true); focus=focus+1 end
            for _,key in ipairs(combo) do love.keyreleased(h.keys[key]) end
            wait(rng:random(1,10)); batches=batches+1
        end
        h.out(); check(scene().id=='home' and not scene().sub,'random recovery round '..round)
        -- 随机状态页可能切语言；继续经真实菜单恢复本轮语言。
        if L.current~=(os.getenv('CHII_LANG') or 'zh') then
            h.menu('status')
            h.until_(function() return L.current==(os.getenv('CHII_LANG') or 'zh') end,function() press('right') end)
            h.out()
        end
        h.save_roundtrip(); h.mark('stress.recovered.'..round)
    end
    inputlog:close()
    check(chords>50 and holds>50 and focus>10 and ab>5,'random input diversity')
    ctx.log(string.format('PASS random stress seconds=%d rounds=%d batches=%d chords=%d holds=%d focus=%d ab=%d',seconds,math.ceil(seconds/30),batches,chords,holds,focus,ab))
    h.mark('stress.done')
end
return M

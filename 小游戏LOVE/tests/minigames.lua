local C=require('tests.daily_common')
local Mini,Family,Study,Life=require('minigames'),require('family'),require('study'),require('life')
local M={prepare=C.prepare}
local function solve(s)
    if s.sample or s.rest or s.paused then s:update({a=true}); return end
    if s.kind=='grass' then
        if s.sel~=s.cards[s.step] then s:update({right=true}) else s:update({a=true}) end
    elseif s.kind=='lemon' then
        if s.offset<0 then s:update({right=true}) elseif s.offset>0 then s:update({left=true}) else s:update({a=true}) end
    elseif s.kind=='rou' then
        if s.sel~=s:expected() then s:update({right=true}) else s:update({a=true}) end
    else
        if s.plated[s.sel] then s:update({right=true})
        elseif s.flipped[s.sel]==0 or s.flipped[s.sel]>=3 then s:update({a=true}) else s:update({}) end
    end
end
local function audit(ctx)
    local f=Family.new(0); local p=f.pets[1]
    assert(Mini.jobs(f)==0)
    for _=1,3 do Study.weed(p) end
    assert(Mini.jobs(f)==3 and p.stats.weed_jobs==3)
    for char=1,3 do for _,kind in ipairs({'grass','lemon','rou','grill'}) do
        local member=f.pets[char]; member.happy,member.hunger=20,20
        local rewards,calls,coins=nil,0,member.coins
        local s=Mini.new(ctx.G,f,member,kind,function(r) rewards=r; calls=calls+1 end)
        s:update({down=true}); assert(s.paused)
        local step,offset,bowls=s.step,s.offset,s.bowls
        for _=1,120 do s:update({right=true}) end
        assert(s.paused and s.step==step and s.offset==offset and s.bowls==bowls)
        s:update({a=true})
        if kind=='grass' then
            s:update({a=true}); s:update({right=true}); s:update({a=true})
            assert(s.help and s.step==1 and member.coins==coins)
        elseif kind=='lemon' then
            s:update({a=true}); assert(s.help and s.step==1)
            for _=1,6 do s:update({right=true}) end
            s:update({a=true}); assert(s.step==2,'Tolerant placement')
            s:update({b=true}); assert(s.step==1 and not s.labels[1],'Undo label')
        elseif kind=='rou' then
            s:update({right=true}); s:update({a=true}); assert(s.help and s.stage==1)
            s:update({right=true}); s:update({a=true}); assert(s.stage==2)
            s:update({b=true}); assert(s.stage==1 and s.bowls==0,'Undo topping')
        end
        for _=1,2000 do if s.complete then break end; solve(s) end
        assert(s.complete and calls==0 and s.result and member.coins==coins+s.result.coins,'Completion settles before leaving')
        if kind=='grass' then
            if char==3 then s:update({a=true,b=true}); assert(calls==1 and not s.recall,'A+B exits completed grass instead of opening recall')
            else s:update({a=true}); assert(s.recall and calls==0) end
        end
        s:update({b=true}); s:update({a=true}); s:settle(); s:close()
        assert(calls==1 and rewards and member.coins==coins+rewards.coins,'One payout')
        assert(rewards.happy==(kind=='lemon' and 2 or kind=='rou' and 5 or 3))
        assert(rewards.food==(kind=='rou' and 10 or kind=='grill' and 8 or 0))
        if kind=='grass' then assert(rewards.coins==(char==1 and 3 or 2)) end
        if kind=='lemon' then assert(rewards.coins==3 and Study.state(member).notes.lemon_break) end
        local value=member.coins
        local abort=Mini.new(ctx.G,f,member,kind,function(r) assert(not r) end)
        abort:update({down=true}); abort:update({b=true}); abort:update({a=true})
        assert(member.coins==value,'Cancel costs nothing')
    end end
    local s=Mini.new(ctx.G,f,p,'grill',function() end)
    s:update({a=true}); for _=1,10000 do s:update({}) end
    assert(s.flipped[1]==3 and not s.complete,'Never burns')
    local both=Mini.new(ctx.G,f,p,'grill',function() end)
    both:update({a=true,b=true})
    assert(both.help and both.flipped[1]==3 and not both.plated[1],'A+B grill help cannot also plate')
    both=Mini.new(ctx.G,f,p,'grass',function() end); both.sample=false; both.sel=both.cards[1]
    both:update({a=true,b=true})
    assert(both.help and both.step==1,'A+B grass help cannot also answer')
    local re=Family.migrate(f,0)
    assert(Mini.jobs(re)==3 and re.life.cards.rou and re.pets[3].stats.mini_grill==1)
    ctx.log('4 games x 3 characters/pause/wrong answers/undo/tolerance/3 bowls/6 cards/6 labels/no burn/cancel/single payout/first bonus/reload=OK')
end
function M.new(ctx)
    audit(ctx)
    local f=ctx.family; for _=1,3 do Study.weed(f.pets[1]) end
    local steps={}
    for _,kind in ipairs({'grass','lemon','rou','grill'}) do
        local k=kind
        steps[#steps+1]={act=function()
            ctx.place(k=='rou' and 'ramen' or k=='grill' and 'rest' or 'work')
            local index=k=='grass' and 3 or k=='lemon' and 4 or 2
            if k=='rou' then   -- 拉面店：第 2 项比赛、第 3 项联机比赛（有 enet 时），点单练习在后面，按文字键找
                for i,o in ipairs(ctx.scene().place.opts) do if o[1]=='option.order' then index=i end end
            end
            ctx.option(index); ctx.press('a')
        end,shot='g_'..k..'_start',verify=function() assert(ctx.scene().kind==k) end}
        steps[#steps+1]={act=function() ctx.press('down') end,shot='g_'..k..'_pause',verify=function() assert(ctx.scene().paused) end}
        steps[#steps+1]={act=function() ctx.press('a') end}
        for index=1,(k=='grill' and 120 or 70) do
            local at=index
            steps[#steps+1]={act=function()
                local s=ctx.scene()
                if s.complete then return end
                if s.sample or s.rest then ctx.press('a')
                elseif k=='grass' then ctx.press(s.sel==s.cards[s.step] and 'a' or 'right')
                elseif k=='lemon' then ctx.press(s.offset<0 and 'right' or s.offset>0 and 'left' or 'a')
                elseif k=='rou' then ctx.press(s.sel==s:expected() and 'a' or 'right')
                elseif s.plated[s.sel] then ctx.press('right')
                elseif s.flipped[s.sel]==0 or s.flipped[s.sel]>=3 then ctx.press('a') end
            end,shot=(at==5 or at==25) and ('g_'..k..'_play_'..at) or nil}
        end
        steps[#steps+1]={shot='g_'..k..'_complete',verify=function() assert(ctx.scene().complete) end}
        if k=='grass' then steps[#steps+1]={act=function() ctx.press('a') end,shot='g_grass_memory'} end
        steps[#steps+1]={act=function() ctx.press('b') end,shot='g_'..k..'_reward',verify=function() assert(f.pets[1].stats['mini_'..k]==1) end}
    end
    steps[#steps+1]={act=function()
        local loaded=ctx.reload()
        assert(loaded.life.cards.grass and loaded.life.cards.lemon and loaded.life.cards.rou and loaded.life.cards.grill)
        assert(loaded.pets[1].stats.mini_grass==1)
        ctx.log('Real work/rou/rest menus + main input loop + all four games + optional memory + post-draw captures + save reload=OK')
    end}
    return C.sequence(ctx,steps)
end
return M

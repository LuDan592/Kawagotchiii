-- g4 野外厨房：布局/三语文字检查的全部画面状态（每个 cook.* 文案至少出现一次）。
local Cooking=require('cooking')
local M={}
function M.build(add,ctx)
    local function start(s)
        local R=require('rpg');local loot=R.loot_state(s.f)
        for _,id in ipairs(s.picks) do
            if R.MATERIALS[id] then loot.stock[id]=math.max(1,loot.stock[id]) end
            if R.ALIASES[id] then loot.unlocked[id]=true end
        end
        s:start_cooking()
        assert(s.phase~='shelf','Cooking layout fixture must satisfy RPG ingredient gates')
    end
    local function cook(mode,fn) return function(c) c.cook(mode,fn) end end
    for char=1,3 do
        add('place_kitchen_cook_'..char,function(c) c.show('place',{place='kitchen'}) end,{char=char})
        -- 架子：每一格停一次（食材名三语都显示到）
        for i=1,#Cooking.INGREDIENTS+1 do
            if char==1 or i==1 or i>#Cooking.INGREDIENTS then
                add('cook_shelf_'..char..'_'..i,cook('shelf',function(s)
                    s.cur=i; if i>3 then s.picks={'egg','flour','milk'} end
                end),{char=char})
            end
        end
    end
    add('cook_shelf_full',cook('shelf',function(s)
        for k=1,8 do s.picks[k]=Cooking.INGREDIENTS[k] end; s.cur=10; s:update({a=true})
    end))
    add('cook_shelf_need_two',cook('shelf',function(s) s.cur=#Cooking.INGREDIENTS+1; s:update({a=true}) end))
    add('first_tip_cook',function(c) c.cook('shelf'); c.ui().tip='tip.cook'; c.ui().tip_t=5 end)
    -- 图鉴：没做过 / 做过（含星级）每一条
    for _,known in ipairs({false,true}) do
        for sel=1,#Cooking.DISHES+1 do
            add('cook_book_'..sel..(known and '_known' or '_new'),function(c)
                if known then
                    for _,d in ipairs(Cooking.DISHES) do Cooking.record(c.family(),d.id,(d.order%3)+1) end
                    Cooking.record(c.family(),'dark')
                end
                c.cook('book',function(s) s.book_sel=sel end)
            end)
        end
    end
    -- 每道菜每一步：准备 / 进行中 / 很棒 / 成功 / 失败；暂停确认
    for _,d in ipairs(Cooking.DISHES) do
        for si=1,#d.steps do
            for _,state in ipairs({'ready','play','great','ok','fail'}) do
                add('cook_'..d.id..'_'..si..'_'..state,cook('shelf',function(s)
                    s.picks={}; for _,id in ipairs(d.core) do s.picks[#s.picks+1]=id end
                    start(s)
                    for k=1,si-1 do s.scores[k]=2 end
                    s.si=si; s:begin_step()
                    if state~='ready' then s.sub='play'
                        for _=1,40 do s.game:update(s.game:solve()) ; if s.game.kind=='hold' then break end end
                        s.game.t=math.min(s.game.t,20)
                    end
                    if state=='great' or state=='ok' or state=='fail' then s.sub,s.outcome,s.wait='result',state,0 end
                end))
            end
        end
    end
    add('cook_confirm',cook('shelf',function(s) s.picks={'bun','patty'}; start(s); s.confirm=true end))
    add('audit_cook_dark_ready',cook('shelf',function(s) s.picks={'strawberry','patty','soy'}; start(s) end))
    add('cook_smoke',cook('shelf',function(s) s.picks={'strawberry','patty','soy'}; start(s); s:update({a=true}); s.t=60 end))
    for _,id in ipairs({'hotcake','burger','dark'}) do
        for _,phase in ipairs({'plate','wall'}) do
            for char=1,3 do
                add('cook_'..id..'_'..phase..'_'..char,cook('shelf',function(s)
                    local d=Cooking.BY_ID[id]
                    s.picks=id=='dark' and {'strawberry','patty','soy'} or {}
                    for _,k in ipairs(d.core) do s.picks[#s.picks+1]=k end
                    start(s)
                    for k=1,#d.steps do s.scores[k]=k==1 and 0 or 2 end
                    s:finish_dish()
                    if phase=='wall' then s:apply(); s.phase,s.t='wall',40 end
                end),{char=char})
            end
        end
    end
    -- 朋友一起吃（2026-10-26）：2/3/4 位，成功和黑暗料理各一张
    local sets={{'furuhonya','chiikabu'},{'momonga','rakko','shisa'},{'kurimanju','furuhonya','momonga','shisa'},{'chiikabu','rakko','kurimanju','momonga'}}
    for n,set in ipairs(sets) do for _,id in ipairs({'pizza','dark'}) do
        add('cook_feast_'..n..'_'..id,cook('shelf',function(s)
            local d=Cooking.BY_ID[id]
            s.picks=id=='dark' and {'strawberry','patty','soy'} or {}
            for _,k in ipairs(d.core) do s.picks[#s.picks+1]=k end
            start(s)
            for k=1,#d.steps do s.scores[k]=2 end
            s:finish_dish(); s:apply(); s.guests=set; s.phase,s.t='wall',40
        end),{char=(n-1)%3+1})
    end end
    add('notice_kitchen_reward',function(c) c.show('place',{place='kitchen'}); c.toast('cook.reward',{key='cook.dish.piestew'},15) end)
    add('notice_kitchen_dark',function(c) c.show('place',{place='kitchen'}); c.toast('cook.reward_dark',-4) end)
end
return M

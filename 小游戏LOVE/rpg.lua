-- 回合制成长数值：均为游戏改编；纯逻辑供存档、战斗、厨房和 playbot 共用。
local R={MAX_LEVEL=40}
-- 到下一级所需经验，39 项；适级 3 胜 + 少量劳动 / 每只每天，约 3–4 周。
R.XP={12,18,24,30,36,42,48,54,60,66,72,78,84,90,96,102,108,114,120,126,
    132,138,144,150,156,162,168,174,180,186,192,198,204,210,216,222,228,234,240}
R.KINDS={'stamina','attack','defense','speed','intellect'}
R.BOOKS={}
for _,kind in ipairs(R.KINDS) do for tier=1,3 do
    R.BOOKS[#R.BOOKS+1]={id=kind..tier,kind=kind,tier=tier,price=({8,18,32})[tier],gain=({2,4,6})[tier]}
end end
-- 吉伊胆小跑得快；小八聪明；乌萨奇皮实。每项包含初值、每级成长。
R.PROFILES={
    {stamina={32,2.5},attack={10,1.5},defense={7,1.1},speed={17,1.6},intellect={9,1.1}},
    {stamina={34,2.6},attack={11,1.5},defense={9,1.2},speed={12,1.3},intellect={17,1.7}},
    {stamina={40,3},attack={12,1.7},defense={16,1.6},speed={10,1.1},intellect={7,1}},
}
R.RECOMMENDED={bug=1,antlion=5,bird=12,pink_bug=9,amiabura=17,cream=24,mimic_rabbit=32}
R.MATERIALS={forest_shroom={monster='pink_bug',chance=30,alias='mushroom'},
    wild_herb={monster='bird',chance=25,alias='scallion'},
    net_seed={monster='amiabura',chance=30,alias='soy'},
    sweet_crystal={monster='cream',chance=25,alias='sugar'}}
R.MATERIAL_ORDER={'forest_shroom','wild_herb','net_seed','sweet_crystal'}
R.RARES={'truffle','aroma_herb'}
R.ALIASES={truffle='mushroom',aroma_herb='scallion'}
local function int(v,max)
    return type(v)=='number' and v==v and v>=0 and v<math.huge and math.min(max or 1000000,math.floor(v)) or 0
end
function R.state(p)
    p.stats=p.stats or {}
    local s=type(p.stats.rpg)=='table' and p.stats.rpg or {}; p.stats.rpg=s
    s.level=math.max(1,int(s.level,40)); s.xp=int(s.xp)
    s.books=type(s.books)=='table' and s.books or {}
    s.items=type(s.items)=='table' and s.items or {}
    s.items.patch=int(s.items.patch,99)
    -- 早期未发布的 dodge 书迁为跑步书，不丢已购加成。
    if s.books.speed==nil then s.books.speed=s.books.dodge end; s.books.dodge=nil
    for _,k in ipairs(R.KINDS) do s.books[k]=int(s.books[k],3) end
    while s.level<40 and s.xp>=R.XP[s.level] do s.xp=s.xp-R.XP[s.level]; s.level=s.level+1 end
    if s.level==40 then s.xp=0 end
    return s
end
function R.add_xp(p,n)
    local s=R.state(p); local before=s.level
    s.xp=s.xp+int(n); R.state(p)
    return s.level-before
end
function R.bonuses(p)
    local s=R.state(p); local b={}
    for _,k in ipairs(R.KINDS) do local n=s.books[k]; b[k]=n*(n+1) end -- 2 + 4 + 6，上限 12
    return b
end
function R.attributes(p)
    local s,b=R.state(p),R.bonuses(p); local a={}
    local profile=R.PROFILES[p.char or 1] or R.PROFILES[1]
    for _,k in ipairs(R.KINDS) do a[k]=math.floor(profile[k][1]+(s.level-1)*profile[k][2]+b[k]) end
    return a
end
-- 所有书/补给从传入角色钱包扣款，缺省为当前照顾角色。
function R.wallet(f,p) return p or require('economy').purse(f) end
R.SUPPLIES={
    {id='nap',price=8}, -- 《午睡指南》：读后照着休息，精力 +35。
    {id='patch',price=4}, -- 《应急手册》一页：战斗中消耗，恢复体力。
}
function R.supply(f,p,id)
    local d; for _,v in ipairs(R.SUPPLIES) do if v.id==id then d=v end end
    if not d then return false,'rpg.book.order' end
    local s,w=R.state(p),R.wallet(f,p)
    if id=='patch' and s.items.patch>=99 or id=='nap' and p.energy>=100 and not p.needs_rest then return false,'rpg.book.cap' end
    if w.coins<d.price then return false,'pet.no_coins' end
    w.coins=w.coins-d.price
    if id=='nap' then p.energy=math.min(100,p.energy+35); p.needs_rest=nil
    else s.items.patch=s.items.patch+1 end
    return true,id=='nap' and 'rpg.restored' or 'rpg.supplied'
end
function R.buy(f,p,book)
    local canonical
    for _,b in ipairs(R.BOOKS) do if book and b.id==book.id then canonical=b; break end end
    if not canonical then return false,'rpg.book.order' end
    book=canonical
    local s=R.state(p); local n=s.books[book.kind]
    if n>=book.tier then return false,'rpg.book.cap' end
    if book.tier~=n+1 then return false,'rpg.book.order' end
    local w=R.wallet(f,p)
    if w.coins<book.price then return false,'pet.no_coins' end
    w.coins=w.coins-book.price; s.books[book.kind]=book.tier
    return true,'rpg.book.read'
end
function R.enemy(id,difficulty,stage)
    local lv=R.RECOMMENDED[id] or 1; local d=difficulty or 1
    return {level=lv,stamina=math.floor((22+lv*3)*4*(1+(d-1)*.15)*(stage==2 and 1.15 or 1)),
        attack=math.floor((9+lv*1.8)*(1+(d-1)*.15)),defense=7+lv*1.35,
        speed=({bug=8,antlion=12,bird=24,pink_bug=15,amiabura=17,cream=16,mimic_rabbit=34})[id]+lv*.9}
end
function R.damage(attack,defense,level,enemy_level,power)
    local gap=math.max(0,(enemy_level or 1)-(level or 1))
    return math.max(1,math.floor((attack*.95-defense*.48)*(power or 1)*math.max(.15,1-gap*.055)))
end
function R.combat(p,id,difficulty)
    local a=R.attributes(p); local s=R.state(p); local e=R.enemy(id,difficulty)
    return {damage=R.damage(a.attack,e.defense,s.level,e.level),
        hurt=R.damage(e.attack,a.defense,e.level,s.level),stamina=a.stamina,
        dodge=math.min(6,math.floor((s.level-1)/10)+math.floor(R.bonuses(p).speed/4))}
end
function R.escape(p,enemy)
    local a=R.attributes(p)
    return math.max(25,math.min(95,55+(a.intellect-10)*1.2+(a.speed-enemy.speed)*.4))
end
function R.loot_state(f)
    f.cook=type(f.cook)=='table' and f.cook or {}
    local s=type(f.cook.hunt)=='table' and f.cook.hunt or {}; f.cook.hunt=s
    for _,k in ipairs({'stock','unlocked','found'}) do s[k]=type(s[k])=='table' and s[k] or {} end
    for _,id in ipairs(R.MATERIAL_ORDER) do s.stock[id]=int(s.stock[id],999); s.found[id]=s.found[id]==true end
    for _,id in ipairs(R.RARES) do s.unlocked[id]=s.unlocked[id]==true end
    return s
end
function R.available(f,id)
    local s=R.loot_state(f)
    if R.MATERIALS[id] then return s.stock[id]>0 end
    if R.ALIASES[id] then return s.unlocked[id] end
    return true
end
function R.consume(f,picks)
    local seen={}
    for _,id in ipairs(picks) do if not R.available(f,id) then return false end end
    local s=R.loot_state(f)
    for _,id in ipairs(picks) do if R.MATERIALS[id] and not seen[id] then s.stock[id]=s.stock[id]-1; seen[id]=true end end
    return true
end
function R.hunt_xp(p,tg,difficulty)
    return math.max(6,math.floor(60*math.min(1,(R.RECOMMENDED[tg.id]+3)/(R.state(p).level+3))*(1+((difficulty or 1)-1)*.1)))
end
function R.reward(f,p,tg,difficulty,rng)
    rng=rng or math.random; difficulty=difficulty or 1
    local xp=R.hunt_xp(p,tg,difficulty)
    local levels=R.add_xp(p,xp); local loot=R.loot_state(f); local drops={}
    if difficulty==3 or R.RECOMMENDED[tg.id]>=24 then
        -- 未解锁物种中选一本；两种全解锁后不再重复占掉落提示。
        if rng(100)<=3 then
            local choices={}; for _,id in ipairs(R.RARES) do if not loot.unlocked[id] then choices[#choices+1]=id end end
            if #choices>0 then local id=choices[rng(#choices)]; loot.unlocked[id]=true; drops[#drops+1]={id=id,book=true} end
        end
    end
    for _,id in ipairs(R.MATERIAL_ORDER) do local d=R.MATERIALS[id]
        if d.monster==tg.id and rng(100)<=d.chance then
            loot.stock[id]=math.min(999,loot.stock[id]+1); loot.found[id]=true; drops[#drops+1]={id=id}
        end
    end
    return {xp=xp,levels=levels,level=R.state(p).level,drops=drops}
end
return R

local D, P, Foods = require('tests.daily_common'), require('pantry'), require('foods')
local Family, Save = require('family'), require('persistence')
local M = {prepare=D.prepare}
function M.new(c)
    if os.getenv('CHII_PANTRY_DEMO')=='1' then return require('tests.pantry_demo').new(c) end
    local f, pet = c.family, c.family.pets[1]
    local function check(v, text) assert(v,text); c.log('OK '..text) end
    local fresh=Family.new(c.now())
    check(#P.owned(fresh)==0,'new game has no unbought food')
    local old=Family.new(c.now()); old.pantry=nil; old.pets[1].coins=123; old.pets[1].owned.pajama=true
    local migrated=Save.decode('return '..Save.encode(old),c.now())
    check(migrated and #P.owned(migrated)==0 and migrated.pets[1].coins==123 and migrated.pets[1].owned.pajama,'legacy save keeps wallet/clothes without inventing food')
    for _,bad in ipairs({-1,1.5,10000,math.huge}) do
        local raw=Family.new(c.now()); raw.pantry.ramen=bad
        check(not Save.valid(raw),'invalid inventory count rejected '..tostring(bad))
    end
    fresh.pets[1].coins=100
    check(not P.buy(fresh,fresh.pets[1],'ramen','cake') and fresh.pets[1].coins==100,'wrong store cannot sell or charge')
    fresh.pantry.cake=P.LIMIT
    check(not P.buy(fresh,fresh.pets[1],'cafe','cake') and fresh.pets[1].coins==100,'full stock cannot charge')
    check(not P.add(fresh,'cake',0/0),'NaN quantity cannot enter stock')
    fresh.pantry={}
    check(P.buy(fresh,fresh.pets[1],'ramen','bun') and P.count(fresh,'bun')==1,'free bun must be collected outside')
    fresh.pets[1].hunger=100
    check(not P.eat(fresh,fresh.pets[1],Foods.bun) and P.count(fresh,'bun')==1,'full character does not consume stock')
    fresh.pets[1].hunger=10; fresh.pets[1].sleeping=true
    check(not P.eat(fresh,fresh.pets[1],Foods.bun) and P.count(fresh,'bun')==1,'sleeping character does not consume stock')
    fresh.pets[1].sleeping=false
    check(P.eat(fresh,fresh.pets[1],Foods.bun) and P.count(fresh,'bun')==0,'eating consumes exactly one')
    check(not P.eat(fresh,fresh.pets[1],Foods.bun),'empty stock cannot feed')
    for _,q in ipairs(f.pets) do q.coins=0; q.hunger=20; q.energy=90; q.sleeping=false end
    f.settings.tips=false
    local steps={}; local function add(s) steps[#steps+1]=s end
    local function home_menu()
        c.G.meal_t,c.G.ramen_t={},{}; c.home(); c.scene().sub='food'; c.scene().fsel=1
    end
    local function store(id)
        c.place(id)
        for i,o in ipairs(c.scene().place.opts) do
            if o[1]=='pantry.entry.'..id then c.option(i); c.press('a'); return end
        end
        error('missing store entrance '..id)
    end
    add({act=home_menu,shot='p01_empty_home',verify=function() check(#P.owned(f)==0,'home empty state') end})
    add({act=function() c.press('a') end,verify=function() check(pet.stats.meals==0 and pet.coins==0,'empty A cannot eat or charge') end})
    add({act=function() store('cafe') end,shot='p02_cafe',verify=function() check(c.scene().id=='food_shop' and #c.scene().list==4,'cafe sells four desserts') end})
    add({act=function() c.press('down') end})
    add({act=function() c.press('a') end,verify=function() check(P.count(f,'pudding')==0 and pet.coins==0,'insufficient money leaves stock unchanged') end})
    add({act=function() pet.coins=100; c.press('a') end,shot='p03_bought',verify=function() check(P.count(f,'pudding')==1 and pet.coins==94 and pet.stats.meals==0,'purchase stores food without eating') end})
    add({act=function() c.press('a') end,verify=function() check(P.count(f,'pudding')==2 and pet.coins==88 and f.pets[2].coins==0,'repeated purchase adds one and charges only buyer') end})
    add({act=function() c.press('a'); c.press('b') end,verify=function() check(c.scene().id=='outing' and pet.coins==88 and P.count(f,'pudding')==2,'A+B exits shop without purchase') end})
    add({act=function() c.pick(2); home_menu() end,shot='p04_home_stock',verify=function() check(#P.owned(f)==1 and P.owned(f)[1].id=='pudding','home only shows acquired food; shared across characters') end})
    add({act=function() c.press('a') end,shot='p05_eating',verify=function()
        check(P.count(f,'pudding')==1 and f.pets[2].stats.meals==1 and f.pets[2].coins==0 and pet.coins==88,'eating at home uses one stock and no coins')
        local loaded=c.reload(); check(P.count(loaded,'pudding')==1 and loaded.pets[1].coins==88,'real save reload preserves stock and payment')
    end})
    add({act=function() home_menu(); f.pets[2].hunger=100; c.press('a') end,verify=function() check(P.count(f,'pudding')==1 and f.pets[2].stats.meals==1,'home full rejection preserves food') end})
    add({act=function() home_menu(); f.pets[2].hunger=10; c.press('a') end,verify=function() check(P.count(f,'pudding')==0,'last serving removed') end})
    add({act=home_menu,shot='p06_empty_again',verify=function() check(#P.owned(f)==0,'used-up food disappears from home') end})
    add({act=function() c.pick(1); store('ramen') end,shot='p07_ramen',verify=function() check(c.scene().id=='food_shop' and #c.scene().list==3,'ramen shop sells three staples') end})
    add({act=function() c.press('a') end,verify=function() check(P.count(f,'bun')==1 and pet.coins==88,'free pickup at ramen shop enters pantry') end})
    add({act=function() c.press('down') end})
    add({act=function() c.press('a') end,verify=function() check(P.count(f,'ramen')==1 and pet.coins==78,'ramen takeaway costs 10 once') end})
    add({act=home_menu,shot='p08_meals_home',verify=function() check(#P.owned(f)==2,'bought staples appear at home') end})
    return D.sequence(c,steps)
end
return M

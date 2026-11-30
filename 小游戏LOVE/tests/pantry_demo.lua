-- 通过真实按键录制：空存粮 → 咖啡店购买 → 回家吃完；截图来自连续游戏渲染。
local M={}
function M.new(c)
    local f, Pantry=c.family,require('pantry')
    f.settings.tips=false
    for _,p in ipairs(f.pets) do p.coins=100; p.hunger=20; p.energy=90; p.sleeping=false end
    local outfits={'ana_crew','pk_picnic','longjing'}
    for i,id in ipairs(outfits) do f.pets[i].owned[id]=true; f.pets[i].wear=id; f.pets[i].manual_wear_day=c.G.festival.day end
    local s={frame=0}
    local function wait(n) for _=1,n do coroutine.yield() end end
    local function press(key) c.press(key); wait(18) end
    local function choose(field,n,key)
        for _=1,20 do if c.scene()[field]==n then return end; press(key) end
        error('demo menu did not reach '..n)
    end
    s.co=coroutine.create(function()
        c.home(); wait(45); press('a'); assert(#Pantry.owned(f)==0); wait(90); press('b')
        choose('sel',c.G.home.index('outing'),'right'); press('a'); wait(30)
        local _,index=require('outings').find('cafe')
        choose('sel',index,'down'); wait(30); press('a'); wait(45)
        assert(c.scene().place.id=='cafe')
        local option
        for i,o in ipairs(c.scene().place.opts) do if o[1]=='pantry.entry.cafe' then option=i end end
        choose('osel',assert(option),'down'); wait(30); press('a'); wait(60)
        assert(c.scene().id=='food_shop'); press('down'); wait(30); press('a')
        assert(Pantry.count(f,'pudding')==1 and f.pets[1].coins==94); wait(90)
        press('b'); press('b'); press('b'); wait(30); assert(c.scene().id=='home')
        choose('sel',c.G.home.index('food'),'right'); press('a'); wait(90)
        assert(#Pantry.owned(f)==1); press('a'); wait(360)
        assert(Pantry.count(f,'pudding')==0 and f.pets[1].coins==94 and f.pets[1].stats.meals==1)
        press('a'); wait(90); assert(c.scene().sub=='food' and #Pantry.owned(f)==0)
        c.log('PASS continuous real-input demo: empty → cafe purchase → home one serving → empty; one payment')
        s.done=true
    end)
    function s:before()
        if self.done then return end
        local ok,err=coroutine.resume(self.co); if not ok then error(err) end
    end
    function s:after_draw()
        self.frame=self.frame+1
        if self.frame%2==0 then c.shot(string.format('frame_%04d',self.frame/2)) end
        if self.done then c.log('recorded_frames='..math.floor(self.frame/2)); c.finish(0) end
    end
    return s
end
return M

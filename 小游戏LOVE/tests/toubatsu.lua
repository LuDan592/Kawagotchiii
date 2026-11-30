local T,R,F,P,L=require('toubatsu'),require('rpg'),require('family'),require('pet'),require('lang')
local D=require('tests.rpg_driver')
local M={}
function M.run(ctx)
 local now=os.time({year=2026,month=3,day=15,hour=12}); local f=F.new(now)
 local first=f.pets[1]
 assert(R.state(first).level==1 and R.add_xp(first,12)==1 and R.state(first).level==2)
 assert(R.state(f.pets[2]).level==1,'Independent XP')
 R.add_xp(first,999999); assert(R.state(first).level==40 and R.state(first).xp==0)
 R.add_xp(first,100); assert(R.state(first).xp==0)
 local a={}; for i,p in ipairs(f.pets) do p.stats.rpg=nil; a[i]=R.attributes(p) end
 assert(a[1].speed>a[2].speed and a[2].intellect>a[1].intellect and a[3].defense>a[2].defense)
 first.coins=1000
 for _,k in ipairs(R.KINDS) do
  local original=R.attributes(first)[k]
  for tier=1,3 do local book
   for _,b in ipairs(R.BOOKS) do if b.kind==k and b.tier==tier then book=b end end
   local coins=first.coins; assert(R.buy(f,first,book)); assert(first.coins==coins-book.price)
   assert(not R.buy(f,first,book) and first.coins==coins-book.price,'No duplicate charge')
  end
  assert(R.bonuses(first)[k]==12 and R.attributes(first)[k]==original+12)
 end
 assert(R.bonuses(f.pets[2]).attack==0)
 local poor=F.new(now); local b=R.BOOKS[1]
 assert(not R.buy(poor,poor.pets[1],b) and poor.pets[1].coins==0)
 assert(not R.buy(poor,poor.pets[1],R.BOOKS[2]))
 first.coins=10; f.pets[2].coins=777; assert(R.buy(f,first,R.BOOKS[1])==false)
 first.stats.rpg=nil; assert(R.buy(f,first,b) and first.coins==2 and f.pets[2].coins==777,'Wallet adapter')
 assert(F.migrate(f,now).pets[1].coins==2)
 ctx.log('rpg levels 1–40 / independent XP / five attributes / personality / books order-cap-wallet migration=OK')
 -- 所有怪物 × 三档；适级三人队真实回合，精准防御零伤；变身不能提前胜利。
 for difficulty=1,3 do for _,tg in ipairs(T.TARGETS) do
  local fam=F.new(now); D.level(fam,R.RECOMMENDED[tg.id]); local calls=0
  local t=T.new(ctx.G,1,tg,function(result) assert(result=='win'); calls=calls+1 end,{family=fam,difficulty=difficulty})
  assert(D.fight(t)=='win')
  for _,actor in ipairs(t.party) do assert(actor.hp==actor.max,'Perfect action command') end
  assert(t.stage==(tg.hp2 and 2 or 1))
  if difficulty==2 then ctx.capture(t,'rpg_win_'..tg.id) end
  D.tick(t,{a=true},90); assert(calls==1)
 end end
 local low=F.new(now); local impossible=T.new(ctx.G,1,T.TARGETS[7],function() end,{family=low,difficulty=3})
 assert(R.combat(low.pets[1],'mimic_rabbit',3).damage==1)
 assert(D.fight(impossible,false)=='lose' and #impossible:alive()==0,'Underlevel party can be defeated')
 ctx.capture(impossible,'rpg_all_down')
 -- 整个回合内按 A 不能抢第二次行动，敌方也不因菜单思考自行推进。
 local t=T.new(ctx.G,1,T.TARGETS[1],function() end,{family=F.new(now)})
 D.tick(t,{},40); assert(t.state=='choose' and t.actor.char==1,'Speed order')
 local hp=t.hp; D.tick(t,{},180); assert(t.hp==hp and t.state=='choose','Turn waits for command')
 t:command(1); D.tick(t,{a=true},18); assert(t.hp<hp); local damaged=t.hp
 D.tick(t,{a=true},23); assert(t.hp==damaged,'One attack hits once')
 -- 撤退成功无奖励无永久扣除；失败必须追击一次。
 for _,success in ipairs({true,false}) do
  local fam=F.new(now); fam.pets[1].coins=41; for _,p in ipairs(fam.pets) do R.state(p) end; local actor=fam.pets[1]; local before=require('persistence').encode(fam)
  local fight=T.new(ctx.G,1,T.TARGETS[2],function() end,{family=fam,rng=function() return success and 1 or 100 end})
  D.tick(fight,{},40); fight:command(4); D.tick(fight,{},25); ctx.capture(fight,success and 'rpg_escape_success' or 'rpg_escape_blocked')
  D.tick(fight,{},31)
  if success then
   assert(fight.result=='retreat' and before==require('persistence').encode(fam))
   ctx.capture(fight,'rpg_escape_gone')
   assert(P.after_toubatsu(actor,'retreat',5,fam)==0 and fam.pets[1].coins==41 and actor.energy==80)
  else assert(fight.state=='enemy' and fight.pursuit,'Failed retreat gives enemy pursuit') end
 end
 -- 战斗道具用一页只扣一次，不恢复养成精力；午睡指南才恢复精力。
 local fam=F.new(now); fam.pets[1].coins=50; local actor=fam.pets[1]; actor.energy=0;actor.needs_rest=true
 assert(R.supply(fam,actor,'nap') and actor.energy==35 and not actor.needs_rest)
 assert(R.supply(fam,actor,'patch')); local t2=T.new(ctx.G,1,T.TARGETS[1],function() end,{family=fam})
 D.tick(t2,{},40); local current=t2.actor; current.hp=1
 local stock=R.state(current.p).items.patch
 t2:command(3); assert(current.hp>1 and R.state(current.p).items.patch==stock-1 and actor.energy==35)
 -- 固定种子统计 3%，每次独立的新图鉴，避免解锁上限污染统计。
 local rng=love.math.newRandomGenerator(20261026); local count=0; local n=20000
 for _=1,n do
  local ff=F.new(now); local result=R.reward(ff,ff.pets[1],T.TARGETS[1],3,function(max) return rng:random(max) end)
  for _,drop in ipairs(result.drops) do if drop.book then count=count+1 end end
 end
 assert(count/n>.025 and count/n<.035,'3% seeded drop rate')
 ctx.log(string.format('rpg seeded book drops=%d/%d (%.3f%%)',count,n,100*count/n))
 for _,tg in ipairs(T.TARGETS) do
  local ff=F.new(now);local report=R.reward(ff,ff.pets[1],tg,1,function() return 1 end)
  for _,drop in ipairs(report.drops) do if not drop.book then assert(R.MATERIALS[drop.id].monster==tg.id) end end
 end
 for _,id in ipairs(R.MATERIAL_ORDER) do
  assert(not R.available(fam,id)); R.loot_state(fam).stock[id]=1; assert(R.available(fam,id))
  assert(R.consume(fam,{id,id}) and R.loot_state(fam).stock[id]==0 and not R.consume(fam,{id}))
 end
 local cook=require('cooking'); assert(cook.resolve({'rice','soy','egg','forest_shroom'}).dish.id=='friedrice')
 local s=R.state(F.migrate({pets={{stats={rpg={level=-4,xp=-99,books={attack=999}}}}}},now).pets[1])
 assert(s.level==1 and s.xp==0 and s.books.attack==3)
 require('tests.rpg_schedule').run(ctx)
 local fresh=F.new(now);fresh.pets[1].coins=999
 local shop=require('rpg_shop').new(ctx.G,fresh,fresh.pets[1],function() end)
 for kind=1,5 do for tier=1,3 do shop.kind,shop.tier=kind,tier;shop:update({a=true}) end end
 for _,k in ipairs(R.KINDS) do assert(R.state(fresh.pets[1]).books[k]==3,'All 15 books reachable by shop') end
 ctx.capture(shop,'rpg_books_all_read')
 shop.tier,shop.kind=4,2;shop:update({right=true});assert(shop.kind>3,'One press switches to First-aid Guide')
 local patch=R.state(fresh.pets[1]).items.patch;shop:update({a=true});assert(R.state(fresh.pets[1]).items.patch==patch+1)
 shop:update({left=true});assert(shop.kind<=3,'One press switches back to Nap Guide')
 -- 真正入口与结算回调：胜利只发一次，败北回家且全员必须休息，夜间/零精力不入场。
 local live=ctx.family;local clock=ctx.now();live.pets[live.current].coins=60;live.hunt_difficulty=2
 for _,goal in ipairs(require('goals').today(live,os.date('%Y-%m-%d',clock)).list) do goal.paid=true end
 D.level(live,1);for _,q in ipairs(live.pets) do q.clean=100 end;ctx.start(T.TARGETS[1]);local real=ctx.scene()
 assert(D.fight(real)=='win' and live.pets[live.current].coins==62,'Win pays before leaving results')
 D.tick(real,{a=true},80)
 for _,q in ipairs(live.pets) do assert(q.clean<100,'11-19 every hunt member gets dirty on a win') end
 assert(ctx.scene().id=='home' and live.pets[live.current].coins==62 and R.state(live.pets[1]).level>1)
 D.tick(real,{a=true},80);assert(live.pets[live.current].coins==62,'Real callback pays once')
 D.level(live,1);live.hunt_difficulty=3;ctx.start(T.TARGETS[7]);real=ctx.scene()
 assert(D.fight(real,false)=='lose');D.tick(real,{a=true},80)
 assert(ctx.scene().id=='home' and live.pets[live.current].coins==62,'Defeat sends home with no reward or dropped money')
 for _,p in ipairs(live.pets) do assert(p.needs_rest and p.energy==95,'Every downed actor must rest') end
 local disk=ctx.reload();for _,p in ipairs(disk.pets) do assert(p.needs_rest,'Rest requirement persists on disk') end
 -- 11-19 作者「去澡堂泡澡干净度却不能变干净」：被打倒要休息、精力还有 95，泡澡/买外带照常，除草这类耗体力的才拦。
 do local p=live.pets[live.current];for _,q in ipairs(live.pets) do q.sleeping=false;q.clean=20 end;p.coins=60
  local before=ctx.scene();local s=ctx.place('sento',1);s:update({a=true})
  assert(p.clean==100 and p.coins==54,'Resting pet can still bathe at the sento')
  for _,q in ipairs(live.pets) do assert(q.clean==100,'Sento bath cleans everyone awake') end
  -- 11-19「外出都是共同活动」「一份价钱全包」：拉面一份 10 币三只一起吃，牛奶 4 币三只一起喝
  for _,q in ipairs(live.pets) do q.hunger=40 end
  s=ctx.place('ramen',1);s:update({a=true})
  assert(p.coins==44,'Group ramen costs one bowl');for _,q in ipairs(live.pets) do assert(q.hunger>40,'Everyone eats ramen') end
  for _,q in ipairs(live.pets) do q.hunger=40;q.happy=50 end
  s=ctx.place('sento',2);s:update({a=true})
  assert(p.coins==40,'Group milk costs one bottle');for _,q in ipairs(live.pets) do assert(q.hunger==45 and q.happy==56,'Everyone drinks milk') end
  ctx.G.meal_t,ctx.G.ramen_t={},{}
  assert(require('pantry').buy(live,p,'ramen',require('pantry').catalog('ramen')[1].id),'Resting pet can still buy takeaway')
  s=ctx.place('work',1);s:update({a=true});assert(ctx.scene()==s,'Resting pet cannot pull weeds')
  ctx.capture(s,'rest_gate_sento_ok_weeds_blocked')
  ctx.set(before) end
 live.pets[live.current].energy=0;local home=ctx.scene();ctx.start(T.TARGETS[1]);assert(ctx.scene()==home)
 D.level(live,1);local night=os.date('*t',clock);night.hour,night.min,night.sec=19,0,0
 ctx.clock(os.time(night));ctx.start(T.TARGETS[1]);assert(ctx.scene()==home,'19:00 real board cannot launch battle')
 ctx.clock(clock)
 ctx.log('rpg real entry / exactly-once payout / full-party defeat-home-rest-save / zero-energy and night gates=OK')
 ctx.log('rpg all targets/difficulties / turn ordering / animations / KO / defeat / escape / items / ingredient gates=OK')
end
return M

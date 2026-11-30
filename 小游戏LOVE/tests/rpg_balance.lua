-- playbot 的独立新档 40 天：生产回合逻辑/成长/睡觉/购买/结算，固定操作习惯和随机种子。
local F,P,R,T,D=require('family'),require('pet'),require('rpg'),require('toubatsu'),require('tests.rpg_driver')
local E=require('economy')
local M={}
function M.run(ctx)
 local rng=love.math.newRandomGenerator(20261026)
 local function random(n) return rng:random(n) end
 local function at(day,h) return os.time({year=2026,month=11,day=day,hour=h}) end
 local f=F.new(at(1,6)) -- 使用正式新档的0金币，不额外补贴。
 for _,p in ipairs(f.pets) do p.energy=100 end
 local csv={'day,chiikawa,hachiware,usagi,wallet,earned,spent,wins,losses,books,materials,rare_books,wallet_chiikawa,wallet_hachiware,wallet_usagi'}
 local first40,earned,spent,wins,losses,books,mats,rare=0,0,0,0,0,0,0,0,0
 local function buy(p,book)
  local old=E.total(f); local ok=R.buy(f,p,book); if ok then spent=spent+old-E.total(f);books=books+1 end
 end
 for day=1,40 do
  F.advance(f,at(day,6))
  for _,p in ipairs(f.pets) do p.hunger,p.clean,p.happy=100,100,80 end
  F.advance(f,at(day,7)); local worker=f.pets[(day-1)%3+1]
  earned=earned+P.after_weeds(worker,30,f)
  for hunt=1,3 do
   F.advance(f,at(day,7+(hunt-1)*2))
   for _,p in ipairs(f.pets) do
    if p.energy<20 or p.needs_rest then
     local old=E.total(f)
     if R.supply(f,p,'nap') then spent=spent+old-E.total(f) else p.sleeping=true end
    end
   end
   local level=40; for _,p in ipairs(f.pets) do level=math.min(level,R.state(p).level) end
   local tg=T.TARGETS[1]
   for _,target in ipairs(T.TARGETS) do if R.RECOMMENDED[target.id]<=level and R.RECOMMENDED[target.id]>=R.RECOMMENDED[tg.id] then tg=target end end
   local difficulty=hunt==3 and 3 or 2
   local lead=(day+hunt-2)%3+1
   local t=T.new(ctx.G,lead,tg,function() end,{family=f,difficulty=difficulty,rng=random})
   local planned_at,planned_frame,planned_rhythm=nil,nil,nil
   for frame=1,12000 do
    local input={}
    if t.state=='choose' then input=D.input(t)
    elseif t.state=='enemy' then
     local r=t.rhythm
     if planned_rhythm~=r or planned_at~=r.at then
      planned_rhythm=r;planned_at=r.at; local roll=random(100)
      planned_frame=roll<=75 and r.at or roll<=90 and r.at+r.config.perfect+1 or r.at+r.config.good+2
     end
     if r.clock+1==planned_frame then input.b=true end
    end
    D.tick(t,input)
    if t.result then break end
   end
   assert(t.result,'40 day bot cannot softlock')
   if t.result=='win' then
    wins=wins+1; local report=R.reward(f,f.pets[lead],tg,difficulty,random)
    for i=1,3 do if i~=lead then R.add_xp(f.pets[i],report.xp) end end
    for _,drop in ipairs(report.drops) do if drop.book then rare=rare+1 else mats=mats+1 end end
   else losses=losses+1 end
   earned=earned+P.after_toubatsu(f.pets[lead],t.result,tg.reward,f)
   for _,actor in ipairs(t.party) do
    if actor.char~=lead then actor.p.energy=math.max(0,actor.p.energy-(t.result=='lose' and 5 or 15)) end
    if actor.hp<=0 then actor.p.needs_rest=true end
   end
  end
  -- 每天最多购一册，三人轮流；先补同阶，再读下一阶。
  local p=f.pets[(day-1)%3+1]; local state=R.state(p)
  for tier=1,3 do
   local done=false
   for _,k in ipairs({'attack','defense','stamina','speed','intellect'}) do
    if state.books[k]<tier then
     for _,book in ipairs(R.BOOKS) do if book.kind==k and book.tier==tier then buy(p,book);done=true;break end end
     break
    end
   end
   if done then break end
  end
  if first40==0 and R.state(f.pets[3]).level==40 then first40=day end
  csv[#csv+1]=table.concat({day,R.state(f.pets[1]).level,R.state(f.pets[2]).level,R.state(f.pets[3]).level,E.total(f),earned,spent,wins,losses,books,mats,rare,f.pets[1].coins,f.pets[2].coins,f.pets[3].coins},',')
  F.advance(f,at(day,22)); assert(F.all_asleep(f))
 end
 assert(first40>=21 and first40<=28,'40-level pacing must be 3–4 weeks, got '..first40)
 assert(E.total(f)>=0 and earned>spent and wins>=100,'Healthy money and combat flow')
 assert(E.total(f)==earned-spent,'No duplicate money in the 0-coin fresh-save ledger')
 local out=assert(io.open(ctx.shots..'/rpg_40days.csv','w'));out:write(table.concat(csv,'\n'),'\n');out:close()
 ctx.log(string.format('rpg40 seed=20261026 days=40 max-level-day=%d wins=%d losses=%d earned=%d spent=%d wallet=%d training-books=%d materials=%d rare-books=%d',first40,wins,losses,earned,spent,E.total(f),books,mats,rare))
 return {day=first40,wins=wins,losses=losses,earned=earned,spent=spent,wallet=E.total(f),books=books,materials=mats,rare=rare}
end
return M

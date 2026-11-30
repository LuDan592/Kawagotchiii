-- 速度排序的三人回合制讨伐；敌方回合沿用 cx_dodge 拍点行动指令。
-- 数值、招式和食材为游戏改编；角色与怪物素材沿用原图。
local UI,Sfx,L=require('ui'),require('sfx'),require('lang')
local Anim,Art,RPG=require('anim'),require('toubatsu_art'),require('rpg')
local Buns,Textures=require('buns'),require('textures')
local T={}; T.__index=T
T.Rhythm=require('toubatsu_rhythm'); T.DIFFICULTIES=T.Rhythm.DIFFICULTIES
T.RESULT_WAIT=70; T.PHASE_WAIT=45
T.STAGE_COLOURS={UI.C.green,{.94,.5,.24}}
T.TARGETS = {
    {id='bug', name='monster.bug', img='mon_bug', bg='bg_forest', hp=3, reward=2, h=150},
    {id='antlion', name='monster.antlion', img='mon_antlion', bg='bg_sandpit', hp=4, reward=3, h=140},
    {id='bird', name='monster.bird', img='mon_bird', bg='bg_forest', hp=6, reward=8, h=230},
    {id='pink_bug', name='monster.pink_bug', img='mon_pink_bug', bg='bg_forest', hp=2, hp2=3, reward=6, h=125, h2=170},
    {id='amiabura', name='monster.amiabura', img='mon_amiabura', bg='bg_forest', hp=4, reward=10, h=175},
    {id='cream', name='monster.cream', img='mon_cream', bg='bg_forest', hp=4, reward=14, h=205},
    {id='mimic_rabbit', name='monster.mimic_rabbit', img='mon_mimic_rabbit', bg='bg_forest', hp=2, hp2=3, reward=18, h=140, h2=200},
}

-- 三种招式各有独立名字、动作、力度与拍数；简单档从前两种轮换。
T.MOVES={
 bug={{'bump','dash',1,1},{'leaf','shot',.8,2},{'rush','dash',.7,3}},
 antlion={{'sand','shot',1,1},{'claw','slash',.8,2},{'trap','wave',1.35,1}},
 bird={{'peck','dash',.8,2},{'wing','wave',1.2,1},{'feather','shot',.65,3}},
 pink_bug={{'feelers','slash',1,1},{'legs','dash',.8,2},{'roar','wave',1.4,1}},
 amiabura={{'net','shot',1.15,1},{'roll','dash',.8,2},{'web','wave',1.3,1}},
 cream={{'cream','shot',1,1},{'whip','slash',.8,2},{'sweet','wave',1.35,1}},
 mimic_rabbit={{'pounce','dash',1,1},{'flurry','slash',.8,2},{'howl','wave',1.45,1}},
}
function T.record(p,id)
 p.stats=p.stats or {}; p.stats.hunt_seen=p.stats.hunt_seen or {}; p.stats.hunt_seen[id]=true
end
function T.seen(f,id)
 for _,p in ipairs(f.pets) do if p.stats.hunt_seen and p.stats.hunt_seen[id] then return true end end
 return false
end
function T.count(f)
 local n=0; for _,tg in ipairs(T.TARGETS) do if T.seen(f,tg.id) then n=n+1 end end; return n
end
function T.new(G,char,target,on_done,opts)
 opts=opts or {}; local members=opts.family and opts.family.pets or {opts.pet or {char=char,energy=100,stats={}}}
 local self=setmetatable({id='toubatsu',G=G,char=char,tg=target,on_done=on_done,opts=opts,
  difficulty=T.Rhythm.difficulty(opts.difficulty),rng=opts.rng or love.math.random,
  party={},f=0,stage=1,phase_t=0,result_f=0,fall=0,bag_t=0,state='opening',timer=40,
  round=0,enemy_turns=0,sel=1,floats={},judge_t=0,banner_t=0,enemy_fx=0,mon_hit_t=0},T)
 for _,p in ipairs(members) do
  if not p.sleeping and (p.energy or 100)>0 and not p.needs_rest then
   local a=RPG.attributes(p)
   self.party[#self.party+1]={p=p,char=p.char,a=a,hp=a.stamina,max=a.stamina,focus=3,hurt=0,down_t=0,anim=Anim.new(G.chars[p.char])}
  end
 end
 if #self.party==0 then -- 防御性处理：入口仍负责提示疲劳，不能凭空恢复角色。
  self:finish('lose')
 end
 self.enemy=RPG.enemy(target.id,self.difficulty); self.hp=self.enemy.stamina; self.maxhp=self.hp
 self.rhythm=T.Rhythm.new(target.id,self.difficulty)
 return self
end
function T:alive()
 local list={}; for _,a in ipairs(self.party) do if a.hp>0 then list[#list+1]=a end end; return list
end
function T:finish(result)
 if self.result then return end
 self.result=result; self.state='result'; self.result_f=0; self.atk=nil
 if self.opts.on_result then self.reward_report=self.opts.on_result(result,self) end
 if result=='win' then
  if self.G.react then for _,a in ipairs(self.party) do if a.hp>0 then self.G.react(a.char,'success') end end end
  Sfx.play('monster_down')
  if self.reward_report and self.reward_report.levels>0 then Sfx.play('boost_start') end
 elseif result=='lose' then Sfx.play('wrong') else Sfx.play('retreat') end
end
function T:begin_round()
 self.round=self.round+1; self.order={}
 for _,a in ipairs(self:alive()) do self.order[#self.order+1]=a end
 self.order[#self.order+1]={enemy=true,a={speed=self.enemy.speed},char=0}
 table.sort(self.order,function(a,b) if a.a.speed==b.a.speed then return a.char<b.char end; return a.a.speed>b.a.speed end)
 self.turn=0; self:next_turn()
end
function T:next_turn()
 if #self:alive()==0 then self:finish('lose'); return end
 self.turn=self.turn+1
 if self.turn>#self.order then self:begin_round(); return end
 self.actor=self.order[self.turn]
 if not self.actor.enemy and self.actor.hp<=0 then self:next_turn(); return end
 if self.actor.enemy then self:start_enemy() else self.state='choose'; self.sel=1; self.banner_t=0 end
end
function T:start_enemy()
 self.enemy_turns=self.enemy_turns+1
 local moves=T.MOVES[self.tg.id]; self.move=moves[(self.enemy_turns-1)%(self.difficulty==1 and 2 or #moves)+1]
 local list=self:alive(); self.target=list[(self.enemy_turns-1)%#list+1]
 self.char=self.target.char
 if not self.encountered then self.encountered=true; if self.opts.on_encounter then self.opts.on_encounter(self.tg.id) end end
 local bonus=RPG.combat(self.target.p,self.tg.id,self.difficulty).dodge
 self.rhythm=T.Rhythm.new(self.tg.id,self.difficulty,self.stage,bonus)
 local r=self.rhythm
 r.move=self.move[4]==3 and 'triple' or self.move[4]==2 and 'double' or 'strike'
 r.remaining=self.move[4]; r.at=r.period*2
 self.state='enemy'; self.banner='rpg.move.'..self.move[1]; self.banner_t=55
 self.enemy_fx=0
end
function T:float(amount,x,y,good)
 self.floats[#self.floats+1]={text=tostring(amount),x=x,y=y,t=50,good=good}
end
function T:hit_enemy(power)
 local a=self.actor; local lv=RPG.state(a.p).level
 local n=RPG.damage(a.a.attack,self.enemy.defense,lv,self.enemy.level,power)*(a.bonus and 2 or 1)
 a.bonus=nil; self.hp=math.max(0,self.hp-n); self.mon_hit_t=22
 self:float(n,548,230); Sfx.play('weapon_hit'); Sfx.play('monster_hurt')
end
function T:resolve_enemy_health()
 if self.hp>0 then return false end
 if self.stage==1 and self.tg.hp2 then
  self.stage=2; self.enemy=RPG.enemy(self.tg.id,self.difficulty,2)
  self.hp,self.maxhp=self.enemy.stamina,self.enemy.stamina
  self.phase_t=T.PHASE_WAIT; self.state='phase'; self.timer=T.PHASE_WAIT; Sfx.play('monster_transform')
 else self:finish('win') end
 return true
end
function T:command(n)
 if self.state~='choose' then return end
 if n==4 then self:start_escape(); return end
 local a=self.actor; self.char=a.char
 if n==3 then
  local s=RPG.state(a.p)
  if s.items.patch<=0 then self.note='rpg.no_item'; Sfx.play('wrong'); return end
  if a.hp==a.max then self.note='rpg.hp_full'; return end
  s.items.patch=s.items.patch-1; a.hp=math.min(a.max,a.hp+math.ceil(a.max*.4))
  self:float('+',self:actor_x(a),250,true); self.state='recover'; self.timer=40; Sfx.play('meal_satisfied')
  if self.opts.on_use then self.opts.on_use() end
  return
 end
 if n==2 and a.focus<=0 then self.note='rpg.no_focus'; Sfx.play('wrong'); return end
 self.note=nil; self.action=n; self.atk=0; self.state='attack'
 if n==2 then a.focus=a.focus-1 end
 self.banner=n==2 and 'rpg.skill.'..a.char or 'rpg.attack.'..a.char; self.banner_t=55
 a.anim:play('attack',true,'timeline'); Sfx.play('weapon_swing')
 if self.G.react then self.G.react(a.char,'attack') end
 if not self.encountered then self.encountered=true; if self.opts.on_encounter then self.opts.on_encounter(self.tg.id) end end
end
function T:start_escape()
 if self.result then return end
 -- ↓ 兼容旧入口，仅在我方回合接受；敌方出招中不能躲过本回合。
 self.escape_actor=self.actor; self.escape_success=self.rng(100)<=RPG.escape(self.actor.p,self.enemy)
 self.state='escape'; self.timer=56; self.escape_t=0; self.banner='rpg.escape'; self.banner_t=56
 Sfx.play('retreat')
end
function T:update_enemy(inp)
 local r=self.rhythm
 local last=r.remaining==1 and r.clock+1>r.at+r.config.good
 local e=r:step(inp.left or inp.right or inp.b or inp.a)
 if e.beat then Sfx.play('timer_tick') end
 if e.strike then self.enemy_fx=30; Sfx.play('weapon_swing') end
 if e.early then self.judge='early'; self.judge_t=40 end
 if e.grade then
  local a=self.target; self.judge=e.grade; self.judge_t=55
  local hurt=RPG.damage(self.enemy.attack,a.a.defense,self.enemy.level,RPG.state(a.p).level,self.move[3])
  if a.guard then hurt=math.max(1,math.floor(hurt*.75)); a.guard=nil end
  local n=e.grade=='perfect' and 0 or e.grade=='good' and math.max(1,math.floor(hurt*.4)) or hurt
  if e.grade=='perfect' then a.bonus=true; Sfx.play('coin') else
   a.hp=math.max(0,a.hp-n); a.hurt=30; self:float(n,self:actor_x(a),255); Sfx.play('wrong')
   if a.hp==0 then a.down_t=1; Sfx.play('monster_down') end
  end
  if a.hp==0 then self.state='down'; self.timer=45; return end
 end
 if last then self.state='cooldown'; self.timer=25 end
end
function T:update(inp)
 if self.done then return end
 self.f=self.f+1
 for _,a in ipairs(self.party) do a.hurt=math.max(0,a.hurt-1); if a.down_t>0 then a.down_t=a.down_t+1 end end
 for _,k in ipairs({'judge_t','banner_t','mon_hit_t','enemy_fx'}) do self[k]=math.max(0,(self[k] or 0)-1) end
 for i=#self.floats,1,-1 do local v=self.floats[i]; v.t=v.t-1; if v.t<=0 then table.remove(self.floats,i) end end
 if self.result then
  self.result_f=self.result_f+1; self.fall=self.fall+1
  if self.result=='win' then self.bag_t=self.bag_t+1; if self.bag_t==58 then Sfx.play('reward_drop') end end
  if inp.a and self.result_f>T.RESULT_WAIT then self.done=true; self.on_done(self.result,self) end
  return
 end
 if self.state=='choose' then
  if inp.left then self.sel=(self.sel-2)%4+1 end
  if inp.right then self.sel=self.sel%4+1 end
  if inp.down then self:command(4) elseif inp.a then self:command(self.sel) end
 elseif self.state=='enemy' then self:update_enemy(inp)
 elseif self.state=='attack' then
  self.atk=self.atk+1
  if self.atk==18 then
   local a=self.actor
   local power=1
   if self.action==2 then
    power=({1.6,1.35,1.8})[a.char]+a.a.intellect*.014
    if a.char==1 and a.hp<a.max*.4 then power=power+0.5 end
    if a.char==2 then a.guard=true end
   end
   self:hit_enemy(power)
  end
  if self.atk>=42 then
   self.atk=nil; self.actor.anim:play('idle')
   if not self:resolve_enemy_health() then self:next_turn() end
  end
 elseif self.state=='escape' then
  self.escape_t=self.escape_t+1; self.timer=self.timer-1
  if self.timer<=0 then
   if self.escape_success then self:finish('retreat')
   else self.note='rpg.escape_failed'; self:start_enemy(); self.pursuit=true end
  end
 else
  self.timer=(self.timer or 0)-1
  if self.timer<=0 then
   if self.state=='opening' then self:begin_round()
   elseif self.state=='phase' then self.phase_t=0; self:next_turn()
   elseif (self.state=='cooldown' or self.state=='down') and self.pursuit then
    self.pursuit=nil; if #self:alive()==0 then self:finish('lose') else self:begin_round() end
   else self:next_turn() end
  end
 end
end
function T:animate(dt) for _,a in ipairs(self.party) do a.anim:update(dt) end end
function T:actor_x(actor)
 for i,a in ipairs(self.party) do if a==actor then return 110+(i-1)*112 end end
 return 110
end
function T.attack_scale(c) return Buns.CHAR_SCALE*(c.anim.attack.fix or 1) end
function T:char_pose(at,actor)
 local a=actor or self.actor or self.party[1]
 local t=at or self.atk
 if not t then return a.anim:image(),self:actor_x(a),a.anim.index end
 local k=t<12 and t/12 or t<24 and 1 or (42-t)/18
 local c=self.G.chars[a.char];local frames=c.anim.attack.frames
 local hit=c.anim.attack.hit or math.min(5,#frames)
 local index=t<18 and math.max(1,math.min(hit-1,1+math.floor(t/18*(hit-1))))
     or math.min(#frames,hit+math.floor((t-18)/24*(#frames-hit+1)))
 local hit_image=Anim.frame(c,'attack',hit)
 local point=require('weapon_points')[hit_image.path]
 local reach=point and 531-(point[1]/point[3]-.5)*hit_image:getWidth()*T.attack_scale(c) or 435
 reach=math.max(self:actor_x(a),reach+48) -- 三人队前移出手，命中帧的脸不藏在待机伙伴身后。
 return Anim.frame(c,'attack',index),self:actor_x(a)+(reach-self:actor_x(a))*math.max(0,k),index
end
function T:draw_actor(a)
 if self.result=='retreat' then return end -- 已跑出画面的角色不在结算时跳回原位。
 local x,y=self:actor_x(a),388
 local img=a.anim:image(); local scale=Buns.CHAR_SCALE; local flip=1
 if self.state=='attack' and a==self.actor then
  img,x=self:char_pose(self.atk,a); scale=T.attack_scale(self.G.chars[a.char])
 elseif self.state=='escape' then
  local t=self.escape_t; local k=math.min(1,t/38)
  if not self.escape_success then k=.15*(t<=27 and t/27 or math.max(0,1-(t-27)/29)) end
  x=x-420*k; flip=-1
  img=Anim.frame(self.G.chars[a.char],'walk',math.floor(t/4)%#self.G.chars[a.char].anim.walk.frames+1)
  y=y-math.abs(math.sin(t*.6))*5
  if x>5 then
   love.graphics.setColor(.85,.8,.7,.65)
   for i=1,3 do love.graphics.circle('fill',x+32+i*10,y-3-i*3,3+i) end
   love.graphics.setColor(.5,.8,1); love.graphics.circle('fill',x+20,y-98,3)
  end
 end
 if a.hurt>0 then img=Art.image('assets/rpg/'..L.characters[a.char]..'_hurt.png') or img; x=x+math.sin(a.hurt*2)*4 end
 if a.hp<=0 then
  img=Art.image('assets/rpg/'..L.characters[a.char]..'_down.png') or img
  -- 只旋转原图，不拉伸，倒下后不再参与行动。
  local angle=-math.min(1,a.down_t/32)*.6
  love.graphics.push('all'); love.graphics.setColor(1,.94,.94)
  Textures.draw(img,x,y,angle,scale,scale,img:getWidth()/2,img:getHeight())
  love.graphics.pop(); return
 end
 if a.hurt>0 then
  love.graphics.push('all'); require('daytime').apply(1,.85,.85)
  Textures.draw(img,x,y,0,scale*flip,scale,img:getWidth()/2,img:getHeight()); love.graphics.pop()
 else UI.char(img,x,y,scale,flip) end
end
local function bar(x,y,w,ratio,colour)
 love.graphics.setColor(.72,.7,.66); love.graphics.rectangle('fill',x,y,w,9,4)
 love.graphics.setColor(colour); love.graphics.rectangle('fill',x,y,w*math.max(0,math.min(1,ratio)),9,4)
end
function T:draw_enemy_fx()
 if self.state~='enemy' or not self.move then return end
 local r=self.rhythm; local progress=math.max(0,math.min(1,(r.clock-r.at+r.period)/r.period))
 local x=550-(550-self:actor_x(self.target))*progress; local y=322-math.sin(progress*math.pi)*38
 love.graphics.push('all'); love.graphics.setColor(.99,.76,.35,.8); love.graphics.setLineWidth(3)
 if self.move[2]=='shot' then
  for i=1,3 do love.graphics.circle('fill',x+i*9,y+i*4,5) end
 elseif self.move[2]=='wave' then
  for i=1,3 do love.graphics.circle('line',550,310,15+progress*130+i*12) end
 elseif self.move[2]=='slash' then
  for i=1,3 do love.graphics.line(x-16,y+i*10,x+20,y-18+i*10) end
 else love.graphics.line(x-14,y,x+24,y-8); love.graphics.line(x-10,y+12,x+20,y+4) end
 love.graphics.pop()
end
function T:draw_skill_fx()
 if self.state~='attack' or self.action~=2 then return end
 local t=self.atk; if t<10 or t>30 then return end
 local _,x=self:char_pose(t,self.actor)
 love.graphics.push('all');love.graphics.setLineWidth(3)
 local strength=math.sin((t-10)/20*math.pi)
 if self.actor.char==2 then
  love.graphics.setColor(.55,.82,1,strength)
  for i=1,3 do love.graphics.line(x+18,300+i*13,x+70+(t%5)*3,295+i*13) end
 elseif self.actor.char==3 then
  love.graphics.setColor(1,.8,.32,strength)
  love.graphics.circle('line',x+35,356,12+(t-10)*1.4)
  for i=1,3 do love.graphics.line(x-22-i*10,344+i*9,x-5-i*10,344+i*9) end
 else
  love.graphics.setColor(1,.7,.77,strength)
  for i=1,5 do local a=i*math.pi*2/5; love.graphics.line(x+36+math.cos(a)*12,330+math.sin(a)*12,x+36+math.cos(a)*28,330+math.sin(a)*28) end
 end
 love.graphics.pop()
end
function T:draw()
 require('backdrop').draw_image(self.G.img[self.tg.bg] or self.G.img.bg_picnic)
 local mx=553+(self.mon_hit_t>0 and math.sin(self.mon_hit_t)*7 or 0)
 if self.state=='enemy' and self.move and self.move[2]=='dash' then mx=mx-math.max(0,math.sin(self.rhythm.clock/self.rhythm.period*math.pi))*26 end
 local h=self.stage==2 and self.tg.h2 or self.tg.h
 local w=Art.width(self.G,self.tg,self.stage,h); if w then mx=math.min(mx,714-w/2) end
 Art.monster(self.G,self.tg,self.stage,mx,388,h,{alpha=self.result=='win' and math.max(0,1-self.fall/30) or 1,hit=self.mon_hit_t>0})
 for _,a in ipairs(self.party) do self:draw_actor(a) end
 self:draw_skill_fx(); self:draw_enemy_fx()
 for _,v in ipairs(self.floats) do UI.fit(v.text,v.x-35,v.y-(50-v.t)*.6,2,v.good and UI.C.green or UI.C.red,70,'center') end
 UI.panel(14,12,360,80,.97)
 UI.fit(L('rpg.round',self.round,L('hunt.difficulty.'..T.DIFFICULTIES[self.difficulty].id)),28,20,1,nil,332,'left')
 -- 行动顺序为真实头像（保持原图比例），当前轮到的头像下画金线。
 for i,a in ipairs(self.order or {}) do
  local x=60+(i-1)*77
  if a.enemy then Art.monster(self.G,self.tg,self.stage,x,79,34)
  else UI.char(self.G.chars[a.char].img,x,79,.16) end
  if i==self.turn then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x-20,82,40,4) end
 end
 UI.panel(390,12,316,80,.97)
 UI.fit(L('rpg.enemy_level',L(self.tg.name),self.enemy.level),404,20,1,nil,288,'center')
 bar(408,53,280,self.hp/self.maxhp,T.STAGE_COLOURS[self.stage])
 UI.fit(L('hunt.stage',self.stage,self.tg.hp2 and 2 or 1),404,68,1,nil,288,'center')
 for i,a in ipairs(self.party) do
  local x=58+(i-1)*112
  UI.fit(L.line(a.char,'name'),x-2,393,1,nil,108,'center')
  bar(x,419,102,a.hp/a.max,a.hp>0 and UI.C.green or UI.C.red)
  for pip=1,3 do love.graphics.setColor(pip<=a.focus and UI.C.yellow or {.55,.55,.55});love.graphics.circle('fill',x+34+(pip-1)*12,434,3) end
 end
 if self.banner_t>0 then
  UI.panel(150,110,420,40,.95)
  UI.fit(L(self.banner),164,118,2,nil,392,'center')
 end
 if self.state=='enemy' then
  UI.panel(14,156,382,69,.96)
  local r=self.rhythm; local x,y=205,179
  love.graphics.setColor(.7,.7,.7); love.graphics.rectangle('fill',42,y-2,326,4)
  local span=145/r.period
  love.graphics.setColor(.7,.88,.78); love.graphics.rectangle('fill',x-r.config.good*span,y-7,r.config.good*span*2,14)
  love.graphics.setColor(1,.83,.4); love.graphics.rectangle('fill',x-r.config.perfect*span,y-7,r.config.perfect*span*2,14)
  love.graphics.setColor(UI.C.ink); love.graphics.rectangle('fill',x-1,y-10,2,20)
  for beat=0,r.remaining-1 do
   local d=(r.at+beat*r.period-r.clock)*span
   if math.abs(d)<155 then love.graphics.setColor(UI.C.red); love.graphics.circle('fill',x+d,y,5) end
  end
  UI.fit(L(self.judge_t>0 and 'hunt.dodge.'..self.judge or 'rpg.action_command'),28,199,1,nil,354,'center')
 elseif self.state=='choose' then
  UI.panel(14,105,370,64,.95)
  UI.fit(L('rpg.turn',L.line(self.actor.char,'name')),28,113,1,nil,342,'center')
  UI.fit(L(self.note or 'rpg.retreat_hint'),28,139,1,nil,342,'center')
 end
 if self.state=='choose' then
  UI.panel(14,440,692,36,.98)
  for i,id in ipairs({'attack','skill','item','escape'}) do
   local x=24+(i-1)*170
   if i==self.sel then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x,446,162,24,4) end
   UI.fit(L('rpg.cmd.'..id),x+6,446,1,nil,150,'center')
  end
 elseif not self.result then
  UI.panel(14,440,692,36,.96)
  UI.fit(L(self.state=='escape' and (self.escape_success and 'rpg.escape_running' or 'rpg.escape_blocked') or self.pursuit and 'rpg.escape_failed' or 'rpg.battle_hint'),28,447,1,nil,664,'center')
 end
 if self.result then
  if self.result=='win' and self.bag_t>30 then Art.bag(553,math.min(384,245+(self.bag_t-30)*5),1) end
  if self.result_f>20 then
   UI.panel(22,106,376,174,.98)
   UI.fit(L(self.result=='win' and 'hunt.win' or self.result=='lose' and 'rpg.defeat' or 'hunt.retreat'),36,114,2,nil,348,'center')
   local r=self.reward_report
   UI.fit(L(self.result=='win' and 'hunt.reward' or 'hunt.no_reward',self.tg.reward),36,150,1,nil,348,'center')
   if r then
    UI.fit(L('rpg.gained',r.xp),36,177,1,nil,348,'center')
    if r.levels>0 then UI.fit(L('rpg.party_level_up'),36,203,1,UI.C.green,348,'center') end
    for i,d in ipairs(r.drops) do UI.fit(L(d.book and 'rpg.drop.book' or 'rpg.drop.item',L('cook.ing.'..d.id)),36,203+i*24,1,UI.C.green,348,'center') end
   elseif self.result=='lose' then UI.fit(L('rpg.sent_home'),36,184,1,nil,348,'center') end
   if self.result_f>T.RESULT_WAIT then
    UI.panel(14,440,692,36,.98); UI.fit(L('back'),28,447,1,nil,664,'center')
   end
  end
 end
end
function T.catalog(G,f,done)
    return {id="bestiary",sel=1,update=function(self,inp)
        if inp.b then done(); Sfx.play('back'); return end
        if inp.up or inp.left then self.sel=(self.sel-2)%#T.TARGETS+1; Sfx.play('move') end
        if inp.down or inp.right then self.sel=self.sel%#T.TARGETS+1; Sfx.play('move') end
    end,draw=function(self)
        UI.image(G.img.bg_home or G.img.bg_picnic,360,240)
        UI.panel(24,18,672,444,0.98)
        UI.fit(L('hunt.book'),44,30,3,nil,632,'center')
        UI.fit(L('hunt.book_progress',T.count(f),#T.TARGETS),44,75,1,nil,632,'center')
        for i,tg in ipairs(T.TARGETS) do
            local y=110+(i-1)*40
            if i==self.sel then
                love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',40,y-2,252,37,6,6)   -- 字形下沿约 y+33：高亮包住整行（final-b，以前字压在高亮下沿）
            end
            UI.fit(L(T.seen(f,tg.id) and tg.name or 'hunt.book_unknown'),52,y+2,2,nil,228,'left')
        end
        local tg=T.TARGETS[self.sel]
        if T.seen(f,tg.id) then
            Art.monster(G,tg,tg.hp2 and 2 or 1,495,235,120)
            UI.fit(L('rpg.enemy_level',L(tg.name),require('rpg').RECOMMENDED[tg.id]),316,242,2,nil,356,'center')
            -- 保留 18px 可读字号，为日英简介预留五行，不挤到页脚。
            UI.text(L('monster.'..tg.id..'.desc'),316,274,1,nil,356,'left')
        else UI.fit(L('hunt.book_locked'),316,229,2,nil,356,'center') end
        local R=require('rpg'); local drop=L('rpg.drop.none'); local loot=R.loot_state(f)
        for _,id in ipairs(R.MATERIAL_ORDER) do local d=R.MATERIALS[id]
            if d.monster==tg.id then drop=L('rpg.catalog.item',L('cook.ing.'..id),d.chance,loot.stock[id]); break end
        end
        UI.fit(T.seen(f,tg.id) and drop or L('hunt.book_note'),44,403,1,nil,632,'center')
        UI.fit(L(R.RECOMMENDED[tg.id]>=24 and 'rpg.catalog.book_all' or 'rpg.catalog.book_hard'),316,378,1,nil,356,'center')
        UI.fit(L('hunt.book_controls'),44,434,1,nil,632,'center')
    end}
end
return T

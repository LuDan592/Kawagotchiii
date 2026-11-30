local M={}
function M.add(add)
 local T,D=require('toubatsu'),require('tests.rpg_driver')
 for difficulty=1,3 do
  local d=difficulty
  add('dodge_menu_'..d,function(c) c.family().hunt_difficulty=d;c.show('place',{place='toubatsu',option=8}) end)
  for _,tg in ipairs(T.TARGETS) do
   local target=tg
   add('dodge_live_'..d..'_'..tg.id,function(c) c.show('hunt',{id=target.id,difficulty=d}) end,
   {frames=4000,live=true,before=function(c) c.input(D.input(c.scene())) end,
    complete=function(c) return c.scene().result=='win' and c.scene().result_f>=75 end,
    verify=function(c) assert(c.scene().result=='win') end})
  end
 end
 for _,status in ipairs({'perfect','good','miss','early'}) do
  local state=status
  add('rpg_feedback_'..state,function(c)
   local s=c.show('hunt',{id='bird',difficulty=3});s.actor={enemy=true};s:start_enemy()
   s.judge,s.judge_t=state,60
   if state=='miss' then s.target.hurt=25;s.target.hp=2 end
  end)
 end
 for _,escape in ipairs({true,false}) do
  add('rpg_escape_'..tostring(escape),function(c)
   local s=c.show('hunt',{id='bug'});s:begin_round();s.rng=function() return escape and 1 or 100 end;s:command(4)
  end,{frames=57,live=true})
 end
 for _,ph in ipairs({'choose','attack','down','lose','win'}) do
  local state=ph
  add('rpg_state_'..state,function(c)
   local s=c.show('hunt',{id='mimic_rabbit'});s:begin_round()
   if state=='attack' then s:command(2);D.tick(s,{},18)
   elseif state=='down' then s.party[1].hp=0;s.party[1].down_t=24
   elseif state=='lose' then for _,a in ipairs(s.party) do a.hp=0;a.down_t=30 end;s:finish('lose');s.result_f=76
   elseif state=='win' then s:finish('win');s.result_f=76;s.reward_report={xp=60,levels=3,drops={{id='truffle',book=true},{id='sweet_crystal'}}} end
  end)
 end
 for _,note in ipairs({'rpg.no_item','rpg.hp_full','rpg.no_focus','rpg.escape_failed'}) do
  local key=note
  add('rpg_note_'..key,function(c)
   local s=c.show('hunt',{id='bug'});s:begin_round();s.note=key
  end)
 end
 for _,note in ipairs({'rpg.need_sleep','rpg.bedtime','rpg.night_hunt','rpg.sent_home','rpg.level_up'}) do
  local key=note
  add('rpg_notice_'..key,function(c) c.show('home');c.toast(key,40) end)
 end
 for char=1,3 do
  add('rpg_normal_attack_'..char,function(c)
   local s=c.show('hunt',{id='bug'});s:begin_round()
   for _,a in ipairs(s.party) do if a.char==char then s.actor=a end end
   s.state='choose';s:command(1)
  end,{char=char})
 end
 for _,tg in ipairs(T.TARGETS) do for index=1,3 do
  local target,move=tg,index
  add('rpg_enemy_move_'..tg.id..'_'..index,function(c)
   local s=c.show('hunt',{id=target.id,difficulty=3});s:begin_round()
   s.enemy_turns=move-1;s:start_enemy()
  end)
 end end
 add('rpg_status_max',function(c)
  for _,p in ipairs(c.family().pets) do local r=require('rpg').state(p);r.level=40;for _,k in ipairs(require('rpg').KINDS) do r.books[k]=3 end end
  c.show('home',{sub='status'})
 end)
 for _,note in ipairs({'read','order','cap','restored','supplied'}) do
  local outcome=note
  add('rpg_shop_result_'..note,function(c)
   local f=c.family();f.pets[f.current].coins=999;f.pets[1].energy=20
   local s=require('rpg_shop').new(c.G,f,f.pets[1],function() end)
   if outcome=='order' then s.tier=2 end
   if outcome=='restored' or outcome=='supplied' then s.tier=4;s.kind=outcome=='restored' and 1 or 4 end
   s:update({a=true});if outcome=='cap' then s:update({a=true}) end
   c.set_scene(s)
  end)
 end
 add('rpg_cook_unlocked',function(c)
  require('rpg').loot_state(c.family()).unlocked.truffle=true
  c.cook('shelf',function(s) for i,id in ipairs(require('cooking').INGREDIENTS) do if id=='truffle' then s.cur=i end end end)
 end)
 add('rpg_cook_locked_notice',function(c) c.cook('shelf',function(s) for i,id in ipairs(require('cooking').INGREDIENTS) do if id=='forest_shroom' then s.cur=i end end;s:update({a=true}) end) end)
 for char=1,3 do for kind=1,5 do for tier=1,4 do
  add('rpg_shop_'..char..'_'..kind..'_'..tier,function(c)
   local f=c.family(); f.pets[f.current].coins=999
   local s=require('rpg_shop').new(c.G,f,f.pets[char],function() end)
   s.kind,s.tier=kind,tier;c.set_scene(s)
  end,{char=char})
 end end end
end
return M

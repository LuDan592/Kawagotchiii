-- 节奏防御仍走原 cx_dodge 时钟，改为只在敌方回合推进。
local T,R,F=require('toubatsu'),require('toubatsu_rhythm'),require('family')
local D=require('tests.rpg_driver');local M={prepare=require('tests.daily_common').prepare}
local function battle(ctx,d)
 local f=F.new(ctx.now()); D.level(f,12)
 local t=T.new(ctx.G,1,T.TARGETS[3],function() end,{family=f,difficulty=d})
 t.actor={enemy=true}; t:start_enemy(); return t
end
function M.check(ctx)
 for d,cfg in ipairs(R.DIFFICULTIES) do
  for _,sign in ipairs({-1,1}) do for _,offset in ipairs({0,cfg.perfect,cfg.perfect+1,cfg.good,cfg.good+1}) do
   local expected=offset<=cfg.perfect and 'perfect' or offset<=cfg.good and 'good' or 'miss'
   assert(R.grade(sign*offset,d)==expected)
  end end
  -- 一级角色没有成长窗口加成，边界由真实敌方回合验证。
  for _,offset in ipairs({0,cfg.perfect,cfg.perfect+1,cfg.good,cfg.good+1}) do
   local t=battle(ctx,d); local r=t.rhythm; r.config.perfect=cfg.perfect;r.config.good=cfg.good
   local hp=t.target.hp
   while r.clock<r.at+offset-1 do D.tick(t) end
   D.tick(t,{b=true})
   while t.judge_t==0 do D.tick(t) end
   if offset<=cfg.perfect then assert(t.target.hp==hp and t.target.bonus)
   elseif offset<=cfg.good then assert(t.target.hp<hp and t.judge=='good')
   else assert(t.target.hp<hp and t.judge=='miss') end
  end
 end
 for _,key in ipairs({'left','right','b','a'}) do
  local t=battle(ctx,2); t.rhythm.clock=t.rhythm.at-1; D.tick(t,{[key]=true});assert(t.judge=='perfect')
 end
 local spam=battle(ctx,3); local r=spam.rhythm
 while r.clock<r.at-r.period do D.tick(spam) end
 local hp=spam.target.hp; D.tick(spam,{b=true},r.period+r.config.good+2)
 assert(spam.target.hp<hp,'One attempt per beat: holding/spam cannot auto-perfect')
 local t=battle(ctx,2);t.state='choose';local clock=t.rhythm.clock
 D.tick(t,{},50);assert(t.rhythm.clock==clock,'Menu freezes action command clock')
 local Touch=require('toubatsu_touch')
 for i,b in ipairs(Touch.buttons) do assert(Touch.key(24+(i-1)*136+50,459,720,480)==b.key) end
 assert(F.migrate({hunt_difficulty=3},0).hunt_difficulty==3)
 for _,bad in ipairs({0,4,1.5,'bad',false}) do assert(F.migrate({hunt_difficulty=bad},0).hunt_difficulty==1) end
 ctx.log('dodge timing boundaries / per-beat attempt / four input buttons / round clock freeze / difficulty save=OK')
end
function M.new(ctx)
 M.check(ctx)
 local n,t,paused=0,nil,nil
 return {before=function()
  n=n+1
  if n==1 then t=battle(ctx,2);ctx.set_scene(t) end
  if n==8 then t.rhythm.clock=t.rhythm.at-1; love.keypressed('x','x',false) end
  if n==9 then assert(t.judge=='perfect');love.keyreleased('x') end
  if n==15 then t:start_enemy();t.judge=nil;t.judge_t=0;t.rhythm.clock=t.rhythm.at-1; love.gamepadpressed({getID=function() return 7 end},'dpleft') end
  if n==16 then assert(t.judge=='perfect');love.gamepadreleased({getID=function() return 7 end},'dpleft') end
  if n==18 then
   t:start_enemy();t.judge=nil;t.judge_t=0;t.rhythm.clock=t.rhythm.at-1
   local sw,sh=love.graphics.getDimensions();local scale=math.min(sw/720,sh/480)
   love.touchpressed(1,(sw-720*scale)/2+320*scale,(sh-480*scale)/2+459*scale)
  end
  if n==19 then assert(t.judge=='perfect' and t.rhythm.judged,'Actual scaled touch callback guards on beat') end
  if n==22 then paused=t.rhythm.clock;ctx.press('start') end
  if n==40 then assert(t.rhythm.clock==paused);ctx.press('start') end
  if n==60 then ctx.log('dodge actual keyboard/gamepad/touch and pause/resume=OK');ctx.finish(0) end
 end,after_draw=function() if n==12 then ctx.shot('rpg_action_command') end end}
end
return M

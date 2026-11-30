local F,P,Time=require('family'),require('pet'),require('daytime')
local M={}
local function at(day,h,m) return os.time({year=2026,month=10,day=day,hour=h,min=m or 0}) end
function M.run(ctx)
 for _,h in ipairs({19,20,21,22,23,0,1,2,3,4,5}) do assert(not Time.hunt_allowed(at(26,h))) end
 for _,h in ipairs({6,7,12,18}) do assert(Time.hunt_allowed(at(26,h))) end
 local f=F.new(at(26,21,59)); F.advance(f,at(26,22))
 for _,p in ipairs(f.pets) do assert(p.sleeping) end
 assert(F.toggle_sleep(f,at(26,22)) and F.all_asleep(f),'Cannot wake at bedtime')
 F.advance(f,at(27,6)); for _,p in ipairs(f.pets) do assert(not p.sleeping and p.energy==100) end
 local offline=F.new(at(24,12)); local online=F.new(at(24,12))
 for t=at(24,12)+600,at(27,7),600 do F.advance(online,t) end
 F.advance(offline,at(27,7))
 for i,p in ipairs(offline.pets) do assert(not p.sleeping and math.abs(p.energy-online.pets[i].energy)<.01,'Offline sleep schedule') end
 local p=P.new(1,at(26,12)); p.energy=0;p.needs_rest=true; p.sleeping=true
 P.advance(p,at(26,14)); assert(not p.needs_rest and p.energy>30,'Manual sleep restores exhaustion')
 local dst=os.time({year=2026,month=9,day=26,hour=22})
 local pd=P.new(1,dst); pd.energy=0
 local morning=os.time({year=2026,month=9,day=27,hour=6})
 P.advance(pd,morning); assert(not pd.sleeping and pd.energy==100,'Calendar boundary crosses DST correctly')
 -- 压力测试通过日历跳次日，夏令时开始/结束都必须是本地06:00，再由真实作息自动醒。
 for _,date in ipairs({{2026,9,26},{2027,4,3}}) do
  local night=os.time({year=date[1],month=date[2],day=date[3],hour=22})
  local next_morning=require('tests.playbot_stress').next_morning(night)
  assert(next_morning==os.time({year=date[1],month=date[2],day=date[3]+1,hour=6}),'Stress clock must infer target DST')
  assert(os.date('*t',next_morning).hour==6,'Stress clock lands at local 06:00')
  local family=F.new(night); F.advance(family,next_morning)
  for _,p in ipairs(family.pets) do assert(not p.sleeping and p.energy==100,'DST morning wakes full family') end
 end
 ctx.log('stress next morning / DST start and end / real family wake=OK')
 ctx.log('rpg 19:00 departure gate / 22:00 sleep / 06:00 full-energy wake / offline 48h cap schedule=OK')
end
return M

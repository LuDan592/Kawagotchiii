local M={}
function M.input(t,guard)
 if t.result then return {} end -- 布局必须完整观察结算；退出由调用方按 A。
 if t.state=='choose' then
  local wanted=t.actor.focus>0 and 2 or 1
  return t.sel==wanted and {a=true} or {right=true}
 end
 if guard~=false and t.state=='enemy' and t.rhythm.clock+1==t.rhythm.at then return {b=true} end
 return {}
end
function M.tick(t,inp,n)
 for _=1,n or 1 do t:update(inp or {}); t:animate(1/60) end
end
function M.fight(t,guard)
 for n=1,12000 do M.tick(t,M.input(t,guard)); if t.result then return t.result,n end end
 error('Battle softlock: '..t.state)
end
function M.level(f,n)
 for _,p in ipairs(f.pets) do p.stats.rpg={level=n}; p.energy=100; p.sleeping=false; p.needs_rest=nil end
end
return M

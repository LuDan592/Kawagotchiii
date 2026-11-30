-- 共用的秒制补间，不依赖逻辑帧或刷新率。
local M = {}
function M.clamp(t) return math.max(0, math.min(1, t)) end
function M.inout(t) t=M.clamp(t); return t*t*(3-2*t) end
function M.out(t) t=1-M.clamp(t); return 1-t*t*t end
function M.lerp(a,b,t) return a+(b-a)*t end
function M.follow(a,b,rate,dt) return M.lerp(a,b,1-math.exp(-rate*dt)) end
function M.jump(t, duration, height)
    local p = M.clamp(t/duration)
    -- 2026-11-02 作者「吉伊有时候突然变扁」：跳只用上下位移，形状不变
    return -height*math.sin(math.pi*p)^2, 1, 1
end
return M

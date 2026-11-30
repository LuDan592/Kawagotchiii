-- 服装「程序动作」（B 方案）：服装没有某个动作的真帧时，用站立图整体做动作。
-- 只做整体平移（整数像素），不缩放、不旋转：脸和身体永远是站立图原样。
-- 记忆 chiikawa-face-rules 第 11、27 条：缺图时不准用程序把角色压扁/拉宽，角色不准变扁（11-06 质检去掉了原型里的 squash）。
-- 返回的 dx/dy 是屏幕像素；sx/sy 恒为 1（保留字段给调用方）。
local P = {}
local function ease(k) k = math.max(0, math.min(1, k)); return k*k*(3-2*k) end
local function round(x) return math.floor(x + 0.5) end

-- 走：两步一个左右摆（±1px）+ 每步轻弹 2px
function P.walk(gait, stride, face)
    local b = math.abs(math.sin(gait))
    return { dx = round(math.sin(gait/2)*1.2*stride), dy = -round(b*2*stride), sx = 1, sy = 1 }
end
-- 跑：弹得更高更快 + 整体向前平移 2px 代替前倾
function P.run(gait, stride, face)
    local b = math.abs(math.sin(gait))
    return { dx = round(face*2*stride + math.sin(gait/2)*1.0*stride), dy = -round(b*4*stride), sx = 1, sy = 1 }
end
-- 坐：约 0.35 秒下沉 2px，之后静止
function P.sit(age)
    return { dx = 0, dy = round(2*ease(age/0.35)), sx = 1, sy = 1 }
end
-- 跳（0.9 秒一轮）：原地小蹲 1px → 抛物线跳起 → 落地
function P.hop(age, height)
    local T, H = 0.9, height or 16
    local u = (age % T) / T
    local dy = 0
    if u < 0.18 then dy = round(ease(u/0.18))                       -- 蓄力：往下沉 1px
    elseif u < 0.72 then local p = (u-0.18)/0.54; dy = -round(H*4*p*(1-p))
    end
    return { dx = 0, dy = dy, sx = 1, sy = 1 }
end
return P

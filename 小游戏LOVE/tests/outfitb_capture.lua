-- B 方案取证：只让乌萨奇穿指定服装，依次做 走/跑/坐/跳 各 90 帧（30fps），逐帧存图 + 记录位置。
-- 用法：CHII_TEST=roam CHII_ROAM_CAPTURE=1 CHII_OUTFITB=<服装id> CHII_SHOTS=<目录> love 小游戏LOVE
local Activities = require("activities")
local M = {}; M.__index = M
-- 乌萨奇没有「坐」类活动：借 proud 的动画名，motion 改成 sit，只为演示坐的程序动作
local function copy(d, motion) local t = {}; for k, v in pairs(d) do t[k] = v end; t.motion = motion; t.duration = { 99, 99 }; return t end
local DEMO = { sit = copy(Activities.find(3, "proud"), "sit"), hop = copy(Activities.find(3, "spin"), "hop") }
local SEG = { "walk", "run", "sit", "hop" }
local LEN = 90
function M.new(ctx)
    local csv = assert(io.open(ctx.shots .. "/outfitb.csv", "w"))
    csv:write("frame,action,x,y,dx,dy,sx,sy\n")
    return setmetatable({ ctx = ctx, n = 0, csv = csv }, M)
end
function M:after_draw()
    local ctx, r = self.ctx, self.ctx.G.roam
    local s = r.actors[3]
    for i, o in ipairs(r.actors) do if i ~= 3 then r:wait(o); o.timer = 99; o.x = -400 end end
    r.duos = {}; s.duo = nil
    local seg = SEG[math.floor(self.n / LEN) + 1]
    local k = self.n % LEN
    if not seg then
        self.csv:close(); ctx.log("outfitb capture done " .. self.n .. " frames"); ctx.finish(0); return
    end
    local lo, hi = r:limits(s)
    if k == 0 then
        r:wait(s); s.timer = 99; s.y = (r.area.y1 + r.area.y2) / 2
        if seg == "walk" or seg == "run" then
            s.x = (lo + hi) / 2 - 90; s.activity = DEMO.sit; r:travel(s, (lo + hi) / 2 + 90, s.y, seg == "run"); self.dir = 1
        elseif seg == "sit" then
            s.x = (lo + hi) / 2; r:start(s, DEMO.sit); s.loop = 99
        else
            s.x = (lo + hi) / 2; r:start(s, DEMO.hop); s.loop = 99
        end
    end
    s.timer = 99
    if (seg == "walk" or seg == "run") and s.state ~= "walk" and s.state ~= "run" then   -- 走到头：掉头继续
        self.dir = -(self.dir or 1)
        r:wait(s); s.timer = 99; s.activity = DEMO.sit
        r:travel(s, self.dir > 0 and (lo + hi) / 2 + 90 or (lo + hi) / 2 - 90, s.y, seg == "run")
    end
    local m = r:motion(s)
    local x, y = r:screen_position(s)
    self.csv:write(string.format("%d,%s,%.2f,%.2f,%.2f,%.2f,%.4f,%.4f\n", self.n, seg, x, y, m.dx or 0, m.dy or 0, m.sx or 1, m.sy or 1))
    self.ctx.shot(string.format("frame_%04d", self.n))
    self.n = self.n + 1
end
return M

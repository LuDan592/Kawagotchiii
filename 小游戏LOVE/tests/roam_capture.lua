-- 原资源、原 Home.draw、原活动调度器：20 秒 / 30 fps，无测试占位图。
local M={}; M.__index=M
local function quote(s) return "'"..s:gsub("'","'\\''").."'" end
function M.new(ctx)
    local csv=assert(io.open(ctx.shots.."/trajectory.csv","w"))
    csv:write("frame,seconds,character,state,activity,phase,x,y,scale_x,duo\n")
    return setmetatable({ctx=ctx,n=0,csv=csv,previous={},max_step=0},M)
end
-- CHII_WALK_ONLY=<1..3>：只看这一只在家左右来回走（另两只站到两边不动），用来验收走路动画（E9）。
local function walk_only(r,id,first)
    if not r.area then return end
    local a,side=r.area,0
    for i,s in ipairs(r.actors) do
        if i~=id then
            if first then s.duo=nil
                -- 第一帧（还没记录位置）把另两只放到两头，让出中间的走道
                r:wait(s); side=side+1
                s.x=side==1 and math.max(a.x1,a.left+s.radius) or math.min(a.x2,a.right-s.radius)
            end
            if s.state=="idle" and not s.duo then s.timer=99 end
        end
    end
    if first then r.duos={}; r:wait(r.actors[id]); r.actors[id].x=(a.x1+a.x2)/2 end
    local s=r.actors[id]
    if s.duo or (s.activity and s.state~="walk") then return end
    s.activity,s.running=nil,nil
    local lo,hi=r:limits(s)
    local L,R=lo+10,hi-10
    if s.state~="walk" or math.abs(s.x-s.tx)<10 then
        local to=(s.state~="walk" and (s.x<(L+R)/2 and R or L)) or (s.tx>=(L+R)/2 and L or R)
        r:travel(s,to,s.y,false)
    end
end
function M:after_draw()
    self.n=self.n+1
    local r=self.ctx.G.roam
    local only=tonumber(os.getenv("CHII_WALK_ONLY") or "")
    if only then walk_only(r,only,self.n==1) end
    require("tests.roam").bounds(r)
    for i,s in ipairs(r.actors) do
        local m,flip=r:motion(s)
        assert(math.abs(flip*m.sx)>=0.35,"No side-on frames in capture")
        local x,y=r:screen_position(s)
        local prev=self.previous[i]
        if prev then
            local step=math.sqrt((x-prev[1])^2+(y-prev[2])^2)
            self.max_step=math.max(step,self.max_step)
            assert(step<6,"No teleports in actual rendered capture")
        end
        self.previous[i]={x,y}
        self.csv:write(string.format("%d,%.6f,%d,%s,%s,%s,%.4f,%.4f,%.4f,%s\n",self.n,self.n/30,
            i,s.state,s.activity and s.activity.id or "idle",s.duo and s.duo.phase or s.phase,s.x,s.y,
            flip*m.sx,s.duo and s.duo.activity.id or ""))
    end
    self.ctx.shot(string.format("frame_%04d",self.n))
    if self.n==600 then
        self.csv:close()
        self.ctx.log(string.format("real art capture 600 frames / 30 fps / 20 seconds; max render step=%.4f px; duos=%d",self.max_step,r.stats.duos))
        local cmd=quote(os.getenv("CHII_FFMPEG") or "ffmpeg").." -y -loglevel error -framerate 30 -start_number 1 -i "
            ..quote(self.ctx.shots.."/frame_%04d.png").." -frames:v 600 -c:v libx264 -crf 18 -pix_fmt yuv420p -movflags +faststart "
            ..quote(self.ctx.shots.."/roam.mp4")
        assert(os.execute(cmd)==0,"Encode roam.mp4")
        self.ctx.finish(0)
    end
end
return M

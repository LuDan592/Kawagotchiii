-- 每次 update 恰好 1/60 秒，每次 draw 之后截图；不会复制上一逻辑帧的 canvas。
local Anim = require("anim")
local M = {}
M.__index = M
local function quote(s) return "'"..s:gsub("'","'\\''").."'" end
function M.prepare(path)
    assert(os.execute("mkdir -p "..quote(path)) == 0,"Create smooth capture directory")
end
function M.new(ctx)
    M.prepare(ctx.shots)
    local csv=assert(io.open(ctx.shots.."/trajectory.csv","w"))
    csv:write("frame,seconds,character,state,action,sprite_frame,x,y,render_x,render_y,step_px,flip,scale_x,scale_y\n")
    return setmetatable({ctx=ctx,csv=csv,n=0,previous={},max_ground=0,max_render=0,
        max_walk=0,walk_samples=0,meal_frames={},meal_started=false,meal_done=false},M)
end
function M:before()
    self.n=self.n+1
    self.ready=true
    -- 6 秒时通过真实家里菜单喂一次包子。
    if not os.getenv("CHII_WEAR") and (self.n == 360 or self.n == 361) then self.ctx.press("a") end
end
function M:after_draw()
    if not self.ready then return end
    self.ready=false
    local ctx=self.ctx
    require("tests.roam").bounds(ctx.G.roam)
    for i,s in ipairs(ctx.G.roam.actors) do
        local a=ctx.G.anims[i]
        local x,y=ctx.G.roam:screen_position(s)
        local prev=self.previous[i]
        local step,ground=0,0
        if prev then
            step=math.sqrt((x-prev.x)^2+(y-prev.y)^2)
            ground=math.sqrt((s.x-prev.gx)^2+(s.y-prev.gy)^2)
            self.max_render=math.max(self.max_render,step)
            self.max_ground=math.max(self.max_ground,ground)
            if s.state == "walk" or prev.state == "walk" then
                self.max_walk=math.max(self.max_walk,step)
                self.walk_samples=self.walk_samples+1
                assert(step<6,"Walk jumped >= 6 px at frame "..self.n.." character "..i)
            end
            assert(step<6,"Home motion jumped >= 6 px at frame "..self.n.." character "..i)
        end
        self.previous[i]={x=x,y=y,gx=s.x,gy=s.y,state=s.state}
        local motion,flip=ctx.G.roam:motion(s)
        self.csv:write(string.format("%d,%.6f,%d,%s,%s,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f\n",
            self.n,self.n/60,i,s.state,a.action,a.index,s.x,s.y,x,y,step,flip,motion.sx,motion.sy))
        if i == ctx.family.current and a.action == "eat" then
            self.meal_started=true
            self.meal_frames[a.index]=true
        end
    end
    if self.meal_started and not ctx.G.meal_t[ctx.family.current] then self.meal_done=true end
    ctx.shot(string.format("frame_%04d",self.n))
    if os.getenv("CHII_WEAR") and self.n == (tonumber(os.getenv("CHII_FRAMES")) or 600) then
        -- 展示录像（穿指定服装）：不做进食断言，只留逐帧图，由外部 ffmpeg 抽帧合成
        self.csv:close()
        ctx.log("wear capture frames="..self.n.." wear="..os.getenv("CHII_WEAR"))
        ctx.finish(0)
        return
    end
    if not os.getenv("CHII_WEAR") and self.n == 600 then
        self.csv:close()
        assert(self.walk_samples>60 and self.max_walk>0,"Capture must contain actual walking")
        assert(self.meal_started and self.meal_done,"One complete home meal")
        for i=1,#ctx.G.chars[ctx.family.current].anim.eat.frames do
            assert(self.meal_frames[i],"Meal frame not captured: "..i)
        end
        assert(ctx.G.reaction_counts[ctx.family.current].meal == 1,"One meal completion reaction")
        ctx.log(string.format("smooth 600 frames/60 fps/10 seconds/full meal=OK; walk_samples=%d",self.walk_samples))
        ctx.log(string.format("max ground delta=%.4f px; max rendered delta=%.4f px; max walk delta=%.4f px (<6)",
            self.max_ground,self.max_render,self.max_walk))
        local output=ctx.shots.."/smooth.mp4"
        local command=quote(os.getenv("CHII_FFMPEG") or "ffmpeg")
            .." -y -loglevel error -framerate 60 -start_number 1 -i "..quote(ctx.shots.."/frame_%04d.png")
            .." -frames:v 600 -c:v libx264 -crf 18 -pix_fmt yuv420p -movflags +faststart "..quote(output)
        assert(os.execute(command) == 0,"FFmpeg smooth.mp4 encode")
        ctx.log("ffmpeg 60 fps H.264 MP4=OK: "..output)
        ctx.finish(0)
    end
end
return M

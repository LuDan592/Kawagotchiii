local Textures = require("textures")
-- 活动调度器：选活动 → 缓动走到位置 → 开始/循环/结束 → 分开。
-- 脚底中心坐标；窄场景保留横向顺序，只与相邻的空闲朋友会合，不穿过第三人。
local L, Voice, UI = require("lang"), require("voice"), require("ui")
local Motion, Particles = require("motion"), require("particles")
local Activities, Anim = require("activities"), require("anim")
local Sfx=require("sfx")
local Pet,Interact=require("pet"),require("interact")
local Roam = {}
-- 测试按固定剧本运行，随机双人活动只在专项显式开启。
Roam.duos_enabled = os.getenv("CHII_TEST") == nil
Roam.__index = Roam
Roam.areas = {
    -- 家：三个家各自的站位带在 homes.lua，Homes.apply 每天把当天的家装进 home/home_guest（这里只是启动前的默认＝吉伊的家）
    home = require("homes").list[1].area,   -- y2≤370：脚下名字不被底部菜单（y=410）切掉
    home_guest = require("homes").list[1].guest,
    -- 地图背景跟着所选地点换，野餐图前景有桌子：统一站在桌沿后一条浅带里（脚被桌子挡住）
    map = { x1=378, x2=666, y1=354, y2=362, scale=0.58, left=330, right=712 },
    map_shop = { x1=340, x2=584, y1=430, y2=438, scale=0.58, left=288, right=628 },
    map_guest = { x1=330, x2=630, y1=350, y2=354, scale=0.5, left=330, right=630 },
    map_shop_guest = { x1=288, x2=588, y1=430, y2=438, scale=0.5, left=288, right=588 },
    work = { x1=64, x2=340, y1=350, y2=402, scale=0.65, left=16, right=392 },
    toubatsu = { x1=64, x2=340, y1=350, y2=402, scale=0.65, left=16, right=392 },
    ramen = { x1=64, x2=340, y1=356, y2=402, scale=0.65, left=16, right=392 },
    -- 手作店左边有陈列桌（桌腿到 y≈436）：站在桌子前面的地板上，不站进桌子里
    -- 手作店：站在左陈列桌（x<137）右边的空地上，脚 y≈410（底部操作条 y=430 以上，名字不被盖），
    -- 右边到店员前为止（2026-10-24 作者：小八被挤到最左边、被篮子和画面边挡住）
    shop = { x1=130, x2=410, y1=394, y2=400, scale=0.65, left=80, right=470 },   -- 名字底边 ≤429，不进底部操作条（y≥430）
    books = { x1=64, x2=340, y1=350, y2=356, scale=0.65, left=16, right=392 },   -- 野餐图：站桌后；桌只藏脚底，宽衣摆也不过度遮挡（B1）
    rest = { x1=64, x2=340, y1=350, y2=356, scale=0.65, left=16, right=392 },
    cafe = { x1=64, x2=340, y1=400, y2=406, scale=0.65, left=16, right=392 },     -- 11-03 拜访地点：三只站左半边，朋友在右
    rice = { x1=64, x2=340, y1=400, y2=406, scale=0.65, left=16, right=392 },
    sento = { x1=64, x2=340, y1=400, y2=406, scale=0.65, left=16, right=392 },
    meadow = { x1=64, x2=340, y1=372, y2=402, scale=0.65, left=16, right=392 },   -- 原っぱ（bg_forest 草地，没有前景家具）
    kitchen = { x1=64, x2=340, y1=372, y2=402, scale=0.65, left=16, right=392 },   -- g4 野外厨房：前景是空草地，站野餐垫前
}
-- 三个家的站位带也按 home_<id> / home_<id>_guest 登记（测试逐个家跑漫游；游戏里用 home/home_guest）
for _,h in ipairs(require("homes").list) do Roam.areas["home_"..h.id],Roam.areas["home_"..h.id.."_guest"]=h.area,h.guest end
local WALK = { 23, 34, 49 }
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function length(x,y) return math.sqrt(x*x+y*y) end
local function moving(s) return s.state=="walk" or s.state=="run" end
local function idle(s) return s.state=="idle" and not s.locked and not s.duo and not s.scn end
local function phase(def,age,loop)
    if age<def.start then return "start",age end
    if age<def.start+loop then return "loop",age-def.start end
    return "finish",age-def.start-loop
end

function Roam.new(G,family,rng)
    local self=setmetatable({G=G,family=family,actors={},rng=rng or love.math.random,
        particles=Particles.new(),duos={},social_t=0,stats={duos=0,completed=0,duo_ids={}}},Roam)
    for i=1,3 do
        self.actors[i]={id=i,state="idle",face=1,vx=0,vy=0,age=0,cooldown=0,scare_cooldown=0,
            stride=0,gait=0,stop_t=1,dust=0,stats={distance=0,talks=0,runs=0,shouts=0,visits=0,
            scares=0,activities={},completed=0}}
    end
    return self
end
function Roam:wait(s)
    if moving(s) then
        s.stop_t,s.stop_face=0,s.face
        s.stop_amount=math.min(1,length(s.vx,s.vy)/self:speed(s))
    end
    s.state,s.age,s.vx,s.vy,s.activity,s.duo,s.scn="idle",0,0,0,nil,nil,nil
    s.running,s.loop=nil,nil
    s.timer=0.8+self.rng()*1.2
    s.phase,s.phase_t,s.face="loop",0,1
end
function Roam:set_area(key)
    if self.area_key==key then return end
    self.area_key,self.area=key,assert(Roam.areas[key])
    self.particles,self.duos,self.social_t=Particles.new(),{},0
    self.scene,self.scene_cd=nil,20   -- 换场景：互动清掉，进家 20 秒后才可能开始第一个
    local a=self.area
    for i,s in ipairs(self.actors) do
        local c,width,height=self.G.chars[i],0,0
        local function measure(img) width=math.max(width,img:getWidth()); height=math.max(height,img:getHeight()) end
        for _,action in ipairs({"idle","walk","run","eat","ramen","contest"}) do
            -- 活动、横躺睡眠适配原占地，不让大画布改变整条通道。
            for _,img in ipairs(c.anim[action].frames) do measure(img) end
        end
        -- 半径取全部衣服里最宽的；大闸蟹太宽，封顶，别让没穿的衣服撑大所有场景的站位
        for _,img in pairs(c.outfit or {}) do width=math.max(width,math.min(img:getWidth(),160)); height=math.max(height,img:getHeight()) end
        s.radius,s.height=width*a.scale/2+8,height*a.scale
        s.y=a.y1+(a.y2-a.y1)*(i==2 and 0.35 or 0.7)
        s.face,s.bubble,s.stride,s.stop_t,s.offset=1,nil,0,1,nil
        s.last_activity,s.depart=nil,nil
        self:wait(s)
    end
    -- 场景入口选站位顺序；五种组合均可能成为邻居，无需挤过中间的朋友。
    local order={1,2,3}
    for i=3,2,-1 do local j=math.floor(self.rng()*i)+1; order[i],order[j]=order[j],order[i] end
    local one,two,three=self.actors[order[1]],self.actors[order[2]],self.actors[order[3]]
    local gap12,gap23=one.radius+two.radius+4,two.radius+three.radius+4
    local lo=math.max(a.x1,a.left+one.radius)
    local hi=math.min(a.x2,a.right-three.radius)
    -- 大闸蟹这类宽衣服三只同穿时站不下：挨近一点也不能崩
    local room=gap12+gap23
    if hi-lo<room then local k=(hi-lo)/room; gap12,gap23=gap12*k,gap23*k end
    local slack=math.max(0,hi-lo-gap12-gap23)
    one.x=lo+slack*0.15
    two.x=one.x+gap12+slack*0.35
    three.x=two.x+gap23+slack*0.35    if self.after_area then self:after_area(key) end
end
function Roam:noise(x,y,radius)
    local c=self.actors[1]
    if length(c.x-x,c.y-y)<(radius or 300) then self:scare(1) end
end
function Roam:voice(i,key,priority)
    local s,p=self.actors[i],self.family.pets[i]
    if p.sleeping or (not priority and (s.cooldown>0 or Voice.busy(L.characters[i]))) then return end
    local _,duration=Voice.play(L.characters[i],key,priority)
    -- 保留事件元数据给节日/回应测试，绘制从不显示头顶文字。
    s.bubble={key=L.voice_line(i,key),t=math.max(2.2,duration or 0)}
    s.cooldown=Activities.poor(p) and 16 or (i==3 and 3.8 or 6)
    s.stats.talks=s.stats.talks+1
    if i==3 and L.usagi_shout[key] then
        s.stats.shouts=s.stats.shouts+1
        if self.rng()<0.5 then self:noise(s.x,s.y,(self.area_key=="home" or self.area_key=="home_guest") and 520 or 300) end
    end
    return s.bubble.key
end
function Roam:say(i,event,priority) return self:voice(i,L.voice_key(i,event,self.rng),priority) end
function Roam:scare(i)
    local s,p=self.actors[i],self.family.pets[i]
    if p.sleeping or s.locked or s.duo or s.scare_cooldown>0 then return end
    s.scare_cooldown=8
    Sfx.play("scared")
    s.stats.scares=s.stats.scares+1
    self:start(s,Activities.find(i,"shiver"))
end
function Roam:limits(s)
    local a=self.area
    local lo,hi=math.max(a.x1,a.left+s.radius),math.min(a.x2,a.right-s.radius)
    for _,o in ipairs(self.actors) do
        if o~=s then
            local gap=s.radius+o.radius+4
            if o.x<s.x then lo=math.max(lo,o.x+gap) else hi=math.min(hi,o.x-gap) end
        end
    end
    return lo,hi
end
function Roam:speed(s)
    return WALK[s.id]*(s.state=="run" and 2.5 or 1)*(Activities.poor(self.family.pets[s.id]) and 0.4 or 1)
end
function Roam:travel(s,x,y,run)
    s.tx,s.ty=x,y
    s.state=run and "run" or "walk"
    s.age,s.travel_age=0,0
end
function Roam:choose(s,p)
    local def=Activities.choose(s.id,p,self.rng,s.last_activity,self:dress_rule(s.id))
    s.activity,s.loop,s.cue,s.phase,s.phase_t=def,def.duration[1]+self.rng()*(def.duration[2]-def.duration[1]),1,"start",0
    local lo,hi=self:limits(s)
    local x=lo+self.rng()*math.max(0,hi-lo)
    if s.depart then
        -- 双人结束各走向可用空间的外侧，再开始下一项生活活动。
        x=s.depart<0 and lo or hi
        s.depart=nil
    end
    self:travel(s,x,self.area.y1+self.rng()*(self.area.y2-self.area.y1),false)
end
function Roam:cues(owner,age)
    local cues=owner.activity.voices
    while cues[owner.cue] and age>=cues[owner.cue].at do
        local cue=cues[owner.cue]
        owner.cue=owner.cue+1 -- 喊声可能触发另一人的活动，先推进游标。
        local who=cue.char or owner.id
        self:voice(who,L.voice_cue(who,cue.key,self.rng),true)
        if cue.noise then
            local source=self.actors[cue.char or owner.id]
            self:noise(source.x,source.y,cue.noise)
        end
    end
end
function Roam:start(s,def)
    -- 会合/走路途中可能跨午夜换装；强制入口也遵守相同约束。
    if not Activities.allowed(def or s.activity,self:dress_rule(s.id)) then self:wait(s); return false end
    local changed=def and def~=s.activity
    def=def or s.activity
    s.activity,s.loop=def,not changed and s.loop or def.duration[1]+self.rng()*(def.duration[2]-def.duration[1])
    s.running=nil
    s.state,s.age,s.vx,s.vy,s.cue=def.id=="shiver" and "scared" or "activity",0,0,0,1
    s.phase,s.phase_t,s.face="start",0,1
    s.stats.activities[def.id]=(s.stats.activities[def.id] or 0)+1
    s.last_activity=def.id
    if def.motion=="run" then
        s.running=true
        s.stats.runs=s.stats.runs+1
        self:run_target(s)
    end
    self:cues(s,0)
end
function Roam:run_target(s)
    local lo,hi=self:limits(s)
    local x=(s.run_dir or 1)>0 and hi or lo
    if math.abs(s.x-x)<3 then s.run_dir=-(s.run_dir or 1); x=s.run_dir>0 and hi or lo end
    s.tx,s.ty=x,clamp(s.y,self.area.y1,self.area.y2)
    s.state="run"
end
function Roam:adjacent(a,b)
    for _,o in ipairs(self.actors) do
        if o~=a and o~=b and o.x>math.min(a.x,b.x) and o.x<math.max(a.x,b.x) then return false end
    end
    return true
end
function Roam:try_duo(def)
    local a,b=self.actors[def.members[1]],self.actors[def.members[2]]
    if not Activities.allowed(def,self:dress_rule2(a.id,b.id)) then return false end
    if not idle(a) or not idle(b) or not self:adjacent(a,b) then return false end
    if def.active and (Activities.poor(self.family.pets[a.id]) or Activities.poor(self.family.pets[b.id])) then return false end
    local left,right=a.x<b.x and a or b,a.x<b.x and b or a
    local lo,hi=self:limits(left)
    -- 忽略搭档的旧位置，保留第三人和面板边界；两人一起让出会合空间。
    lo=math.max(self.area.x1,self.area.left+left.radius)
    hi=math.min(self.area.x2,self.area.right-right.radius)
    for _,o in ipairs(self.actors) do
        if o~=a and o~=b then
            if o.x<left.x then lo=math.max(lo,o.x+o.radius+left.radius+4)
            else hi=math.min(hi,o.x-o.radius-right.radius-4) end
        end
    end
    local gap=left.radius+right.radius+10
    if hi-lo<gap then return false end
    local lx=clamp(a==left and a.x or a.x-gap,lo,hi-gap)
    local y=clamp((a.y+b.y)/2,self.area.y1,self.area.y2)
    local d={activity=def,members={a,b},left=left,right=right,state="meeting",age=0,cue=1,
        loop=def.duration[1]+self.rng()*(def.duration[2]-def.duration[1]),initiator=a.id}
    self.duos[#self.duos+1]=d
    for _,s in ipairs(d.members) do s.duo,s.activity=d,def; self:travel(s,s==left and lx or lx+gap,y,false) end
    return true
end
function Roam:end_duo(d,completed)
    for _,s in ipairs(d.members) do
        self:wait(s)
        s.depart=s==d.left and -1 or 1
        s.timer=0.1+self.rng()*0.3
    end
    d.done=true
    if completed then self.stats.completed=self.stats.completed+1 end
end
function Roam:step_duos(dt)
    for _,d in ipairs(self.duos) do
        local a,b=unpack(d.members)
        if a.locked or b.locked or not Activities.allowed(d.activity,self:dress_rule2(a.id,b.id)) then self:end_duo(d,false)
        elseif d.state=="meeting" then
            d.age=d.age+dt
            if not moving(a) and not moving(b) then
                d.state,d.age,d.phase,d.phase_t="playing",0,"start",0
                self.stats.duos=self.stats.duos+1
                self.stats.duo_ids[d.activity.id]=(self.stats.duo_ids[d.activity.id] or 0)+1
                -- 并排后朝搭档微侧（正面微侧图翻转即可，不画侧面）
                for _,s in ipairs(d.members) do s.state,s.age,s.face="duo",0,s==d.left and 1 or -1; s.stats.visits=s.stats.visits+1 end
                self:cues(d,0)
            elseif d.age>16 then self:end_duo(d,false) end
        else
            d.age=d.age+dt
            d.phase,d.phase_t=phase(d.activity,d.age,d.loop)
            self:cues(d,d.age)
            if d.age>=d.activity.start+d.loop+d.activity.finish then self:end_duo(d,true) end
        end
    end
    for i=#self.duos,1,-1 do if self.duos[i].done then table.remove(self.duos,i) end end
end
function Roam:move(s,dt)
    local dx,dy=s.tx-s.x,s.ty-s.y
    local dist=length(dx,dy)
    s.travel_age=(s.travel_age or 0)+dt
    if dist<0.6 then
        s.vx,s.vy=0,0
        if s.duo or s.scn then s.state="meeting"
        elseif s.activity.motion=="run" and s.running then s.run_dir=-(s.run_dir or 1); self:run_target(s)
        else self:start(s) end
        return
    end
    local speed=math.min(self:speed(s),dist*4)
    local blend=1-math.exp(-dt*7)
    s.vx,s.vy=s.vx+(dx/dist*speed-s.vx)*blend,s.vy+(dy/dist*speed-s.vy)*blend
    local lo,hi=self:limits(s)
    local x=clamp(s.x+s.vx*dt,lo,hi)
    local y=clamp(s.y+s.vy*dt,self.area.y1,self.area.y2)
    local traveled=length(x-s.x,y-s.y)
    s.stats.distance=s.stats.distance+traveled
    if math.abs(x-s.x)>0.02 then s.face=x<s.x and -1 or 1 end
    s.x,s.y=x,y
    s.dust=s.dust+traveled
    if s.dust>12 then s.dust=0; self.particles:emit("dust",s.x-s.face*8,s.y) end
    -- 第三人接近时提前结束通勤，在合法位置开始活动；会合保留目标、等待邻居走开。
    if not s.duo and not s.scn and traveled<0.01 and s.travel_age>0.7 then
        if s.running then s.run_dir=-(s.run_dir or 1); self:run_target(s) else self:start(s) end
    end
end
function Roam:update(dt,focus,paused,busy)
    while dt>1e-9 do local step=math.min(dt,1/60); self:step(step,focus,paused,busy); dt=dt-step end
end
function Roam:step(dt,focus,paused,busy)
    if not self.area then return end
    self.particles:update(dt)
    for i,s in ipairs(self.actors) do s.locked=paused or focus==i or self.family.pets[i].sleeping or (busy and busy[i]) or false end
    self:step_duos(dt)
    self.scene_cd=math.max(0,(self.scene_cd or 0)-dt)
    self:step_scene(dt)
    self.social_t=self.social_t-dt
    if self.social_t<=0 and not paused then
        self.social_t=0.6
        if Roam.duos_enabled and self.rng()<0.42 then
            local candidates={}
            for _,def in ipairs(Activities.duo) do
                local a,b=self.actors[def.members[1]],self.actors[def.members[2]]
                if Activities.allowed(def,self:dress_rule2(a.id,b.id))
                    and idle(a) and idle(b) and self:adjacent(a,b) then candidates[#candidates+1]=def end
            end
            if #candidates>0 then self:try_duo(candidates[math.floor(self.rng()*#candidates)+1]) end
        end
        if not self.scene and self.rng()<0.2 then self:scene_maybe() end
    end
    for i,s in ipairs(self.actors) do
        local p,anim=self.family.pets[i],self.G.anims[i]
        if s.activity and not s.duo and not Activities.allowed(s.activity,self:dress_rule(i)) then self:wait(s) end
        s.stop_t=s.stop_t+dt
        s.cooldown,s.scare_cooldown=math.max(0,s.cooldown-dt),math.max(0,s.scare_cooldown-dt)
        if s.bubble then s.bubble.t=s.bubble.t-dt; if s.bubble.t<=0 then s.bubble=nil end end
        if s.locked then
            if s.state~="idle" or s.activity then self:wait(s) end
            s.face=1
            if p.sleeping then s.bubble=nil; Voice.stop(L.characters[i]) end
        elseif s.duo or s.scn then
            if moving(s) then self:move(s,dt) end
        elseif s.state=="idle" then
            s.timer=s.timer-dt
            if s.timer<=0 then self:choose(s,p) end
        elseif moving(s) and not s.running then self:move(s,dt)
        else
            assert(s.activity,'actor '..i..' has no activity in state '..tostring(s.state)..' scn='..tostring(s.scn))
            s.age=s.age+dt
            s.phase,s.phase_t=phase(s.activity,s.age,s.loop)
            self:cues(s,s.age)
            if s.activity.motion=="run" then
                s.running=true
                if s.phase=="loop" then self:move(s,dt) else s.vx,s.vy=0,0; s.face=1 end
            end
            if s.age>=s.activity.start+s.loop+s.activity.finish then
                s.stats.completed=s.stats.completed+1
                s.running,s.loop=nil,nil
                self:wait(s)
            end
        end
        local action="idle"
        if p.sleeping then action="sleep"
        elseif moving(s) and (not s.running or s.phase=="loop") then action=s.state
        elseif s.activity and not s.duo then action="act_"..s.activity.id end
        anim.mood=not p.sleeping and Pet.tier(p) or 2   -- 供状态和后备动作判断，日常绘制不换脸。
        if not s.scn then anim.override,anim.mood_force=nil,nil end
        if s.scn and s.scn.state=="playing" and not (busy and busy[i]) and not p.sleeping and s.spec then
            self:scene_anim(s)
        elseif not (busy and busy[i]) and not p.sleeping and self:duo_anim(s) then
            -- 双人活动：已由 duo_anim 切到本人的单人动作并按双人共享时钟定帧
        elseif not (busy and busy[i]) then
            anim:play(action,false,action:match("^act_") and "timeline" or nil)
            if action:match("^act_") then
                local clip=anim.c.anim[action]
                anim.index=Anim.activity_frame(clip,s.phase,clip.real and s.phase_t or anim.clock)
            end
        end
        s.stride=Motion.follow(s.stride,math.min(1,length(s.vx,s.vy)/self:speed(s)),14,dt)
        local old_gait=s.gait
        s.gait=s.gait+dt*(s.state=="run" and 22 or 10)
        if not s.locked and moving(s) and s.stride>.15 and math.floor(s.gait/math.pi)>math.floor(old_gait/math.pi) then
            Sfx.play(s.id==3 and s.state=="run" and "usagi_run" or "footstep")
        end
        local owner=s.duo and s.duo.state=="playing" and s.duo or s
        local def=owner.activity
        local kind=def and (s.duo and def.motions[s.id==def.members[1] and 1 or 2] or def.motion)
        local cycle=math.floor((owner.age or 0)/.9)
        if not s.locked and not moving(s) and (kind=="hop" or kind=="highfive") then
            if s.jump_owner~=owner or s.jump_cycle~=cycle then Sfx.play("jump") end
            s.jump_owner,s.jump_cycle=owner,cycle
        else s.jump_owner,s.jump_cycle=nil,nil end
        anim:set_facing(s.face)
        local target=self:target_motion(s)
        s.offset=s.offset or {dx=0,dy=0,sx=1,sy=1,rotation=0,gait=true}
        if target.pixel then   -- 程序动作：整数像素、不平滑（平滑会把跳的压扁/拉伸抹掉）
            for _,key in ipairs({"dx","dy","sx","sy","rotation"}) do s.offset[key]=target[key] or (key=="sx" and 1 or key=="sy" and 1 or 0) end
            s.offset.pixel=true
        else
            s.offset.pixel=nil
            for _,key in ipairs({"dx","dy","sx","sy","rotation"}) do s.offset[key]=Motion.follow(s.offset[key],target[key] or 0,24,dt) end
        end
    end
end
-- B 方案：这件衣服登记了 proc=true 且缺这个动作的真帧时，用站立图做程序动作（procmotion.lua）
function Roam:proc_clip(i,clip)
    if not self:dressed(i) then return false end
    local c=self.G.chars[i]; local img=self.wear(i)
    if not (c.outfit_proc and c.outfit_proc[img]) then return false end
    local set=c.outfit_sets and c.outfit_sets[img]
    return not (set and set[clip])
end
function Roam:target_motion(s)
    local m=self:target_motion_base(s)
    if s.scn and s.scn.state=="playing" then return m end
    if s.duo and s.duo.state=="playing" then return m end
    local P=require("procmotion")
    local r
    if moving(s) then
        if self:proc_clip(s.id,s.state) then r=(s.state=="run" and P.run or P.walk)(s.gait,s.stride,s.face) end
    elseif s.activity then
        local def=s.activity
        local clip=Activities.DRESSED_CLIP[def.motion]
        if (clip=="sit" or clip=="hop") and self:proc_clip(s.id,clip) then
            local t=s.age
            local env=s.phase=="finish" and (1-Motion.inout(s.phase_t/def.finish)) or 1
            if clip=="sit" then r=P.sit(t) else r=P.hop(t,def.motion=="highfive" and 20 or 14) end
            if env<1 then r.dy,r.sx,r.sy=math.floor(r.dy*env+0.5),1+(r.sx-1)*env,1+(r.sy-1)*env end
        end
    end
    if r then m.dx,m.dy,m.sx,m.sy,m.rotation,m.pixel=r.dx,r.dy,r.sx,r.sy,0,true end
    return m
end
function Roam:target_motion_base(s)
    local m={stride=s.stride,gait=true,dy=-math.sin(s.gait)^2*2*s.stride,
        rotation=math.sin(s.gait)*0.018*s.stride,sx=1,sy=1,dx=0}
    if s.scn and s.scn.state=="playing" and s.spec then   -- 互动演出：只做位移/微倾，不缩放
        m.dx,m.dy,m.rotation=s.spec.dx or 0,s.spec.dy or 0,s.spec.rot or 0
        return m
    end
    local def,t,ph,pt=s.activity,s.age,s.phase,s.phase_t
    local kind=def and def.motion
    if s.duo and s.duo.state=="playing" then
        local d=s.duo
        def,t,ph,pt=d.activity,d.age,d.phase,d.phase_t
        local slot=s.id==def.members[1] and 1 or 2
        kind=def.motions[slot]
        local action,_,spec=self:duo_clip(s)
        local envelope=ph=="start" and Motion.inout(pt/def.start) or ph=="finish" and (1-Motion.inout(pt/def.finish)) or 1
        -- 合成双人：只做位移/微倾，不缩放（头宽必须和单人一样）。
        -- 会合点按占地半径留得较宽，开始时两只再往中间靠到「小间隔」（只是画的位置，逻辑站位不变）。
        m.dx=self:duo_pull(s)*envelope
        -- 同步小跳：真图（如小八伸懒腰）和待机图都跳，只上下位移
        if spec.hop then m.dy=Motion.jump(t%0.9,0.9,spec.hop)*envelope; return m end
        if action~="idle" then return m end
        if spec.lean then
            m.rotation=(s==d.left and 1 or -1)*0.05*envelope
            m.dy=-math.abs(math.sin(t*1.6))*1.5*envelope
            return m
        end
        if (spec.clip=="idle" or spec.camera) and def.compose.prop=="camera" then return m end
        -- 本该有真图但缺图：退回原 motions 的轻微位移（下面统一去掉缩放）
    elseif moving(s) then return m end
    if not kind then return m end
    local envelope=ph=="start" and Motion.inout(pt/def.start) or ph=="finish" and (1-Motion.inout(pt/def.finish)) or 1
    -- 真图负责道具/肢体；程序仅补缺图动作，避免二次变形。
    local clip=not s.duo and self.G.chars[s.id].anim["act_"..def.id]
    if clip and clip.real and not self:dressed(s.id) then return m end
    -- 服装动作套真帧负责手脚；切帧时脚底都贴画布底，所以跳跃类仍由程序给离地高度（下面 hop 分支）
    if self:outfit_clip(s.id,"act_"..def.id) and kind~="hop" and kind~="highfive" then return m end
    -- 缺图后备形变一律 ≤4%（2026-10-24 作者：程序压扁/拉宽会被看成角色忽胖忽瘦），主要靠上下位移和轻晃
    if kind=="sit" or kind=="book" then m.sy,m.dy=1-0.03*envelope,3*envelope
    elseif kind=="shiver" then m.dx=math.sin(t*65)*1.6*envelope; m.sy=1-0.025*envelope
    elseif kind=="hop" or kind=="highfive" then m.dy,m.sx,m.sy=Motion.jump(t%0.9,0.9,kind=="highfive" and 12 or 7)
    -- 转圈缺真图时不横向压扁（2026-10-24 作者：乌萨奇忽宽忽窄），改原地小跳 + 左右晃
    elseif kind=="spin" then m.dy=-math.abs(math.sin(t*5))*6*envelope; m.rotation=math.sin(t*5)*0.06*envelope
    elseif kind=="guitar" then m.rotation=math.sin(t*5)*0.025*envelope; m.sy=1-0.025*math.sin(t*10)^2*envelope
    elseif kind=="camera" then m.sy=1-0.04*math.sin(t*2)^2*envelope
    elseif kind=="stretch" then m.sy=1+0.03*math.sin(math.min(1,t/2)*math.pi)*envelope; m.dy=-2*math.sin(math.min(1,t/2)*math.pi)*envelope
    elseif kind=="proud" or kind=="pose" then m.sx,m.sy=1+0.02*envelope,1+0.02*envelope; m.dy=-math.abs(math.sin(t*3))*2*envelope
    elseif kind=="eat" then m.sx,m.sy=1+0.02*math.sin(t*9)^2*envelope,1-0.02*math.sin(t*9)^2*envelope
    elseif kind=="shout" then m.dy=-math.abs(math.sin(t*9))*5*envelope; m.rotation=math.sin(t*18)*0.03*envelope
    elseif kind=="clap" then m.dy=-math.sin(t*7)^2*2*envelope
    elseif kind=="share" then m.rotation=math.sin(t*2)*0.04*envelope end
    if kind=="hop" or kind=="highfive" then m.dy=m.dy*envelope; m.sx=1+(m.sx-1)*envelope; m.sy=1+(m.sy-1)*envelope end
    m.sx,m.sy=1,1 -- 2026-11-02：任何动作都不压扁拉长角色，只用位移和轻微旋转
    return m
end
function Roam:motion(s) return s.offset or self:target_motion(s),self.G.anims[s.id].facing end
function Roam:screen_position(s)
    local m=self:motion(s); local anim=self.G.anims[s.id]
    return s.x+(m.dx or 0),s.y+(m.dy or 0)+anim:breath()*1.4*anim.idle_amount
end
-- 服装活动仅保留立绘可自然表现的轻晃/小跳，不叠加悬空道具。
function Roam:dressed(i) return self.wear~=nil and self.wear(i)~=nil end
-- 给 Activities.allowed 的穿衣规则：nil＝没穿；表＝这件衣服已有的动作套（资料/服装动作规范.md）；true＝只有立绘
function Roam:dress_rule(i)
    if not self:dressed(i) then return nil end
    local clips=self.G.chars[i].outfit_clips
    return clips and clips[self.wear(i)] or true
end
-- 双人：两只的规则合起来（任一只只有立绘＝按白名单；都有动作套＝取交集）
function Roam:dress_rule2(a,b)
    local x,y=self:dress_rule(a),self:dress_rule(b)
    if not x then return y end
    if not y then return x end
    if x==true or y==true then return true end
    local both={}
    for k in pairs(x) do if y[k] then both[k]=true end end
    return both
end
-- 这只穿着的衣服有没有这个动作的服装动作套（有就由 Anim 画真帧，不再程序晃动/换待机图）
function Roam:outfit_clip(i,action)
    if not self:dressed(i) then return false end
    local sets=self.G.chars[i].outfit_sets
    local set=sets and sets[self.wear(i)]
    local clip=set and Anim.dressed_clip(self.G.chars[i],action)
    return clip and set[clip] and true or false
end
-- 合成双人（2026-10-25）：每只播自己的单人动作。返回动作名、片段、该成员的 compose 设定。
function Roam:duo_clip(s)
    local d=s.duo
    if not d or d.state~="playing" then return end
    local def=d.activity
    local slot=s.id==def.members[1] and 1 or 2
    local spec=def.compose and def.compose[slot] or {clip="idle"}
    local anim=self.G.chars[s.id].anim
    local action=spec.clip or "idle"
    -- 穿衣时只有立绘；缺真图时用待机图（不借别人的图、不用合图）
    -- 穿着的衣服有这一类的服装动作套就照播（Anim 换成服装真帧），否则只剩立绘
    if (self:dressed(s.id) and not self:outfit_clip(s.id,action)) or not anim[action] or (action~="idle" and not anim[action].real and not spec.stills) then action="idle" end
    return action,anim[action],spec
end
-- 两只往中间靠多少（像素，左正右负）：按两人这次要播的单人图画布宽算，画布之间留 compose.gap（图内像素×比例）。
function Roam:duo_pull(s)
    local d=s.duo
    if not (self.area and d.left and d.right) then return 0 end
    if not d.pull then
        local function width(m)
            local _,clip=self:duo_clip(m)
            local w=0
            for _,img in ipairs(clip.frames) do w=math.max(w,img:getWidth()) end
            return w
        end
        local scale=self.area.scale
        local spare=(d.right.x-d.left.x)-(width(d.left)+width(d.right))/2*scale
        d.pull=math.max(0,spare-(d.activity.compose.gap or 6)*scale)/2
    end
    return (s==d.left and 1 or -1)*d.pull
end
-- 切到成员自己的动作，按双人共享时钟（d.phase/d.phase_t）定帧，两只同步起落。
function Roam:duo_anim(s)
    local action,clip=self:duo_clip(s)
    if not action then return false end
    local anim,d=self.G.anims[s.id],s.duo
    if action=="idle" then
        anim:play("idle")
        -- 待机循环也按双人共享时钟走帧（截图/暂停后不会停在第 1 帧，和搭档同步）
        anim.index=math.floor((d.age or 0)*Anim.FPS.idle)%#clip.frames+1
    else
        anim:play(action,false,"timeline")
        anim.index=Anim.activity_frame(clip,d.phase or "start",d.phase_t or 0)
    end
    return true
end
-- 共用道具：用现成的美术（minigames/plate.png、bun.png、minigames/correct_spark.png）；相机没有现成图，画简单的侧面小相机。
local prop_img={}
local function prop(path)
    if prop_img[path]==nil then prop_img[path]=Textures.image(path) or false end
    return prop_img[path] or nil
end
function Roam:duo_props(d)
    local def=d.activity
    local kind=def.compose and def.compose.prop
    if not kind or d.state~="playing" then return end
    local L,R=d.left,d.right
    if self:dressed(L.id) or self:dressed(R.id) then return end
    if self.family.pets[L.id].sleeping or self.family.pets[R.id].sleeping then return end
    local ph,pt=d.phase,d.phase_t
    if (ph=="start" and pt<def.start/2) or (ph=="finish" and pt>=def.finish/2) then return end
    local scale=self.area.scale
    local mx,y=(L.x+R.x)/2,(L.y+R.y)/2
    if kind=="plate" then
        -- 两只中间地上一盘点心：盘子 + 三个小包子
        local plate,bun=prop("assets/minigames/plate.png"),prop("assets/bun.png")
        local pw=60*scale
        local plate_h=plate and pw*plate:getHeight()/plate:getWidth() or 0
        if plate then
            love.graphics.setColor(0.28,0.2,0.16,0.3)
            love.graphics.ellipse("fill",mx,y+3,pw*0.52,plate_h*0.32)
            love.graphics.setColor(1,1,1)
            Textures.draw(plate,mx,y+4,0,pw/plate:getWidth(),pw/plate:getWidth(),plate:getWidth()/2,plate:getHeight())
        end
        if bun then
            local k=21*scale/bun:getWidth()
            local base=y+4-plate_h*0.38
            love.graphics.setColor(1,1,1)
            for _,o in ipairs({{-11,0},{11,0},{0,-9}}) do
                Textures.draw(bun,mx+o[1]*scale,base+o[2]*scale,0,k,k,bun:getWidth()/2,bun:getHeight())
            end
        end
    elseif kind=="sparkle" then
        -- 两只同时跳到最高点时，中间（手的高度）闪一下
        local p=(d.age%0.9)/0.9
        local up=math.sin(math.pi*p)^2
        local spark=prop("assets/minigames/correct_spark.png")
        if spark and up>0.55 then
            local a=math.min(1,(up-0.55)/0.25)
            local m=self:motion(L)
            local k=(30+10*a)*scale/spark:getWidth()
            -- 闪光在两人举起的手之间（头顶高度），不是肚子前（2026-10-25 终审 A）
            local hh=self.G.chars[L.id].anim.idle.frames[1]:getHeight()*scale
            love.graphics.setColor(1,1,1,a)
            Textures.draw(spark,mx,y-hh*0.82+(m.dy or 0),d.age*1.5,k,k,spark:getWidth()/2,spark:getHeight()/2)
        end
    elseif kind=="camera" then
        -- 拿相机的一方（compose 里 camera=true，旧写法 clip=idle 的那只）
        local slot=def.compose[1].camera and 1 or def.compose[2].camera and 2 or (def.compose[1].clip=="idle" and 1 or 2)
        local cam_s=self.actors[def.members[slot]]
        local other=cam_s==L and R or L
        if self:duo_clip(cam_s)=="act_camera" then
            -- 真相机图：相机和第 3 帧（按快门）闪光都画在图里，不再叠程序相机；只让被拍的一方同一帧亮一下
            if ph=="loop" and self.G.anims[cam_s.id].index==3 then
                local om=self:motion(other)
                local oh=self.G.chars[other.id].anim.idle.frames[1]:getHeight()*scale
                love.graphics.setColor(1,1,0.95,0.3)
                love.graphics.ellipse("fill",other.x+(om.dx or 0),other.y-oh*0.5,oh*0.52,oh*0.56)
                love.graphics.setColor(1,1,1)
            end
            return
        end
        -- 缺真图：手边举着侧面小相机，镜头朝搭档；每 1.6 秒闪光一次
        local dir=other.x>cam_s.x and 1 or -1
        local img=self.G.chars[cam_s.id].anim.idle.frames[1]
        local w,h=img:getWidth()*scale,img:getHeight()*scale
        local m=self:motion(cam_s)
        local cx,cy=cam_s.x+dir*w*0.36+(m.dx or 0),cam_s.y-h*0.36+(m.dy or 0)
        love.graphics.push()
        love.graphics.translate(cx,cy); love.graphics.scale(1.25*scale*dir,1.25*scale)
        love.graphics.setColor(0.18,0.18,0.2); love.graphics.rectangle("fill",-13,-10,24,18,3)
        love.graphics.setColor(0.32,0.33,0.36); love.graphics.rectangle("fill",-12,-9,22,16,3)
        love.graphics.setColor(0.18,0.18,0.2); love.graphics.rectangle("fill",-8,-14,9,5,1)
        love.graphics.rectangle("fill",10,-6,8,11,2)
        love.graphics.setColor(0.55,0.75,0.9); love.graphics.rectangle("fill",17,-4,2,7)
        love.graphics.setColor(0.95,0.95,0.92); love.graphics.rectangle("fill",-10,-7,6,4)
        local t=(d.age-def.start)%1.6
        if ph=="loop" and t<0.9 and math.floor(t/0.3)%2==0 then
            love.graphics.setColor(1,0.3,0.25); love.graphics.circle("fill",4,-6,1.8)
        end
        love.graphics.pop()
        if ph=="loop" and t>=1.0 and t<1.3 then
            local a=1-(t-1.0)/0.3
            local fx=cx+dir*24*scale
            -- 被拍的一方身上亮一下（先画，闪光星在上面）
            local om=self:motion(other)
            local oh=self.G.chars[other.id].anim.idle.frames[1]:getHeight()*scale
            love.graphics.setColor(1,1,0.95,0.3*a)
            love.graphics.ellipse("fill",other.x+(om.dx or 0),other.y-oh*0.5,oh*0.52,oh*0.56)
            love.graphics.setColor(1,1,0.9,0.85*a)
            love.graphics.circle("fill",fx,cy,(7+12*(1-a))*scale)
            love.graphics.setColor(1,0.95,0.55,a)
            love.graphics.setLineWidth(math.max(1.5,3*scale))
            for r=0,7 do
                local ang=r*math.pi/4+0.2
                local len=(r%2==0 and 30 or 20)*scale
                love.graphics.line(fx+math.cos(ang)*10*scale,cy+math.sin(ang)*10*scale,fx+math.cos(ang)*len,cy+math.sin(ang)*len)
            end
            love.graphics.setLineWidth(1)
        end
    end
end

-- 没有专用帧时，用已有正面角色图与简洁道具表现活动，真图到位后自动省去道具。
function Roam:draw_props(s)
    if self:dressed(s.id) then return end
    local def=s.activity
    if not def or (moving(s) and not s.running) then return end
    local kind=def.motion
    if s.duo then return end   -- 双人的道具在 duo_props 里统一画
    if self.G.chars[s.id].anim["act_"..def.id].real and not self:dressed(s.id) then return end
    local owner=s
    local ph,pt=owner.phase,owner.phase_t
    -- 道具在起/收的中点直接出现/消失，不半透明淡入（像残影）
    local alpha=(ph=="start" and pt<def.start/2 or ph=="finish" and pt>=def.finish/2) and 0 or 1
    local function color(r,g,b) love.graphics.setColor(r,g,b,alpha) end
    local m=self:motion(s)
    local scale=self.area.scale
    local x,y=s.x+(m.dx or 0),s.y-s.height*0.22+(m.dy or 0)
    love.graphics.push()
    love.graphics.translate(x,y); love.graphics.scale(scale,scale)
    if kind=="book" then
        color(0.44,0.66,0.43); love.graphics.rectangle("fill",-23,-21,46,30,3)
        color(1,0.97,0.85); love.graphics.rectangle("fill",-20,-19,40,25,2)
        color(0.55,0.65,0.43); love.graphics.line(0,-19,0,6)
        for j=1,3 do love.graphics.line(-16,-16+j*5,-5,-16+j*5); love.graphics.line(5,-16+j*5,16,-16+j*5) end
    elseif kind=="guitar" then
        love.graphics.rotate(-0.25)
        color(0.78,0.51,0.25); love.graphics.ellipse("fill",-7,0,18,13)
        love.graphics.rectangle("fill",1,-6,36,7,2)
        color(0.3,0.22,0.16); love.graphics.circle("fill",-6,-2,5)
        color(0.95,0.85,0.65); love.graphics.line(-18,-3,33,-3)
    elseif kind=="camera" then
        color(0.28,0.35,0.4); love.graphics.rectangle("fill",-18,-34,36,23,4)
        color(0.67,0.82,0.9); love.graphics.circle("fill",0,-23,8)
        color(0.2,0.28,0.36); love.graphics.circle("fill",0,-23,5)
        color(1,0.95,0.7); love.graphics.rectangle("fill",9,-31,5,4)
    elseif kind=="eat" or kind=="share" then
        color(1,0.86,0.6); love.graphics.ellipse("fill",kind=="share" and 22 or 0,-12,13,9)
        color(0.7,0.45,0.25); love.graphics.arc("line","open",0,-12,6,0,math.pi)
    end
    love.graphics.pop()
end
-- 跳跃真图离地多高：画布底边到脚底的透明行数（按需解一次 PNG，缓存）；和第 1 帧比就是离地高度
local foot_gap_cache={}
local function foot_gap(img)
    local path=type(img)=="table" and rawget(img,"path")
    if not path then return 0 end
    if foot_gap_cache[path]==nil then
        local gap=0
        local ok,data=pcall(love.image.newImageData,path)
        if ok then
            local W,H=data:getDimensions()
            for y=H-1,0,-1 do
                local hit=false
                for x=0,W-1,2 do local _,_,_,al=data:getPixel(x,y); if al>0.5 then hit=true; break end end
                if hit then gap=(H-1-y)*(img.h/img.ph); break end
            end
            data:release()
        end
        foot_gap_cache[path]=gap
    end
    return foot_gap_cache[path]
end
-- 角色离地高度（像素）：程序小跳看 dy，跳跃真图看当前帧脚底比第 1 帧高多少；影子留在地上随高度变小
function Roam:lift(s,motion)
    local up=math.max(0,-(motion.dy or 0))
    if s.duo and s.duo.state~="playing" then return up end   -- 还在走过去会合
    if moving(s) then return up end
    local owner=s.duo and s.duo.state=="playing" and s.duo or s
    local def=owner.activity
    local kind=def and (s.duo and def.motions[s.id==def.members[1] and 1 or 2] or def.motion)
    if kind~="hop" and kind~="highfive" then return up end
    local clip
    if s.duo then
        local action,c=self:duo_clip(s)
        clip=action~="idle" and c
    else clip=self.G.chars[s.id].anim["act_"..def.id] end
    if clip and clip.real and not self:dressed(s.id) then
        local anim=self.G.anims[s.id]
        return up+math.max(0,foot_gap(anim:image())-foot_gap(clip.frames[1]))*self.area.scale
    end
    return up
end
-- 名字中心：双人靠拢时跟着身体走，但两块名字底板之间至少留 4px（英文名长，map 比例下会碰到）
function Roam:name_x(s,font)
    local d=s.duo
    if not (d and d.state=="playing") then return s.x end
    local function w(a) return math.min(98,font:getWidth(L.line(a.id,"name")))+14 end
    local xl=d.left.x+(self:motion(d.left).dx or 0)
    local xr=d.right.x+(self:motion(d.right).dx or 0)
    local over=(xl+w(d.left)/2+4)-(xr-w(d.right)/2)
    if over>0 then xl,xr=xl-over/2,xr+over/2 end
    -- 不比逻辑站位更往外（逻辑站位本来就不重叠）
    xl,xr=math.max(xl,d.left.x),math.min(xr,d.right.x)
    return s==d.left and xl or xr
end
function Roam:draw(wear,ramen,front)
    local a,order=self.area,{1,2,3}
    self.particles:draw()
    self:draw_scene_items(false)
    table.sort(order,function(i,j) return self.actors[i].y<self.actors[j].y end)
    for _,i in ipairs(order) do
        local s,p=self.actors[i],self.family.pets[i]
        local motion,face=self:motion(s)
        -- 影子一直贴在地上（不跟着跳），跳得越高越小越淡：起跳时一看就知道离地了，而不是浮在半空
        local k=math.max(0.55,1-math.max(0,self:lift(s,motion)-2)/50)
        if not (front and i==self.family.current) then
            if i==self.family.current then love.graphics.setColor(UI.C.yellow[1],UI.C.yellow[2],UI.C.yellow[3],0.55+0.45*k)
            else love.graphics.setColor(0.25,0.2,0.17,0.22*k) end
            love.graphics.ellipse("fill",s.x+(s.duo and motion.dx or 0),s.y+1,s.radius*0.78*k,7*k)
        end
        if s.duo and not p.sleeping and not s.locked then self:duo_anim(s) end
        do
            -- 固定比例（各套图已按头宽校准）：活动/睡觉的大画布不再按占地宽度缩小，否则一换动作脸就变小
            local outfit,anim=wear(i),self.G.anims[i]
            -- 有真睡觉帧（盖被躺着）就原色画；只有缺睡觉图、拿站立图顶替时才压暗偏蓝表示在睡（2026-10-24）
            local sleep_tint=p.sleeping and not self.G.chars[i].anim.sleep.real and {0.55,0.58,0.72} or nil   -- 穿不穿衣服都一样（2026-10-25）
            anim:draw(s.x,s.y,a.scale,face,outfit,sleep_tint,nil,motion)
            if not p.sleeping and not s.locked then self:draw_props(s) end
            -- 吃东西：食物由 Anim（foods.lua）画在手里/胸前，不再在地上放一个小盘子（g2 2026-10-25）
            if ramen[i] and not p.sleeping and not self.G.chars[i].anim.ramen.real and self.G.img.ramen then
                UI.image(self.G.img.ramen,s.x+36*a.scale,s.y-12,0.35*a.scale)
            end
        end
    end
    self:draw_scene_items(true)
    -- 双人共用道具画在两只之后（盘子在两只中间的地上，不和身体重叠）
    for _,d in ipairs(self.duos) do self:duo_props(d) end
    if front then
        front()   -- 桌子等前景盖在角色前、名字后
        -- 当前照顾的角色：黄色圈画在前景上，站在桌后也看得出是谁
        local s=self.actors[self.family.current]
        love.graphics.setColor(UI.C.yellow); love.graphics.ellipse("fill",s.x,s.y+1,s.radius*0.78,7)
    end
    -- 名字最后画：不被后画的朋友、双人图挡住（2026-10-24 录像里「小八」「乌萨奇」被身体盖掉一半）
    -- 名字下垫浅色圆角底：地点背景里的木凳/树桩是深棕色，深色字直接写上去看不清
    local font=UI.font[1]
    for _,i in ipairs(order) do
        local s,name=self.actors[i],L.line(i,"name")
        local w=math.min(98,font:getWidth(name))+14
        local x=self:name_x(s,font)
        love.graphics.setColor(1,0.98,0.92,0.78)
        love.graphics.rectangle("fill",x-w/2,s.y+7,w,font:getHeight()+2,9,9)
        UI.fit(name,x-49,s.y+7,1,nil,98,"center")
    end
end
Interact.install(Roam)
return Roam

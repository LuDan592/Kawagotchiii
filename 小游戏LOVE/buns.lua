local Textures = require("textures")
local Backdrop = require("backdrop")
-- 郎的三回合早吃会。固定 60Hz；输入、进食、动作和上菜各自推进，动画不锁按键。
local UI, Sfx, L, Voice = require("ui"), require("sfx"), require("lang"), require("voice")
local Buns = {}
Buns.__index = Buns
Buns.DURATION, Buns.READY, Buns.GO, Buns.INTERMISSION = 1200, 90, 30, 180
Buns.TIME_UP, Buns.RESULT_WAIT, Buns.PODIUM_WAIT = 75, 210, 180
Buns.FOODS = {
    {id="pizzaman", portions=4, bites=6, points=1000},
    {id="meatbun", art="riceball", portions=4, bites=8, points=2000},
    {id="puff", portions=4, bites=10, points=5000},
}
-- 每回合固定20秒；难度改变对手的保底口速 floor、追赶系数 chase、对手冲刺时长及玩家加速持续时间。
-- 2026-10-25 作者：「比赛配角水平太差……我玩到 11 万分的时候其他角色却只有 3 万分左右」。
-- 对手 AI 改成「保底 + 追赶」：
--   floor  = 不看玩家也会达到的口速（口/秒，乘角色 strength）。只按住 A 自动吃（约 3.3 口/秒、触发不了加速）
--            或每秒点 3 下的轻松玩法，会输给最强的配角。
--   chase  = 追赶系数：配角本回合的目标口数 = 玩家本回合口数 × strength × chase。计分只看口数
--            （同一回合大家吃同一种点心，口数之比＝分数之比），所以最强配角的总分落在玩家的 80–110%。
--            每天（daily）好手险胜，认真（serious）要拼，大胃王（gourmand）最强配角可能赢。
-- 数值由 tests/contest.lua 的模拟玩家（狂按+加速、普通、轻松、按住 A）断言，改这里要一起跑 CHII_TEST=contest。
Buns.DIFFICULTIES = {
    {id="daily", boost=180, ai_boost=90, floor=4.3, chase=0.90},
    {id="serious", boost=150, ai_boost=120, floor=4.9, chase=0.96},
    {id="gourmand", boost=120, ai_boost=150, floor=5.5, chase=1.02},
}
-- 配角性格（Buns.IDS 编号）。strength＝整体实力；rhythm＝每口间隔的循环倍数（会按平均值归一，只改节奏不改总量）；
-- curve(frac)＝回合进度 0..1 时目标口数的倍数（结尾都回到 1，只改先后快慢）；boost_first/boost_every＝自己冲刺的时机（帧）。
-- 性格依据 资料/角色与玩法/玩法设计.md（乌萨奇：一阵快吃、停一下得意、再继续）；其余为游戏化设定。
Buns.AI = {
    {strength=0.89, rhythm={1,1,1,1,1,1,1.9}, boost_first=260, boost_every=430},           -- 吉伊：认真慢慢吃，偶尔停一下
    {strength=0.93, rhythm={1}, boost_first=240, boost_every=400},                         -- 小八：稳稳地吃
    {strength=0.97, rhythm={0.62,0.62,0.62,0.62,0.62,2.9}, boost_first=150, boost_every=300}, -- 乌萨奇：一阵猛吃→停下得意→再来
    {strength=0.91, rhythm={1.1,0.9}, boost_first=700, boost_every=330,                    -- 栗子馒头：前面悠哉、后半追上来
        curve=function(f) return 0.82+0.18*f end},
    {strength=0.95, rhythm={0.78,1.22}, boost_first=120, boost_every=380,                  -- 飞鼠：开场抢先炫耀，忽快忽慢
        curve=function(f) return 1.12-0.12*f end},
    {strength=1.00, rhythm={0.9,0.9,0.9,0.9,1.4}, boost_first=300, boost_every=360},       -- 海獭老师（甜点回）：榜首，稳而强
}
for _,ai in ipairs(Buns.AI) do
    local sum=0; for _,v in ipairs(ai.rhythm) do sum=sum+v end
    ai.rhythm_mean=sum/#ai.rhythm
end
Buns.IDS = {"chiikawa", "hachiware", "usagi", "kurimanju", "momonga", "rakko"}
Buns.CHAR_SCALE = 0.82
-- 包子故事连贯（2026-10-24 作者：咬过的包子不能又变回完整的）：三主角全身坐姿 12 帧里
-- 1=准备（吉伊空手），first..last=已咬过的包子循环，rest=咬过后停下的帧。咬过一口后只在
-- first..last 之间循环，停下时直接切到 rest（不倒放回第 1 帧），吃完一份才回到第 1 帧拿新包子。
-- 只对帧数等于 count 的那套图生效（测试夹具等其他帧数仍走通用循环）。
Buns.EAT_SEQ = {
    chiikawa={count=12, first=7, last=11, rest=10},   -- 2-6 完整、6 咬下、7-11 咬过、12 空手（不用）
    hachiware={count=12, first=6, last=12, rest=12},  -- 1-5 完整、6-12 咬过
    usagi={count=12, first=5, last=12, rest=12},      -- 1-4 完整、5 咬下、6-12 咬过
}
local SEATS, TABLE_Y = {150,360,570}, 298
Buns.TABLE_Y, Buns.SEAT_BOTTOM, Buns.TABLE_TOP = TABLE_Y, TABLE_Y+24, TABLE_Y-12   -- 坐姿底锚与长桌图上沿（main 的同深度坐姿以此为准，不再下移桌沿）
local function image(path)
    if not love.filesystem.getInfo(path,"file") then return end
    local ok,img=pcall(Textures.image,path)
    if ok and img then img:setFilter("linear","linear"); return img end
end
local function frames(root,prefix,limit)
    -- 按实际文件编号排序，支持缺中间帧；不让 Lua 稀疏数组截断整套动作。
    local found={}
    for n=1,limit do
        local img=image(root.."/"..prefix..n..".png")
        if img then found[#found+1]=img end
    end
    return found
end
function Buns.load(G,root,anim_root)
    root,anim_root=root or "assets/contest",anim_root or "assets/anim"
    local a={bg=image(root.."/bg_rou.png"),table=image(root.."/table.png"),plate=image(root.."/plate.png"),
        chars={},food={},crowd={},server=frames(root,"server_shisa_",24),shisa=image("assets/cast/shisa.png"),
        podium=image(root.."/podium.png"),confetti=frames(root,"confetti_",4),boost=frames(root,"boost_flame_",8)}
    for i,id in ipairs(Buns.IDS) do
        local c={frames=frames(root,id.."_eat_",24),legacy=frames(anim_root,id.."_contest_",24)}
        c.seated=#c.frames>0
        local seq=Buns.EAT_SEQ[id]
        if seq and #c.frames==seq.count then c.seq=seq end
        c.still=image(root.."/"..id..".png") or image("assets/"..id..".png") or image("assets/cast/"..id..".png")
            or (G.chars[i] and G.chars[i].img)
        a.chars[i]=c
        a.crowd[id]={still=c.still,cheer=frames(root,"crowd_"..id.."_",6)}
    end
    for _,id in ipairs({"furuhonya","ode","ramen_yoroi","roudou_yoroi","pochette_yoroi"}) do
        a.crowd[id]={still=image("assets/cast/"..id..".png"),cheer=frames(root,"crowd_"..id.."_",6)}
    end
    for _,f in ipairs(Buns.FOODS) do
        a.food[f.id]={}
        for n=1,4 do a.food[f.id][n]=image(root.."/food_"..(f.art or f.id).."_"..n..".png") end
    end
    -- 狮萨端盘帧画得比立绘大：按身高对齐到立绘，保持和其他角色同一比例
    -- 端盘帧已按腮红距校准到立绘大小（工具/腮红校准.py），不再另算系数
    G.contest=a
    if a.bg then Backdrop.register("bg_rou",a.bg) end   -- 比赛在拉面店里：窗外天空/夜灯跟时段（g7）
    return a
end
local function clamp(n,a,b) return math.max(a,math.min(b,n)) end
local function ease(t) return 1-(1-clamp(t,0,1))^3 end
local function fit_image(img,x,y,w,h,alpha,sx,sy)
    if not img then return end
    local scale=math.min(w/img:getWidth(),h/img:getHeight())
    love.graphics.setColor(1,1,1,alpha or 1)
    Textures.draw(img,x,y,0,scale*(sx or 1),scale*(sy or 1),img:getWidth()/2,img:getHeight()/2)
end
function Buns.new(G,player,opponents,on_done,options)
    options=options or {}
    assert(type(opponents)=="table" and #opponents==2,"Contest needs two opponents")
    local self=setmetatable({G=G,player=player,on_done=on_done,options=options,phase="select",phase_f=0,
        f=0,elapsed=0,round=1,round_elapsed=0,bites={0,0,0},racers={},dessert=options.dessert or false,
        difficulty=clamp(math.floor(tonumber(options.difficulty) or 1),1,3),paused=false,result_f=0,
        auto_timer=0,particles={},confetti={},shake=0,cheer_cooldown=0,round_history={},
        server={x=48,direction=1,state="walk",age=0,deliveries=0},crowd={},me=2,humans={[2]=true}},Buns)
    self:set_opponents(opponents)
    return self
end
function Buns:set_opponents(opponents)
    assert(opponents[1]~=opponents[2] and opponents[1]~=self.player and opponents[2]~=self.player)
    self.opponents=opponents
    self:set_racers({opponents[1],self.player,opponents[2]})
end
-- chars[座位1..3] = 角色编号（Buns.IDS）；联机时三个座位的角色都由玩家选，海獭不限甜点回（self.net）。
function Buns:set_racers(chars)
    self.crowd={}
    local participants={}
    for seat,char in ipairs(chars) do
        assert(char>=1 and char<=6 and (char~=6 or self.dessert or self.net),"Rakko only joins dessert rounds")
        participants[Buns.IDS[char]]=true
        self.racers[seat]={char=char,food=1,portion=1,mouths=0,servings=4,counts={0,0,0},score=0,
            total_bites=0,vis_bites=0,crumbs={},frame=1,age=100,interval=20,timer=24+seat*3,boost=0,round_mouths=0,
            boost_cooldown=0,taps={},next_boost=Buns.AI[char].boost_first,food_visual=0,cheek=0,refill=0,auto=0}
    end
    for _,id in ipairs({"chiikawa","hachiware","usagi","kurimanju","momonga","rakko",
        "furuhonya","ramen_yoroi","roudou_yoroi","pochette_yoroi"}) do
        if not participants[id] and #self.crowd<6 then
            self.crowd[#self.crowd+1]={id=id,jump=0,next=45+#self.crowd*47}
        end
    end
end
function Buns:voice(seat,event)
    local char=self.racers[seat].char
    if seat==self.me and not self.net and self.G.react then return self.G.react(char,event) end
    local id=Buns.IDS[char]
    local key=char<=3 and L.voice_key(char,event) or L.contest_voice_events[id][event]
    -- 结算喊声（赢/输）打断本人还没说完的吃东西声；以前对手正在说 meal 时结算句会被吞掉（E10）。
    Voice.play(id,key,event=="win" or event=="lose")
end
function Buns:cheer()
    if self.cheer_cooldown>0 or #self.crowd==0 then return end
    self.cheer_cooldown=100
    local c=self.crowd[love.math.random(#self.crowd)]
    c.jump=36
    local char
    for n,id in ipairs(Buns.IDS) do if id==c.id then char=n end end
    -- 使用该角色已有的加油/开心原声；NPC 只读精确事件绑定，不借其他角色音轨。
    Voice.play(c.id,char and char<=3 and L.voice_key(char,"happy") or "cheer",false)
end
function Buns:start_round()
    self.round_elapsed,self.auto_timer=0,0
    for _,r in ipairs(self.racers) do
        r.auto=0
        r.food,r.portion,r.mouths,r.servings=self.round,1,0,4
        r.food_visual,r.frame,r.age,r.boost,r.refill=0,1,100,0,0
        r.bitten=false
        r.crumbs,r.taps={},{}
        r.timer=24; r.next_boost=Buns.AI[r.char].boost_first; r.round_mouths=0
    end
    self.server.state,self.server.target,self.server.age="walk",nil,0
    self.phase,self.phase_f="ready",0
end
function Buns:begin()
    Voice.stop(); self:start_round()
    if self.options.on_difficulty then self.options.on_difficulty(self.difficulty) end
end
function Buns:boost(seat)
    local r=self.racers[seat]
    local d=Buns.DIFFICULTIES[self.difficulty]
    r.boost=self.humans[seat] and d.boost or d.ai_boost
    r.boost_cooldown=r.boost+120
    r.boosts=(r.boosts or 0)+1
    if seat==self.me then Sfx.play("boost_start") end
    self:voice(seat,"call"); self:cheer()
end
-- 咬一口的画面和声音（不含计分）：联机客户端预测自己的按键、看到别人的 total_bites 增加时也只走这里。
function Buns:visual_bite(seat)
    local r=self.racers[seat]
    r.combo=r.age<48 and (r.combo or 0)+1 or 0
    r.interval=clamp(r.age,4,30); r.age=0
    if r.frame==1 then r.frame=2 end
    r.cheek=1; self.shake=math.max(self.shake,seat==self.me and 2.2 or 0.7)
    for n=1,5 do
        local angle=(n/5)*math.pi
        self.particles[#self.particles+1]={x=SEATS[seat],y=268,vx=math.cos(angle)*1.4,
            vy=-1.2-n*0.22,life=24,kind=r.food}
    end
    if seat==self.me then
        Sfx.play("bite",{combo=r.combo})
        -- 狂按也保留已经排好的嚼声，不能每一口都把它推迟到未来。
        r.chew_due=r.chew_due or 6
    end
end
-- 吃完一份：下一口从新的完整包子开始（第 1 帧准备），满盘用滑入动画衔接。
function Buns:dish_visual(seat)
    local r=self.racers[seat]
    local a=self.G.contest and self.G.contest.chars[r.char]
    if a and a.seated and a.seq then r.bitten=false; r.frame=1 end
    r.new_dish=12
    if seat==self.me then Sfx.play("portion_done") end
    self:voice(seat,"meal")
end
function Buns:bite(seat)
    if self.phase~="playing" or self.paused and not self.net then return false end
    local r=self.racers[seat]
    if self.humans[seat] then
        r.taps[#r.taps+1]=self.elapsed
        while #r.taps>0 and self.elapsed-r.taps[1]>48 do table.remove(r.taps,1) end
        if #r.taps>=4 and r.boost_cooldown==0 then self:boost(seat); r.taps={} end
    end
    self:visual_bite(seat)
    r.total_bites=r.total_bites+1; self.bites[seat]=r.total_bites
    local gain=r.boost>0 and 1.5 or 1
    r.mouths=r.mouths+gain; r.round_mouths=(r.round_mouths or 0)+gain
    local food=Buns.FOODS[r.food]
    if r.mouths>=food.bites then
        r.counts[r.food]=r.counts[r.food]+1; r.score=r.score+food.points
        r.crumbs[#r.crumbs+1]=r.food
        if #r.crumbs>9 then table.remove(r.crumbs,1) end
        r.mouths,r.food_visual,r.portion=0,0,r.portion+1
        r.servings=math.max(0,r.servings-1)
        self:dish_visual(seat)
    end
    return true
end
-- 对手下一口的间隔（帧）。目标口数 = max(保底, 玩家本回合口数 × 追赶)，落后就吃快、领先就放慢（最多慢到 0.6 倍），
-- 再乘性格节奏；冲刺中每口 1.5 份且间隔 ×0.75，所以冲刺看得出是一阵猛吃，过后自己会缓下来。
function Buns:ai_interval(r,d)
    local ai=Buns.AI[r.char]
    local t=math.max(90,self.round_elapsed)
    local frac=clamp(self.round_elapsed/Buns.DURATION,0,1)
    local player=0   -- 追赶的对象：在场真人里本回合吃得最多的那位
    for seat in pairs(self.humans) do player=math.max(player,self.racers[seat].round_mouths or 0) end
    local shape=ai.curve and ai.curve(frac) or 1
    local floor_rate=d.floor*ai.strength                    -- 口/秒
    local target=math.max(floor_rate*t/60, player*ai.strength*d.chase)*shape
    local rate=math.max(floor_rate, target*60/t)
    local behind=target-(r.round_mouths or 0)
    rate=rate*clamp(1+0.12*behind,0.6,1.8)
    local n=r.total_bites
    local rhythm=ai.rhythm[n%#ai.rhythm+1]/ai.rhythm_mean
    local frames=60/rate*rhythm*(r.boost>0 and 0.75 or 1)
    return math.max(5,math.min(60,math.floor(frames+0.5)))
end
function Buns:ranking()
    local ranking={1,2,3}
    table.sort(ranking,function(a,b)
        if self.racers[a].score~=self.racers[b].score then return self.racers[a].score>self.racers[b].score end
        return a<b
    end)
    local ranks={}
    for pos,seat in ipairs(ranking) do
        local prev=ranking[pos-1]
        ranks[seat]=prev and self.racers[prev].score==self.racers[seat].score and ranks[prev] or pos
    end
    return ranking,ranks
end
function Buns:finish(aborted)
    if self.result then return end
    local ranking,ranks=self:ranking()
    local p=self.racers[self.me]
    local won=not aborted and p.score>0 and ranks[self.me]==1
    local coins,base,bonus=require("economy").contest(p.score,won)
    self.result={char=p.char,won=won,aborted=aborted or false,started=self.started == true,
        score=p.score,counts={unpack(p.counts)},rank=ranks[self.me],
        ranking=ranking,ranks=ranks,base_coins=base,bonus=bonus}
    self.result.coins=coins
    self.phase,self.phase_f,self.paused="timeup",0,false
    if self.options.on_result then self.options.on_result(self.result) end
    if aborted then Sfx.play("round_end") end
    for seat=1,3 do self:voice(seat,(not aborted and ranks[seat]==1 and self.racers[seat].score>0) and "win" or "lose") end
end
function Buns:update_server()
    local s=self.server
    s.age=s.age+1
    if s.state=="serve" then
        if s.age==18 then
            local r=self.racers[s.target]
            r.servings,r.refill=4,36
            s.deliveries=s.deliveries+1
            Sfx.play("shisa_serve")
        end
        if s.age>=36 then s.state,s.target,s.age="walk",nil,0 end
        return
    end
    if not s.target then
        local lowest=3
        for seat,r in ipairs(self.racers) do
            if r.servings<=2 and r.servings<lowest then s.target,lowest=seat,r.servings end
        end
    end
    local target=s.target and (SEATS[s.target]+76) or (s.direction==1 and 660 or 48)
    local delta=target-s.x
    s.direction=delta>=0 and 1 or -1
    s.x=s.x+clamp(delta,-4,4)
    if math.abs(delta)<=4 then
        if s.target then s.state,s.age="serve",0
        else s.direction=-s.direction end
    end
end
function Buns:animate()
    self.shake=self.shake*0.76
    if self.notice_t then self.notice_t=math.max(0,self.notice_t-1) end
    self.cheer_cooldown=math.max(0,self.cheer_cooldown-1)
    for seat,r in ipairs(self.racers) do
        if seat==self.me then
            if r.chew_due then
                r.chew_due=r.chew_due-1
                if r.chew_due==0 then Sfx.play("chew"); r.chew_due=nil end
            end
            if r.new_dish==7 then Sfx.play("new_plate") end
            if self.phase=="playing" and r.boost>0 and r.boost%24==0 then Sfx.play("boost_flame") end
        end
        r.age=r.age+1; r.cheek=r.cheek*0.84
        r.refill=math.max(0,r.refill-1); r.new_dish=math.max(0,(r.new_dish or 0)-1)
        r.boost=math.max(0,r.boost-1); r.boost_cooldown=math.max(0,r.boost_cooldown-1)
        local a=self.G.contest and self.G.contest.chars[r.char]
        local count=a and (a.seated and #a.frames or #a.legacy) or 12
        count=math.max(2,count)
        r.frame_count=count
        local seq=a and a.seated and a.seq
        if seq then
            -- 停下：直接切帧（不倒放经过完整包子）；咬过就停在咬过的那帧
            if r.age>math.max(24,r.interval*1.3) then r.frame=r.bitten and seq.rest or 1
            else
                local f=r.frame+count/math.max(8,r.interval*1.4)
                if f>=seq.last+1 then f=seq.first+(f-seq.last-1)%(seq.last+1-seq.first) end
                if f>=seq.first then r.bitten=true end
                r.frame=f
            end
        elseif r.age>math.max(32,r.interval*1.6) then r.frame=1
        elseif r.age>math.max(24,r.interval*1.3) then
            r.frame=r.frame+(1-r.frame)*0.38
            if r.frame<1.05 then r.frame=1 end
        else r.frame=2+(r.frame-2+count/math.max(8,r.interval*1.4))%(count-1) end
        r.food_visual=r.food_visual+(r.mouths/Buns.FOODS[r.food].bites-r.food_visual)*0.25
    end
    for n=#self.particles,1,-1 do
        local p=self.particles[n]
        p.x,p.y,p.vy,p.life=p.x+p.vx,p.y+p.vy,p.vy+0.13,p.life-1
        if p.life<=0 then table.remove(self.particles,n) end
    end
    -- 连续狂按时也保持有界，掌机不积累不可见粒子。
    while #self.particles>180 do table.remove(self.particles,1) end
    for _,c in ipairs(self.crowd) do
        c.jump=math.max(0,c.jump-1); c.next=c.next-1
        if c.next<=0 then c.jump,c.next=36,love.math.random(130,300) end
    end
end
function Buns:update(input)
    if self.phase=="closed" then return end
    self.f=self.f+1
    if self.net then return self:update_net(input) end
    if self.phase=="select" then
        if input.left or input.right then
            self.difficulty=(self.difficulty-1+(input.right and 1 or -1))%3+1; Sfx.play("move")
            if self.options.on_difficulty then self.options.on_difficulty(self.difficulty) end
        end
        if (input.up or input.down) and self.options.pick then
            self.dessert=not self.dessert; self:set_opponents(self.options.pick(self.dessert)); Sfx.play("move")
        end
        if input.b then self.phase="closed"; self.on_done(nil); return end
        if input.a then self:begin() end
        return
    end
    if self.paused then
        if input.up or input.down then self.pause_exit=not self.pause_exit; Sfx.play("move") end
        if input.b or (input.a and not self.pause_exit) then self.paused=false; Sfx.play("menu_close")
        elseif input.a then self.paused=false; self:finish(true) end
        return
    end
    if input.b and (self.phase=="playing" or self.phase=="ready" or self.phase=="go" or self.phase=="intermission") then
        self.paused,self.pause_exit=true,false; Sfx.play("menu_open"); return
    end
    self:animate()
    self.phase_f=self.phase_f+1
    if self.phase=="ready" and self.phase_f%30==1 then
        Sfx.play("countdown_"..(3-math.floor(self.phase_f/30)))
    end
    if self.phase=="intermission" and self.phase_f==1 then Sfx.play("rank_flip") end
    if self.phase=="ready" and self.phase_f>=Buns.READY then
        self:enter_go()
    elseif self.phase=="go" and self.phase_f>=Buns.GO then self:start_playing()
    elseif self.phase=="playing" then
        self.auto_timer=math.max(0,self.auto_timer-1)
        local held=self.options.hold_to_eat and input.a_down
        if input.a or (held and self.auto_timer==0) then
            self:bite(2); self.auto_timer=self.racers[2].boost>0 and 12 or 18
        end
        if not held then self.auto_timer=0 end
        local d=Buns.DIFFICULTIES[self.difficulty]
        for _,seat in ipairs({1,3}) do
            local r=self.racers[seat]
            if self.round_elapsed>=r.next_boost and r.boost_cooldown==0 then
                self:boost(seat); r.next_boost=self.round_elapsed+Buns.AI[r.char].boost_every
            end
            r.timer=r.timer-1
            if r.timer<=0 then self:bite(seat); r.timer=self:ai_interval(r,d) end
        end
        self:update_server()
        local leader=self:ranking()
        if leader[1]~=self.leader and self.racers[leader[1]].score>0 then self.leader=leader[1]; self:cheer() end
        self.elapsed,self.round_elapsed=self.elapsed+1,self.round_elapsed+1
        if self.round_elapsed>=Buns.DURATION-300 and self.round_elapsed<Buns.DURATION and self.round_elapsed%60==0 then
            Sfx.play("timer_tick")
        end
        if self.round_elapsed>=Buns.DURATION then
            Sfx.play("round_end")
            local ranking,ranks=self:ranking()
            self.round_history[self.round]={ranking=ranking,ranks=ranks}
            if self.round<3 then self.phase,self.phase_f="intermission",0 else self:finish() end
        end
    elseif self.phase=="intermission" and self.phase_f>=Buns.INTERMISSION then
        self.round=self.round+1; self:start_round()
    else self:step_post(input) end
end
-- 比赛结束后的三个阶段（时间到 → 结算 → 颁奖）；联机时房主和客户端各自推进，不等快照。
function Buns:step_post(input)
    if self.phase=="timeup" and self.phase_f>=Buns.TIME_UP then self.phase,self.phase_f="results",0
    elseif self.phase=="results" then
        self.result_f=self.phase_f
        -- 数字与滴声共用 50ms 节拍；同一拍多列一起跳只发一声，保持清楚。
        local changed=false
        for _,r in ipairs(self.racers) do
            for kind,count in ipairs(r.counts) do
                if Buns.tally_count(count,kind,self.phase_f)~=Buns.tally_count(count,kind,self.phase_f-1) then changed=true end
            end
        end
        if changed then Sfx.play("score_tick") end
        if self.phase_f==165 then Sfx.play("score_total") end
        if self.phase_f==1 or self.phase_f==55 or self.phase_f==109 then Sfx.play("rank_flip") end
        if self.phase_f>=Buns.RESULT_WAIT then
            self:enter_podium()
        end
    elseif self.phase=="podium" then
        if self.phase_f==24 then Sfx.play(self.result.won and "champion_cheer" or "contest_lose") end
        if self.phase_f==40 then Sfx.play("confetti") end
        for _,p in ipairs(self.confetti) do p.y=p.y+p.speed; if p.y>480 then p.y=-20 end end
        if input.a and self.phase_f>=Buns.PODIUM_WAIT then
            self.phase,self.done="closed",true
            if self.net then self.net:close() end
            self.on_done(self.result)
        end
    end
end
function Buns:enter_podium()
    self.phase,self.phase_f="podium",0
    Sfx.play("award_drum")
    for n=1,90 do
        self.confetti[n]={x=love.math.random(20,700),y=love.math.random(-360,0),
            speed=love.math.random()*1.2+0.8,color=n%4+1,spin=love.math.random()*6}
    end
end
function Buns:enter_go()
    self.phase,self.phase_f="go",0
    Sfx.play("go")
    for seat=1,3 do self:voice(seat,"call") end
end
function Buns:start_playing()
    self.phase,self.phase_f="playing",0
    if not self.started then
        self.started=true
        if self.options.on_start then self.options.on_start() end
    end
end
-- ======================= 联机（net.lua） =======================
-- 房主权威：房主跑完整的比赛（倒计时、出菜、计时、判定、分数），每 1/20 秒广播一次全场快照；
-- 加入方只上传自己的按键（A 连按 = {t="p"}，按住状态变化 = {t="d",on=,hold=}），按快照画画面，
-- 自己的按键本地先做出咬一口的画面和声音（预测），分数等数字一律以房主快照为准。
-- 掉线：加入方掉线 → 房主让 AI 接管那个座位继续打；房主掉线 → 加入方回拉面店（结果出来之后掉线不影响结算）。
Buns.SEAT_OF_SLOT={[1]=2,[2]=1,[3]=3}   -- 房主坐中间（座位 2），加入方依次坐左（座位 1）、右（座位 3）
local PHASE_ORDER={ready=1,go=2,playing=3,intermission=4,timeup=5,results=6,podium=7}
Buns.PHASE_ORDER=PHASE_ORDER
-- spec = {session=Net 会话, chars={[座位]=角色编号}, humans={[座位]=槽位}, me=自己的座位, difficulty=}
function Buns.new_net(G,spec,on_done,options)
    options=options or {}
    local S=spec.session
    local self=setmetatable({G=G,player=spec.chars[spec.me],on_done=on_done,options=options,phase="ready",phase_f=0,
        f=0,elapsed=0,round=1,round_elapsed=0,bites={0,0,0},racers={},dessert=false,net=S,keep_running=true,
        difficulty=clamp(math.floor(tonumber(spec.difficulty) or 1),1,3),paused=false,result_f=0,
        auto_timer=0,particles={},confetti={},shake=0,cheer_cooldown=0,round_history={},
        server={x=48,direction=1,state="walk",age=0,deliveries=0},crowd={},me=spec.me,humans={},
        remote_in={},slot_seat={},net_tick=0,sent_down=false,sent_hold=false},Buns)
    for seat,slot in pairs(spec.humans) do
        self.humans[seat]=true; self.slot_seat[slot]=seat
        local m=S.members[slot]
        self.remote_in[seat]={press=0,down=false,hold=m and m.hold or false}
    end
    self:set_racers(spec.chars)
    S.on_input=function(slot,d) self:net_input(slot,d) end
    S.on_state=function(d)
        self.snap_count=(self.snap_count or 0)+1
        if not self.result and (PHASE_ORDER[d.ph] or 0)>=PHASE_ORDER.timeup then
            self.snap_in=nil
            self:apply_snapshot(d)
        else self.snap_in=d end
    end
    S.on_leave=function(slot) self:net_leave(slot) end
    S.on_host_lost=function() self:net_host_lost() end
    S.on_lobby=nil; S.on_start=nil
    Voice.stop(); self:start_round()
    return self
end
function Buns:net_input(slot,d)
    local seat=self.slot_seat[slot]
    local ri=seat and self.humans[seat] and self.remote_in[seat]
    if not ri then return end
    if d.t=="p" then ri.press=math.min(8,ri.press+1)
    elseif d.t=="d" then ri.down=d.on and true or false; ri.hold=d.hold and true or false end
end
-- 某位加入方掉线：座位交给 AI（沿用同一个角色的 AI 性格和难度）
function Buns:net_leave(slot)
    local seat=self.slot_seat[slot]
    if not seat or not self.humans[seat] or seat==self.me then return end
    self.humans[seat]=nil; self.remote_in[seat]=nil
    local r=self.racers[seat]
    r.timer=math.min(r.timer,10); r.ai_takeover=true
    self.taken_over=(self.taken_over or 0)+1
    self.notice_t=300
end
function Buns:net_host_lost()
    if self.result or self.done then return end   -- 结果已出：房主走了不影响结算和领奖
    self.done=true; self.phase="closed"
    self.net:close()
    self.on_done(nil,"host_lost")
end
function Buns:net_leave_match()
    self.done=true; self.phase="closed"
    self.net:close()
    self.on_done(nil,"left")
end
function Buns:update_net(input)
    local S=self.net
    S:update()
    if self.done then return end
    if self.paused then
        if input.up or input.down then self.pause_exit=not self.pause_exit; Sfx.play("move") end
        if input.b or (input.a and not self.pause_exit) then self.paused=false; Sfx.play("menu_close")
        elseif input.a then self:net_leave_match(); return end
        input={}   -- 离开确认面板开着：比赛照常走，这时按键不吃东西
    elseif input.b and (self.phase=="playing" or self.phase=="ready" or self.phase=="go" or self.phase=="intermission") then
        self.paused,self.pause_exit=true,false; Sfx.play("menu_open"); input={}
    end
    local host=S.role=="host"
    if not host and self.snap_in then local d=self.snap_in; self.snap_in=nil; self:apply_snapshot(d) end
    if not host then
        -- 按住状态（连发由房主按这个状态算；本地同样的节奏只做画面）
        local down=input.a_down and not self.paused and true or false
        local hold=self.options.hold_to_eat and true or false
        if down~=self.sent_down or hold~=self.sent_hold then
            self.sent_down,self.sent_hold=down,hold
            S:send_input({t="d",on=down,hold=hold})
        end
    end
    self:animate()
    self.phase_f=self.phase_f+1
    if self.phase=="ready" and self.phase_f%30==1 and self.phase_f<Buns.READY then
        Sfx.play("countdown_"..(3-math.floor(self.phase_f/30)))
    end
    if self.phase=="intermission" and self.phase_f==1 then Sfx.play("rank_flip") end
    if self.phase=="ready" and self.phase_f>=Buns.READY then self:enter_go()
    elseif self.phase=="go" and self.phase_f>=Buns.GO then self:start_playing()
    elseif self.phase=="playing" then
        if host then self:host_playing(input) else self:client_playing(input) end
    elseif self.phase=="intermission" and self.phase_f>=Buns.INTERMISSION then
        if host then self.round=self.round+1; self:start_round() end
    else self:step_post(input) end
    if host and not self.done then self:net_send() end
end
function Buns:host_playing(input)
    local d=Buns.DIFFICULTIES[self.difficulty]
    for seat=1,3 do
        if self.humans[seat] then
            local r=self.racers[seat]
            local presses,down,hold
            if seat==self.me then presses,down,hold=input.a and 1 or 0,input.a_down,self.options.hold_to_eat
            else
                local ri=self.remote_in[seat]
                presses,down,hold=math.min(ri.press,3),ri.down,ri.hold
                ri.press=ri.press-presses
            end
            local held=hold and down
            r.auto=math.max(0,r.auto-1)
            if presses==0 and held and r.auto==0 then presses=1 end
            for _=1,presses do self:bite(seat); r.auto=r.boost>0 and 12 or 18 end
            if not held then r.auto=0 end
        end
    end
    for seat=1,3 do
        if not self.humans[seat] then
            local r=self.racers[seat]
            if self.round_elapsed>=r.next_boost and r.boost_cooldown==0 then
                self:boost(seat); r.next_boost=self.round_elapsed+Buns.AI[r.char].boost_every
            end
            r.timer=r.timer-1
            if r.timer<=0 then self:bite(seat); r.timer=self:ai_interval(r,d) end
        end
    end
    self:update_server()
    local leader=self:ranking()
    if leader[1]~=self.leader and self.racers[leader[1]].score>0 then self.leader=leader[1]; self:cheer() end
    self.elapsed,self.round_elapsed=self.elapsed+1,self.round_elapsed+1
    if self.round_elapsed>=Buns.DURATION-300 and self.round_elapsed<Buns.DURATION and self.round_elapsed%60==0 then
        Sfx.play("timer_tick")
    end
    if self.round_elapsed>=Buns.DURATION then
        Sfx.play("round_end")
        local ranking,ranks=self:ranking()
        self.round_history[self.round]={ranking=ranking,ranks=ranks}
        if self.round<3 then self.phase,self.phase_f="intermission",0 else self:finish() end
    end
end
function Buns:client_playing(input)
    local r=self.racers[self.me]
    local held=self.options.hold_to_eat and input.a_down
    r.auto=math.max(0,r.auto-1)
    local press=input.a and true or false
    if press or (held and r.auto==0) then
        self:visual_bite(self.me); r.vis_bites=r.vis_bites+1   -- 预测：画面和声音先出，数字等房主
        if press then self.net:send_input({t="p"}) end
        r.auto=r.boost>0 and 12 or 18
    end
    if not held then r.auto=0 end
    local s=self.server
    s.age=s.age+1
    if s.tx then s.x=s.x+clamp(s.tx-s.x,-6,6) end
    self.elapsed=self.elapsed+1
    self.round_elapsed=math.min(self.round_elapsed+1,Buns.DURATION-1)   -- 回合结束以房主快照为准
    if self.round_elapsed>=Buns.DURATION-300 and self.round_elapsed%60==0 then Sfx.play("timer_tick") end
end
function Buns:net_snapshot()
    local d={ph=self.phase,pf=self.phase_f,rd=self.round,re=self.round_elapsed,el=self.elapsed,r={}}
    for seat,r in ipairs(self.racers) do
        d.r[seat]={f=r.food,m=r.mouths,sv=r.servings,c={r.counts[1],r.counts[2],r.counts[3]},sc=r.score,tb=r.total_bites,
            cr=r.crumbs,bo=r.boost,bc=r.boost_cooldown,rm=r.round_mouths or 0,rf=r.refill,pt=r.portion,ai=not self.humans[seat]}
    end
    local s=self.server
    d.sv={x=s.x,d=s.direction,st=s.state,tg=s.target or 0,ag=s.age,dl=s.deliveries}
    return d
end
function Buns:net_send()
    self.net_tick=self.net_tick+1
    local key=self.round*10+PHASE_ORDER[self.phase]
    local critical=key~=self.last_key
    if critical or self.net_tick%3==0 then
        self.last_key=key
        self.net:broadcast(self:net_snapshot(),critical)   -- 阶段/回合变化用可靠通道，平时每 3 个逻辑帧（1/20 秒）一次不可靠
    end
end
function Buns:apply_snapshot(d)
    local key_new,key_cur=d.rd*10+(PHASE_ORDER[d.ph] or 0),self.round*10+PHASE_ORDER[self.phase]
    local advance=key_new>key_cur
    if advance and d.ph=="ready" then self.round=d.rd; self:start_round() end
    for seat=1,3 do
        local s,r=d.r[seat],self.racers[seat]
        if s then
            local before=r.counts[1]+r.counts[2]+r.counts[3]
            r.food,r.mouths,r.servings,r.score,r.portion=s.f,s.m,s.sv,s.sc,s.pt
            r.counts={s.c[1],s.c[2],s.c[3]}
            r.crumbs={}
            for n=1,#s.cr do r.crumbs[n]=s.cr[n] end
            r.round_mouths,r.boost_cooldown=s.rm,s.bc
            if s.bo>r.boost+20 then   -- 刚开始加速
                if seat==self.me then Sfx.play("boost_start") end
                self:voice(seat,"call"); self:cheer()
            end
            r.boost=s.bo
            if s.rf>r.refill then r.refill=s.rf end
            if r.counts[1]+r.counts[2]+r.counts[3]>before then self:dish_visual(seat) end
            if s.tb>r.vis_bites then
                if seat~=self.me or s.tb>r.vis_bites+1 then self:visual_bite(seat) end
                r.vis_bites=s.tb
            elseif r.vis_bites>s.tb+4 then r.vis_bites=s.tb end
            r.total_bites=s.tb; self.bites[seat]=s.tb
            self.humans[seat]=(not s.ai) and true or nil
        end
    end
    local sv,server=d.sv,self.server
    if sv then
        if sv.dl>server.deliveries then Sfx.play("shisa_serve") end
        server.deliveries,server.state,server.direction,server.age,server.tx=sv.dl,sv.st,sv.d,sv.ag,sv.x
        server.target=sv.tg>0 and sv.tg or nil
        if advance and d.ph=="ready" then server.x=sv.x end
    end
    if advance then
        local order=PHASE_ORDER[d.ph]
        if d.rd>1 or order>=PHASE_ORDER.playing then self.started=true end
        if order>=PHASE_ORDER.intermission then Sfx.play("round_end") end
        if order>=PHASE_ORDER.timeup and not self.result then self:finish() end
        if d.ph=="go" then self:enter_go()
        elseif d.ph=="playing" then self.phase=d.ph
        elseif d.ph=="intermission" then
            local ranking,ranks=self:ranking()
            self.round_history[self.round]={ranking=ranking,ranks=ranks}
            self.phase=d.ph
        elseif d.ph=="results" then self.phase=d.ph
        elseif d.ph=="podium" then self:enter_podium() end
        if d.ph~="ready" then self.phase_f=d.pf end
    elseif d.ph==self.phase then
        -- 快照在路上要花时间，所以本地略微领先房主是正常的：只在落后 >2 帧时追上、领先 >20 帧时退回，不来回倒带
        local function sync(mine,theirs) if theirs-mine>2 or mine-theirs>20 then return theirs end return mine end
        self.phase_f=sync(self.phase_f,d.pf)
        if d.ph=="playing" then
            self.round_elapsed=math.min(sync(self.round_elapsed,d.re),Buns.DURATION-1)
            self.elapsed=sync(self.elapsed,d.el)
        end
    end
end
function Buns:pose(seat,index)
    local r=self.racers[seat]
    local a=self.G.contest and self.G.contest.chars[r.char]
    index=math.floor(index or r.frame)
    if a then
        if a.seated then return a.frames[clamp(index,1,#a.frames)],true end
        if #a.legacy>0 then return a.legacy[clamp(index,1,#a.legacy)],false end
    end
    -- 没有坐姿/比赛帧：用平时的吃东西连贯动作（contest → eat），不再定格成一张站立图
    local c=self.G.chars[r.char]
    if c then
        for _,act in ipairs({"eat","contest"}) do
            local fs=c.anim and c.anim[act] and c.anim[act].frames
            if fs and #fs>1 then return fs[(index-1)%#fs+1],false end
        end
        return c.img,false
    end
    if a and a.still then return a.still,false end
end
-- 鼓腮只许轻微：横向 ≤+3%、纵向 ≥-3%（规则 11/15：不准拉伸身体）
function Buns.squash(cheek)
    return 1,1 -- 2026-11-02：不再压扁，咬一口靠帧动画表现
end
function Buns:draw_character(seat)
    local x,r=SEATS[seat],self.racers[seat]
    local img,seated=self:pose(seat)
    local function draw(img,alpha)
        if not img then return end
        local sx,sy=Buns.squash(r.cheek)   -- 咬一口的鼓腮 ≤3%：再大就像整个人变胖变瘦
        -- 固定比例：所有角色图已按「脸宽」校准（工具/统一尺寸.py），这里统一乘 CHAR_SCALE，
        -- 不再按座位框各自缩放，保持角色之间原作的身高/大小差距。
        local scale=Buns.CHAR_SCALE
        local hide=seated and 0 or 0.18   -- 站立后备图：手捧食物在胸前，只藏脚和肚子下半
        local bottom=seated and Buns.SEAT_BOTTOM or TABLE_Y
        local by=bottom+img:getHeight()*scale*sy*hide
        -- 头顶不顶到名牌（y≥112）：太高就整体往下沉
        local topy=by-img:getHeight()*scale*sy
        if topy<112 then by=by+(112-topy) end
        by=by-math.sin(math.min(1,r.age/math.max(10,r.interval))*math.pi)*r.cheek*2
        love.graphics.setColor(1,1,1,alpha)
        Textures.draw(img,x,by,0,scale*sx,scale*sy,img:getWidth()/2,img:getHeight())
    end
    if img then
        -- 只画当前整帧：以前把下一帧半透明叠上去，手和包子会出现两份半透明残影（2026-10-24 录像）
        draw(img,1)
        if not seated and r.age<22 then
            local t=clamp(r.age/22,0,1)
            local lift=math.sin(t*math.pi)
            self:draw_food(r.food,1,x+20-12*lift,291-30*lift,17*(1-t*0.7),15*(1-t*0.7),1-t*0.6)
        end
    else
        love.graphics.setColor(0.85,0.79,0.68); love.graphics.circle("fill",x,244,46)
        love.graphics.ellipse("fill",x,310,64,46)
    end
end
function Buns:food_image(kind,stage)
    local a=self.G.contest
    return a and a.food[Buns.FOODS[kind].id] and a.food[Buns.FOODS[kind].id][stage]
end
function Buns:draw_food(kind,stage,x,y,w,h,alpha,sx,sy)
    local img=self:food_image(kind,stage)
    if img then fit_image(img,x,y,w,h,alpha,sx,sy); return end
    love.graphics.push(); love.graphics.translate(x,y); love.graphics.scale(sx or 1,sy or 1)
    local colors={{0.96,0.72,0.34},{0.97,0.94,0.81},{0.91,0.70,0.42}}
    local c=colors[kind]; love.graphics.setColor(c[1],c[2],c[3],alpha or 1)
    if stage==4 then love.graphics.ellipse("fill",0,0,w*0.18,h*0.08)
    else
        local size=1-(stage-1)*0.23
        love.graphics.ellipse("fill",0,0,w*0.46*size,h*0.4*size)
        love.graphics.setColor(0.40,0.25,0.14,alpha or 1); love.graphics.ellipse("line",0,0,w*0.32*size,h*0.22*size)
    end
    love.graphics.pop()
end
function Buns:draw_plate(seat)
    local x,r=SEATS[seat],self.racers[seat]
    local plate=self.G.contest and self.G.contest.plate
    if plate then fit_image(plate,x,354,202,94)
    else
        love.graphics.setColor(0.97,0.94,0.85); love.graphics.ellipse("fill",x,353,99,43)
        love.graphics.setColor(0.73,0.67,0.52); love.graphics.ellipse("line",x,353,86,33)
    end
    for i,kind in ipairs(r.crumbs) do self:draw_food(kind,4,x-73+(i-1)*18,379,20,16) end
    for n=1,math.max(0,r.servings-1) do self:draw_food(r.food,1,x-58+(n-1)*42,329,46,40) end
    local progress=clamp(r.food_visual*3,0,2.99)
    local stage=1+math.floor(progress); local blend=progress-math.floor(progress)
    local squish=math.sin(r.age*0.6)*r.cheek*0.09
    local slide=(r.new_dish or 0)/12
    self:draw_food(r.food,stage,x+slide*20,352-slide*6,83*(1-r.food_visual*0.16),68,1,1+squish,1-squish)
    self:draw_food(r.food,math.min(4,stage+1),x+slide*20,352-slide*6,83*(1-r.food_visual*0.16),68,blend,1+squish,1-squish)
    -- 热气位于食物层，每份三缕，透明度随上升消散。
    for n=1,3 do
        local t=(self.f+n*18)%72/72
        love.graphics.setColor(1,0.98,0.90,(1-t)*0.25)
        love.graphics.setLineWidth(2)
        local px=x-16+n*9+math.sin(t*6+n)*4
        love.graphics.line(px,322-t*25,px+3,316-t*25,px,310-t*25)
    end
    if r.refill>0 then
        local t=1-r.refill/36
        love.graphics.setColor(1,0.87,0.35,(1-t)*0.9); love.graphics.ellipse("line",x,349,92+t*20,37+t*9)
        self:draw_food(r.food,1,x+55*(1-ease(t)),313-16*math.sin(t*math.pi),46,40,1-t)
    end
    local f=Buns.FOODS[r.food]
    if self:panel_up() or self.phase~='playing' then return end   -- 预备/开吃/时间到大字期间也不画（cx1），面板/暗幕下不画（a1）
    -- 座位下四行（余量 393／名字 413／分数 432／加速提示 457）各留 3px 以上，不贴在一起
    UI.fit(r.servings>0 and L("buns.dish",L("buns.food."..f.id),r.servings) or L("buns.serving"),x-96,393,1,UI.C.white,192,"center")
end
-- 选择／回合排名／暂停面板盖在桌面下半部时，座位名字、分数、余量那几行只会从面板边缘露出半截，干脆不画。
function Buns:panel_up()
    return self.phase=="select" or self.phase=="intermission" or self.paused
        or self.phase=="results" or self.phase=="podium" or self.phase=="closed"   -- 结算/颁奖的半透明暗幕下不透出「余 N 份」
end
function Buns:draw_crowd()
    local a=self.G.contest
    for n,c in ipairs(self.crowd) do
        -- 观众站在桌子后面，和参赛者同一套比例（远一点，乘 0.85），下半身被桌子挡住
        local x=64+(n-1)*118   -- 六位观众都在画面内，不把最后两位放到 -12/732。
        local jump=math.sin(c.jump/36*math.pi)*14
        local art=a and a.crowd[c.id]
        local img=art and (c.jump>0 and art.cheer[1+math.floor((36-c.jump)/6)%math.max(1,#art.cheer)] or art.still)
        if img then
            local sc=Buns.CHAR_SCALE*0.85
            love.graphics.setColor(0.86,0.84,0.82)   -- 后排稍暗，和前排参赛者区分
            Textures.draw(img,x,TABLE_Y+1-jump,0,sc,sc,img:getWidth()/2,img:getHeight())   -- 只遮脚底，主体遮挡低于 15%。
        else love.graphics.setColor(0.85,0.77,0.64,0.8); love.graphics.circle("fill",x,179-jump,15) end
    end
end
function Buns:draw_server()
    local s,a=self.server,self.G.contest
    local frame=1+math.floor(s.age/7)%math.max(1,a and #a.server or 1)
    if a and #a.server>=24 then
        frame=s.state=="serve" and (17+math.min(7,math.floor(s.age/5))) or (1+math.floor(s.age/7)%16)
    elseif s.state=="serve" then frame=1 end
    local img=a and (a.server[frame] or a.shisa)
    local bob=s.state=="walk" and math.sin(s.age*0.3)*2 or -math.sin(s.age/36*math.pi)*6
    if img then
        -- 狮萨和角色同一比例（立绘按脸宽校准过；端盘帧另外按身高对齐立绘）
        local sc=Buns.CHAR_SCALE*0.85*(a.server_k or 1)
        love.graphics.setColor(1,1,1)
        Textures.draw(img,s.x,TABLE_Y+10+bob,0,sc*s.direction,sc,img:getWidth()/2,img:getHeight())   -- 站在桌子后面的地上
    else
        love.graphics.setColor(1,0.82,0.47); love.graphics.circle("fill",s.x,215+bob,20)
        love.graphics.ellipse("fill",s.x,250+bob,23,27)
    end
    -- 真图狮萨自带托盘和菜，不再叠程序托盘。
    if a and #a.server>0 then return end
    local reach=s.state=="serve" and math.sin(s.age/36*math.pi)*15 or 0
    love.graphics.setColor(0.94,0.92,0.83); love.graphics.ellipse("fill",s.x+s.direction*(22+reach),249+bob,23,7)
    self:draw_food(self.round,1,s.x+s.direction*(22+reach),241+bob,27,23)
end
function Buns:draw_boost()
    local active=false
    for _,r in ipairs(self.racers) do if r.boost>0 then active=true end end
    if active then
        love.graphics.setLineWidth(2)
        for n=1,22 do
            local x=(n*79-self.f*12)%820-50
            local y=110+(n*37)%182
            love.graphics.setColor(1,0.90,0.48,0.25); love.graphics.line(x,y,x+36,y-6)
        end
    end
    local flames=self.G.contest and self.G.contest.boost or {}
    for seat,r in ipairs(self.racers) do if r.boost>0 and #flames>0 then
        -- 加速光效图：画在选手身后（先于角色绘制），底边落在桌沿，不遮脸
        local img=flames[1+math.floor(self.f/5)%#flames]
        local sc=200/img:getHeight()
        love.graphics.setColor(1,1,1,0.85)
        Textures.draw(img,SEATS[seat],TABLE_Y+8,0,sc,sc,img:getWidth()/2,img:getHeight())
    elseif r.boost>0 then
        local x=SEATS[seat]
        for n=-2,2 do
            local wave=math.sin(self.f*0.35+n)*8
            love.graphics.setColor(1,0.58,0.16,0.30)
            love.graphics.polygon("fill",x+n*40-15,294,x+n*40,225+wave-math.abs(n)*4,x+n*40+15,294)
            love.graphics.setColor(1,0.88,0.38,0.38); love.graphics.circle("fill",x+n*40,276,10)
        end
    end end
end
-- 同分并列：显示「并列第N」
local function tied(ranks,seat)
    for other,rank in pairs(ranks) do if other~=seat and rank==ranks[seat] then return true end end
    return false
end
Buns.tied=tied
function Buns:draw_ranking()
    local ranking,ranks=self:ranking()
    UI.panel(60,310,600,134,0.97)
    UI.fit(L("buns.round_rank",self.round),80,317,2,nil,560,"center")
    -- 三张卡各在自己的位置从面板下沿依次升起：不横穿彼此、不出画面（以前左右各飞 760px，入场帧叠字、第一名被切到画面外）
    love.graphics.push("all")
    love.graphics.intersectScissor(60,345,600,97)
    for pos,seat in ipairs(ranking) do
        local t=ease(clamp((self.phase_f-(pos-1)*6)/22,0,1))
        local x,y=75+(pos-1)*195,355+(1-t)*90
        UI.panel(x,y,180,77,0.96)
        UI.fit(L(tied(ranks,seat) and "buns.rank_tie" or "buns.rank",ranks[seat],L.line(self.racers[seat].char,"name")),x+8,y+8,2,seat==self.me and UI.C.red or UI.C.ink,164,"center")
        UI.fit(L("buns.score",self.racers[seat].score),x+8,y+42,2,nil,164,"center")
    end
    love.graphics.pop()
end
-- 三帧一跳（50ms），48 帧数完一行；三行仍在总分出现前完整显示。
function Buns.tally_count(count,kind,frame)
    local start=(kind-1)*54
    local progress=clamp(math.floor((frame-start)/3)*3/48,0,1)
    return math.floor(count*progress)
end
function Buns:draw_results()
    love.graphics.setColor(0.10,0.07,0.06,0.95); love.graphics.rectangle("fill",24,20,672,440,12)
    UI.fit(L("buns.results"),40,32,3,UI.C.yellow,640,"center")
    for seat,x in ipairs(SEATS) do
        UI.fit(L.line(self.racers[seat].char,"name"),x-96,85,2,seat==self.me and UI.C.yellow or UI.C.white,192,"center")
        for kind,f in ipairs(Buns.FOODS) do
            local start=(kind-1)*54
            if self.result_f>=start then
                local count=self.racers[seat].counts[kind]
                local shown=Buns.tally_count(count,kind,self.result_f)
                local y=138+(kind-1)*62
                self:draw_food(kind,1,x-72,y+13,38,35)
                UI.fit(L("buns.row",shown,shown*f.points),x-47,y,2,UI.C.white,145,"left")
            end
        end
        if self.result_f>=165 then UI.fit(L("buns.total",self.racers[seat].score),x-98,342,2,UI.C.yellow,196,"center") end
    end
    UI.fit(L("buns.tally_hint"),45,410,1,UI.C.white,630,"center")
end
function Buns:draw_podium()
    love.graphics.setColor(0.12,0.08,0.05,0.85); love.graphics.rectangle("fill",24,22,672,436,12)
    UI.fit(L("buns.awards"),40,35,3,UI.C.yellow,640,"center")
    local art=self.G.contest and self.G.contest.podium
    local rise=ease(self.phase_f/50)
    local K=0.75
    local labels={}
    local slots={360,184,536}
    local pieces={{x=204,w=194,center=300,top=0,bottom=96},{x=0,w=204,center=119,top=43,bottom=123},{x=398,w=202,center=483,top=59,bottom=132}}
    self.podium_layout={}
    for pos,seat in ipairs(self.result.ranking) do
        local rank=self.result.ranks[seat]
        local piece=pieces[rank]
        local slot={x=slots[pos]}
        local y=228+piece.top*K+(1-rise)*40
        local place=L(tied(self.result.ranks,seat) and "buns.place_tie" or "buns.place",rank)
        local name=L.line(self.racers[seat].char,"name")
        if art then
            love.graphics.push('all')
            love.graphics.intersectScissor(slot.x+(piece.x-piece.center)*K,y,piece.w*K,(240-piece.top)*K)
            love.graphics.setColor(1,1,1,rise)
            Textures.draw(art,slot.x-piece.center*K,y-piece.top*K,0,K,K)
            love.graphics.pop()
        else
            love.graphics.setColor(rank==1 and {0.95,0.72,0.22} or rank==2 and {0.70,0.77,0.81} or {0.73,0.48,0.30})
            love.graphics.rectangle("fill",slot.x-76,y,152,408-y,8)
        end
        local width=rank==1 and 116 or 100
        local box={x=slot.x-width/2,y=y+7,w=width,h=(piece.bottom-piece.top)*K-14}
        self.podium_layout[seat]={rank=rank,y=y,medal=rank,box=box}
        -- 名次和名字写在本名次那块台子的木牌正面（a1）：两行 18px，y+5／y+26 落在牌内（左二约 y+4…y+54、右三约 y+3…y+47）；
        -- 台子淡入过半才写；彩带之后再写，飘落的彩带不盖住名字
        if rise>=0.6 then
            labels[#labels+1]=function()
                -- 木牌浅色内面：冠军约 128px、二三名约 108px。长名字（くりまんじゅう 约 126px）以前按 128 宽写，
                -- 两端压到木牌深色边框上、像被切掉（final-b）；整行等比缩到牌内，不滚动、不出牌。
                local inner=rank==1 and 128 or 108
                for _,line in ipairs({{place,y+(art and 5 or 12),UI.C.ink},{name,y+(art and 26 or 42),seat==self.me and UI.C.red or UI.C.ink}}) do
                    local font=UI.font[1]
                    local sc=math.min(1,inner/math.max(1,font:getWidth(line[1])))
                    love.graphics.push()
                    love.graphics.translate(slot.x-inner/2,line[2]+font:getHeight()*(1-sc)/2)
                    love.graphics.scale(sc,sc)
                    UI.text(line[1],0,0,1,line[3],inner/sc,"center")
                    love.graphics.pop()
                end
            end
        end
        -- 全身站立图（主角 assets/<en>.png、配角 assets/cast/<id>.png，已按脸宽统一），
        -- 固定 CHAR_SCALE，脚底踩在台面；冠军整只跳起。坐姿比赛帧只有上半身，不能用在台上。
        local c=self.G.contest and self.G.contest.chars[self.racers[seat].char]
        local img=c and c.still or (self.G.chars[self.racers[seat].char] or {}).img
        local jump=rank==1 and math.abs(math.sin(self.phase_f*math.pi/42))*14 or 0
        if img then
            local sc=Buns.CHAR_SCALE
            love.graphics.setColor(0.18,0.12,0.08,0.25)
            love.graphics.ellipse("fill",slot.x,y+2,img:getWidth()*sc*0.32*(1-jump/60),5)
            love.graphics.setColor(1,1,1)
            Textures.draw(img,slot.x,y+2-jump,0,sc,sc,img:getWidth()/2,img:getHeight())
        else love.graphics.setColor(1,0.9,0.7); love.graphics.circle("fill",slot.x,y-40-jump,30) end
    end
    local colors={UI.C.yellow,UI.C.pink,UI.C.blue,UI.C.green}
    local pieces=self.G.contest and self.G.contest.confetti or {}
    for _,p in ipairs(self.confetti) do
        local piece=pieces[(p.color-1)%math.max(1,#pieces)+1]
        love.graphics.push(); love.graphics.translate(p.x+math.sin(self.f*0.04+p.spin)*10,p.y)
        love.graphics.rotate(self.f*0.04+p.spin)
        if piece then love.graphics.setColor(1,1,1); Textures.draw(piece,0,0,0,0.4,0.4,piece:getWidth()/2,piece:getHeight()/2)
        else love.graphics.setColor(colors[p.color]); love.graphics.rectangle("fill",-3,-2,6,4) end
        love.graphics.pop()
    end
    for _,label in ipairs(labels) do label() end
    local r=self.result
    UI.fit(L("buns.payout",r.base_coins,r.bonus,r.coins),40,412,1,UI.C.white,640,"center")
    if self.phase_f>=Buns.PODIUM_WAIT then UI.fit(L("buns.back"),40,436,1,UI.C.yellow,640,"center") end
end
function Buns:draw()
    local G,a=self.G,self.G.contest
    local bg=a and a.bg or G.img and (G.img.bg_ramen or G.img.bg_picnic)
    love.graphics.push("all")
    if self.shake>0.1 and not self.paused then love.graphics.translate(math.sin(self.f*2.1)*self.shake,math.cos(self.f*1.7)*self.shake*0.4) end
    if bg then
        Backdrop.draw_image(bg)   -- 室内：夜里暖灯、窗外天空跟时段（g7）
    else love.graphics.clear(0.78,0.63,0.43) end
    -- 结算/颁奖独占画面，不在不透明结果页下面继续画上一阶段的角色和文字。
    if self.phase=='results' then love.graphics.pop(); self:draw_results(); return end
    if self.phase=='podium' or self.phase=='closed' and self.result then love.graphics.pop(); self:draw_podium(); return end
    self:draw_boost(); self:draw_crowd(); self:draw_server()
    for seat=1,3 do self:draw_character(seat) end
    if a and a.table then
        local t=a.table; local top=Buns.TABLE_TOP
        love.graphics.setColor(1,1,1); Textures.draw(t,0,top,0,720/t:getWidth(),(480-top)/t:getHeight())
    else
        love.graphics.setColor(0.62,0.35,0.18); love.graphics.rectangle("fill",0,TABLE_Y,720,182)
        love.graphics.setColor(0.83,0.55,0.29); love.graphics.rectangle("fill",0,TABLE_Y,720,120)
    end
    for seat=1,3 do self:draw_plate(seat) end
    for _,p in ipairs(self.particles) do
        love.graphics.setColor(0.98,0.78,0.41,p.life/24); love.graphics.rectangle("fill",p.x,p.y,3,2)
    end
    love.graphics.pop()
    -- 所有文字只在 HUD / 桌面；不在角色或观众头顶放名字、对白或加速字。
    UI.panel(10,6,700,57,0.91)
    UI.fit(L("buns.round",self.round,L("buns.food."..Buns.FOODS[self.round].id)),20,10,2,nil,268,"left")
    UI.fit(L("buns.clock",math.ceil((Buns.DURATION-self.round_elapsed)/60)),303,7,4,nil,114,"center")
    UI.fit(L(self.options.hold_to_eat and "buns.hold_hint" or "buns.tap_hint"),442,12,1,nil,256,"right")
    UI.fit(L("buns.difficulty."..Buns.DIFFICULTIES[self.difficulty].id).." · "..L("buns.pause_hint"),442,35,1,nil,256,"right")
    for seat,x in ipairs(self:panel_up() and {} or SEATS) do
        UI.fit(L.line(self.racers[seat].char,"name"),x-90,413,1,UI.C.white,180,"center")
        UI.outlined(L("buns.score",self.racers[seat].score),x-95,432,2,seat==self.me and UI.C.yellow or UI.C.white,190)
        if self.racers[seat].boost>0 then
            love.graphics.setColor(1,0.76,0.19); love.graphics.rectangle("fill",x-65,454,130*self.racers[seat].boost/180,3)
        end
    end
    if not self:panel_up() then
        -- 有人掉线、电脑接手：提示占用底部提示行 4 秒（放在角色头顶会盖住观众）
        if (self.notice_t or 0)>0 then UI.fit(L("mp.takeover"),150,457,1,UI.C.yellow,420,"center")
        else UI.fit(L(self.racers[self.me].boost>0 and "buns.boost" or "buns.combo_hint"),210,457,1,UI.C.white,300,"center") end
    end
    if not self.paused then
    if self.phase=="select" then
        UI.panel(64,309,592,141,0.97)
        UI.fit(L("buns.title"),80,316,2,nil,560,"center")
        UI.fit(L("buns.difficulty."..Buns.DIFFICULTIES[self.difficulty].id),80,346,2,UI.C.red,560,"center")
        UI.fit(L(self.dessert and "buns.dessert" or "buns.normal"),80,380,1,nil,560,"center")
        UI.fit(L("buns.select_hint"),80,418,1,nil,560,"center")
    elseif self.phase=="ready" or self.phase=="go" or self.phase=="timeup" then
        UI.outlined(L(self.phase=="timeup" and self.result and self.result.aborted and "buns.aborted" or "buns."..self.phase),80,334,4,self.phase=="go" and UI.C.green or UI.C.yellow,560)
    elseif self.phase=="intermission" then self:draw_ranking()
    end
    end
    if self.paused then
        UI.panel(150,309,420,130,0.97)
        UI.fit(L(self.net and "mp.leave_title" or "buns.paused"),170,316,3,nil,380,"center")
        UI.fit(L(self.pause_exit and (self.net and "mp.leave" or "buns.exit") or "buns.resume"),170,355,2,nil,380,"center")
        if self.net then
            UI.fit(L(self.net.role=="host" and "mp.leave_host_hint" or "mp.leave_client_hint"),170,387,1,nil,380,"center")
            UI.fit(L("buns.pause_menu"),170,411,1,nil,380,"center")
        else UI.fit(L("buns.pause_menu"),170,406,1,nil,380,"center") end
    end
end
return Buns

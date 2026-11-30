local Roam, Anim, Family = require("roam"), require("anim"), require("family")
local Voice = require("voice")
local M = {}

function M.bounds(r)
    local a = r.area
    for i, s in ipairs(r.actors) do
        assert(s.x >= a.x1-0.001 and s.x <= a.x2+0.001 and s.y >= a.y1 and s.y <= a.y2,
            r.area_key.." bounds char="..i)
        for j = i+1, 3 do
            local other = r.actors[j]
            assert(math.abs(s.x-other.x) >= s.radius+other.radius+3.99,
                r.area_key.." overlap "..i.."/"..j)
        end
        -- 全身（含程序摆动）不能进入右侧地点选项或左侧地图列表。
        if r.area_key:match("^home") then
            -- 家：身体外沿不进前景家具列（homes.lua 的 left/right）
            assert(s.x-s.radius>=r.area.left-0.001 and s.x+s.radius<=r.area.right+0.001, r.area_key.." furniture columns")
        else
            if r.area_key=='map_shop' then assert(s.x-s.radius>=280,'Shop map panel')
            elseif r.area_key == "map" then assert(s.x-s.radius >= 320, "Map panel")
            elseif r.area_key == "shop" then assert(s.x-s.radius >= 79.999 and s.x+s.radius <= 470.001, "Shop floor: clear of display table, basket, hint bar")
            else assert(s.x+s.radius < 400, "Option panel") end
        end
    end
end

-- 缺图后备：每种活动动作（单人/双人）在任何时刻横竖形变都 ≤5%（2026-10-24 乌萨奇转圈忽宽忽窄）
function M.fallback_shape(G, log)
    local A=require("activities")
    local chars={}
    for i,c in ipairs(G.chars) do
        local anim={}
        for k,v in pairs(c.anim) do anim[k]=v end
        for _,def in ipairs(A.solo[i]) do anim["act_"..def.id]={frames=c.anim.idle.frames,real=false,fps=def.fps} end
        chars[i]={anim=anim}
    end
    local r=Roam.new({chars=chars,anims=G.anims},Family.new(0),function() return 0.5 end)
    local kinds=0
    local function sweep(s,def,owner)
        for k=0,240 do
            local t=k/30
            owner.age,owner.phase,owner.phase_t=t,"loop",t
            if t<def.start then owner.phase,owner.phase_t="start",t end
            local m=r:target_motion(s)
            assert(m.sx>=0.95 and m.sx<=1.05 and m.sy>=0.95 and m.sy<=1.05,
                string.format("Fallback %s squash sx=%.3f sy=%.3f",def.id,m.sx,m.sy))
        end
        kinds=kinds+1
    end
    for i=1,3 do
        for _,def in ipairs(A.solo[i]) do
            local s={id=i,state="activity",activity=def,stride=0,gait=0}
            sweep(s,def,s)
        end
    end
    for _,def in ipairs(A.duo) do
        for slot,id in ipairs(def.members) do
            local d={activity=def,state="playing"}
            sweep({id=id,state="duo",duo=d,stride=0,gait=0},def,d)
        end
    end
    log("fallback activity motion sx/sy within [0.95,1.05] kinds="..kinds.."=OK")
end

function M.audit(G, log)
    local auto_duos=Roam.duos_enabled;Roam.duos_enabled=true
    require("tests.b2").audit(G,log)
    M.fallback_shape(G, log)
    local A=require("activities")
    local total,coverage,duo_ids,duos={0,0,0},{{},{},{}},{},0
    for seed=1,8 do
        local rng=love.math.newRandomGenerator(seed*12345)
        local f=Family.new(0)
        local resources={chars=G.chars,anims={}}
        for i,c in ipairs(G.chars) do resources.anims[i]=Anim.new(c) end
        local r=Roam.new(resources,f,function(n) return n and rng:random(n) or rng:random() end)
        for _,key in ipairs({"home","map","map_shop","work","ramen","shop","home_chiikawa","home_chiikawa_guest","home_hachiware","home_hachiware_guest","home_usagi","home_usagi_guest","toubatsu","books","rest"}) do
            r:set_area(key)
            local working={0,0,0}
            for frame=1,60*90 do
                r:update(1/60)
                for i,anim in ipairs(resources.anims) do anim:update(1/60) end
                M.bounds(r)
                for i,s in ipairs(r.actors) do
                    local m,flip=r:motion(s)
                    assert(math.abs(flip*m.sx)>=0.35,"No flattened side frame")
                    assert(m.sx>=0.95 and m.sx<=1.05 and m.sy>=0.95 and m.sy<=1.05,"No visible squash/stretch (<=5%)")
                    if s.activity then working[i]=working[i]+1 end
                end
                for _,d in ipairs(r.duos) do
                    if d.state=="playing" then
                        local x,y=unpack(d.members)
                        assert(math.abs(x.x-y.x)<=x.radius+y.radius+12,"Duo must meet before playback")
                        assert(math.abs(x.y-y.y)<1.3,"Shared baseline")
                        assert(x.state=="duo" and y.state=="duo" and not x.locked and not y.locked)
                    end
                end
            end
            for i=1,3 do assert(working[i]>60*50,"Every awake character does activities: "..key.."/"..i) end
        end
        for i,s in ipairs(r.actors) do
            assert(s.stats.distance>100 and s.stats.talks>0)
            for id,n in pairs(s.stats.activities) do coverage[i][id]=(coverage[i][id] or 0)+n end
            total[i]=total[i]+s.stats.distance
        end
        assert(r.actors[3].stats.runs>0 and r.actors[3].stats.shouts>0)
        assert(r.stats.duos>=2 and r.stats.completed>=2,"At least two complete duos per seed")
        duos=duos+r.stats.duos
        for id,n in pairs(r.stats.duo_ids) do duo_ids[id]=(duo_ids[id] or 0)+n end
        r:set_area("home")
        local c=r.actors[1]
        local x,y,talks=c.x,c.y,c.stats.talks
        f.pets[1].sleeping=true
        for _=1,600 do r:update(1/60); M.bounds(r) end
        assert(c.x==x and c.y==y and c.stats.talks==talks and resources.anims[1].action=="sleep")
        f.pets[1].sleeping=false
        for _=1,300 do r:update(1/60,1); M.bounds(r) end
        assert(c.x==x and c.y==y and c.face==1,"Menu holds current member facing screen")
        c.locked=false; c.scare_cooldown=0
        r:noise(c.x,c.y,10)
        assert(c.activity.id=="shiver" and (c.bubble.key=="voice.chiikawa.wa" or c.bubble.key=="voice.chiikawa.e"))
        c.state="walk"; local walk=r:speed(c)
        f.pets[1].energy=5
        assert(r:speed(c)==walk*0.4)
        c.cooldown=0; c.bubble=nil; r:say(1,"roam",true); assert(c.cooldown==16)
        local u=r.actors[3]; u.state="walk"; walk=r:speed(u); u.state="run"
        assert(r:speed(u)==walk*2.5)
        -- 饥饿、困倦、脏污分别降低活泼活动权重、提高发呆权重。
        for _,stat in ipairs({"hunger","energy","clean"}) do
            local healthy={hunger=80,energy=80,clean=80}
            local poor={hunger=80,energy=80,clean=80}; poor[stat]=5
            assert(A.weight(A.find(3,"spin"),poor)<A.weight(A.find(3,"spin"),healthy))
            assert(A.weight(A.find(2,"daze"),poor)>A.weight(A.find(2,"daze"),healthy))
        end
    end
    for i,seen in ipairs(coverage) do
        local count=0; for _ in pairs(seen) do count=count+1 end
        assert(count>=3,"Three distinct solo activities for char "..i)
        log("solo activity coverage char="..i.." kinds="..count)
    end
    for _,def in ipairs(A.duo) do assert(duo_ids[def.id] and duo_ids[def.id]>0,"Duo coverage "..def.id) end
    log(string.format("roam seeds=8 scenes=9 seconds/scene=90 bounds/body-gap/panels/scale>=0.35=OK distance=%.0f/%.0f/%.0f",unpack(total)))
    log("all awake actors active; solo>=3 each; duo="..duos.." all 5 kinds/adjacent/shared-clock/completed>=2 per seed=OK")
    Roam.duos_enabled=auto_duos
    log("sleep/menu/noise/low hunger-energy-clean weights/low-energy-speed/voice=OK")
end

function M.new(ctx)
    -- 快进使用模拟时间，音频设备使用墙钟时间；真实长台词不能影响确定性行为断言。
    Voice.load("roam_test_no_voice")
    M.audit(ctx.G,ctx.log)
    require("tests.activities").audit(ctx.G,ctx.log)
    require("tests.homes").audit(ctx.G,ctx.log)
    require("tests.reactions").audit(ctx.G,ctx.log)
    require("tests.voice").audit(ctx.log)
    Voice.load("roam_test_no_voice")
    local trace = assert(io.open(ctx.shots.."/trajectory.csv","w"))
    trace:write("scene,seconds,character,x,y,state,talks,runs,shouts\n")
    local stages = {
        {"home",60},{"map",12},{"work",12},{"ramen",12},{"shop",12},{"home_hachiware",12},{"home_usagi",12},{"home_chiikawa",12},{"toubatsu",12},{"books",12},{"rest",12},
        {"food",4},{"status",3},{"sleep",6},{"poor",6},{"buns",3},{"weeds",3},{"hunt",3},
        {"meal1",4},{"meal2",4},{"meal3",4},
    }
    for i=1,3 do
        stages[#stages+1]={"ramen_home"..i,2}
        stages[#stages+1]={"ramen_shop"..i,2}
    end
    local index, frame, previous, seen = 0, 0, nil, {}
    return function()
        if frame == 0 then
            index=index+1
            if not stages[index] then
                trace:close()
                Voice.load()
                ctx.log("integration all scenes/menu/sleep/minigame-isolation=OK; trajectory.csv recorded")
                ctx.finish()
                return
            end
            ctx.enter(stages[index][1])
            previous,seen=nil,{}
        end
        frame=frame+1
        local key, seconds=unpack(stages[index])
        local ramen_place,ramen_char=key:match("^ramen_(%a+)(%d)$")
        local meal_char=tonumber(key:match("^meal(%d)$") or ramen_char)
        -- 吃包子：吉伊/小八用手拿包子真图，乌萨奇用捧手吃（g2 foods.lua）
        local action=ramen_place and "ramen" or (meal_char and require("foods").action(ctx.G.chars[meal_char],require("foods").bun,ctx.wear and ctx.wear(meal_char))) or "eat"
        local meal_end=meal_char and math.ceil(Anim.duration(ctx.G.chars[meal_char],action)*60)
        if meal_char and ctx.G.anims[meal_char].action == action then seen[ctx.G.anims[meal_char].index]=true end
        if meal_char and frame==meal_end-1 then assert(not ctx.G.reaction_counts[meal_char].meal) end
        if meal_char and frame==meal_end+2 then assert(ctx.G.reaction_counts[meal_char].meal==1, "Meal completion voice") end
        if meal_char and frame==math.floor(meal_end/2) then ctx.shot("roam_"..key.."_eating") end
        local r=ctx.G.roam
        M.bounds(r)
        local frozen = key=="buns" or key=="weeds" or key=="hunt" or key=="status"
        for i,s in ipairs(r.actors) do
            if previous and (frozen or (key=="food" and i==ctx.family.current) or (key=="sleep" and i==2)) then
                assert(s.x==previous[i][1] and s.y==previous[i][2], key.." frozen position")
            end
            if frame%30==0 then trace:write(string.format("%s,%.2f,%d,%.3f,%.3f,%s,%d,%d,%d\n",
                key,frame/60,i,s.x,s.y,s.state,s.stats.talks,s.stats.runs,s.stats.shouts)) end
        end
        previous={}
        for i,s in ipairs(r.actors) do previous[i]={s.x,s.y} end
        if frame==seconds*60 then
            if meal_char then
                if not ramen_place then assert(ctx.G.reaction_counts[meal_char].call==1) end
                assert(ctx.G.reaction_counts[meal_char].meal==1)
                for i=1,#ctx.G.chars[meal_char].anim[action].frames do assert(seen[i],"Full meal frame "..i) end
                ctx.log("live full-clip/single-meal-completion "..key.."=OK")
            end
            if key=="home" then
                for i,s in ipairs(r.actors) do
                    assert(s.stats.distance>30 and s.stats.talks>0, "Live movement and speech "..i)
                    ctx.log(string.format("live home char=%d distance=%.1f talks=%d runs=%d shouts=%d visits=%d scares=%d",
                        i,s.stats.distance,s.stats.talks,s.stats.runs,s.stats.shouts,s.stats.visits,s.stats.scares))
                end
                assert(r.actors[3].stats.shouts>0 and next(r.actors[3].stats.activities),"Live activity and original voice")
            end
            ctx.shot("roam_"..key)
            frame=0
        elseif os.getenv("CHII_GIF") and frame<=600 and frame%6==0 then
            ctx.shot(string.format("gif_%02d_%04d",index,frame))
        end
    end
end
return M

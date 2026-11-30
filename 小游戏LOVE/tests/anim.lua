-- 夹具只写测试存档；覆盖旧 4/6 帧、8 帧、缺号、变 dt 与场景时间轴。
local Anim, Motion = require("anim"), require("motion")
local M = {}
function M.audit(G, log)
    local root="anim_test_tmp"
    love.filesystem.createDirectory(root)
    local function cleanup()
        for _,f in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root.."/"..f) end
        love.filesystem.remove(root)
    end
    local ok,err=pcall(function()
        local data=love.filesystem.read("assets/chiikawa.png")
        local function fixture(name,count)
            for _,action in ipairs(Anim.ACTIONS) do
                local n=action == "sleep" and (count == 8 and 4 or 2) or count
                for i=1,n do assert(love.filesystem.write(root.."/"..name.."_"..action.."_"..i..".png",data)) end
            end
            local c={img=G.chars[1].img}
            Anim.load(c,name,root)
            return c
        end
        local modern
        for _,n in ipairs({4,6,8}) do
            local c=fixture("frames"..n,n)
            if n == 8 then modern=c end
            for _,action in ipairs(Anim.ACTIONS) do
                local clip=c.anim[action]
                local count=action == "sleep" and (n == 8 and 4 or 2) or n
                -- 捧手吃：同一套帧连播 HOLD_PASSES 遍（每遍咬一口）
                if action == "hold" then count=count*require("foods").HOLD_PASSES end
                assert(clip.real and #clip.frames == count, "Load every actual frame: "..action)
                local p=Anim.new(c)
                p:play(action,true)
                p:update(1/Anim.FPS[action]-0.0001)
                assert(p.index == 1)
                p:update(0.0001)
                assert(p.index == 2, "Per-action fps: "..action)
                p:update((count-2)/Anim.FPS[action]+0.0001)
                assert(p.action == action and p.index == count, "Last frame gets a full exposure")
                p:update(1/Anim.FPS[action])
                local loop=action == "idle" or action == "walk" or action == "run" or action == "sleep"
                assert(p.action == (loop and action or "idle") and p.index == 1)
                local ref=Anim.new(c); ref:play(action,true); ref:update(2.371)
                for _,hz in ipairs({30,60,144}) do
                    local q=Anim.new(c); q:play(action,true)
                    local elapsed=0
                    while elapsed < 2.371-1e-9 do
                        local dt=math.min(1/hz,2.371-elapsed)
                        q:update(dt); elapsed=elapsed+dt
                    end
                    assert(q.action == ref.action and q.index == ref.index and math.abs(q.elapsed-ref.elapsed)<1e-7,
                        "Refresh independent "..action.." @"..hz)
                end
                local q=Anim.new(c); q:play(action,true)
                for _,dt in ipairs({0.013,0.22,0.007,0.6,0.031,1.5}) do q:update(dt) end
                assert(q.action == ref.action and q.index == ref.index and math.abs(q.elapsed-ref.elapsed)<1e-7,
                    "Uneven dt "..action)
            end
        end
        love.filesystem.remove(root.."/frames8_walk_5.png")
        local partial={img=G.chars[1].img}; Anim.load(partial,"frames8",root)
        assert(partial.anim.walk.real and #partial.anim.walk.frames == 4, "Read stops at first gap")
        love.filesystem.remove(root.."/frames8_run_1.png")
        Anim.load(partial,"frames8",root)
        assert(not partial.anim.run.real and partial.anim.run.frames == partial.anim.walk.frames,"Missing run reuses real walk, not a sliding still")
        for _,original in ipairs(G.chars) do
            local fallback={img=original.img,eat1=original.eat1,eat2=original.eat2,
                bite=original.bite,chew=original.chew,ready=original.ready,strike=original.strike}
            Anim.load(fallback,"missing",root)
            assert(not fallback.anim.ramen.real and not fallback.anim.attack.real)
            assert(Anim.frame(fallback,"eat",1) == (original.eat1 or original.bite or original.img))
            assert(Anim.frame(fallback,"ramen",1) == (original.bite or original.img))
            assert(Anim.frame(fallback,"attack",5) == (original.strike or original.img))
        end
        -- 小八吃包子撤下后不借旧 eat1/eat2，也不混播其他动作的脸。
        local original = G.chars[2]
        local quiet = {img=original.img,eat1=original.eat1,eat2=original.eat2,
            bite=original.bite,chew=original.chew}
        Anim.load(quiet,"hachiware",root.."/missing")
        assert(not quiet.anim.eat.real and quiet.anim.eat.retired,"Retired Hachi bun clip")
        assert(math.abs(Anim.duration(quiet,"eat") - 2.2) < 1e-9,"Retired bun keeps meal duration")
        for i = 1, #quiet.anim.eat.frames do
            assert(Anim.frame(quiet,"eat",i) == quiet.anim.idle.frames[1],"Retired bun uses one complete idle frame")
        end
        local p=Anim.new(modern)
        local old=p:image(); p:play("eat")
        assert(p.previous == old and p.blend == 0)
        p:update(2/60); assert(p.blend < Anim.BLEND)
        p:update(1/60); assert(p.blend == Anim.BLEND)
        assert(not p:crossfades(),"Eat is a one-shot clip: never crossfaded")
        p:set_facing(-1); assert(p.facing==-1,"Immediate front-quarter flip")
        p:update(0.025); assert(p.facing<0 and math.abs(p.facing)>=0.96)
        p:update(0.025); assert(math.abs(p.facing)>=0.96,"Gentle squash (<=4%), never side-on")
        p:update(0.05); assert(p.facing == -1)
        p:set_facing(1); p:update(0.1); assert(p.facing == 1)
        assert(p.particles.emitted > 0, "Meal hearts/stars")
        p:play("walk"); assert(not p:crossfades(),"Leaving a one-shot clip stays opaque")
        p:update(1/60); p:play("idle"); assert(not p:crossfades(),"Loop-to-loop changes cut cleanly (no ghost)")
        p:play("attack"); assert(not p:crossfades(),"Attack never blends")
        for i=0,60 do
            local dy,sx,sy=Motion.jump(i/60,1,16)
            assert(dy<=0.0001 and sx==1 and sy==1,"Jump never squashes")
        end
        local Buns=require("buns")
        local b=Buns.new({chars={modern,modern,modern}},1,{2,3},function() end)
        b:begin()
        for _=1,Buns.READY+Buns.GO do b:update({}) end
        for i=1,10 do
            b:update({a=true})
            assert(b.racers[2].total_bites==i,"Every press advances a bite without animation lock")
            assert(math.floor(b.racers[2].frame)>=2 and math.floor(b.racers[2].frame)<=12)
        end
        for _=1,50 do b:update({}) end
        assert(b.racers[2].frame==1,"Rest returns to seated frame")
        local T=require("toubatsu")
        for _,c in ipairs({modern,fixture("oldattack",6)}) do
            local t=T.new({chars={c}},1,T.TARGETS[1],function() end)
            t:begin_round(); local actor=t.actor
            local hp=t.hp
            t:update({a=true})
            assert(not actor.anim:crossfades(),"Attack draws opaque, no ghost")
            for _=1,17 do t:update({});t:animate(1/60) end
            assert(t.hp==hp,'No hit before impact')
            t:update({});t:animate(1/60)
            assert(t.hp<hp,'Hit on frame 18')
            assert(select(3,t:char_pose())==(c.anim.attack.hit or math.min(5,#c.anim.attack.frames)),'Impact uses the calibrated strike frame')
            local seen={}
            for at=0,41 do seen[select(3,t:char_pose(at))]=true end
            for i=1,#c.anim.attack.frames do assert(seen[i],"Attack exposes every frame "..i) end
            for _=1,24 do t:update({});t:animate(1/60) end
            assert(not t.atk and actor.anim.action=='idle','One hit and return idle')
        end
    end)
    cleanup()
    assert(not love.filesystem.getInfo(root),"Fixture cleanup")
    assert(ok,err)
    -- 乌萨奇跑步图原图朝左：往右跑（facing=1）时必须水平翻转成朝右，往左跑时保持原图（2026-10-25 倒着跑）
    local Textures=require("textures")
    local draw=Textures.draw
    local ok2,err2=pcall(function()
        local u=G.chars[3]
        assert(u.anim.run.real and u.native_face and u.native_face.run == -1,"Usagi run registered as left-facing art")
        for _,face in ipairs({1,-1}) do
            local p=Anim.new(u); p:play("run",true); p:set_facing(face); p:update(0.2)
            local sx
            Textures.draw=function(_,_,_,_,x) sx=x end
            p:draw(360,400,1)
            Textures.draw=draw
            assert(sx and (sx<0) == (face>0),"Usagi run faces travel direction: "..face)
            -- 穿衣服时画正面服装图，不翻
            Textures.draw=function(_,_,_,_,x) sx=x end
            p:draw(360,400,1,nil,u.img)
            Textures.draw=draw
            assert((sx>0) == (face>0),"Outfit image ignores native facing")
            local tea=assert(u.outfit.longjing)
            assert(u.outfit_no_mirror[tea],"Longjing registered as asymmetric")
            for _,action in ipairs({'idle','walk','run'}) do
                p:play(action,true); p:set_facing(face); p:update(.2)
                local rendered
                Textures.draw=function(img,_,_,_,x) rendered=img; sx=x end
                p:draw(360,400,1,nil,tea)
                Textures.draw=draw
                assert(rendered==tea and sx>0,"Longjing spout stays left in "..action.." facing "..face)
            end
        end
        local Foods, Roam, Family = require("foods"), require("roam"), require("family")
        local hachi = G.chars[2]
        local roam = Roam.new(G, Family.new(0))
        -- 12-01：小八舞妓的「跳」动作帧袖子边缘像被切掉，撤掉 8 帧，跳改用立绘整体跳动；坐、捧着吃仍用动作帧。
        do
            local outfit = assert(hachi.outfit.kyoto_maiko)
            roam.wear = function() return outfit end
            assert(roam:proc_clip(2, "hop"), "kyoto_maiko hachiware hops with standing art")
            assert(not roam:proc_clip(2, "sit"), "kyoto_maiko hachiware keeps drawn sit frames")
            assert(not love.filesystem.getInfo("assets/anim/outfit/hachiware_kyoto_maiko_hop_1.png"), "cut-looking hop frames stay removed")
        end
        for _, id in ipairs({"hokkaido_bear", "roastchicken", "hz_lotus", "hanbok", "inari_fox"}) do
            local outfit = assert(hachi.outfit[id])
            roam.wear = function() return outfit end
            for _, clip in ipairs({"walk", "run", "sit", "hop"}) do
                assert(roam:proc_clip(2, clip), id .. " uses standing motion for " .. clip)
            end
            local player = Anim.new(hachi)
            for _, action in ipairs({"walk", "run", "act_daze", "act_happy_hop"}) do
                player:play(action, true)
                player:draw(360, 400, 1, 1, outfit)
                assert(player.last_image == outfit, id .. " shows standing art for " .. action)
            end
            for _, food in ipairs(Foods.list) do
                local action = Foods.action(hachi, food, outfit)
                player:play(action, true)
                player.food, player.meal_len = food, Anim.duration(hachi, action)
                local food_image, shirt_y, first_y
                Textures.draw = function(img, _, y, _, sx, sy)
                    if img == outfit then
                        assert(sx == 1 and sy == 1, "Standing outfit keeps its proportions")
                        shirt_y = y
                    elseif img == Foods.image(food.stages[1]) then food_image = img end
                end
                player:draw(360, 400, 1, 1, outfit)
                assert(player.last_image == outfit and food_image and shirt_y, id .. " shows outfit and " .. food.id)
                first_y = shirt_y
                player:update(0.16)
                player:draw(360, 400, 1, 1, outfit)
                assert(player.last_image == outfit and shirt_y < first_y, id .. " bobs as a whole while eating " .. food.id)
                Textures.draw = draw
            end
        end
        if Anim.DRESSED_MEAL == "undressed" then
            local pumpkin = assert(u.outfit.pumpkin)
            local player = Anim.new(u)
            local action = Foods.action(u, Foods.bun, pumpkin)
            assert(action == "hold" and not u.outfit_standing[pumpkin] and not u.outfit_hold[pumpkin])
            player:play(action, true)
            player:draw(360, 400, 1, 1, pumpkin)
            assert(player.last_image == u.anim.hold.frames[1], "Pumpkin meal uses the original Usagi frame")
            player:update(Anim.duration(u, action) + 0.01)
            player:draw(360, 400, 1, 1, pumpkin)
            assert(player.action == "idle" and player.last_image == pumpkin, "Usagi wears pumpkin again after the meal")
        end
    end)
    Textures.draw=draw
    assert(ok2,err2)
    log("usagi run left-facing art flips to travel direction; outfits unaffected=OK")
    log("Longjing asymmetric spout/handle stay in place during idle/walk/run in both directions=OK")
    log("standing motion: five Hachiware outfits for walk/run/sit/hop and all seven foods; pumpkin meal fallback=OK")
    log("animation 4/6/8 frames/all actions/read-gap/fallback/fps/30-60-144Hz/uneven-dt/one-shot/blend/turn/particles/squash=OK")
    log("contest A advances; attack all frames/calibrated-impact-18/one-hit/return-idle/fixture-cleanup=OK")
end
return M

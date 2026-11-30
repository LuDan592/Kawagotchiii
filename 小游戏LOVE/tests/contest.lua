-- 状态机和资源夹具只用于断言；所有交付截图/录像均使用游戏真图。
local Buns,Family,Pet,Voice=require("buns"),require("family"),require("pet"),require("voice")
local M={}
local function quote(s) return "'"..s:gsub("'","'\\''").."'" end
function M.prepare(path) assert(os.execute("mkdir -p "..quote(path))==0) end
local function fixtures(G,log)
    local original,root=G.contest,"contest_test_tmp"
    love.filesystem.createDirectory(root)
    local canvas=love.graphics.newCanvas(40,40)
    love.graphics.push("all"); love.graphics.setCanvas(canvas); love.graphics.clear(1,0.8,0.4,1); love.graphics.pop()
    local data=canvas:newImageData()
    for n=1,24 do data:encode("png",root.."/chiikawa_eat_"..n..".png") end
    for n=1,12 do data:encode("png",root.."/hachiware_eat_"..n..".png") end
    data:release(); canvas:release()
    local a=Buns.load(G,root,root)
    assert(#a.chars[1].frames==24 and #a.chars[2].frames==12 and #a.chars[3].frames==0)
    local animation=Buns.new(G,1,{2,3},function() end)
    animation:begin(); for _=1,Buns.READY+Buns.GO do animation:update({}) end
    local seen={[1]=true}
    for tick=1,160 do
        animation:update({a=tick%20==1})
        seen[math.floor(animation.racers[2].frame)]=true
    end
    for n=1,24 do assert(seen[n],"24-frame playback skips frame "..n) end
    love.filesystem.remove(root.."/chiikawa_eat_6.png")
    love.filesystem.write(root.."/chiikawa_eat_9.png","broken PNG")
    local partial=Buns.load(G,root,root)
    assert(#partial.chars[1].frames==22,"Missing/corrupt middle frames must not truncate animation")
    local b=Buns.new(G,1,{2,3},function() end)
    b.racers[2].frame=22; assert(b:pose(2)==partial.chars[1].frames[22])
    -- 完全缺图依然能绘制所有阶段，真实背景不被这组夹具替换。
    local missing={chars={},img={}}
    local fallback=Buns.new(missing,1,{4,5},function() end)
    fallback:draw(); fallback:finish(); fallback.phase="podium"; fallback:draw()
    G.contest=original
    for _,file in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root.."/"..file) end
    love.filesystem.remove(root)
    log("12/24 frames + missing/corrupt middle frame + all-art-missing drawing + fixture cleanup=OK")
end
local function enter(b)
    b:begin(); for _=1,Buns.READY+Buns.GO do b:update({}) end
    assert(b.phase=="playing" and b.elapsed==0)
end
local function audit(G,log)
    local quiet={chars=G.chars,img=G.img,contest=G.contest,react=function() end}
    local original,voiced=Voice.play,{}
    Voice.play=function(id,event) voiced[id..":"..event]=true end
    local ok,err=pcall(function()
        local function run(char,pair,period,options)
            local calls=0
            local b=Buns.new(quiet,char,pair,function() calls=calls+1 end,options)
            enter(b)
            b:update({b=true}); local timer=b.racers[1].timer
            for _=1,80 do b:update({a_down=true}) end
            assert(b.paused and b.elapsed==0 and b.racers[1].timer==timer)
            b:update({b=true})
            local intermission_ticks,round_ticks=0,{0,0,0}
            while not b.result do
                if b.phase=="playing" then round_ticks[b.round]=round_ticks[b.round]+1 end
                if b.phase=="intermission" then intermission_ticks=intermission_ticks+1 end
                b:update({a=b.phase=="playing" and period and b.round_elapsed%period==0 or false,
                    a_down=options and options.hold_to_eat})
                assert(b.f<5000,"Three-round timeout")
            end
            for _,n in ipairs(round_ticks) do assert(n==1200,"Every round is exactly 20s") end
            assert(intermission_ticks==360 and b.elapsed==3600 and #b.round_history==3)
            local bites=b.racers[2].total_bites
            for _=1,Buns.TIME_UP+Buns.RESULT_WAIT+Buns.PODIUM_WAIT-1 do b:update({a=true}) end
            assert(calls==0 and b.phase=="podium","Cannot skip counting or awards")
            b:update({a=true}); b:update({a=true}); assert(calls==1)
            assert(b.racers[2].total_bites==bites)
            return b
        end
        for char=1,3 do
            local pool={}; for n=1,5 do if n~=char then pool[#pool+1]=n end end
            for i=1,#pool-1 do for j=i+1,#pool do
                local b=run(char,{pool[i],pool[j]},20)
                local c=b.result.counts
                assert(c[1]==10 and c[2]==7 and c[3]==6 and b.result.score==54000)
                -- 2026-10-25 起每秒点 3 下（轻松玩）会输给最强配角：只拿分数币、没有冠军奖励
                assert(not b.result.won and b.result.coins==27,"Daily 3Hz casual player loses")
                assert(b.server.deliveries>0 and b.racers[1].boosts and b.racers[3].boosts)
            end end
        end
        local fast=run(1,{4,5},10)
        assert(fast.result.score>54000 and fast.racers[2].boosts>0)
        local hold=run(1,{4,5},nil,{hold_to_eat=true})
        assert(hold.result.score>54000 and not hold.result.won,"Holding A must not dominate")
        assert((hold.racers[2].boosts or 0)==0,"Holding A alone never triggers the boost")
        local idle=run(2,{4,5},nil)
        assert(not idle.result.won and idle.result.coins==0)
        run(3,{4,6},20,{dessert=true})
        for _,spacing in ipairs({16,17}) do
            local boundary=Buns.new(quiet,1,{4,5},function() end); enter(boundary)
            for tick=0,spacing*3 do boundary:update({a=tick%spacing==0}) end
            assert((boundary.racers[2].boost>0)==(spacing==16),"0.8s combo boundary")
        end
        local ai={}
        for difficulty=1,3 do
            local b=run(1,{4,5},nil,{difficulty=difficulty})
            ai[difficulty]=b.racers[1].score+b.racers[3].score
        end
        assert(ai[1]<ai[2] and ai[2]<ai[3],"Difficulty increases AI pressure")
        local b=Buns.new(quiet,1,{4,5},function() end); enter(b)
        for n=1,4 do b:update({a=true}); for _=1,9 do b:update({}) end end
        assert(b.racers[2].boost>0 and b.racers[2].mouths>4 and #b.particles>0)
        for _=1,80 do b:update({}) end
        -- 停下直接切帧：咬过就停在咬过的 rest 帧（包子不会变回完整），没咬过才回第 1 帧
        local seq=quiet.contest.chars[b.racers[2].char].seq
        assert(b.racers[2].frame==(seq and b.racers[2].bitten and seq.rest or 1),"Stopping returns to preparation")
        local r=b.racers[2]
        assert(r.food_visual>0 and r.food_visual<=r.mouths/Buns.FOODS[1].bites)
        -- 连续最高速输入也不得积累无限粒子或冻结补菜。
        for _=1,300 do b:update({a=true}) end
        assert(#b.particles<=180 and b.server.deliveries>0)
        b=Buns.new(quiet,1,{4,5},function() end); enter(b); b:bite(2); b:finish()
        assert(b.result.score==0 and not b.result.won)
        b=Buns.new(quiet,1,{4,5},function() end)
        b.racers[1].score,b.racers[2].score=1000,1000; b:finish()
        assert(b.result.ranks[1]==1 and b.result.ranks[2]==1 and b.result.coins==5)
        assert(Buns.tied(b.result.ranks,1) and Buns.tied(b.result.ranks,2) and not Buns.tied(b.result.ranks,3),"Equal scores show 并列")
        b=Buns.new(quiet,1,{4,5},function() end); enter(b)
        for n=1,6 do b:bite(2); b.elapsed=b.elapsed+60 end
        b:update({b=true}); b:update({down=true}); b:update({a=true})
        assert(b.result.aborted and b.result.coins==0 and not b.result.won)
        local p=Pet.new(1,0); p.hunger,p.happy=40,40
        p.coins=10; assert(Pet.after_buns(p,b.result)==0 and p.coins==10)
        local canceled=false
        b=Buns.new(quiet,1,{4,5},function(result) assert(result==nil); canceled=true end)
        b:update({b=true}); assert(canceled and b.phase=="closed")
        for _,value in ipairs({0,1.5,4,"bad"}) do
            assert(Family.migrate({contest_difficulty=value},0).contest_difficulty==1)
        end
        for char=1,3 do for _,sweet in ipairs({false,true}) do
            local f=Family.new(0); f.current=char; local seen={}
            for n=1,(sweet and 10 or 6) do
                local pair=Family.opponents(f,sweet)
                assert(pair[1]~=char and pair[2]~=char and pair[1]~=pair[2])
                local key=pair[1]..":"..pair[2]; assert(not seen[key]); seen[key]=true
                f=Family.migrate(f,0)
            end
        end end
        assert(voiced["kurimanju:call"] and voiced["kurimanju:meal"] and voiced["rakko:meal"])
    end)
    Voice.play=original; assert(ok,err)
    log("18 matchups: 3x20s + 2x3s standings; 3Hz = 10/7/6 dishes = 54000 points = 27 coins, casual loses=OK")
    log("boost/AI boost/server/full motion/pause/exit/ties/hold/idle/difficulty/migration/voices/single payout=OK")
end
-- 难度平衡（2026-10-25 作者：玩家 11 万、配角只有 3 万）。模拟五种玩家，全部 18 组对手 × 三难度 + 甜点回：
--   max     每 6 帧按一次（10 次/秒，掌机上能按到的极限）+ 连按触发的加速
--   strong  每 8 帧（7.5 次/秒）+ 加速 —— 「好手」
--   average 每 12 帧（5 次/秒）+ 加速 —— 普通玩家（≈ 作者 那局 11 万分）
--   casual  每 20 帧（3 次/秒，太慢触发不了加速）
--   hold    设置里开「按住 A 自动吃」一直按住（约 3.3 口/秒，触发不了加速）
-- 断言：好手/极限时最强配角是玩家分数的 80–110%；每天、认真两档好手都赢（险胜），大胃王最强配角可以赢；
-- 普通玩家最强配角 80–115%；轻松点和按住 A 一定输给最强配角（按住 A 不能躺赢）。
local function balance(G,log)
    local quiet={chars=G.chars,img=G.img,contest=G.contest,react=function() end}
    local original=Voice.play; Voice.play=function() end
    local ok,err=pcall(function()
        local function play(char,pair,difficulty,period,hold,dessert)
            local b=Buns.new(quiet,char,pair,function() end,{difficulty=difficulty,hold_to_eat=hold,dessert=dessert})
            b:begin()
            while not b.result do
                b:update({a=b.phase=="playing" and period~=nil and b.round_elapsed%period==0,a_down=hold})
                assert(b.f<5000,"balance timeout")
            end
            local top=math.max(b.racers[1].score,b.racers[3].score)
            return top/math.max(1,b.racers[2].score),b.result.won,b
        end
        local profiles={{"max",6},{"strong",8},{"average",12},{"casual",20},{"hold",nil,true}}
        local lines={}
        for difficulty=1,3 do
            for _,pr in ipairs(profiles) do
                local lo,hi,wins,n=math.huge,0,0,0
                local function one(char,pair,dessert)
                    local ratio,won=play(char,pair,difficulty,pr[2],pr[3],dessert)
                    lo,hi,n=math.min(lo,ratio),math.max(hi,ratio),n+1
                    if won then wins=wins+1 end
                    local tag=string.format("%s d%d %s vs %d+%d ratio %.2f",pr[1],difficulty,Buns.IDS[char],pair[1],pair[2],ratio)
                    if pr[1]=="max" or pr[1]=="strong" then
                        assert(ratio>=0.80 and ratio<=1.10,"top NPC outside 80-110% of a strong player: "..tag)
                        if difficulty<3 then assert(won,"a strong player should still win narrowly: "..tag) end
                    elseif pr[1]=="average" then
                        assert(ratio>=0.80 and ratio<=1.15,"average player match not close: "..tag)
                    else
                        assert(not won and ratio>1,"casual / hold-A player must lose to the best NPC: "..tag)
                    end
                end
                for char=1,3 do
                    local pool={}; for k=1,5 do if k~=char then pool[#pool+1]=k end end
                    for i=1,#pool-1 do for j=i+1,#pool do one(char,{pool[i],pool[j]}) end end
                    one(char,{char==1 and 2 or 1,6},true)   -- 甜点回：海獭老师
                end
                lines[#lines+1]=string.format("d%d %-7s top/player %.2f-%.2f wins %d/%d",difficulty,pr[1],lo,hi,wins,n)
            end
        end
        -- 性格：乌萨奇一阵猛吃再停下得意（间隔里要有明显的长停顿），小八稳（间隔起伏小）
        local function spread(seat)
            local lo,hi=math.huge,0
            local fresh=Buns.new(quiet,1,{3,2},function() end); fresh:begin()
            for _=1,Buns.READY+Buns.GO+300 do fresh:update({a=fresh.phase=="playing" and fresh.round_elapsed%8==0}) end
            local x=fresh.racers[seat]
            for k=0,11 do x.total_bites=k; x.boost=0; local v=fresh:ai_interval(x,Buns.DIFFICULTIES[1]); lo,hi=math.min(lo,v),math.max(hi,v) end
            return hi/lo
        end
        local usagi,hachi=spread(1),spread(3)
        assert(usagi>=3 and hachi<=1.3,string.format("personality rhythm usagi %.2f hachiware %.2f",usagi,hachi))
        lines[#lines+1]=string.format("rhythm max/min interval: usagi %.1f (bursts) hachiware %.1f (steady)",usagi,hachi)
        for _,line in ipairs(lines) do log("balance "..line) end
    end)
    Voice.play=original; assert(ok,err)
    log("balance: strong/max top NPC 80-110% (win narrowly on daily/serious), average 80-115%, casual + hold-A lose=OK")
end
-- 坐姿帧＝头＋上半身＋搭在桌沿的手（图底就是胸口/手那一行）。所有参赛者同一相对深度：
-- 每套图最低的不透明行都落在长桌上沿下方 2～8px——切口藏住，但不能沉到下巴（2026-10-24 作者：
-- 乌萨奇切口悬在桌上露墙；吉伊/小八沉到「脖子在桌下」）。也不准把身体拉长去盖切口（规则 15）。
local function seated_bottoms(log)
    local tdata=love.image.newImageData("assets/contest/table.png")
    local tw,th=tdata:getDimensions()
    local edge=th
    for x=0,tw-1,2 do for y=0,th-1 do
        local _,_,_,al=tdata:getPixel(x,y); if al>0.5 then edge=math.min(edge,y); break end
    end end
    tdata:release()
    local table_top=Buns.TABLE_TOP+edge*(480-Buns.TABLE_TOP)/th
    local depths,count={},0
    for _,id in ipairs({"chiikawa","hachiware","usagi","kurimanju","momonga","rakko"}) do
        local n,set_low=1,-math.huge
        while love.filesystem.getInfo("assets/contest/"..id.."_eat_"..n..".png","file") do
            local d=love.image.newImageData("assets/contest/"..id.."_eat_"..n..".png")
            local w,h=d:getDimensions(); local low=-1
            for y=h-1,0,-1 do
                for x=0,w-1 do local _,_,_,al=d:getPixel(x,y); if al>0.1 then low=y; break end end
                if low>=0 then break end
            end
            d:release()
            -- 咬一口时整体最多上抬 2px：最不利情况下切口仍要在桌沿以下
            local screen=Buns.SEAT_BOTTOM-(h-1-low)*Buns.CHAR_SCALE
            assert(screen-2>=table_top,string.format("%s_eat_%d cut y=%.1f shows above table %.1f",id,n,screen,table_top))
            set_low=math.max(set_low,screen); count=count+1; n=n+1
        end
        if n>1 then
            assert(set_low-table_top<=8,string.format("%s sunk too deep: lowest row %.1fpx below table",id,set_low-table_top))
            depths[#depths+1]=string.format("%s %.1f",id,set_low-table_top)
        end
    end
    assert(count>0,"Seated contest frames found")
    log("seated frames "..count..": every set's lowest row 2-8px under table top ("..table.concat(depths,", ")..")=OK")
end
-- 规则 15/17（2026-10-24 作者）：三主角全身坐姿重画后，桌沿必须落在同一胸口深度——
-- 量每帧头部最宽那一行（眼睛那层）到图底（＝桌沿下切口）的距离，以头宽为单位；三只的
-- 中位数相差 ≤0.04 头宽，每帧离三只总平均 ≤0.04。再逐帧确认拿食物的手不被切掉
-- （切口行＝最低不透明行只能是身体白/米色/描边，不能切到包子或其他食物色）。
local MAIN_SEATED={"chiikawa","hachiware","usagi"}
local function chest_depths(log)
    local medians,all,report={}, {}, {}
    for _,id in ipairs(MAIN_SEATED) do
        local vals={}
        local n=1
        while love.filesystem.getInfo("assets/contest/"..id.."_eat_"..n..".png","file") do
            local d=love.image.newImageData("assets/contest/"..id.."_eat_"..n..".png")
            local w,h=d:getDimensions()
            local widths,best={},0
            for y=0,math.floor(h*0.75) do
                local l,r
                for x=0,w-1 do local _,_,_,al=d:getPixel(x,y); if al>0.5 then l=l or x; r=x end end
                widths[y]=l and (r-l+1) or 0; best=math.max(best,widths[y])
            end
            local sum,c=0,0
            for y=0,math.floor(h*0.75) do if widths[y]>=best-1 then sum=sum+y; c=c+1 end end
            -- 切口行＝最低的不透明行（图底留的透明边不算）
            local low=-1
            for y=h-1,0,-1 do
                for x=0,w-1 do local _,_,_,al=d:getPixel(x,y); if al>0.1 then low=y; break end end
                if low>=0 then break end
            end
            -- 切口行只能是身体：不准切到包子（橙/黄）
            for x=0,w-1 do
                local r,g,b,al=d:getPixel(x,low)
                assert(not (al>0.5 and r>0.66 and r-b>0.25 and g<0.86),
                    string.format("%s_eat_%d: table cut goes through the food",id,n))
            end
            d:release()
            local v=(low-sum/c)/best
            vals[#vals+1]=v; all[#all+1]=v; n=n+1
        end
        assert(#vals==12,id.." seated set must have 12 frames")
        table.sort(vals); medians[id]=(vals[6]+vals[7])/2
        report[#report+1]=string.format("%s %.3f",id,medians[id])
    end
    local lo,hi,mean=math.huge,-math.huge,0
    for _,id in ipairs(MAIN_SEATED) do lo=math.min(lo,medians[id]); hi=math.max(hi,medians[id]) end
    for _,v in ipairs(all) do mean=mean+v/#all end
    assert(hi-lo<=0.04,string.format("Chest depth differs between contestants: %.3f..%.3f head widths",lo,hi))
    for _,v in ipairs(all) do assert(math.abs(v-mean)<=0.04,string.format("Frame chest depth %.3f vs mean %.3f",v,mean)) end
    log("chest depth (eye row→table cut, head widths): "..table.concat(report,", ").." spread "..string.format("%.3f",hi-lo).."≤0.04=OK")
end
-- 鼓腮/咬一口：画角色时纵横缩放只能在 CHAR_SCALE 的 0.97～1.03 倍之内（不准把身体拉长/压扁）
local function squash_limits(G,log)
    for i=0,20 do
        local sx,sy=Buns.squash(i/20)
        assert(sx>=0.97 and sx<=1.03 and sy>=0.97 and sy<=1.03,"Buns.squash out of range")
    end
    assert(select(2,Buns.squash(5))>=0.97 and select(2,Buns.squash(-5))<=1.03,"squash clamps input")
    local Textures=require("textures"); local original=Textures.draw
    local seen=0
    Textures.draw=function(img,x,y,r,sx,sy,...)
        if Textures._probe_img==img then
            local kx,ky=(sx or 1)/Buns.CHAR_SCALE,(sy or sx or 1)/Buns.CHAR_SCALE
            assert(ky>=0.97 and ky<=1.03 and kx>=0.97 and kx<=1.03,string.format("character drawn with sx %.3f sy %.3f",kx,ky))
            seen=seen+1
        end
    end
    local ok,err=pcall(function()
        local b=Buns.new(G,1,{2,3},function() end)
        for seat=1,3 do
            for _,cheek in ipairs({0,0.3,0.7,1}) do
                local r=b.racers[seat]; r.cheek=cheek; r.age=3; r.interval=12; r.frame=6
                Textures._probe_img=b:pose(seat); b:draw_character(seat)
            end
        end
    end)
    Textures.draw=original; Textures._probe_img=nil
    assert(ok,err); assert(seen==12,"probe saw every character draw")
    log("cheek squash sx/sy within CHAR_SCALE×[0.97,1.03] at cheek 0..1 for all three seats=OK")
end
-- 咬过的包子不会再变回完整：真实三主角素材下，第一次进入咬过区间后，直到这一份吃完都不再出现 first 之前的帧
local function bun_story(G,log)
    local quiet={chars=G.chars,img=G.img,contest=G.contest,react=function() end}
    local b=Buns.new(quiet,1,{2,3},function() end)
    b:begin(); for _=1,Buns.READY+Buns.GO do b:update({}) end
    local checked=0
    for seat=1,3 do
        local a=G.contest.chars[b.racers[seat].char]
        assert(a and a.seated and a.seq,Buns.IDS[b.racers[seat].char].." uses the bitten-bun sequence")
    end
    local portion,bitten={},{}
    for tick=1,1200 do
        b:update({a=tick%7==1})
        for seat=1,3 do
            local r=b.racers[seat]; local seq=G.contest.chars[r.char].seq
            if portion[seat]~=r.portion then portion[seat]=r.portion; bitten[seat]=false end
            local f=math.floor(r.frame)
            if f>=seq.first then bitten[seat]=true end
            if bitten[seat] then
                assert(f>=seq.first and f<=seq.last or f==seq.rest,
                    string.format("%s portion %d: frame %d after bite shows a whole bun",Buns.IDS[r.char],r.portion,f))
                checked=checked+1
            end
        end
        if b.phase~="playing" then break end
    end
    assert(checked>300,"bun story sampled")
    -- 停下来不倒放：等到休息时停在咬过的帧
    for _=1,80 do b:update({}) end
    for seat=1,3 do
        local r=b.racers[seat]
        if r.bitten then assert(r.frame==G.contest.chars[r.char].seq.rest,"Rest stays on a bitten frame") end
    end
    log("bitten bun never turns whole again within a portion ("..checked.." samples)=OK")
end
-- 交付截图：真实比赛场景四个阶段（准备/咬/嚼/结果），只在 CHII_SEAT_CAPTURE 指定目录时运行
function M.seat_capture(G,dir)
    local canvas=love.graphics.newCanvas(720,480)
    local function shot(b,name)
        love.graphics.push("all"); love.graphics.setCanvas(canvas); love.graphics.clear(0,0,0,1)
        love.graphics.origin(); b:draw(); love.graphics.pop()
        local data=canvas:newImageData(); local png=data:encode("png"); data:release()
        local f=assert(io.open(dir.."/"..name..".png","wb")); f:write(png:getString()); f:close()
    end
    local quiet={chars=G.chars,img=G.img,contest=G.contest,react=function() end}
    local b=Buns.new(quiet,1,{2,3},function() end)
    b:begin(); for _=1,30 do b:update({}) end
    shot(b,"1_ready")
    for _=1,Buns.READY+Buns.GO-30 do b:update({}) end
    -- 真实按键推进到咬过的区间，然后截「咬一口」和「嚼」各一张（帧号取各自序列）
    for tick=1,240 do b:update({a=tick%9==1}) end
    for seat=1,3 do
        local r=b.racers[seat]; local seq=G.contest.chars[r.char].seq
        r.frame=seq.first; r.age=2; r.cheek=1; r.bitten=true
    end
    shot(b,"2_biting")
    for seat=1,3 do
        local r=b.racers[seat]; local seq=G.contest.chars[r.char].seq
        r.frame=math.min(seq.last,seq.first+2); r.age=6; r.cheek=0.4
    end
    shot(b,"3_chewing")
    b:finish(); for _=1,Buns.TIME_UP+60 do b:update({}) end
    shot(b,"4_result")
    for _=1,Buns.RESULT_WAIT+60 do b:update({}) end
    shot(b,"5_podium")
    canvas:release()
end
function M.new(ctx)
    if os.getenv("CHII_SEAT_CAPTURE") then M.seat_capture(ctx.G,os.getenv("CHII_SEAT_CAPTURE")) end
    fixtures(ctx.G,ctx.log); audit(ctx.G,ctx.log); balance(ctx.G,ctx.log); seated_bottoms(ctx.log)
    chest_depths(ctx.log); squash_limits(ctx.G,ctx.log); bun_story(ctx.G,ctx.log)
    local self={f=0,shots={},capture=require("lang").current=="zh" and os.getenv("CHII_CONTEST_CAPTURE"),capture_n=0}
    if self.capture then M.prepare(self.capture) end
    function self:before()
        self.f=self.f+1; self.ready=true
        local s=ctx.scene()
        if self.f==1 then ctx.start()
        elseif self.f==2 then ctx.press("right")
        elseif self.f==3 then
            assert(ctx.family.contest_difficulty==2 and ctx.reload().contest_difficulty==2)
            ctx.press("right")
        elseif self.f==4 then
            assert(ctx.reload().contest_difficulty==3); ctx.press("right")
        elseif self.f==5 then
            assert(ctx.reload().contest_difficulty==1); self.match=s; ctx.press("a")
        elseif s.phase=="playing" then
            -- 好手节奏（每 8 帧一下 + 加速）：2026-10-25 起每秒 3 下会输，主循环这局验证赢的结算
            local period=self.capture and s.round==1 and s.round_elapsed<900 and 6 or 8
            if s.round_elapsed%period==0 then ctx.press("a") end
        elseif s.phase=="podium" and s.phase_f>=Buns.PODIUM_WAIT then
            self.reward=s.result.coins
            assert(s.result.won and self.reward==require("economy").contest(s.result.score,s.result.won))
            ctx.press("a")
        elseif self.match and self.match.phase=="closed" then
            assert(ctx.family.pets[1].coins==self.reward and ctx.family.pets[2].coins==0 and ctx.family.pets[1].stats.buns_games==1)
            assert(ctx.family.pets[1].stats.buns_wins==1 and ctx.family.pets[2].stats.buns_games==0)
            assert(ctx.reload().pets[1].coins==self.reward and ctx.reload().contest_difficulty==1)
            self.match:update({a=true}); assert(ctx.family.pets[1].coins==self.reward)
            self.finished=true
        end
        assert(self.f<5000,"Contest main-loop timeout")
    end
    function self:after_draw()
        if not self.ready then return end
        self.ready=false
        local s=ctx.scene()
        local function capture(key,condition)
            if condition and not self.shots[key] then ctx.shot(key); self.shots[key]=true end
        end
        capture("01_difficulty",self.f==3)
        capture("02_READY",s.phase=="ready" and s.phase_f==30)
        capture("03_round1",s.phase=="playing" and s.round==1 and s.round_elapsed==120)
        capture("04_boost",s.phase=="playing" and s.racers[2].boost>0)
        capture("05_server",s.phase=="playing" and s.server.state=="serve" and s.server.age==20)
        capture("06_standings",s.phase=="intermission" and s.phase_f==90)
        capture("07_round2",s.phase=="playing" and s.round==2 and s.round_elapsed==120)
        capture("08_round3",s.phase=="playing" and s.round==3 and s.round_elapsed==120)
        capture("09_tally",s.phase=="results" and s.result_f==165)
        capture("10_podium",s.phase=="podium" and s.phase_f==150)
        if self.capture and s.phase=="playing" and s.round==1 and s.round_elapsed>0 and s.round_elapsed<=900 and s.round_elapsed%2==0 then
            self.capture_n=self.capture_n+1
            local name=string.format("frame_%04d",self.capture_n)
            -- ctx.shot 直接从本帧游戏 canvas 编码，之后仅移动到交付目录。
            ctx.shot(name)
            assert(os.rename(ctx.shots.."/"..name..".png",self.capture.."/"..name..".png"))
        end
        if self.finished then
            for _,key in ipairs({"01_difficulty","03_round1","05_server","06_standings","07_round2","08_round3","09_tally","10_podium"}) do assert(self.shots[key],key) end
            ctx.shot("11_home_reward")
            if self.capture then
                assert(self.capture_n==450)
                local cmd=quote(os.getenv("CHII_FFMPEG") or "ffmpeg").." -y -loglevel error -framerate 30 -start_number 1 -i "
                    ..quote(self.capture.."/frame_%04d.png").." -frames:v 450 -c:v libx264 -crf 18 -pix_fmt yuv420p -movflags +faststart "..quote(self.capture.."/contest.mp4")
                assert(os.execute(cmd)==0,"Encode real gameplay")
                ctx.log("Real assets: 450 unique main-loop frames / 30fps / 15s / contest.mp4=OK")
            end
            ctx.log("Real-art main-loop difficulty/save/reload/3 rounds/serving/standings/tally/podium/reward=OK")
            ctx.finish(0)
        end
    end
    return self
end
return M

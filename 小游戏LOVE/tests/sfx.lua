-- 先走生产场景逻辑收集事件，再独立测解码/混音；播放目录审计不能冒充事件覆盖。
local S=require('sfx')
local B,T,Mini,W=require('buns'),require('toubatsu'),require('minigames'),require('weeds')
local Roam,A,F,Voice=require('roam'),require('activities'),require('festival'),require('voice')
local M={}
local simulated_steps=0
local function tick(s,inp,n)
    for i=1,n or 1 do
        S.update(1/60); s:update(type(inp)=='function' and inp(s) or inp or {})
        -- 同步逻辑审计没有等待音频硬件时钟；隔八步清理播放实例，不伪造事件。
        simulated_steps=simulated_steps+1
        if simulated_steps%8==0 then S.stop() end
    end
end
local function scenes(ctx)
    local G,f=ctx.G,ctx.family
    for _,fast in ipairs({true,false}) do
        local b
        if fast then ctx.contest(); b=ctx.scene() else b=B.new(G,1,{4,5},function() end) end
        b:begin()
        for i=1,4800 do
            tick(b,{a=fast and b.phase=='playing' and i%10==0})
            if b.phase=='podium' and b.phase_f>=45 then break end
        end
        assert(b.phase=='podium' and b.result.won==fast,'Both contest outcomes')
        b:draw()
        if fast then tick(b,{},B.PODIUM_WAIT); tick(b,{a=true}) end
    end
    local Driver=require('tests.rpg_driver')
    for _,index in ipairs({4,3,7}) do
        Driver.level(f,require('rpg').RECOMMENDED[T.TARGETS[index].id])
        local t=T.new(G,1,T.TARGETS[index],function() end,{family=f,difficulty=3})
        for _=1,6000 do
            tick(t,Driver.input(t))
            if t.result_f>=T.RESULT_WAIT+1 then break end
        end
        assert(t.result=='win' and t.bag_t>=58);t:draw()
    end
    local retreat=T.new(G,1,T.TARGETS[1],function() end,{rng=function() return 1 end})
    tick(retreat,{},40);tick(retreat,{down=true});tick(retreat,{},56)
    assert(retreat.result=='retreat')
    local weeds=W.new(G,1,function() end,love.math.newRandomGenerator(42))
    tick(weeds,{a=true},1801); assert(weeds.pulled>0 and weeds.done); weeds:draw()
    for _,kind in ipairs({'grass','lemon','rou','grill'}) do
        local m=Mini.new(G,f,f.pets[1],kind,function() end)
        for _=1,650 do
            if m.complete then break end
            local inp={a=true}
            if kind=='grass' then m.sel=m.cards[m.step]
            elseif kind=='lemon' then m.offset=0
            elseif kind=='rou' then m.sel=m:expected()
            else
                for i=1,3 do if not m.plated[i] then m.sel=i; break end end
            end
            tick(m,inp)
        end
        assert(m.complete,'Minigame completion: '..kind); m:draw()
    end
    -- 答错/没对准要有「不对」声，且不能再响「确认」（2026-10-24 前学习问答答错也是 ok）。
    local study=require('study').new(G,f,f.pets[1],function() end)
    study.q={{'grass',2}}; study.sel=1
    local ok0,wrong0=S.counts.ok or 0,S.counts.wrong or 0
    tick(study,{a=true}); assert(S.counts.wrong==wrong0+1 and (S.counts.ok or 0)==ok0 and study.help,'Wrong answer sound')
    S.update(.1); study.sel=2; tick(study,{a=true}); assert(S.counts.ok==ok0+1 and study.step==2,'Right answer sound')
    for _,kind in ipairs({'grass','lemon','rou'}) do
        local m=Mini.new(G,f,f.pets[1],kind,function() end)
        m.sample=false -- 草类先看样本卡，A 只是收起样本
        if kind=='grass' then m.sel=3-m.cards[m.step] elseif kind=='lemon' then m.offset=90 else m.sel=m:expected()==1 and 2 or 1 end
        local before=S.counts.wrong or 0
        S.update(.1); tick(m,{a=true}); assert(S.counts.wrong==before+1 and m.help,'Minigame miss sound: '..kind)
    end
    local grill=Mini.new(G,f,f.pets[1],'grill',function() end)
    tick(grill,{a=true}); S.update(.1)
    local before=S.counts.wrong or 0; tick(grill,{a=true}); assert(S.counts.wrong==before+1,'Grill: not cooked yet')
    grill.flipped[grill.sel]=3; S.update(.1); before=S.counts.topping or 0
    tick(grill,{a=true}); assert(grill.plated[grill.sel] and S.counts.topping==before+1,'Grill plating sound')
    -- 跑步/脚步跟随生产步态；起跳由活动时间线驱动，受惊由原噪声入口触发。
    local roam=Roam.new(G,f,function() return .8 end); roam:set_area('home')
    for _,s in ipairs(roam.actors) do s.timer=100; s.cooldown=100 end
    local s=roam.actors[3]
    roam:start(s,A.find(3,'run_shout'))
    for _=1,180 do S.update(1/60); roam:update(1/60,nil,false) end
    local c=roam.actors[1]
    c.activity=A.find(1,'happy_hop'); roam:travel(c,c.x+14,c.y,false)
    for _=1,90 do S.update(1/60); roam:update(1/60,nil,false) end
    c.scare_cooldown=0; roam:scare(1)
    roam:start(c,A.find(1,'happy_hop'))
    for _=1,120 do S.update(1/60); roam:update(1/60,nil,false) end
    local festival=F.new(); festival:sync(G.chars,'2026-12-24')
    require('life').buy(f,'exam')
    S.stop(); Voice.stop()
end
local function playback(ctx)
    -- 完整覆盖来自真实场景入口，先冻结，之后手动播放不参与此断言。
    local n=0
    local ordered={}; for event in pairs(S.events) do ordered[#ordered+1]=event end; table.sort(ordered)
    for _,event in ipairs(ordered) do
        ctx.log('event '..event..' requests='..(S.counts[event] or 0)..' played='..(S.played[event] or 0))
    end
    for _,event in ipairs(ordered) do
        if not S.events[event].retired then
        assert((S.counts[event] or 0)>0,'Unwired/unvisited event: '..event)
        assert((S.played[event] or 0)>0,'Inaudible scene event: '..event)
        n=n+1
        else ctx.log("retired random-assist event (decode-only): "..event) end
    end
    -- 连按间隔短于嚼声延迟时，也必须继续嚼，不能一直重置预约。
    local rapid=B.new(ctx.G,1,{4,5},function() end)
    rapid:begin()
    while rapid.phase~='playing' do tick(rapid,{}) end
    local chews=S.counts.chew or 0
    for i=1,60 do tick(rapid,{a=i%2==0}) end
    assert((S.counts.chew or 0)>chews,'Rapid bites cannot starve chewing')
    local paused=Mini.new(ctx.G,ctx.family,ctx.family.pets[1],'lemon',function() end)
    tick(paused,{down=true}); assert(paused.paused)
    local closes=S.counts.menu_close or 0
    tick(paused,{a=true}); assert(not paused.paused and S.counts.menu_close==closes+1)
    S.stop()
    local peak_min,peak_max,rms_min,rms_max=1,0,1,0
    for path,level in pairs(S.levels) do
        assert(level.peak<=.16001 and level.rms>0,'PCM headroom: '..path)
        peak_min=math.min(peak_min,level.peak); peak_max=math.max(peak_max,level.peak)
        rms_min=math.min(rms_min,level.rms); rms_max=math.max(rms_max,level.rms)
        local data=love.sound.newSoundData(path)
        local count=data:getSampleCount()*data:getChannelCount()
        assert(math.abs(data:getSample(0))<.002 and math.abs(data:getSample(count-1))<.002,'No boundary clicks')
        data:release()
    end
    -- 响度一致：按最响 100ms 窗口，所有官方/后备片段都在目标 ±1.5 dB 内（峰值仍 ≤0.16）。
    local short_min,short_max=math.huge,-math.huge
    for path,level in pairs(S.levels) do
        local db=20*math.log10(level.short/S.TARGET)
        assert(math.abs(db)<=1.5,string.format('SFX loudness %.2f dB off target: %s',db,path))
        short_min=math.min(short_min,db); short_max=math.max(short_max,db)
    end
    ctx.log(string.format('sfx loudness max-100ms vs target: %.2f..%.2f dB across %d files',short_min,short_max,(function() local n=0 for _ in pairs(S.levels) do n=n+1 end return n end)()))
    -- 目录里不能有对不上任何事件的音频（放了也永远不会响），每个事件都有两个后备。
    local function event_of(file)
        local stem=file:gsub('%.%w+$',''):gsub('^sfx_','')
        if S.events[stem] then return stem end
        local base=stem:match('^(.-)_%d+$'); return base and S.events[base] and base
    end
    for _,dir in ipairs({'assets/sfx','assets/sfx/fallback'}) do
        for _,file in ipairs(love.filesystem.getDirectoryItems(dir)) do
            if file:match('%.ogg$') or file:match('%.wav$') then
                assert(event_of(file),'Audio file matches no SFX event: '..dir..'/'..file)
            end
        end
    end
    for event in pairs(S.events) do
        for v=1,2 do assert(love.filesystem.getInfo('assets/sfx/fallback/'..event..'_'..v..'.wav'),'Fallback '..event..'_'..v) end
    end
    for event in pairs(S.events) do
        S.stop(); S.update(.1)
        local src=assert(S.play(event)); assert(src:isPlaying())
        assert(not S.play(event),'50ms event limit')
        S.update(.049); assert(not S.play(event))
        S.update(.001); assert(S.play(event),'Exactly 50ms permits replay')
        assert(S.inspect().events[event]==1,'Same-event playback must not stack')
    end
    S.stop(); S.update(.1)
    local active={}
    for _,event in ipairs({'coin','go','bite','weapon_hit','label','outfit','stamp'}) do
        local source=S.play(event); if source then active[#active+1]=source end
    end
    assert(#active==6 and S.inspect().active==6 and S.inspect().peak_bound<=.96001,'Bounded six-channel peak sum')
    S.set_volume(.3)
    for _,src in ipairs(active) do assert(src:getVolume()<=.30001) end
    S.set_volume(0); assert(S.duck()==1)
    S.set_volume(.8); S.stop()
    S.update(.1)
    local step=assert(S.play('footstep'))
    for _,event in ipairs({'coin','go','bite','weapon_hit','label'}) do assert(S.play(event)) end
    assert(S.play('round_end'),'Foreground displaces ambient at the voice limit')
    assert(not step:isPlaying() and S.inspect().active==6)
    assert(not S.play('usagi_run'),'Ambient cannot displace foreground')
    S.stop()
    S.update(.1)
    local game_random=love.math.getRandomState()
    local low=assert(S.play('bite',{combo=0})):getPitch(); S.stop(); S.update(.1)
    local high=assert(S.play('bite',{combo=12})):getPitch(); assert(high>low+.08,'Combo pitch rises')
    assert(love.math.getRandomState()==game_random,'SFX randomness must not change gameplay')
    S.stop()
    -- 模拟官方交付目录，只写隔离测试存档；Ogg/WAV/多变体/坏文件均走正式 loader。
    local root='sfx_test_tmp'; love.filesystem.createDirectory(root)
    local data=assert(love.filesystem.read('assets/sfx/fallback/bite_1.wav'))
    love.filesystem.write(root..'/bite.wav',data)
    love.filesystem.write(root..'/bite_3.wav',data)
    love.filesystem.write(root..'/sfx_bite_7.wav',data)
    love.filesystem.write(root..'/chew.ogg','broken')
    -- 真实立体声、满幅且首尾非零的官方裁剪，检查正式 loader 消除边缘爆音。
    local abrupt=love.sound.newSoundData(2205,44100,16,2)
    for i=0,4409 do abrupt:setSample(i,i%2==0 and .99 or -.99) end
    local function u16(n) return string.char(n%256,math.floor(n/256)%256) end
    local function u32(n) return u16(n%65536)..u16(math.floor(n/65536)) end
    local pcm=abrupt:getString(); abrupt:release()
    love.filesystem.write(root..'/weapon_hit.wav','RIFF'..u32(36+#pcm)..'WAVEfmt '..u32(16)
        ..u16(1)..u16(2)..u32(44100)..u32(44100*4)..u16(4)..u16(16)..'data'..u32(#pcm)..pcm)
    -- 非静音 Ogg 由 runner 从后备 WAV 转码，使用真正 Vorbis 解码。
    local fixture_path=os.getenv('CHII_SFX_FIXTURE')
    if not fixture_path then
        local function quote(value) return "'"..value:gsub("'","'\\''").."'" end
        local dir=love.filesystem.getSaveDirectory()..'/'..root
        love.filesystem.write(root..'/coin.wav',data)
        local executable=(os.getenv('HOME') or '')..'/.local/bin/ffmpeg'
        local file=io.open(executable,'rb'); if file then file:close() else executable='ffmpeg' end
        assert(os.execute(quote(executable)..' -y -loglevel error -i '..quote(dir..'/coin.wav')
            ..' -c:a libvorbis '..quote(dir..'/coin.ogg'))==0)
        fixture_path=dir..'/coin.ogg'
    end
    local fixture=assert(io.open(fixture_path,'rb')); local bytes=fixture:read('*a'); fixture:close()
    love.filesystem.write(root..'/coin.ogg',bytes)
    love.filesystem.write(root..'/manifest.lua','return {usagi={yaha={"coin.ogg"}}}')
    S.load(root)
    assert(S.paths.bite.official and #S.paths.bite.files==3)
    assert(S.paths.coin.official and #S.paths.coin.files==1 and S.paths.coin.files[1]:match('%.ogg$'))
    assert(not S.paths.chew.official and S.errors[root..'/chew.ogg'])
    local cleaned=S.levels[root..'/weapon_hit.wav']
    assert(S.paths.weapon_hit.official and cleaned.edge==0 and cleaned.peak<=.16001,'Stereo crop de-click/headroom')
    local Bgm=require('bgm')
    Bgm.set_scene('home'); Bgm.update(.5)
    assert(S.play('bite')); assert(math.abs(Bgm.inspect().duck-.7)<1e-6)
    Voice.load(root); assert(Voice.play('usagi','yaha'))
    assert(math.abs(Bgm.inspect().duck-.4)<1e-6,'Voice duck takes precedence over SFX')
    S.stop(); assert(math.abs(Bgm.inspect().duck-.4)<1e-6)
    Voice.stop(); assert(Bgm.inspect().duck==1)
    S.update(.1); assert(S.play('coin')); love.audio.stop()
    S.update(.001); Bgm.update(.001); assert(Bgm.inspect().duck<1)
    S.update(.2); Bgm.update(.2); assert(Bgm.inspect().duck==1,'SFX duck release')
    Voice.load()
    for _,path in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root..'/'..path) end
    love.filesystem.remove(root); S.load()
    ctx.log(string.format('sfx events=%d requested+played PCM_RMS=%.4f..%.4f peak=%.4f..%.4f; load/variants/corrupt fallback/stereo de-click/50ms/6 voices/foreground priority/volume/combo/rapid chew/pause=OK',n,rms_min,rms_max,peak_min,peak_max))
end
function M.new(ctx)
    S.stop(); S.reset_counts(); scenes(ctx)
    assert(require("pantry").buy(ctx.family,ctx.family.pets[ctx.family.current],"ramen","bun"))
    -- 真实主循环执行家里菜单、吃饭/洗澡/睡醒、商店以及进出场景的调用。
    local steps={
        function() ctx.home(); ctx.input({right=true}) end, -- move
        function() ctx.home(); ctx.input({b=true}) end, -- 生活入口
        function() ctx.home(); ctx.input({a=true}) end,
        function() ctx.input({b=true}) end,
        function() ctx.home(); ctx.input({a=true}) end,
        function() ctx.family.pets[ctx.family.current].hunger=40; ctx.input({a=true}) end, -- 免费包子
        function() ctx.tick(4) end,
        function() ctx.home(); ctx.menu('bath'); ctx.input({a=true}) end,
        function() ctx.menu('sleep'); ctx.input({a=true}) end,
        function() ctx.input({a=true}) end,
        function() ctx.input({down=true}) end,
        -- 缺钱提示来自外带柜台，家中吃已买食物不再检查钱包。
        function() ctx.home(); ctx.menu('outing'); ctx.input({a=true}) end,
        function() ctx.place(2); ctx.input({a=true}) end,
        function()
            local s=ctx.scene()
            for i,o in ipairs(s.place.opts) do if o[1]=='pantry.entry.ramen' then s.osel=i end end
            ctx.input({a=true})
        end,
        function() assert(ctx.scene().id=='food_shop'); ctx.input({down=true}) end,
        function() ctx.family.pets[ctx.family.current].coins=0; ctx.input({a=true}) end,
        function() ctx.home(); ctx.input({start=true}) end,
        function() ctx.input({start=true}) end,
        function() ctx.home(); ctx.menu('outing'); ctx.input({a=true}) end,
        function()
            assert(ctx.scene().place==nil,'Expected outing map')
            ctx.place(3); ctx.input({a=true})
        end,
        function()
            assert(ctx.scene().place and ctx.scene().place.name=='place.shop','Expected outfit shop')
            ctx.family.pets[ctx.family.current].coins=1000; ctx.input({a=true})
        end,
        function() assert((S.counts.outfit or 0)>0,'Shop purchase must equip outfit'); ctx.input({b=true}) end,
        function() ctx.input({b=true}) end,
        function() ctx.home(); ctx.menu(1); ctx.input({a=true}) end,
        function() ctx.input({b=true}) end,
        function() playback(ctx); ctx.finish(0) end,
    }
    local state={i=0,n=0}
    function state:before()
        self.n=self.n+1
        if self.n%24==1 then self.i=self.i+1; steps[self.i]() end
    end
    function state:after_draw() end
    return state
end
return M

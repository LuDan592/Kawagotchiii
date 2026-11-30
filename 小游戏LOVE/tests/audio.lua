local Bgm, Voice, Sfx, Family = require("bgm"), require("voice"), require("sfx"), require("family")
local M = {}
local function near(a,b) assert(math.abs(a-b)<1e-5, string.format("%.8f ~= %.8f",a,b)) end
local function steady(name, pitch, gain)
    local s=Bgm.inspect()
    assert(s.scene==name and #s.sources==1, "One settled music stream: "..name)
    local source=s.sources[1]
    assert(source.playing and source.looping and source.kind=="stream")
    near(source.pitch,pitch or 1); near(source.gain,gain or 1)
    near(source.volume,Bgm.MIX_GAIN*s.volumes.bgm/10*(gain or 1)*s.duck)
    return s,source
end
local function memory()
    collectgarbage("collect")
    local lua=collectgarbage("count")
    local ok,ffi=pcall(require,"ffi")
    local rss
    if ok then
        ffi.cdef("int getpid(void);")
        local pipe=io.popen("ps -o rss= -p "..tonumber(ffi.C.getpid()))
        if pipe then rss=tonumber(pipe:read("*a")); pipe:close() end
    end
    return lua,rss
end
local function fixtures()
    local root="audio_test_tmp"
    love.filesystem.createDirectory(root)
    local fixture=os.getenv("CHII_VOICE_FIXTURE")
    if fixture then
        local file=assert(io.open(fixture,"rb")); local data=file:read("*a"); file:close()
        love.filesystem.write(root.."/voice.ogg",data)
    else
        local ffmpeg=(os.getenv("HOME") or "").."/.local/bin/ffmpeg"
        local file=io.open(ffmpeg,"rb"); if file then file:close() else ffmpeg="ffmpeg" end
        local function quote(s) return "'"..s:gsub("'","'\\''").."'" end
        assert(os.execute(quote(ffmpeg).." -y -loglevel error -f lavfi -i anullsrc=r=44100:cl=mono -t 2 -c:a libvorbis "
            ..quote(love.filesystem.getSaveDirectory().."/"..root.."/voice.ogg"))==0)
    end
    love.filesystem.write(root.."/other.ogg",assert(love.filesystem.read(root.."/voice.ogg")))
    love.filesystem.write(root.."/broken.ogg","invalid ogg")
    love.filesystem.write(root.."/manifest.lua",'return {usagi={yaha={"voice.ogg"}},chiikawa={wa={"other.ogg"}}}')
    return root
end

local function audit_levels(ctx,file)
    -- 核对真实 PCM 的电平；只比较两个 Source 的音量档位不足以判断能否听清。
    local pcm=love.sound.newSoundData(file)
    local sum, samples=0, pcm:getSampleCount()*pcm:getChannelCount()
    for i=0,samples-1 do local value=pcm:getSample(i); sum=sum+value*value end
    local music_rms=math.sqrt(sum/samples)*Bgm.MIX_GAIN*0.7
    pcm:release(); pcm=nil
    local margin,count=math.huge,0
    for name,info in pairs(Sfx.levels) do
        count=count+1
        assert(info.peak<=0.161 and info.rms>0,"SFX peak: "..name)
        -- 短促音效按最响 100ms 比；整段 RMS 会被锣声/铃声尾巴拖低，不代表听感。
        local db=20*math.log10(info.short*0.8/(music_rms*.7))
        assert(db>=6,"SFX at least 6 dB above ducked music at defaults: "..name)
        margin=math.min(margin,db)
    end
    local expected=0
    for _,files in pairs(Sfx.paths) do expected=expected+#files.files end
    assert(count==expected,"Every loaded SFX variant measured")
    -- 原声：默认满档 × MIX_GAIN 后比音效响 0～9 dB（对白最清楚但不突兀），叠加不削波。
    local sfx_level=Sfx.TARGET*0.8
    local lo,hi,peak,n=math.huge,-math.huge,0,0
    -- 逐条增益（manifest.gain_db，E10）按播放时的实际倍数计入响度和峰值。
    local gains=assert(love.filesystem.load("assets/voice/manifest.lua"))().gain_db or {}
    for _,name in ipairs(love.filesystem.getDirectoryItems("assets/voice")) do
        if name:match("%.ogg$") then
            local data=love.sound.newSoundData("assets/voice/"..name)
            local g=10^((gains[name] or 0)/20)
            local frames,ch,w=data:getSampleCount(),data:getChannelCount(),math.floor(data:getSampleRate()*.1)
            local sq,acc,best={},0,0
            for i=0,frames*ch-1 do local v=data:getSample(i); peak=math.max(peak,math.abs(v)*g); sq[i]=v*v end
            for i=0,frames*ch-1 do acc=acc+sq[i]; if i>=w*ch then acc=acc-sq[i-w*ch] end; best=math.max(best,acc) end
            local level=math.sqrt(best/math.min(frames*ch,w*ch))*Voice.MIX_GAIN*g
            local db=20*math.log10(level/sfx_level)
            assert(db>=0 and db<=9,string.format("Voice %.2f dB vs SFX: %s",db,name))
            lo,hi,n=math.min(lo,db),math.max(hi,db),n+1
            data:release()
        end
    end
    local headroom=peak*Voice.MIX_GAIN+2*Sfx.PEAK*0.8+Bgm.MIX_GAIN*0.7*0.4
    assert(n>0 and headroom<1,"Voice + two SFX + ducked BGM stay below full scale: "..headroom)
    ctx.log(string.format("mix measured_PCM quietest_SFX_over_ducked_BGM=%.2f dB; voice_over_SFX=%.2f..%.2f dB (%d clips); voice+2SFX+BGM peak_bound=%.2f; SFX_peak<=0.16",
        margin,lo,hi,n,headroom))
end

function M.audit(ctx,root)
    Sfx.stop(); love.audio.stop() -- 前置动画审计触发过音效，专项基线从无活动 Source 开始。
    Voice.load(root); Bgm.load(ctx.family)
    local file="assets/bgm/bgm_hitorigotsu_loop.ogg"
    local decoder=love.sound.newDecoder(file)
    assert(decoder:getSampleRate()==44100 and decoder:getChannelCount()==2, "44.1k stereo Vorbis")
    local duration=decoder:getDuration()
    ctx.log(string.format("format=Ogg Vorbis 44100 Hz stereo duration=%.3fs file=%d bytes full_PCM16=%.3f MiB",
        duration,love.filesystem.getInfo(file).size,duration*44100*2*2/1048576))
    decoder:release()
    local lua0,rss0=memory()
    assert(Bgm.set_scene("home")); Bgm.update(0.5); steady("home")
    local lua1,rss1=memory()
    assert(not Voice.busy() and Bgm.inspect().duck==1)
    -- 同曲同速的场景切换只保留原来那条流：两条同曲流相差一个混音周期，淡化中段会像回声。
    local before=Bgm.inspect().sources[1].position
    assert(Bgm.set_scene("outing"))
    Bgm.update(0.25)
    local s=Bgm.inspect()
    assert(#s.sources==1 and love.audio.getActiveSourceCount()==1,
        "Same-tempo switch must not double the music: streams="..#s.sources)
    assert(s.sources[1].position>=before,"Same stream keeps playing forward")
    steady("outing")
    -- 变速（比赛/讨伐 1.25×）才交叉淡化，最多两条流。
    assert(Bgm.set_scene("contest"))
    Bgm.update(0.25)
    s=Bgm.inspect()
    assert(#s.sources==2 and love.audio.getActiveSourceCount()==2,
        "Crossfade streams="..#s.sources.." active="..love.audio.getActiveSourceCount())
    for _,source in ipairs(s.sources) do near(source.gain,0.5) end
    local lua2,rss2=memory()
    Bgm.update(0.25); steady("contest",1.25)
    Bgm.set_scene("outing"); Bgm.update(0.5); steady("outing")
    -- 切到后台（失焦/最小化）整体静音、回来恢复；Source 不停，BGM 位置连续。
    love.focus(false); near(love.audio.getVolume(),0)
    Bgm.update(0.1); assert(Bgm.inspect().sources[1].playing,"Muted, not stopped, in background")
    love.focus(true); near(love.audio.getVolume(),1)
    love.visible(false); near(love.audio.getVolume(),0)
    love.focus(false); love.visible(true); near(love.audio.getVolume(),0)
    love.focus(true); near(love.audio.getVolume(),1)
    -- 掌机兜底：只收到「失焦」没收到「获得焦点」时，任何按键都恢复声音。
    love.focus(false); near(love.audio.getVolume(),0)
    love.keypressed("f13"); love.keyreleased("f13"); near(love.audio.getVolume(),1)
    for _,name in ipairs({"minigame","contest","toubatsu","home"}) do
        Bgm.set_scene(name); Bgm.update(0.5)
        steady(name,(name=="contest" or name=="toubatsu") and 1.25 or 1)
    end
    for i=1,120 do
        Bgm.set_scene(i%2==0 and "home" or "contest"); Bgm.update(0.01)
        assert(#Bgm.inspect().sources<=2 and love.audio.getActiveSourceCount()<=2, "Bounded rapid switches")
    end
    Bgm.set_scene("home"); Bgm.update(0.5); steady("home")
    Bgm.set_scene("home",true); Bgm.update(0.5); steady("home",1,0.3)
    assert(Voice.play("usagi","yaha")); near(Bgm.inspect().duck,0.4)
    steady("home",1,0.3) -- 睡眠系数与原声压低相乘。
    assert(Voice.play("chiikawa","wa")); Voice.stop("usagi"); near(Bgm.inspect().duck,0.4)
    Voice.stop("chiikawa"); near(Bgm.inspect().duck,1)
    assert(not Voice.play("hachiware","missing")); near(Bgm.inspect().duck,1)
    Bgm.set_scene("home"); Bgm.update(0.5)
    assert(Voice.play("usagi","yaha"))
    assert(Bgm.set_volume("voice",0)); near(Voice.volume,0); near(Bgm.inspect().duck,1)
    assert(Bgm.set_volume("voice",10)); near(Voice.volume,1); near(Bgm.inspect().duck,0.4)
    Voice.stop()
    local effect=assert(Sfx.play("coin")); assert(effect:isPlaying())
    assert(Bgm.set_volume("sfx",3)); near(effect:getVolume(),0.3)
    assert(Bgm.set_volume("sfx",0)); near(effect:getVolume(),0)
    assert(Bgm.set_volume("sfx",8)); near(effect:getVolume(),0.8)
    assert(Bgm.set_volume("bgm",0)); steady("home"); near(Bgm.inspect().sources[1].volume,0)
    assert(Bgm.set_volume("bgm",7)); steady("home")
    assert(Bgm.inspect().sources[1].volume < effect:getVolume(), "BGM leaves SFX headroom")
    effect:stop()
    assert(not Bgm.set_volume("invalid",1) and not Bgm.set_volume("bgm","invalid"))
    assert(not Bgm.set_volume("bgm",0/0) and not Bgm.set_volume("bgm",math.huge))
    Bgm.set_volume("bgm",-5); near(ctx.family.bgm_volume,0)
    Bgm.set_volume("bgm",20); near(ctx.family.bgm_volume,10)
    Bgm.set_volume("bgm",4); Bgm.set_volume("sfx",6); Bgm.set_volume("voice",9)
    local loaded=ctx.reload()
    assert(loaded.bgm_volume==4 and loaded.sfx_volume==6 and loaded.voice_volume==9, "Saved channel levels")
    Bgm.load(loaded); Bgm.set_scene("home"); Bgm.update(0.5); steady("home")
    near(Sfx.volume,0.6); near(Voice.volume,0.9)
    ctx.family.bgm_volume,ctx.family.sfx_volume,ctx.family.voice_volume=7,8,10
    Bgm.apply_settings(ctx.family); steady("home")
    local legacy=Family.migrate({char=1},os.time())
    assert(legacy.bgm_volume==7 and legacy.sfx_volume==8 and legacy.voice_volume==10)
    local invalid=Family.migrate({bgm_volume=-9,sfx_volume="bad",voice_volume=math.huge},os.time())
    assert(invalid.bgm_volume==0 and invalid.sfx_volume==8 and invalid.voice_volume==10)
    Bgm.load(ctx.family,"missing.ogg"); assert(not Bgm.set_scene("home"))
    Bgm.load(ctx.family,root.."/broken.ogg"); assert(not Bgm.set_scene("home"))
    Bgm.stop(); assert(#Bgm.inspect().sources==0 and love.audio.getActiveSourceCount()==0)
    local lua3,rss3=memory()
    ctx.log(string.format("memory Lua_KiB baseline=%.1f steady=%.1f crossfade=%.1f released=%.1f",lua0,lua1,lua2,lua3))
    if rss0 and rss1 and rss2 and rss3 then
        ctx.log(string.format("memory process_RSS_KiB baseline=%d steady=%d crossfade=%d released=%d; BGM_delta_KiB steady=%d crossfade=%d",
            rss0,rss1,rss2,rss3,rss1-rss0,rss2-rss0))
    end
    ctx.log("audio streams/0.5s crossfade/1.25 pitch/rapid switching/sleep/40% duck/independent levels/save/migrate/missing/corrupt/release=OK")
    audit_levels(ctx,file) -- 整首 PCM 测电平放在内存采样之后，不污染流式播放基线。
    Bgm.load(ctx.family)
end

function M.new(ctx)
    local root=fixtures()
    M.audit(ctx,root)
    -- 经过主循环切换真实场景；每次留足 0.5 秒淡化，禁止只测模块映射。
    local steps
    steps={
        {act=ctx.home,verify=function() steady("home") end},
        {act=ctx.outing,verify=function() steady("outing") end},
        {act=ctx.mini,verify=function() steady("minigame") end},
        {act=ctx.contest,verify=function() steady("contest",1.25) end},
        {act=ctx.toubatsu,verify=function() steady("toubatsu",1.25) end},
        {act=function() ctx.family.pets[1].sleeping=true; ctx.home() end,
            verify=function() steady("home",1,0.3) end},
        {act=function() ctx.family.pets[1].sleeping=false; ctx.home() end,
            verify=function() steady("home") end},
        {act=function()
            -- 关掉漫游原声，只保留真实解码的短语音，以验证自然结束。
            ctx.mini(); ctx.G.roam_active=false; Voice.load(root)
            local played,duration=Voice.play("usagi","yaha")
            assert(played); steps[8].duration=duration; near(Bgm.inspect().duck,0.4)
        end, natural=true},
    }
    local s={i=0,n=0}
    function s:before()
        if self.n==0 then
            self.i=self.i+1
            local step=steps[self.i]
            if not step then
                Voice.load()
                for _,name in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root.."/"..name) end
                love.filesystem.remove(root)
                assert(not love.filesystem.getInfo(root))
                ctx.log("audio real scenes/home/outing/minigame/contest/toubatsu/sleep/wake/natural voice end/cleanup=OK")
                ctx.finish(0); return
            end
            step.act(); self.started=love.timer.getTime()
        end
        self.n=self.n+1
    end
    function s:after_draw()
        local step=steps[self.i]
        if step.natural then
            -- 以 Bgm 在 update 里算好的 duck 为准：语音可能恰好在 update 和 draw 之间播完，
            -- 这时实时查 Voice.busy() 已是 false、duck 要到下一帧 update 才恢复（2026-10-24 偶发失败）。
            -- duck 只在语音结束后的 update 里恢复，所以「duck=1 ⇒ 语音已结束」是确定的。
            local duck=Bgm.inspect().duck
            if duck<1 then
                assert(love.timer.getTime()-self.started<8,"Natural voice end timeout")
                near(duck,0.4); return
            end
            assert(not Voice.busy(),"Music restores only after the voice has ended")
            assert(love.timer.getTime()-self.started>=step.duration-0.1,"Voice must finish naturally")
        elseif self.n<36 then return
        else step.verify() end
        self.n=0
    end
    return s
end
return M

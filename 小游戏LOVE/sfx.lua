-- 语义事件总线；官方短片段优先，缺失/损坏自动退回可重现的 8-bit 后备。
local Sfx = {volume=0.8, levels={}, paths={}, errors={}, events=require('sfx_events'),
    MAX_VOICES=6, COOLDOWN=0.05, counts={}, played={}, suppressed={}}
local sounds, active, last = {}, {}, {}
local clock, release = 0, 0
-- 声音变体绝不消耗 AI/服装/助攻共用的随机流。
local rng=love.math.newRandomGenerator(20261024)
-- 响度按「最响 100ms 窗口」统一：短促音效听感取决于瞬态段，整段 RMS 会被尾巴拖低。
-- 峰值仍限 0.16（六路同相叠加 <0.96）；官方片段峰值因数大，先用 2ms 预看/30ms 释放的
-- 限幅器压掉尖峰再提增益，否则挥叉/盛面会比 8-bit 后备轻 7 dB（2026-10-24 实测）。
Sfx.TARGET,Sfx.PEAK,Sfx.WINDOW=.075,.16,.1
local buffer,ahead,energy={},{},{} -- 跨片段复用，避免每段新建十万级表引发 GC
local function short_level(x,frames,channels,window)
    -- 滑动窗口求最响一段的均方；单声道走无闭包的快路径（掌机加载时间）。
    local w=math.max(1,math.min(frames,window))
    local sum,best=0,0
    if channels==1 then
        for i=1,w do local v=x[i]; sum=sum+v*v end
        best=sum
        for i=w+1,frames do local a,b=x[i],x[i-w]; sum=sum+a*a-b*b; if sum>best then best=sum end end
        return math.sqrt(math.max(0,best)/w)
    end
    local e=energy
    for f=0,frames-1 do
        local t=0
        for c=1,channels do local v=x[f*channels+c]; t=t+v*v end
        e[f]=t/channels
    end
    for f=0,w-1 do sum=sum+e[f] end
    best=sum
    for f=w,frames-1 do sum=sum+e[f]-e[f-w]; if sum>best then best=sum end end
    return math.sqrt(math.max(0,best)/w)
end
local function limit(x,frames,channels,threshold,rate)
    local step=1/math.max(1,math.floor(rate*.002))
    local nextg=1
    for f=frames-1,0,-1 do
        local m=0
        for c=1,channels do local v=math.abs(x[f*channels+c]); if v>m then m=v end end
        nextg=math.min(m>threshold and threshold/m or 1,nextg+step); ahead[f]=nextg
    end
    local release,g,peak=1-math.exp(-1/(rate*.03)),1,0
    for f=0,frames-1 do
        g=math.min(ahead[f],g+(1-g)*release)
        for c=1,channels do
            local i=f*channels+c; local v=x[i]*g; x[i]=v
            if v>peak then peak=v elseif -v>peak then peak=-v end
        end
    end
    return peak
end
local function prepare(data)
    local frames,channels,rate=data:getSampleCount(),data:getChannelCount(),data:getSampleRate()
    local n=frames*channels
    -- 官方裁剪可能从非零波形截断；按帧给所有声道相同的短淡入淡出。
    local attack=math.max(1,math.min(math.floor(frames/4),math.floor(rate*.004)))
    local tail=math.max(1,math.min(math.floor(frames/4),math.floor(rate*.010)))
    -- 每个采样只读、写各一次；读的同时求能量和峰值。
    local x,sum,peak=buffer,0,0
    for frame=0,frames-1 do
        local envelope=math.min(1,frame/attack,(frames-1-frame)/tail)
        for channel=0,channels-1 do
            local i=frame*channels+channel
            local v=data:getSample(i)*envelope
            x[i+1]=v; sum=sum+v*v
            if v>peak then peak=v elseif -v>peak then peak=-v end
        end
    end
    if n==0 or sum==0 then error('silent sound') end
    local window=math.floor(rate*Sfx.WINDOW)
    local short=short_level(x,frames,channels,window)
    -- 峰值因数过大时逐次压尖峰，直到 0.16 峰值内能达到目标短时响度（最多 8 次）。
    for _=1,8 do
        local gain=Sfx.TARGET/short
        if peak*gain<=Sfx.PEAK*1.01 then break end
        peak=limit(x,frames,channels,Sfx.PEAK/gain*.85,rate)
        short=short_level(x,frames,channels,window)
    end
    local gain=math.min(Sfx.TARGET/short,Sfx.PEAK/peak)
    sum=0
    for i=1,n do local v=x[i]*gain; sum=sum+v*v; data:setSample(i-1,v) end
    local edge=0
    for c=1,channels do edge=math.max(edge,math.abs(x[c]*gain),math.abs(x[n-channels+c]*gain)) end
    return {rms=math.sqrt(sum/n),peak=peak*gain,short=short*gain,edge=edge}
end
local function notify() if Sfx.on_activity then Sfx.on_activity() end end
local function prune()
    for i=#active,1,-1 do
        local a=active[i]
        if not a.source:isPlaying() then table.remove(active,i) end
    end
end
function Sfx.set_volume(v)
    Sfx.volume=math.max(0,math.min(1,tonumber(v) or 0))
    for _,a in ipairs(active) do a.source:setVolume(Sfx.volume*Sfx.events[a.event].gain) end
    notify()
end
function Sfx.stop()
    for _,a in ipairs(active) do a.source:stop() end
    active={}; release=0; notify()
end
function Sfx.update(dt)
    clock=clock+math.max(0,dt)
    prune()
    local foreground=false
    for _,a in ipairs(active) do if not Sfx.events[a.event].ambient then foreground=true end end
    release=foreground and .18 or math.max(0,release-dt)
end
function Sfx.duck()
    if Sfx.volume==0 then return 1 end
    for _,a in ipairs(active) do
        if a.source:isPlaying() and not Sfx.events[a.event].ambient then return .7 end
    end
    return 1-.3*math.min(1,release/.18)
end
local function candidates(root,event)
    local files={}
    if not love.filesystem.getInfo(root,'directory') then return files end
    for _,file in ipairs(love.filesystem.getDirectoryItems(root)) do
        if file:match('^'..event..'%.ogg$') or file:match('^'..event..'%.wav$')
            or file:match('^'..event..'_%d+%.ogg$') or file:match('^'..event..'_%d+%.wav$')
            or file:match('^sfx_'..event..'_%d+%.ogg$') or file:match('^sfx_'..event..'_%d+%.wav$') then
            files[#files+1]=root..'/'..file
        end
    end
    -- Ogg 优先，其次按文件名排序；同名 ogg/wav 只用 ogg，编号允许不连续。
    table.sort(files,function(a,b)
        local ao,bo=a:match('%.ogg$')~=nil,b:match('%.ogg$')~=nil
        if ao~=bo then return ao end
        return a<b
    end)
    return files
end
local function decode(path)
    local data
    local ok,result=pcall(function()
        local decoder=love.sound.newDecoder(path)
        local duration=decoder:getDuration(); decoder:release()
        assert(duration>0 and duration<=3,'SFX duration must be 0..3s')
        data=love.sound.newSoundData(path)
        local level=prepare(data)
        local source=love.audio.newSource(data,'static')
        return {source=source,level=level,path=path,pool={source}}
    end)
    if data then data:release() end
    if not ok then Sfx.errors[path]=tostring(result); return end
    return result
end
function Sfx.load(root)
    Sfx.stop()
    for _,variants in pairs(sounds) do
        for _,v in ipairs(variants) do for _,s in ipairs(v.pool) do s:release() end end
    end
    sounds={}; last={}; Sfx.levels={}; Sfx.paths={}; Sfx.errors={}
    root=root or 'assets/sfx'
    for event in pairs(Sfx.events) do
        local variants,seen={},{}
        for _,path in ipairs(candidates(root,event)) do
            local stem=path:gsub('%.%w+$','')
            if not seen[stem] then
                local v=decode(path)
                if v then variants[#variants+1]=v; seen[stem]=true end
            end
        end
        local official=#variants>0
        if not official then
            for _,path in ipairs(candidates('assets/sfx/fallback',event)) do
                local v=decode(path); if v then variants[#variants+1]=v end
            end
        end
        assert(#variants>0,'Missing SFX fallback: '..event)
        sounds[event]=variants; Sfx.paths[event]={official=official,files={}}
        for _,v in ipairs(variants) do
            Sfx.paths[event].files[#Sfx.paths[event].files+1]=v.path
            Sfx.levels[v.path]=v.level
        end
    end
    buffer,ahead,energy={},{},{} -- 加载完就放掉 PCM 处理缓冲（约 1～2 MB Lua 表）
end
function Sfx.play(event,options)
    event=({lose="contest_lose",pull="weed_pull"})[event] or event
    assert(Sfx.events[event],'Unknown SFX event: '..tostring(event))
    Sfx.counts[event]=(Sfx.counts[event] or 0)+1 -- 包括被限流的真实触发请求
    local variants=sounds[event]; if not variants then return end
    prune()
    if clock-(last[event] or -math.huge)<Sfx.COOLDOWN-1e-9 then
        Sfx.suppressed[event]=(Sfx.suppressed[event] or 0)+1; return
    end
    -- 同一语义音效只保留一条声部；快按/三名选手同时吃东西不会叠成六层。
    for i=#active,1,-1 do
        if active[i].event==event then active[i].source:stop(); table.remove(active,i) end
    end
    if #active>=Sfx.MAX_VOICES then
        -- 脚步/火苗不能占满六路，让开赛、命中、结算等前景动作失声。
        local victim
        if not Sfx.events[event].ambient then
            for i,a in ipairs(active) do
                if Sfx.events[a.event].ambient then victim=i; break end
            end
        end
        if not victim then
            Sfx.suppressed[event]=(Sfx.suppressed[event] or 0)+1; return
        end
        active[victim].source:stop(); table.remove(active,victim)
    end
    local variant=variants[rng:random(#variants)]
    local source
    for _,s in ipairs(variant.pool) do if not s:isPlaying() then source=s; break end end
    if not source then
        source=variant.source:clone(); variant.pool[#variant.pool+1]=source
    end
    local combo=options and options.combo or 0
    local pitch=1+rng:random()*.03-.015+math.min(12,math.max(0,combo))*.01
    source:setPitch(pitch); source:setVolume(Sfx.volume*Sfx.events[event].gain); source:play()
    active[#active+1]={source=source,event=event}
    last[event]=clock; Sfx.played[event]=(Sfx.played[event] or 0)+1
    if not Sfx.events[event].ambient then release=.18 end
    notify()
    return source
end
function Sfx.inspect()
    prune()
    local peak,events=0,{}
    for _,a in ipairs(active) do
        peak=peak+.16*a.source:getVolume(); events[a.event]=(events[a.event] or 0)+1
    end
    return {active=#active,peak_bound=peak,clock=clock,events=events}
end
function Sfx.reset_counts()
    Sfx.counts={}; Sfx.played={}; Sfx.suppressed={}; last={}
end
return Sfx

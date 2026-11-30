-- 真主循环、真图片、固定 60Hz 逻辑，关闭 vsync；计时含 update/draw/flush/present。
-- 截图、GC 审计、文件输出在计时外；冷进入和首秒不混进稳定帧统计。
local T=require('textures')
local Memory=require('tests.process_memory')
local M={}
local function json(v)
    if type(v)=='table' then
        local parts={}; for k,x in pairs(v) do parts[#parts+1]=string.format('%q:%s',tostring(k),json(x)) end
        return '{'..table.concat(parts,',')..'}'
    elseif type(v)=='string' then return string.format('%q',v)
    else return tostring(v) end
end
local function summary(a)
    local sorted={}; for j,v in ipairs(a) do sorted[j]=v end; a=sorted
    table.sort(a); local total=0; for _,v in ipairs(a) do total=total+v end
    return {n=#a,mean_ms=total/math.max(1,#a),p95_ms=a[math.max(1,math.ceil(#a*.95))] or 0,
        max_ms=a[#a] or 0}
end
function M.install(ctx)
    local visual_clock=os.getenv("CHII_PERF_PIXELS")=="1" and require("tests.perf_clock").install()
    local root=os.getenv('CHII_SHOTS') or (love.filesystem.getSource():match('^(.*)/[^/]+$') or '..')..'/测试截图/性能'
    assert(os.execute("mkdir -p '"..root:gsub("'","'\\''").."'")==0)
    ctx.output(root)
    local cases={{name='home',frames=360},{name='language'},{name='map'}}
    for _,s in ipairs({'work','ramen','shop','books','rest','toubatsu'}) do cases[#cases+1]={name='place_'..s} end
    for _,s in ipairs({'food','status','sleep','eat','ramen'}) do cases[#cases+1]={name='home_'..s} end
    for _,s in ipairs({'hachiware','usagi'}) do cases[#cases+1]={name='home_at_'..s} end
    for _,s in ipairs({'pochette','gift','momonga','kurimanju','rakko','shisa','furuhonya'}) do cases[#cases+1]={name='visit_'..s} end
    for _,s in ipairs({'grass','lemon','rou','grill'}) do cases[#cases+1]={name='mini_'..s} end
    for _,s in ipairs({'bug','antlion','bird'}) do cases[#cases+1]={name='hunt_'..s,frames=300} end
    for _,s in ipairs({'weeds','life','read','study'}) do cases[#cases+1]={name=s} end
    for _,s in ipairs({'shelf','play','active','feast','dark'}) do cases[#cases+1]={name='cook_'..s} end
    for _,name in ipairs({'rpg_books','home_wardrobe','home_mood_low','home_mood_sad','mood_gallery','home_scene','cook_book_new','cook_feast_night','mp_menu'}) do cases[#cases+1]={name=name} end
    cases[#cases+1]={name='contest',frames=4400}
    cases[#cases+1]={name='home_return',frames=360}
    if os.getenv('CHII_PERF_STARTUP_ONLY')=='1' then cases={{name='home',frames=360}} end
    local limits={texture_bytes=48*1024*1024,lua_kib=24*1024,rss_bytes=384*1024*1024,
        entry_ms=tonumber(os.getenv('CHII_PERF_ENTRY_MS')) or 500,
        startup_ms=tonumber(os.getenv('CHII_PERF_STARTUP_MS')) or 3000}
    local result={limits=limits,scenes={},language=require('lang').current,texture_limit=T.limit}
    local csv=assert(io.open(root..'/frames.csv','w'))
    csv:write('scene,frame,phase,work_ms,present_ms,frame_ms,images,texture_bytes,lua_kib,cache_bytes,loads\n')
    local load,update,draw,present=love.load,love.update,love.draw,love.graphics.present
    local i,n,start,work=1,0,0,0
    local all,steady={},{}
    local draws,switches={},{}
    local load_ms,first,done,entry_load_start,entry_load_ms,scene_load_start
    local peak_texture,peak_lua=0,0
    local scene_peak={texture_bytes=0,lua_kib=0,cache_bytes=0,rss_bytes=0}
    local function sample()
        local s=T.stats()
        s.rss_bytes=Memory.bytes()
        scene_peak.rss_bytes=math.max(scene_peak.rss_bytes,s.rss_bytes or 0)
        peak_texture=math.max(peak_texture,s.texture_bytes); peak_lua=math.max(peak_lua,s.lua_kib)
        scene_peak.texture_bytes=math.max(scene_peak.texture_bytes,s.texture_bytes)
        scene_peak.lua_kib=math.max(scene_peak.lua_kib,s.lua_kib)
        scene_peak.cache_bytes=math.max(scene_peak.cache_bytes,s.bytes)
        return s
    end
    -- Capture transient texture peaks during uploads, including old/new scene overlap.
    local new_image=love.graphics.newImage
    love.graphics.newImage=function(...)
        local img=new_image(...); sample(); return img
    end
    love.load=function()
        load(); result.deferred_outfit_clips=require('tests.lazy_assets').startup(ctx.G)
        ctx.setup(); ctx.show('home')
        do  -- 每个字体文件只读一份 FileData（7 MB CJK 字体），五个字号共用；非日文不读 ja 版
            local UI,code=require('ui'),require('lang').current
            local variant=UI.font_variant(code)
            assert(UI.font_data[variant] and UI.font[2]==UI.fonts_for(code)[2],'all font sizes must share one FileData (7 MB CJK font)')
            local other=variant=='ja' and 'zh_hans' or 'ja'
            assert(UI.font_data[other]==nil,'unused font file must not be loaded: '..other)
            result.font=variant
        end
        result.language=require('lang').current
        load_ms=(love.timer.getTime()-ctx.boot)*1000
        result.after_load=sample(); result.load_ms=load_ms
        result.startup_peak=scene_peak; scene_peak={texture_bytes=0,lua_kib=0,cache_bytes=0,rss_bytes=0}
    end
    love.update=function()
        start=love.timer.getTime()
        if done then return end
        local c=cases[i]
        if n==0 then
            entry_load_start=T.load_ms; scene_load_start=T.load_ms
            if i>1 then ctx.show(c.name) end
        end
        if visual_clock then visual_clock(1/60) end
        n=n+1; ctx.drive(c.name,n)
        update(1/60)
    end
    love.draw=function()
        draw(); love.graphics.flushBatch()
        work=(love.timer.getTime()-start)*1000
    end
    love.graphics.present=function()
        -- 计数在 present 时清零，先取本帧的 draw call / 纹理切换（GPU 负担的设备无关指标）。
        local gs=love.graphics.getStats()
        draws[#draws+1]=gs.drawcalls; switches[#switches+1]=gs.canvasswitches
        local p=love.timer.getTime(); present()
        if done then return end
        local presented=love.timer.getTime()
        local frame_ms=(presented-start)*1000
        local present_ms=(presented-p)*1000
        local c=cases[i]; local stats=sample()
        if n==1 then entry_load_ms=T.load_ms-entry_load_start end
        peak_texture=math.max(peak_texture,stats.texture_bytes); peak_lua=math.max(peak_lua,stats.lua_kib)
        all[#all+1]=frame_ms
        if n>60 then steady[#steady+1]=frame_ms end
        if not first then
            first=true; result.first_home_ms=(love.timer.getTime()-ctx.boot)*1000
            local ready=assert(io.open(root..'/first_frame.ready','w')); ready:write('ready'); ready:close()
            result.first_home=stats
            assert(result.first_home_ms<=limits.startup_ms,'Startup first home budget')
            assert(stats.resident<50 and stats.bytes<16*1024*1024,'Startup must load home only')
        end
        assert(stats.bytes<=T.limit,'Texture cache cap')
        csv:write(string.format('%s,%d,%s,%.6f,%.6f,%.6f,%d,%d,%.3f,%d,%d\n',c.name,n,
            n==1 and 'entry' or n<=60 and 'warmup' or 'steady',work,present_ms,frame_ms,
            stats.images,stats.texture_bytes,stats.lua_kib,stats.bytes,stats.loads))
        if n==41 and c.name:match('^hunt_') then ctx.shot(c.name..'_choose') end
        if n==120 then ctx.shot(c.name) end
        if n>=(c.frames or 180) then
            local dsum,dmax=0,0; for _,v in ipairs(draws) do dsum=dsum+v; dmax=math.max(dmax,v) end
            local smax=0; for _,v in ipairs(switches) do smax=math.max(smax,v) end
            assert(scene_peak.texture_bytes<=limits.texture_bytes,c.name..': texture peak exceeded 48 MiB')
            assert(scene_peak.rss_bytes<=limits.rss_bytes,c.name..': process RSS peak exceeded 384 MiB')
            assert(scene_peak.lua_kib<=limits.lua_kib,c.name..': Lua heap peak exceeded 24 MiB')
            assert(all[1]<=limits.entry_ms,c.name..': first entry '..all[1]..' ms exceeds '..limits.entry_ms)
            result.scenes[c.name]={entry_ms=all[1],entry_load_ms=entry_load_ms,scene_load_ms=T.load_ms-scene_load_start,peak=scene_peak,all=summary(all),steady=summary(steady),exit=stats,
                drawcalls_mean=dsum/math.max(1,#draws),drawcalls_max=dmax,canvas_switches_max=smax}
            draws,switches={},{}
            scene_peak={texture_bytes=0,lua_kib=0,cache_bytes=0,rss_bytes=0}
            if c.name=='home' then result.home_settled=stats end
            if c.name=='home_return' then
                local shared={spark='assets/minigames/correct_spark.png',cup='assets/visit/cup.png'}
                for name,im in pairs(require('cooking').art) do
                    if shared[name] then
                        assert(im.path==shared[name],'Shared cooking/roam image path changed: '..name)
                    else assert(not T.is_resident(im),'Exclusive cooking texture retained after leaving: '..name) end
                end
                assert(not T.is_resident(ctx.G.contest.bg),'Contest texture retained after returning home')
                assert(not T.is_resident(ctx.G.img.bg_kitchen),'Kitchen background retained after returning home')
            end
            i,n,all,steady=i+1,0,{},{}
            if not cases[i] then
                done=true; csv:close()
                result.peak_texture_bytes,result.peak_lua_kib=peak_texture,peak_lua
                collectgarbage('collect'); result.final=T.stats()
                local name,version,vendor,device=love.graphics.getRendererInfo()
                result.renderer={name=name,version=version,vendor=vendor,device=device}
                result.love_version=table.concat({love.getVersion()},'.')
                local f=assert(io.open(root..'/metrics.json','w')); f:write(json(result)); f:close()
                local ranked={}
                for name,v in pairs(result.scenes) do ranked[#ranked+1]={name=name,v=v} end
                table.sort(ranked,function(a,b) return a.v.drawcalls_max>b.v.drawcalls_max end)
                for k=1,math.min(6,#ranked) do
                    local r=ranked[k]
                    ctx.log(string.format('heavy scene %d %s drawcalls mean=%.1f max=%d canvas_switches=%d steady_mean=%.2fms p95=%.2fms',
                        k,r.name,r.v.drawcalls_mean,r.v.drawcalls_max,r.v.canvas_switches_max,r.v.steady.mean_ms,r.v.steady.p95_ms))
                end
                ctx.log(string.format('startup load_ms=%.1f first_home_ms=%.1f peak_texture=%.2fMiB peak_lua=%.0fKiB',
                    result.load_ms or 0,result.first_home_ms or 0,peak_texture/1048576,peak_lua))
                require('tests.lazy_assets').dressed(ctx.G)
                require('tests.textures').audit(ctx.log)
                ctx.log('perf budgets: every scene texture<=48MiB Lua<=24MiB RSS<=384MiB entry<='..limits.entry_ms..'ms; first home<='..limits.startup_ms..'ms')
                ctx.log('perf real scenes/update/draw/present/startup/64MiB cap=OK; timings=frames.csv')
                ctx.finish(0)
            end
        end
    end
end
return M

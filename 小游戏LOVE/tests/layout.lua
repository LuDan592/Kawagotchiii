-- 使用生产场景/素材/输入函数。静态边界状态 + 连续动画轨迹，逐 draw 检查。
local Geo=require('tests.layout.geometry')
local R=require('tests.layout.recorder')
local Text=require('tests.layout.text')
local M={}
function M.install(ctx)
    local load,update,draw=love.load,love.update,love.draw
    -- CHII_TEST=text：同一套真实场景，只判文字相关项（截断/出框/叠字/折行/缺字/混语言）并统计键覆盖。
    local text_only=os.getenv('CHII_TEST')=='text'
    local gallery=os.getenv('CHII_LAYOUT_GALLERY')=='1'
    local root=os.getenv('CHII_SHOTS') or love.filesystem.getSource()..'/../测试截图/'..(text_only and '三语文字/' or '布局检查/')..(os.getenv('CHII_LANG') or 'zh')
    assert(os.execute("mkdir -p '"..root:gsub("'","'\\''").."'")==0)
    os.remove(root..'/layout.json')
    ctx.output(root)
    local recorder=R.new()
    local cases,i,n,done,stream,result,seen,states
    love.load=function()
        load(); recorder:selftest(); recorder:install(); Text.install(recorder)
        -- 固定在当天中午：来访有时段（如海獭 8–18 点），否则晚上跑布局检查会因来客被日历清掉而失败。
        do local t=os.date('*t'); t.hour,t.min,t.sec=12,0,0; ctx.G.time_offset=os.time(t)-(ctx.G.test_now or os.time()) end
        cases=require('tests.layout.states').build(ctx)
        result={language=require('lang').current,cases={},violations={},frames=0,threshold=.15,
            suite=os.getenv('CHII_LAYOUT_SUITE') or 'full',
            source=love.filesystem.getSource(),timestamp=os.date('%Y-%m-%d %H:%M:%S'),
            filtered=os.getenv('CHII_LAYOUT_FILTER') or os.getenv('CHII_LAYOUT_STATIC') or false,
            alpha_threshold=.5,method='real draw order; alpha mask; transformed bounds; union occlusion; head safety region'}
        i,n,seen=1,0,{}
        stream=assert(io.open(root..'/frames.jsonl','w'))
    end
    love.update=function()
        if done then return end
        local c=cases[i]
        if n==0 then ctx.reset(c.char or 1); c.enter(ctx); states={} end
        n=n+1
        if c.before then c.before(ctx,n) end
        if c.live then update(1/60) end
        if c.after then c.after(ctx,n) end
    end
    love.draw=function()
        if done then return end
        local c=cases[i]
        local mode=os.getenv('CHII_LAYOUT_GALLERY')
        local gallery=mode=='1' or mode=='b1' and c.name:match('^b1_')
        recorder:begin(c,n)
        draw()
        local failures=recorder:check()
        for _,f in ipairs(recorder:relations(ctx.scene())) do failures[#failures+1]=f end
        if text_only then
            local kept={}; for _,f in ipairs(failures) do if Text.CODES[f.code] then kept[#kept+1]=f end end
            failures=kept
        end
        local scene=ctx.scene()
        local state={phase=scene.phase,round=scene.round,stage=scene.stage,result=type(scene.result)=='string' and scene.result or nil,
            kind=scene.kind,sub=scene.sub,menu=ctx.ui().menu}
        local state_key=(scene.phase or scene.kind or scene.sub or 'static')..(scene.round and (':round'..scene.round) or '')..(scene.stage and (':stage'..scene.stage) or '')
        if text_only and gallery and not states[state_key] and not (c.name:match('^activity_') or c.name:match('^duo_') or c.name:match('^contest_poses_') or c.name:match('^home_live_')) then ctx.shot(string.format('text_%04d_%s_%s',i,c.name,state_key:gsub('[^%w]','_'))) end
        if text_only and gallery and (os.getenv('CHII_LAYOUT_SHOT_FRAMES') or ''):find('%f[%d]'..n..'%f[%D]') then
            ctx.shot(string.format('text_%04d_%s_f%04d',i,c.name,n))
        end
        states[state_key]=true
        result.frames=result.frames+1
        stream:write(Geo.json({case=c.name,frame=n,state=state,objects=recorder:serialize(),violations=failures})..'\n')
        local unique={}
        for _,f in ipairs(failures) do
            local function stable(s) return (s or ''):gsub('%d+','#') end
            local key=table.concat({c.name,f.code,f.source or '',stable(f.object),stable(f.other)},'|')
            if not seen[key] then seen[key]=true; unique[#unique+1]=f end
        end
        if #unique>0 then
            local shot=string.format('%04d_%s_%04d',i,c.name,n)
            ctx.shot(shot)
            for _,f in ipairs(unique) do
                f.case,f.frame,f.screenshot=c.name,n,shot..'.png'
                result.violations[#result.violations+1]=f
            end
        end
        if n==1 and gallery and not text_only then ctx.shot('gallery_'..c.name) end
        -- 逐帧截图（终审人工看帧序列）：CHII_LAYOUT_EVERY=k 每 k 帧存一张
        local every=tonumber(os.getenv('CHII_LAYOUT_EVERY') or '')
        if every and n>1 and (n-1)%every==0 then ctx.shot(string.format('f_%s_%04d',c.name,n)) end
        if gallery then for _,at in ipairs(c.shots or {}) do
            if n==at then ctx.shot('step_'..c.name..'_'..n) end
        end end
        if n>=(c.frames or 1) or c.complete and c.complete(ctx,n) then
            if c.verify then c.verify(ctx,n) end
            if gallery and n>1 then ctx.shot('gallery_end_'..c.name) end
            local observed={}; for key in pairs(states) do observed[#observed+1]=key end; table.sort(observed)
            result.cases[#result.cases+1]={name=c.name,frames=n,states=observed}
            i,n=i+1,0
            if not cases[i] then
                done=true; stream:close()
                result.counts=recorder.counts
                if text_only then
                    result.text_coverage=Text.coverage(recorder)
                    for _,key in ipairs(result.filtered and {} or result.text_coverage.unseen) do   -- 筛选运行不判覆盖
                        result.violations[#result.violations+1]={code='text_unseen_key',object=key,case='coverage',frame=0,screenshot=''}
                    end
                    local listed={}
                    for _,f in ipairs(result.violations) do
                        local k=f.code..'|'..tostring(f.source)..'|'..tostring(f.object)
                        if not listed[k] and #listed<60 then listed[k]=true; listed[#listed+1]=k
                            ctx.log(string.format('  %s %s %s "%s" %s %s',f.code,f.case,tostring(f.source),tostring(f.object),tostring(f.detail or f.other or ''),f.screenshot or ''))
                        end
                    end
                end
                result.images={}; for path in pairs(recorder.seen_images) do result.images[#result.images+1]=path end
                table.sort(result.images)
                local f=assert(io.open(root..'/layout.json','w')); f:write(Geo.json(result)); f:close()
                local function quote(s) return "'"..s:gsub("'","'\\''").."'" end
                if not text_only then os.execute('python3 '..quote(love.filesystem.getSource()..'/tests/layout_report.py')..' '..quote(root:match('^(.*)/[^/]+/layout$') or root:match('^(.*)/[^/]+$') or root)) end
                ctx.log(string.format('%s '..(text_only and 'text' or 'layout')..' language=%s cases=%d frames=%d violations=%d',#result.violations==0 and 'PASS' or 'FAIL',
                    result.language,#result.cases,result.frames,#result.violations))
                ctx.finish(#result.violations==0 and 0 or 1)
            end
        end
    end
end
return M

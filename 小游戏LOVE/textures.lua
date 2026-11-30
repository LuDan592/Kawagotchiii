-- 轻量图片句柄只保存路径/逻辑尺寸；GPU Image 只归这里持有，可安全释放再加载。
-- 所有 PNG 绘制经 draw；Canvas/测试自建 Image 原样透传，不修改 love.graphics 全局 API。
local T = {limit=64*1024*1024, bytes=0, count=0, loads=0, evictions=0, peak=0, load_ms=0}
local Handle = {}; Handle.__index=Handle
local handles=setmetatable({}, {__mode='v'})
local resident,queue,queued={}, {}, {}
local tick,frame,epoch,changed,scene=0,0,0,0,nil
local hints={}
T.prefetch_budget_ms=math.max(0,tonumber(os.getenv("CHII_PREFETCH_MS")) or 2)
T.idle_frames=math.max(1,tonumber(os.getenv("CHII_TEXTURE_IDLE_FRAMES")) or 120)
local manifest={}
if love.filesystem.getInfo('asset_sizes.lua') then manifest=require('asset_sizes') end
local env=tonumber(os.getenv('CHII_TEXTURE_MB'))
if env and env>=2 then T.limit=math.floor(env*1024*1024) end
local function dimensions(path)
    T.header_reads=(T.header_reads or 0)+1
    -- 网页版（love.js 11.4）：File:open 打不开时直接抛错（11.5 是返回 false），且文件不存在也会抛
    -- 「Could not open file … Does not exist」，把整个游戏弄崩。可选图（读书合图等）缺了很正常，
    -- 所以先查文件在不在，再用 pcall 兜住 open/read，任何失败都当作「没有这张图」。
    if not love.filesystem.getInfo(path,'file') then return end
    local ok,h=pcall(function()
        local file=love.filesystem.newFile(path)
        if not file:open('r') then return end
        local data=file:read(24); file:close()
        return data
    end)
    if not ok then return end
    if not h or #h<24 or h:sub(1,8)~='\137PNG\r\n\26\n' or h:sub(13,16)~='IHDR' then return end
    local function u32(i) local a,b,c,d=h:byte(i,i+3); return ((a*256+b)*256+c)*256+d end
    local w,hgt=u32(17),u32(21)
    if w==0 or hgt==0 then return end
    return w,hgt
end
function T.image(path)
    -- 开发目录每次注册重新核对header，测试替换/删除文件后不能命中旧句柄。
    local size=manifest[path]
    local w,h
    if size and size[3] and size[4] then
        -- 正式包的尺寸索引随PNG一起生成，免去逐图打开/解压header；开发目录仍检查header。
        if not love.filesystem.getInfo(path,'file') then return end
        w,h=size[3],size[4]
    else w,h=dimensions(path) end
    if not w then return end
    local old=handles[path]
    if old and old.pw==w and old.ph==h then return old end
    local im=setmetatable({path=path,pw=w,ph=h,w=size and size[1] or w,h=size and size[2] or h},Handle)
    handles[path]=im; return im
end
-- 按键首次读取才创建句柄；缺图仍返回 nil，保持所有调用处的后备路径。
function T.lazy_images(paths)
    local missing={}
    return setmetatable({}, {__index=function(t,k)
        if missing[k] or not paths[k] then return nil end
        local path=paths[k]
        if type(path)=='function' then path=path() end
        local im=path and T.image(path)
        if im then rawset(t,k,im) else missing[k]=true end
        return im
    end})
end
-- clip 本身可遍历；只有读 frames/base 等内容时才扫描连续 PNG。
function T.lazy_value(loader)
    return setmetatable({}, {__index=function(t,k)
        local value=loader()
        for key,v in pairs(value) do rawset(t,key,v) end
        setmetatable(t,nil)
        return rawget(t,k)
    end})
end
function Handle:getWidth() return self.w end
function Handle:getHeight() return self.h end
function Handle:getDimensions() return self.w,self.h end
function Handle:setFilter(min,mag) self.min,self.mag=min,mag end
local function release(im)
    local e=resident[im]
    if not e then return end
    -- LÖVE 自动批处理可能仍引用刚画过的纹理；先提交再 release。
    love.graphics.flushBatch()
    e.image:release(); resident[im]=nil
    T.bytes,T.count=T.bytes-e.bytes,T.count-1; T.evictions=T.evictions+1
end
local function room(bytes)
    while T.bytes+bytes>T.limit do
        local oldest,used
        for im,e in pairs(resident) do if not used or e.used<used then oldest,used=im,e.used end end
        if not oldest then return false end
        release(oldest)
    end
    return true
end
function T.resolve(im)
    if getmetatable(im)~=Handle then return im end
    tick=tick+1
    local e=resident[im]
    if not e and not im.failed then
        local bytes=im.pw*im.ph*4
        if bytes>T.limit or not room(bytes) then return end
        local start=love.timer.getTime()
        local ok,image=pcall(love.graphics.newImage,im.path,{mipmaps=false})
        T.load_ms=T.load_ms+(love.timer.getTime()-start)*1000
        if not ok then im.failed=true; return end
        image:setFilter(im.min or 'linear',im.mag or 'linear')
        e={image=image,bytes=bytes}; resident[im]=e
        T.bytes,T.count,T.loads=T.bytes+bytes,T.count+1,T.loads+1
        T.peak=math.max(T.peak,T.bytes)
    end
    if e then e.used,e.frame,e.epoch=tick,frame,epoch; return e.image end
end
function T.draw(im,x,y,r,sx,sy,ox,oy,kx,ky)
    local image=T.resolve(im)
    if not image then return end
    if getmetatable(im)==Handle then
        -- 打包降采样保留逻辑坐标：脚底、头宽、固定 CHAR_SCALE 均不改变。
        local dx,dy=im.w/im.pw,im.h/im.ph
        love.graphics.draw(image,x,y,r or 0,(sx or 1)*dx,(sy or sx or 1)*dy,
            (ox or 0)/dx,(oy or 0)/dy,(kx or 0)*dy/dx,(ky or 0)*dx/dy)
        -- 节日配角饰品（npc_festival.lua）：紧跟在配角图后面画，跟着同一个变换和颜色
        if T.after then T.after(im,x,y,r,sx,sy,ox,oy) end
    else love.graphics.draw(image,x,y,r,sx,sy,ox,oy,kx,ky) end
end
function T.request(frames)
    for _,im in ipairs(frames) do
        if getmetatable(im)==Handle then
            local e=resident[im]
            if e then e.frame,e.epoch=frame,epoch
            elseif not im.failed then
                if not queued[im] then queue[#queue+1]=im end
                queued[im]=frame
            end
        end
    end
end
-- 菜单当前选中的下一场景；替换旧意向，不累积浏览过的所有目的地。
-- 预测加载不得驱逐当前画面，且最多占缓存的 1/4（上限 8 MiB）。
function T.hint(frames)
    hints=frames or {}
end
function T.begin_frame(token)
    frame=frame+1
    if token~=scene then
        scene,epoch,changed=token,epoch+1,frame
        queue,queued,hints={},{},{}
    end
end
function T.end_frame()
    for im,e in pairs(resident) do
        if (frame-changed>=2 and e.epoch~=epoch) or frame-e.frame>T.idle_frames then release(im) end
    end
    -- 当前动作优先；每帧最多两张，达到时间预算就停止。单张 PNG 解码不可中断。
    local start=love.timer.getTime()
    local loaded=0
    while #queue>0 and loaded<2 and (love.timer.getTime()-start)*1000<T.prefetch_budget_ms do
        local im=table.remove(queue,1)
        local requested=queued[im]; queued[im]=nil
        if requested and frame-requested<=2 and not resident[im] then T.resolve(im); loaded=loaded+1 end
    end
    local hint_bytes=0
    for _,im in ipairs(hints) do
        if getmetatable(im)==Handle then
            hint_bytes=hint_bytes+im.pw*im.ph*4
            if hint_bytes>math.min(T.limit/4,8*1024*1024) then break end
            local e=resident[im]
            if e then e.frame,e.epoch=frame,epoch
            elseif loaded<2 and T.bytes+im.pw*im.ph*4<=T.limit and (love.timer.getTime()-start)*1000<T.prefetch_budget_ms then
                T.resolve(im); loaded=loaded+1
            end
        end
    end
    T.prefetch_ms=(love.timer.getTime()-start)*1000
end
function T.clear()
    for im in pairs(resident) do release(im) end
    queue,queued,hints={},{},{}
end
function T.is_resident(im) return resident[im]~=nil end
function T.stats()
    local s=love.graphics.getStats()
    return {header_reads=T.header_reads or 0,resident=T.count,bytes=T.bytes,loads=T.loads,evictions=T.evictions,peak=T.peak,
        texture_bytes=s.texturememory,images=s.images,prefetch_ms=T.prefetch_ms or 0,lua_kib=collectgarbage('count'),load_ms=T.load_ms}
end
return T

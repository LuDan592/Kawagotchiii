local T=require('textures')
local M={}
function M.audit(log)
    T.clear()
    local limit=T.limit
    local root='texture_test_tmp'; love.filesystem.createDirectory(root)
    local data=love.image.newImageData(16,16)
    data:mapPixel(function() return 0.2,0.6,0.9,1 end)
    for _,name in ipairs({'a','b','c'}) do data:encode('png',root..'/'..name..'.png') end
    data:release()
    local a,b,c=T.image(root..'/a.png'),T.image(root..'/b.png'),T.image(root..'/c.png')
    assert(a:getWidth()==16 and a:getHeight()==16 and T.count==0,'Metadata never decodes/uploads')
    assert(not T.image(root..'/missing.png'))
    love.filesystem.write(root..'/bad.png','broken PNG'); assert(not T.image(root..'/bad.png'))
    T.limit=2048
    T.begin_frame('audit')
    local ai=T.resolve(a); T.resolve(b); assert(T.bytes==2048 and T.count==2)
    assert(T.resolve(a)==ai,'Deduplicate hits')
    T.resolve(c); assert(T.count==2 and T.bytes<=T.limit and T.resolve(a)==ai,'LRU preserves most recently used')
    local loads=T.loads; assert(T.resolve(b) and T.loads==loads+1,'Evicted handles reload safely')
    T.begin_frame('other'); T.resolve(a); T.end_frame()
    for _=1,2 do T.begin_frame('other'); T.resolve(a); T.end_frame() end
    assert(T.count==1,'Scene switch releases unused textures')
    for _=1,121 do T.begin_frame('other'); T.end_frame() end
    assert(T.count==0,'Inactive action released after 120 render frames')
    T.limit=512; assert(not T.resolve(a) and T.bytes==0,'Oversized texture cannot exceed cap')
    T.limit=limit
    -- 延迟元数据、缺图后备，以及首次访问只执行一次加载器。
    local lazy=T.lazy_images({a=root..'/a.png',missing=root..'/missing.png',bad=root..'/bad.png'})
    assert(rawget(lazy,'a')==nil and lazy.a==a and not lazy.missing and not lazy.bad)
    local calls=0
    local value=T.lazy_value(function() calls=calls+1; return {frames={a,b},base=2} end)
    assert(calls==0 and #value.frames==2 and value.base==2 and calls==1)
    T.clear(); T.begin_frame('prefetch')
    local budget=T.prefetch_budget_ms; T.prefetch_budget_ms=100
    T.request({a,b,c}); T.end_frame()
    assert(T.count==2,'At most two uploads per frame')
    T.begin_frame('cancelled'); T.end_frame()
    assert(not T.is_resident(c),'Previous scene queued uploads cancelled')
    T.clear(); T.begin_frame('hint'); T.limit=4096
    local wide_data=love.image.newImageData(32,24)
    wide_data:encode('png',root..'/wide.png'); wide_data:release()
    local wide=T.image(root..'/wide.png')
    T.resolve(wide); T.resolve(a) -- 当前场景恰好占满 4096 bytes
    T.hint({b}); T.end_frame() -- b 在预测额度内，但没有剩余空间；不得驱逐当前场景
    assert(T.is_resident(wide) and T.is_resident(a) and not T.is_resident(b),'Hint never evicts current scene')
    T.clear(); T.hint({a}); T.end_frame()
    assert(T.is_resident(a),'Next scene first texture loads before entering')
    T.hint({}); T.begin_frame('arrived'); local reuse=T.loads; T.resolve(a); T.end_frame()
    assert(T.loads==reuse,'Prefetched texture reused at entry')
    T.clear(); T.request({b}); T.prefetch_budget_ms=0
    for _=1,4 do T.begin_frame('arrived'); T.end_frame() end
    T.prefetch_budget_ms=100; T.end_frame()
    assert(not T.is_resident(b),'Unrequested old action does not preload later')
    T.prefetch_budget_ms=budget; T.limit=limit; T.clear()
    -- 模拟包内缩小到一半的像素：仍画在原来的32×32逻辑范围，锚点不能偏移。
    a.w,a.h=32,32
    local canvas=love.graphics.newCanvas(40,40)
    love.graphics.push('all'); love.graphics.setCanvas(canvas); love.graphics.clear(0,0,0,0)
    love.graphics.setColor(1,1,1); T.draw(a,20,36,0,1,1,16,32)
    love.graphics.pop()
    local pixels=canvas:newImageData()
    assert(select(4,pixels:getPixel(4,4))>.99 and select(4,pixels:getPixel(35,35))>.99,'Logical image bounds')
    assert(select(4,pixels:getPixel(3,4))==0 and select(4,pixels:getPixel(36,35))==0,'No scale/anchor drift')
    pixels:release();canvas:release();a.w,a.h=16,16
    -- A valid header with damaged pixel stream must fail gracefully at demand time.
    local png=love.filesystem.read(root..'/a.png'); love.filesystem.write(root..'/truncated.png',png:sub(1,24))
    local bad=T.image(root..'/truncated.png'); assert(bad and not T.resolve(bad))
    T.clear()
    for _,f in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root..'/'..f) end
    love.filesystem.remove(root)
    log('textures metadata-only/dedup/LRU/hard-cap/reload/scene-release/idle-release/logical-size-anchor/missing-corrupt/lazy/next-scene-prefetch/cancel/stale/budget=OK')
end
return M

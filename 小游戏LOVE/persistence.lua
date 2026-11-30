-- 先完整写临时档，再原子替换；上一份完整档独立保留，坏档不会覆盖备份。
local P = {}
local function finite(n) return type(n)=='number' and n==n and math.abs(n)<math.huge end
function P.valid(f)
    if type(f)~='table' then return false end
    if not finite(f.current) or f.current%1~=0 or f.current<1 or f.current>3 then return false end
    if type(f.pets)~='table' or #f.pets~=3 then return false end
    if f.pantry ~= nil and not require('pantry').valid(f.pantry) then return false end
    local function numbers(t)
        for _,v in pairs(t) do
            if type(v)=='number' and not finite(v) then return false end
            if type(v)=='table' and not numbers(v) then return false end
        end
        return true
    end
    if not numbers(f) then return false end
    for i,p in ipairs(f.pets) do
        if p.char~=i or type(p.sleeping)~='boolean' then return false end
        for _,key in ipairs({'buns_games','buns_wins','meals','weeds','visits','toubatsu','toubatsu_win',
            'weed_jobs','buns_starts','mini_grass','mini_lemon','mini_rou','mini_grill','outdoor'}) do
            local v=p.stats[key]
            if v~=nil and (not finite(v) or v<0 or v%1~=0 or v>1e12) then return false end
        end
        for _,k in ipairs({'hunger','happy','clean','energy'}) do
            if not finite(p[k]) or p[k]<0 or p[k]>100 then return false end
        end
        if not finite(p.last) or not finite(p.born) or type(p.owned)~='table' then return false end
        if not finite(p.coins) or p.coins<0 or p.coins%1~=0 or p.coins>1e12 then return false end   -- 每只自己的钱包
    end
    return true
end
function P.encode(v)
    if type(v)=='table' then
        local keys,out={}, {'{'}
        for k in pairs(v) do keys[#keys+1]=k end
        table.sort(keys,function(a,b) return tostring(a)<tostring(b) end)
        for _,k in ipairs(keys) do out[#out+1]='['..P.encode(k)..']='..P.encode(v[k])..',' end
        out[#out+1]='}'; return table.concat(out)
    elseif type(v)=='string' then return string.format('%q',v)
    else return tostring(v) end
end
function P.decode(data,now)
    if type(data)~='string' then return nil end
    local chunk=loadstring(data)
    if not chunk then return nil end
    setfenv(chunk,{})
    local ok,f=pcall(function()
        local raw=chunk()
        if type(raw)~='table' then return nil end
        if raw.pets then
            if type(raw.pets)~='table' then return nil end
            for i=1,3 do if type(raw.pets[i] or raw.pets[tostring(i)])~='table' then return nil end end
        elseif not raw.char or raw.last==nil then return nil end
        return require('family').migrate(raw,now)
    end)
    return ok and P.valid(f) and f or nil
end
-- 不存在的档直接当作没有：LÖVE 11.5 返回 nil，网页版 love.js 11.4 会抛错，两种都按「无档」处理。
local function raw(path)
    if not love.filesystem.getInfo(path,'file') then return nil end
    local ok,data=pcall(love.filesystem.read,path)
    return ok and data or nil
end
P.raw=raw
local function read(path,now) return P.decode(raw(path),now) end
local function root() return love.filesystem.getSaveDirectory()..'/' end
-- 掌机断电：rename 只保证目录项原子替换，数据可能还在页缓存里。Linux（muOS）上先 fsync 文件再改名，
-- 改名后 fsync 目录；其他平台或 FFI 不可用时静默跳过（PhysFS 关闭文件已写完整）。
local sync=function() end
do
    local ok,ffi=pcall(require,'ffi')
    if ok and love.system and love.system.getOS()=='Linux' then
        pcall(ffi.cdef,'int open(const char *path, int flags, ...); int fsync(int fd); int close(int fd);')
        sync=function(path)
            pcall(function()
                local fd=ffi.C.open(path,0) -- O_RDONLY；Linux 允许对只读描述符 fsync
                if fd>=0 then ffi.C.fsync(fd); ffi.C.close(fd) end
            end)
        end
    end
end
-- 网页版：存档目录在 Emscripten 虚拟文件系统（IndexedDB），没有 fsync；os.rename 不可用时
-- 退回「写目标 → 校验 → 删临时档」，页面再把整个目录同步进 IndexedDB（见 web/index.html）。
local function copy_replace(from,to)
    local data=assert(raw(from),'Missing temp save '..from)
    assert(love.filesystem.write(to,data))
    assert(raw(to)==data,'Save copy verification failed')
    love.filesystem.remove(from)
end
local function replace(from,to)
    sync(root()..from)
    local ok,renamed=pcall(os.rename,root()..from,root()..to)
    if not (ok and renamed) then
        assert(love.system and love.system.getOS()=='Web','Save rename failed')
        return copy_replace(from,to)
    end
    sync(root())
end
-- 主档 → 已校验但未来得及改名的新临时档 → 上一份备份。临时档只在写入并校验通过后才会改名，
-- 留下来且能完整解析，说明断电发生在改名前，它比主档更新；主档坏了时优先用它。
function P.load(now)
    return read('save.lua',now) or read('save.lua.tmp',now) or read('save.lua.bak',now)
end
function P.save(f,now)
    assert(P.valid(f),'Invalid family state; previous save preserved')
    local data='return '..P.encode(f)..'\n'
    assert(love.filesystem.write('save.lua.tmp',data))
    assert(read('save.lua.tmp',now),'Save verification failed')
    local old=raw('save.lua')
    if P.decode(old,now) then
        assert(love.filesystem.write('save.lua.bak.tmp',old))
        replace('save.lua.bak.tmp','save.lua.bak')
    end
    replace('save.lua.tmp','save.lua')
    return true
end
function P.clear_test()
    for _,file in ipairs({'save.lua','save.lua.bak','save.lua.tmp','save.lua.bak.tmp'}) do love.filesystem.remove(file) end
end
return P

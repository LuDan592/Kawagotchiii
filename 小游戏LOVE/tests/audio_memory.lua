-- 由 audio_memory.py 在不加载图片的临时 LÖVE 进程内运行。
local Bgm, ffi = require("bgm"), require("ffi")
ffi.cdef("int getpid(void);")
if ffi.os=="OSX" then
    -- macOS SDK mach/task_info.h，TASK_VM_INFO rev1 前缀；包含压缩页的 footprint 更适合比较。
    ffi.cdef([[
        extern unsigned int mach_task_self_;
        int task_info(unsigned int task, int flavor, void *info, unsigned int *count);
        typedef struct {
            uint64_t virtual_size; int32_t region_count, page_size;
            uint64_t resident_size, resident_size_peak, device, device_peak;
            uint64_t internal, internal_peak, external, external_peak, reusable, reusable_peak;
            uint64_t purgeable_pmap, purgeable_resident, purgeable_virtual;
            uint64_t compressed, compressed_peak, compressed_lifetime, phys_footprint;
        } AudioTaskVMInfo;
    ]])
end
local phase, age, report = 1, 0, {}
local function sample(name, expected)
    collectgarbage("collect")
    local count=#Bgm.inspect().sources
    assert(count==expected,name.." source count")
    local pipe=assert(io.popen("ps -o rss= -p "..tonumber(ffi.C.getpid())))
    local rss=assert(tonumber(pipe:read("*a"))); pipe:close()
    local footprint=""
    if ffi.os=="OSX" then
        local info=ffi.new("AudioTaskVMInfo[1]")
        local words=ffi.new("unsigned int[1]",ffi.sizeof(info)/4)
        assert(ffi.C.task_info(ffi.C.mach_task_self_,22,info,words)==0)
        footprint=string.format(" footprint_kib=%.1f",tonumber(info[0].phys_footprint)/1024)
    end
    report[#report+1]=string.format("%s rss_kib=%d lua_kib=%.1f streams=%d%s",name,rss,collectgarbage("count"),count,footprint)
end
local function next_phase() phase,age=phase+1,0 end
function love.load()
    Bgm.load()
    Bgm.set_volume("bgm",0) -- 静音仍实际解码、排队并播放，避免额外试听干扰。
end
function love.update(dt)
    age=age+dt
    Bgm.update(dt)
    if phase==1 and age>=5 then -- 等框架启动时的临时驻留页回落，避免把启动回收误算成音乐成本。
        sample("baseline",0); Bgm.set_scene("home"); next_phase()
    elseif phase==2 and age>=0.75 then
        sample("steady",1); Bgm.set_scene("contest"); next_phase()
    elseif phase==3 and age>=0.20 then
        sample("crossfade",2); next_phase()
    elseif phase==4 and age>=0.65 then
        for i=1,120 do
            Bgm.set_scene(i%2==0 and "home" or "contest"); Bgm.update(0.01)
            assert(#Bgm.inspect().sources<=2)
        end
        next_phase()
    elseif phase==5 and age>=0.75 then
        sample("after_120_switches",1); Bgm.stop(); next_phase()
    elseif phase==6 and age>=0.50 then
        sample("released",0)
        assert(love.audio.getActiveSourceCount()==0)
        local file=assert(io.open(assert(os.getenv("CHII_AUDIO_REPORT")),"w"))
        file:write(table.concat(report,"\n").."\nPASS isolated audio memory\n"); file:close()
        love.event.quit(0)
    end
end
function love.quit() Bgm.stop() end
function love.errorhandler(err)
    io.stderr:write(debug.traceback(tostring(err),2).."\n")
    return function() return 1 end
end

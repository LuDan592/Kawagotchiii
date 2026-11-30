-- 测试专用：RSS 包含原生分配/解码/音频/字体；与 Lua 堆、纹理统计分列，不能相加。
-- macOS ABI 核对自 SDK mach/task_info.h (MACH_TASK_BASIC_INFO=20)；Linux 读 /proc/self/status。
local M={}
local ok,ffi=pcall(require,'ffi')
if ok and ffi.os=='OSX' then
    ffi.cdef[[
        extern unsigned int mach_task_self_;
        int task_info(unsigned int task, int flavor, int *info, unsigned int *count);
        typedef struct { uint64_t virtual_size, resident_size, resident_size_max;
            int user_sec,user_usec,system_sec,system_usec,policy,suspend_count; } chii_task_basic_info;
    ]]
    local info=ffi.new('chii_task_basic_info[1]')
    local count=ffi.new('unsigned int[1]')
    function M.bytes()
        count[0]=ffi.sizeof(info)/4
        if ffi.C.task_info(ffi.C.mach_task_self_,20,ffi.cast('int *',info),count)==0 then
            return tonumber(info[0].resident_size)
        end
        return nil
    end
elseif ok and ffi.os=='Linux' then
    function M.bytes()
        local f=io.open('/proc/self/status','r'); if not f then return nil end
        local s=f:read('*a'); f:close()
        return (tonumber(s:match('VmRSS:%s+(%d+)')) or 0)*1024
    end
else function M.bytes() return nil end end
return M

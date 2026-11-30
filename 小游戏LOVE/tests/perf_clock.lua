-- 可选像素专项：音频仍真实加载/播放，仅 busy 的判断按固定模拟时间走。
-- 否则 zip 解压/机器负载会改变“音轨是否结束”，再改变助攻/漫游随机序列。
local M={}
function M.install()
    local Voice=require('voice')
    local play,stop=Voice.play,Voice.stop
    local clock,ends=0,{}
    Voice.busy=function(char)
        if char then return (ends[char] or 0)>clock end
        for _,t in pairs(ends) do if t>clock then return true end end
        return false
    end
    Voice.stop=function(char)
        if char then ends[char]=nil else ends={} end
        return stop(char)
    end
    Voice.play=function(char,key,interrupt)
        local ok,duration,file=play(char,key,interrupt)
        if ok then ends[char]=clock+(duration or 0) end
        return ok,duration,file
    end
    return function(dt) clock=clock+dt end
end
return M

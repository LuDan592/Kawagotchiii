-- perf 在首帧前运行，普通功能测试会主动遍历全部素材，不能用于测启动惰性。
local M={}
function M.startup(G)
    assert(rawget(require('interact').images,'cheese_1')==nil,'Unused home interaction art must be lazy at startup')
    assert(rawget(require('cooking').art,'i_egg')==nil,'Cooking header must be lazy at startup')
    assert(rawget(require('cast').images,'goblin')==nil,'Unused cast header must be lazy at startup')
    assert(rawget(G.contest,'chars')==nil,'Contest frames must be lazy at startup')
    local deferred=0
    for _,c in ipairs(G.chars) do
        for _,sets in pairs(c.outfit_sets) do
            for _,clip in pairs(sets) do if rawget(clip,'frames')==nil then deferred=deferred+1 end end
        end
    end
    assert(deferred>=100,'Unworn outfit clips must not scan/decode all frames on boot')
    return deferred
end
function M.dressed(G)
    local T,Anim=require('textures'),require('anim')
    local requested,request={},T.request
    T.request=function(frames) for _,im in ipairs(frames) do requested[im]=true end end
    local ok,err=pcall(function()
        for _,c in ipairs(G.chars) do
            local outfit
            for im,sets in pairs(c.outfit_sets) do if sets.walk then outfit=im; break end end
            assert(outfit)
            local player=Anim.new(c); player:play('walk')
            player:draw(-1000,-1000,.5,1,outfit)
            for _,f in ipairs(c.anim.walk.frames) do assert(not requested[f],'Hidden undressed frames must not prefetch') end
            for _,f in ipairs(c.outfit_sets[outfit].walk.frames) do assert(requested[f],'Visible outfit frames prefetch') end
            local saved=c.outfit_sets[outfit].walk
            c.outfit_sets[outfit].walk={frames={}}
            assert(player:meal_frames(outfit)==nil,'Empty deferred outfit sequence falls back instead of modulo zero')
            c.outfit_sets[outfit].walk=saved
        end
    end)
    T.request=request
    assert(ok,err)
end
return M

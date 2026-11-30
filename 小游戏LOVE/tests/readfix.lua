-- fix-readcrash 回归：三个家 × 「来访与读书」菜单每个选项（见来访朋友／读检定教材／翻料理书／资格与学习见闻册）
-- 都能进、能按 B 退回，不崩溃（语言由 CHII_LANG 决定，run.py 三语各跑一遍）。走真实主循环：按键 → update → draw。
local C=require('tests.daily_common')
local V=require('visits')
local M={prepare=C.prepare}
local HOMES={'chiikawa','hachiware','usagi'}
local OPTIONS={'visitor','exam','cook','study'}
-- 模拟 love.js 11.4：File:open 对不存在的文件直接抛错（11.5 返回 false）。读书合图
-- assets/life/read_trio_*.png 本来就没有，textures.lua 必须自己先查再兜住，不能让游戏崩。
local function emulate_lovejs_open()
    local fs=love.filesystem
    if fs.__lovejs_open then return end
    fs.__lovejs_open=true
    local real=fs.newFile
    fs.newFile=function(path,...)
        local file=real(path,...)
        return setmetatable({},{__index=function(_,k)
            local v=file[k]
            if k~='open' then return function(_,...) return v(file,...) end end
            return function(_,mode)
                if not fs.getInfo(path,'file') then error('Could not open file '..path..'. Does not exist.',2) end
                return v(file,mode)
            end
        end})
    end
end
function M.new(ctx)
    emulate_lovejs_open()
    local G,f=ctx.G,ctx.family
    for _,p in ipairs(f.pets) do p.coins=50 end
    local s=V.calendar(f,ctx.now())
    s.books.exam=true; s.books.cook=true     -- 两本书都买了（作者 的存档就是这样）
    local steps={}
    for _,home in ipairs(HOMES) do
        for opt,name in ipairs(OPTIONS) do
            local tag=home..'_'..name
            steps[#steps+1]={act=function()
                G.home_force=home; ctx.pick(1); ctx.home()
                assert(G.house.id==home,'home '..home)
                for _,p in ipairs(f.pets) do p.sleeping=false end
                ctx.press('b')
            end,verify=function() assert(ctx.scene().id=='life','life menu opens in '..tag) end}
            steps[#steps+1]={act=function()
                local sc=ctx.scene(); sc.sel=opt; ctx.press('a')
            end,shot='rf_'..tag,verify=function()
                local id=ctx.scene().id
                if name=='exam' or name=='cook' then assert(id=='life' and ctx.scene().child and ctx.scene().child.id=='reading','reading opens in '..tag) end
                if name=='study' then assert(ctx.scene().child and ctx.scene().child.id=='study','study opens in '..tag) end
            end}
            steps[#steps+1]={act=function() ctx.press('b') end,verify=function()
                local sc=ctx.scene()
                -- 来访可能是一个新场景（Visits）：再按 B 回到菜单/家，最终都不能留在子画面
                assert(sc.id~='reading','left reading in '..tag)
            end}
            steps[#steps+1]={act=function() ctx.press('b') end}
            steps[#steps+1]={act=function() ctx.press('b') end}
        end
    end
    return C.sequence(ctx,steps)
end
return M

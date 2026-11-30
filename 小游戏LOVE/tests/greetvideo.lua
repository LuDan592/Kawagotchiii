-- 飞鼠「打招呼」录像：逐帧存图（每 4 个 60Hz 逻辑帧一张＝15fps），之后用 ffmpeg 合成 mp4。
-- 片段 1：来访 → 打招呼 → 台词 → 光标上下 → 回复 1；片段 2–4：偶遇（有开心动画）→ 回复 1/2/3。
-- 用法：python3 tests/run.py --isolated --shots <目录> --languages zh --modes greetvideo
local V,E,Family=require('visits'),require('encounters'),require('family')
local M={prepare=function(path) os.execute("mkdir -p '"..path.."'") end}
local function time(day,hour) return os.time({year=2026,month=10,day=day,hour=hour or 12,min=0,sec=0}) end
function M.new(ctx)
    local G,f=ctx.G,ctx.family
    for _,p in ipairs(f.pets) do p.sleeping=false; p.happy=40 end
    local ev,at={},0
    local function add(dt,fn) at=at+dt; ev[#ev+1]={at,fn} end
    local function press(dt,k) add(dt,function() ctx.press(k) end) end
    local set=os.getenv('CHII_GREET_SET') or 'momonga'
    local function encounter(id,place,reply)
        add(1,function()
            for _,p in ipairs(f.pets) do p.sleeping=false end
            ctx.set_scene(E.new({G=G,family=f,pet=f.pets[1],now=ctx.now},id,place,nil,function() end))
        end)
        press(60,'a'); add(50,function() end)
        if reply==1 then press(25,'down'); press(25,'up') end
        for _=2,reply do press(25,'down') end
        press(40,'a'); add(130,function() end)
    end
    if set=='momonga' then
        -- 片段 1：来访 → 打招呼 → 台词 → 光标上下 → 回复 1
        add(1,function()
            local s=V.calendar(f,time(21)); s.pending.momonga={day=s.day,area='home'}
            ctx.home(); ctx.visit('momonga')
        end)
        press(60,'a'); press(70,'down'); press(30,'down'); press(30,'up'); press(40,'a'); add(150,function() end)
        for reply=1,3 do encounter('momonga','meadow',reply) end
    else   -- 其它朋友：乐啦（告示板）回复 1、栗子馒头（休息处）回复 2
        encounter('rakko','work',1); encounter('kurimanju','rest',2)
    end
    local total=at+20
    local n=0
    local s={}
    function s:before()
        n=n+1
        for _,e in ipairs(ev) do if e[1]==n then e[2]() end end
        if n>=total then ctx.finish(0) end
    end
    function s:after_draw() if n%4==0 then ctx.shot(string.format('vid_%05d',n/4)) end end
    return s
end
return M

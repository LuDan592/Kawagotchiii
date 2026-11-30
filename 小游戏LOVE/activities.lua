-- 日常活动目录。性格依据：资料/官方设定调研.md、资料/角色与玩法/角色设定.md。
-- 这是游戏化日常演出，不把组合动作宣称为某一话的逐帧复刻。
-- duration 是循环秒数范围；start/finish 是起落秒数；8 帧建议 1–2 起、3–6 循环、7–8 收。
local A = { solo={}, duo={} }
local function solo(char, id, weight, duration, motion, active, voices)
    local d={id=id,weight=weight,duration=duration,motion=motion,active=active,
        start=0.28,finish=0.32,fps=8,voices=voices or {}}
    A.solo[char]=A.solo[char] or {}; table.insert(A.solo[char],d)
    return d
end
-- 2026-11-09（作者：台词太少、一直重复）：key 可写成列表，播放时按 Lang.voice_cue 洗牌袋轮流抽，
-- 同一角色不连续两次同一句；乌萨奇跑/喊两声共用一张表，两声不会是同一句。
-- 2026-11-09 合并后 playbot：乌萨奇在家出声不够（去掉发呆/吃东西里不对语境的「フン」后）。按她爱喊的性格，
-- 只在本来就喊的动作里补：跑着喊第三声（跑够 3 秒才有）、转完「フゥー！」、开心蹦落地再喊一声；安静动作不塞。
local USAGI_RUN={"yaha","ura","yahho","guhu","wii"}
local USAGI_SHOUT={"yaha","ura","ora"}
-- voices 的 key 直接对应 assets/voice/manifest.lua（台词原句写在那里）。2026-10-24：小八原用 happy
-- 随机抽到「よかった！討伐成功！」「作るね！」，弹吉他/伸懒腰时说讨伐成功属错配，改成意思合适的单句。
solo(1,"sit_daze",5,{4,8},"sit",false,{{at=0,key={"hun","un"}}})
solo(1,"study",4,{5,9},"book",false,{{at=0,key={"un","hun","nn"}}})
solo(1,"shiver",0,{1.2,2},"shiver",false,{{at=0,key={"wa","e"}}}).trigger="noise"
-- life2（2026-10-26 B）：吉伊「哭哭」（官方招牌，原作第 56/181/185 话）借发抖那套含泪的真帧，慢一点、只是抽泣，不是被吓；
-- 乌萨奇「ハァ!!」突然大喊（第 84/234 话）：缺专用图时待机图 + 轻跳（只位移）+ 原声「ヤハ」，图到位自动换。
local cry=solo(1,"cry",2,{3,5},"cry",false,{{at=0.2,key="wa"}}); cry.alias="shiver"; cry.fps=6
solo(1,"happy_hop",3,{1.8,3.2},"hop",true,{{at=0,key={"un","hun"}},{at=1.2,key="wa"}})
-- 2026-11-07：小八补「开心跳」（不穿衣服原版 8 帧，参数照吉伊 happy_hop）
solo(2,"happy_hop",3,{1.8,3.2},"hop",true,{{at=0,key="ne"},{at=1.2,key="koreii"}})
solo(2,"guitar",5,{4,7},"guitar",false,{{at=0,key="ne"},{at=2.2,key="koreii"}})
solo(2,"camera",4,{3,5},"camera",false,{{at=0,key={"neenee","ne"}},{at=1.4,key={"koredesho","koreii"},noise=140}})
solo(2,"stretch",3,{2,3.5},"stretch",true,{{at=0,key="ne"},{at=0.9,key="ganbaru",noise=160}})
-- 2026-10-25 E10：穿节日/服装时只允许坐、跳、跑等动作（A.allowed），小八能做的只剩发呆，而发呆原来没有声音，
-- 万圣节等节日期间（全员换装）在家几乎听不到小八。发呆时自言自语一句「あのね」。
-- 「なんだろう？これ」来源 2024-08（小八变声争议期）已停用，拍照开头也改「あのね」→「これでしょ！」。
solo(2,"daze",1,{4,7},"sit",false,{{at=0.8,key={"onaji","iroiro"}}})
-- 2026-11-07：乌萨奇补「坐着发呆」「开心跳」（原版 8 帧，参数照吉伊 sit_daze / happy_hop；坐着时轻轻「フン」一声，保证累了也有声）
solo(3,"sit_daze",5,{4,8},"sit",false,{})
solo(3,"happy_hop",3,{1.8,3.2},"hop",true,{{at=0,key={"yaha","yahho","fuu"}},{at=1.4,key={"yaha","fuu"}}})
solo(3,"run_shout",6,{3,5},"run",true,{{at=0,key=USAGI_RUN},{at=1.5,key=USAGI_RUN},{at=3.0,key=USAGI_RUN}})
solo(3,"shout",3,{1.6,2.6},"shout",true,{{at=0.35,key=USAGI_SHOUT,noise=240},{at=1.5,key=USAGI_SHOUT}})
solo(3,"spin",4,{2,4},"spin",true,{{at=0,key={"yaha","fuu"}},{at=1.6,key={"fuu","yaha"}}})
solo(3,"proud",3,{2,4},"proud",false,{{at=0,key="yaha"}})
solo(3,"big_eat",4,{3,5},"eat",false,{{at=1.7,key="yaha"}})
-- 2026-10-26 作者 定：乌萨奇的「疲倦发呆」（折耳）整套撤下；累了她就少做活泼的，剩下的安静活动是「得意叉腰」。
local function duo(id,members,motions,active,voices,compose)
    A.duo[#A.duo+1]={id=id,members=members,motions=motions,active=active,weight=1,
        duration={4,6},start=0.35,finish=0.4,fps=8,voices=voices,compose=compose}
end
-- members 的顺序 = compose 的顺序。2026-10-25 起双人活动不再用「两只画在一张图里」的合图
-- （GPT 合图里两只都比单人图高 10–60%、身体变圆，作者：「突然变得圆起来了，不像」），
-- 改成每只各播自己已验收的单人动作（同一套图、同一比例），并排站开，再加共用道具。
-- clip = 该角色的动作名（act_* / eat / idle）；缺真图时退回 idle + 原 motions 的轻微位移。
-- stills = 该角色没有逐帧吃东西图时，用根目录 eat1/eat2 单张（乌萨奇：手里是白包子，和吉伊、盘子里的一样；
--   不用 act_big_eat——那套是深色点心、嘴边有碎屑，看着像脏点，2026-10-25 协调者）。
-- lean = 待机图朝搭档微倾（只转角度不变形）；hop = 待机图原地小跳高度（只上下位移）。
-- prop = 两人之间/手上的共用道具：plate 点心盘、sparkle 击掌闪光、camera 相机+闪光；gap = 两张画布之间留的空（图内像素，默认 6）。
-- camera=true 标出拿相机的一方：有 act_camera 真图（v7，2026-10-25）时相机和闪光都在图里，程序只让被拍的一方在闪光帧亮一下；缺图/穿衣退回 idle + 程序画的侧面小相机。
duo("read_together",{1,2},{"book","book"},false,{{at=0,char=2,key="oboerarenai"},{at=1.4,char=1,key={"un","hun"}}},
    {{clip="act_study"},{clip="idle",lean=true}})
duo("guitar_clap",{2,1},{"guitar","clap"},false,{{at=0,char=2,key="koreii"},{at=1.5,char=1,key={"un","hun"}}},
    {{clip="act_guitar"},{clip="act_happy_hop"}})
duo("share_snack",{3,1},{"share","eat"},false,{{at=0,char=3,key={"yaha","yahho"}},{at=1.5,char=1,key={"un","hun"}}},
    {{clip="eat",stills=true},{clip="eat"},prop="plate",gap=52})
-- 击掌（2026-10-25 终审 A：以前两只都停在待机第 1 帧只上下跳）：小八播伸懒腰真图（两手举过头），
-- 乌萨奇播待机循环（按双人时钟走帧，不再停在第 1 帧），两只同步小跳，最高点在两人举起的手之间闪光。
duo("highfive",{2,3},{"highfive","highfive"},true,{{at=0,char=2,key="koreii"},{at=1,char=3,key={"yaha","yahho"}}},
    {{clip="act_stretch",hop=12},{clip="idle",hop=12},prop="sparkle",gap=24})
duo("photo_together",{2,1},{"camera","pose"},false,{{at=0,char=2,key={"ne","koreii"}},{at=1.4,char=1,key={"un","wa"}}},
    {{clip="act_camera",camera=true},{clip="act_happy_hop"},prop="camera",gap=16})
function A.find(char,id)
    for _,d in ipairs(A.solo[char]) do if d.id==id then return d end end
end
function A.poor(p) return p.hunger<25 or p.energy<25 or p.clean<25 end
-- 服装只有垂手立绘：仅允许无需持物或手部配合也自然的动作。
-- 白名单使以后新增持物动作也不会自动进入服装池。
local dressed_motions={sit=true,shiver=true,hop=true,run=true,spin=true,proud=true,cry=true,shout=true}
-- 服装 5 套标准动作（资料/服装动作规范.md，2026-10-26 作者「不要漏了动作」）：活动 motion → 服装动作
A.DRESSED_CLIP={ walk="walk", run="run", eat="hold", share="hop",
    sit="sit", book="sit", guitar="sit", camera="sit", shiver="sit",
    hop="hop", cry="sit", shout="hop", highfive="hop", clap="hop", stretch="hop", proud="hop", pose="hop", spin="hop" }
-- dressed：nil/false＝没穿衣；true＝穿着、这件衣服没有动作套（只剩立绘，按白名单）；
-- 表＝这件衣服已有的动作套 {walk=true,sit=true,...}：活动每个 motion 对应的动作都在才允许。
function A.allowed(d,dressed)
    if not dressed then return true end
    if type(dressed)=="table" then
        for _,motion in ipairs(d.motions or {d.motion}) do
            local clip=A.DRESSED_CLIP[motion]
            if not (clip and dressed[clip]) and not dressed_motions[motion] then return false end
        end
        return true
    end
    if d.motions then
        for _,motion in ipairs(d.motions) do if not dressed_motions[motion] then return false end end
        return true
    end
    return dressed_motions[d.motion]==true
end
function A.weight(d,p,last,dressed)
    if not A.allowed(d,dressed) then return 0 end
    local w=d.weight
    if A.poor(p) then
        if d.active then w=w*0.08
        elseif d.motion=="sit" then w=w*9
        else w=w*0.6 end
    end
    if d.id==last then w=w*0.22 end
    return w
end
function A.choose(char,p,rng,last,dressed)
    local total=0
    for _,d in ipairs(A.solo[char]) do total=total+A.weight(d,p,last,dressed) end
    local roll=rng()*total
    for _,d in ipairs(A.solo[char]) do
        roll=roll-A.weight(d,p,last,dressed)
        if roll<0 then return d end
    end
    for _,d in ipairs(A.solo[char]) do if A.allowed(d,dressed) then return d end end
end
return A

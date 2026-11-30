-- §3 的时段、活跃日、随机与奖励是游戏规则；日常池不包含剧透角色。
local L, UI, Voice, Cast, Study = require('lang'), require('ui'), require('voice'), require('cast'), require('study')
local Backdrop = require("backdrop")
local Anim = require('anim')
local Sfx=require("sfx")
local Textures=require("textures")
local V = {}
-- 来访道具真图（R2-06）：缺图时才退回简图
local prop_cache={}
local function prop(path)
    if prop_cache[path]==nil then
        local ok,img=pcall(Textures.image,path)
        prop_cache[path]=ok and img or false
    end
    local img=prop_cache[path]
    if img and Textures.resolve(img) then return img end
end
local function draw_prop(path,x,by,h)
    local img=prop(path)
    if not img then return false end
    UI.char(img,x,by,h/img:getHeight()); return true
end
V.prop=prop
V.events={
    {id='pochette',cast='pochette',area='home',first=9,last=18,gap=3},
    {id='gift',cast='pochette',area='home',first=9,last=18,gap=1},
    {id='momonga',cast='momonga',area='home',first=0,last=24,gap=3},
    {id='kurimanju',cast='kurimanju',area='rest',first=17,last=21,gap=1},
    {id='rakko',cast='rakko',area='work',first=8,last=18,gap=3},
    {id='shisa',cast='shisa',area='map',first=10,last=18,gap=1},
    {id='furuhonya',cast='furuhonya',area='home',first=10,last=18,gap=5},
}
function V.state(f)
    if type(f.life)~='table' then f.life={} end
    local s=f.life
    for _,k in ipairs({'days','last','pending','seen','books','items','rewards','cards'}) do
        if type(s[k])~='table' then s[k]={} end
    end
    s.active=math.max(0,tonumber(s.active) or 0)
    return s
end
function V.calendar(f,t)
    local s=V.state(f); local d=os.date('%Y-%m-%d',t)
    if s.day~=d then
        s.day=d; s.pending={}
        if not s.days[d] then s.days[d]=true; s.active=s.active+1 end
    end
    local date=os.date('*t',t)
    for _,e in ipairs(V.events) do
        if s.pending[e.id] and (date.hour<e.first or date.hour>=e.last) then s.pending[e.id]=nil end
    end
    -- 大家睡着了：等着的朋友回去了（来访作废）。以前飞鼠（0–24 点）22 点后整晚站在屋里，
    -- 提示「B 见面」，按 B 只说在睡觉；醒来后也不再冒出睡前的来客。
    if not V.awake(f) then s.pending={} end
    return s,date
end
local function total(f,key)
    local n=0; for _,p in ipairs(f.pets) do n=n+(p.stats[key] or 0) end; return n
end
-- 作者 11-07：朋友要到亲密度一定档位才会来家里；没到的只能在外面偶遇、在店里见。外出地点的来访（乐啦 work、栗子馒头 rest、狮萨 map）不受限
V.HOME_MIN_TIER=2
function V.eligible(f,e,area,hour)
    local s=V.state(f)
    if area~=e.area or hour<e.first or hour>=e.last then return false end
    if e.area=='home' and require('affinity').tier(f,e.cast)<V.HOME_MIN_TIER then return false end
    if s.last[e.id] and s.active-s.last[e.id]<e.gap then return false end
    -- 今天外出已经偶遇过这位朋友（encounters.lua），同一天不再来访
    local enc=s.enc
    if type(enc)=='table' and enc.day==s.day and type(enc.today)=='table' and enc.today[e.cast] then return false end
    if e.id=='pochette' then
        if s.seen.pochette then return false end
        for _,p in ipairs(f.pets) do if p.owned.pajama then return true end end
        return false
    elseif e.id=='gift' then return s.seen.pochette and not s.seen.gift and s.active>(s.last.pochette or s.active)
    elseif e.id=='momonga' then return s.seen.momonga_outside==true
    elseif e.id=='kurimanju' then return (tonumber(s.items.mushroom) or 0)>0
    elseif e.id=='rakko' then return total(f,'toubatsu')>=3
    elseif e.id=='shisa' then return s.seen.rou==true and not s.seen.shisa
    elseif e.id=='furuhonya' then return s.books.exam==true or s.books.cook==true end
    return false
end
-- 调用者只在清醒、无菜单、无进食的家庭／外出闲置状态调用。每45秒抽一次。
function V.poll(f,area,t,rng)
    local s,date=V.calendar(f,t); rng=rng or love.math.random
    if not V.awake(f) then return nil,false end
    -- 2026-11-07：不再在外面用「来访」框触发飞鼠第一次见面（它会抢走其它朋友的偶遇）；
    -- 第一次见面由外出偶遇负责（encounters.lua 的 E.finish/E.dismiss 记 seen.momonga_outside）。
    V.sync(f,area)
    local eligible={}
    for _,e in ipairs(V.events) do
        if not s.pending[e.id] and V.eligible(f,e,area,date.hour) then eligible[#eligible+1]=e end
    end
    if #eligible>0 and rng()<0.65 then
        local e=eligible[rng(#eligible)]
        s.pending[e.id]={area=e.area,day=s.day}
    end
    local id=V.available(f,area)
    if id and s.auto_day~=s.day then s.auto_day=s.day; return id,true end
    return id,false
end
-- 来访只在对应地点有效：人不在那个地点时，挂着的来访作废（当天不再补）
function V.clear_area(f,area)
    local s=V.state(f)
    for id,p in pairs(s.pending) do if type(p)~='table' or p.area==area then s.pending[id]=nil end end
end
function V.sync(f,area)
    local s=V.state(f)
    for id,p in pairs(s.pending) do if type(p)~='table' or p.area~=area then s.pending[id]=nil end end
end
function V.cast(id)
    for _,e in ipairs(V.events) do if e.id==id then return e.cast end end
end
function V.available(f,area)
    local s=V.state(f)
    if not V.awake(f) then return nil end   -- 睡着时不显示来客（日历下次刷新时作废，见 V.calendar）
    for _,e in ipairs(V.events) do
        local pending=s.pending[e.id]
        if pending and pending.day==s.day and pending.area==area then return e.id end
    end
end
function V.awake(f)
    for _,p in ipairs(f.pets) do if p.sleeping then return false end end
    return true
end
-- 飞鼠「打招呼」的三个回复（1 夸可爱 2 约点心 3 聊天气）：开心额外加成、亲密度；encounters.lua 共用同一套数字
V.HI_HAPPY={3,1,0}
V.HI_AFF={4,3,2}
-- 走「打招呼 → 3 个回复」流程的来访：飞鼠（选第 1 项时）、乐啦、栗子馒头；其它来访不变
function V.greets(id,sel) return id=='rakko' or id=='kurimanju' or (id=='momonga' and sel==1) end
V.MUSHROOM_REWARD = {happy=7,hunger=8}
function V.share_mushroom(f)
    local s, eaters = V.state(f), {}
    for _, p in ipairs(f.pets) do
        if not p.sleeping then
            eaters[p.char]=true
            p.hunger=math.min(100,p.hunger+V.MUSHROOM_REWARD.hunger)
            p.happy=math.min(100,p.happy+V.MUSHROOM_REWARD.happy)
            Study.record(p,'rest')
        end
    end
    if next(eaters) then s.items.mushroom=math.max(0,(tonumber(s.items.mushroom) or 0)-1) end
    return eaters
end

function V.finish(f,p,id,choice,reply)
    local s=V.state(f); local token=id..':'..s.active
    if s.rewards[token] or ((id=='pochette' or id=='gift') and s.seen[id]) then return false end
    if id=='momonga' and choice==2 and not require('pantry').take(f,'bun') then return false, 'visit.no_bun' end
    s.pending[id]=nil
    s.rewards[token]=true; s.seen[id]=true; s.last[id]=s.active
    s.cards[id]=true
    -- 每次见面互动在当前照顾的角色的 stats.visits 中计一次，供「见一次朋友」使用。
    p.stats.visits=(p.stats.visits or 0)+1
    local hi=V.greets(id,choice) and reply
    local eaters
    if id=='kurimanju' and (not hi or hi==1) then eaters=V.share_mushroom(f)
    else p.happy=math.min(100,p.happy+3+(hi and V.HI_HAPPY[hi] or 0)) end
    if id=='gift' then s.items.pouch=true end
    if id=='kurimanju' and not eaters then Study.record(p,'rest')
    elseif id=='shisa' then p.hunger=math.min(100,p.hunger+5)
    elseif id=='rakko' then
        if hi==3 then -- 聊天气：没有额外内容
        elseif choice==2 or hi==2 then Study.record(p,'rest') else s.training=true; Study.record(p,'weapons') end
    elseif id=='furuhonya' then
        local kind=choice==2 and 'cook' or 'exam'
        -- 来客带书即可一起翻看；不凭空变成已买教材。
        for _, member in ipairs(f.pets) do Study.read(f,member,kind,s.day,true) end
    end
    -- 亲密度（affinity.lua）：来访互动 +3，送吃的／一起做事 +4
    local together=id=='gift' or (id=='kurimanju' and not hi) or id=='shisa' or id=='furuhonya' or (id=='momonga' and choice==2)
    require('affinity').gain(f,V.cast(id),hi and V.HI_AFF[hi] or (together and 4 or 3),s.day)
    return true,nil,eaters
end
V.SCALE=0.7
-- 回复选项框（上下选）：visits 和 encounters 的飞鼠「打招呼」共用；y 是框顶
function V.draw_replies(y,sel,id)
    UI.panel(150,y,420,110,0.97)   -- 11-07：英文第 3 行下伸字母不压底框
    for i=1,3 do
        local yy=y+8+(i-1)*32
        if i==sel then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',160,yy-1,400,30,6,6) end
        UI.fit(L('greet.'..id..'.c'..i),170,yy+3,2,nil,380,'center')
    end
end
function V.new(G,f,p,id,done,save)
    local e
    for _,v in ipairs(V.events) do if v.id==id then e=v end end
    assert(e,'Unknown visit')
    Voice.stop()
    local self={event=e,id=id,sel=id=='pochette' and p.char or 1,t=0,done=false}
    local function line()
        if id=='shisa' and not f.life.seen.shisa then return 'visit.shisa.snack' end
        if id=='momonga' and self.sel==2 then return 'visit.momonga.snack' end
        return 'visit.'..id..'.line'
    end
    -- 新写句子不借用不对应的原声；仅允许 manifest 显式绑定这一场景的音轨。
    Voice.play(e.cast,'visit_'..id,true)
    -- 2026-11-09：有人来访，当前是小八时打招呼「こんにちは！」（只有小八有对得上的打招呼原声）
    if p.char==2 then Voice.play('hachiware','konnichiwa',true) end
    function self:update(inp)
        if inp.a then Sfx.play("ok") elseif inp.b then Sfx.play("back")
        elseif inp.left or inp.right then Sfx.play("move") end
        self.t=self.t+1/60
        if self.done then if inp.a or inp.b then done() end; return end
        if self.greet then   -- 飞鼠打招呼：说完一句，玩家上下选回复；B 回到上一步
            if inp.b then self.greet=nil; return end
            if inp.up or inp.down then self.greet.sel=(self.greet.sel-1+(inp.up and -1 or 1))%3+1; Sfx.play("move") end
            if not inp.a then return end
        elseif inp.b then Voice.stop(); done(); return end
        if not self.greet and (inp.left or inp.right) then
            self.error=nil
            Voice.stop(e.cast) -- 选项改变气泡后，不让上一句原声继续覆盖新字幕。
            local n=id=='pochette' and 3 or (id=='momonga' or id=='furuhonya') and 2 or 1
            self.sel=(self.sel-1+(inp.left and -1 or 1))%n+1
        end
        if inp.a and V.greets(id,self.sel) and not self.greet then
            Voice.stop(e.cast); self.greet={sel=1}; return
        end
        if inp.a then
            Voice.stop(e.cast)
            local reply=self.greet and self.greet.sel; self.greet_reply=reply
            self.rewarded,self.error,self.eaters=V.finish(f,p,id,self.sel,reply)
            if self.error then Sfx.play("wrong"); return end
            self.done=true; self.greet=nil
            self.result_key=not self.rewarded and "visit.result.repeat" or
                reply and "greet."..id..".r"..reply or
                id=="furuhonya" and (self.sel==1 and "visit.result.book.exam" or "visit.result.book.cook") or
                id=="momonga" and "visit.result.snack" or
                "visit.result."..id
            self.result_args=self.rewarded and reply and {self.eaters and V.MUSHROOM_REWARD.happy or 3+V.HI_HAPPY[reply]} or nil
            if save then save() end
            self.reply_char=(id=='gift' or id=='pochette') and 2 or p.char
            self.reply=self.reply_char==2 and (id=='gift' and 'visit.thanks' or 'visit.reply.2') or 'life.read.'..self.reply_char
            -- 短音有确切 key；小八的新句子保持无配音，避免配错台词。
            -- 2026-11-09：小八这两句回应都以「ありがとう！」开头，配 arigatou；吉伊「ワ…」配 wa，乌萨奇来访打招呼 yahho
            Voice.play(L.characters[self.reply_char],({'wa','arigatou','yahho'})[self.reply_char],true)
        end
    end
    function self:draw()
        local bg=G.img[self.event.area=='home' and 'bg_home' or self.event.area=='work' and 'bg_board' or 'bg_picnic'] or G.img.bg_picnic
        Backdrop.draw_image(bg)   -- 按时段（g7）；家里不是登记的户外背景，照常画
        -- 野餐图前面有桌子：大家站在桌后，脚底在桌沿下 17px、被桌子挡住（以前脚踩在桌面上＝站在桌上）
        local picnic=bg==G.img.bg_picnic
        local feet=picnic and 360 or 350
        UI.panel(20,14,680,88,0.97)
        UI.fit(L('visit.'..id),36,22,3,nil,648,'center')
        UI.fit(L('life.original'),36,68,1,nil,648,'center')
        -- 固定比例（2026-10-22 规则）：主角和来客都按头宽校准过，统一乘 VISIT_SCALE，不按框各自放大缩小
        Cast.draw(e.cast,548,feet-2,nil,nil,V.SCALE)
        -- 古本屋带书来：选完后吉伊捧书看、小八凑过来一起看（和读教材同一画法），以前三人空手站着（R2-07）
        -- 2026-10-25 起各用自己的单人图并排（双人合图里身体比单人图大，已撤下）
        local reading=id=='furuhonya' and self.done and not f.pets[1].sleeping and not f.pets[2].sleeping
            and Anim.draw_reading(G,151,feet,V.SCALE,self.t,nil,self.sel==2 and 'cook' or nil)
        for i,member in ipairs(f.pets) do
            if not member.sleeping and not (reading and i<=2) then
                local c=G.chars[i]; local img=c.img
                -- 试穿只穿在选中的那一只身上（以前三只同时穿着睡衣，和「试穿：某某」对不上）
                if id=='pochette' and i==self.sel then img=c.outfit.pajama or c.img end
                -- 吃东西的来访：选完后玩家这只换成鼓腮嚼的图（看得见在吃，R3-04/R3-06）
                local eating=self.done and self.rewarded and
                    ((self.eaters and self.eaters[i]) or (id=='shisa' and member==p))
                if eating then img=c.chew or img end
                local x,scale=90+(i-1)*122,V.SCALE
                local flip=id=='pochette' and i==self.sel and math.sin(self.t*3)<-0.7 and -1 or 1
                local bob=((id=='pochette' and self.done and i==self.sel) and math.sin(self.t*6)*3 or 0)
                if eating then bob=-math.abs(math.sin(self.t*5))*2 end
                UI.char(img,x,feet+bob,scale,flip)
                if eating then self.eat_x=x end
            end
        end
        if picnic then UI.picnic_front(bg) end
        UI.bubble(L(self.done and self.reply or line()),self.done and (90+(self.reply_char-1)*122) or 520,122,200,350)
        if id=='rakko' and (not self.done or self.greet_reply==1) and not require('scene_art').draw('assets/visits/training_weapons.png',273,355,330,66) then
            -- 原作各自的武器；距离线仅是游戏里的指导示意。
            for i=1,3 do
                local x=151+(i-1)*122   -- 武器立在每个角色右侧空隙里，不插在身体上
                love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(2)
                love.graphics.line(x-25,354,x+25+(i==3 and 15 or 0),354)
                if not draw_prop('assets/visit/weapon_'..i..'.png',x,feet,100) then
                    love.graphics.setColor(i==1 and UI.C.pink or i==2 and UI.C.blue or UI.C.yellow)
                    love.graphics.setLineWidth(5); love.graphics.line(x,300,x,350)
                    if i<3 then love.graphics.arc('line','open',x,296,10,0,math.pi)
                    else love.graphics.circle('fill',x,296,5); love.graphics.circle('fill',x,354,5) end
                end
            end
        elseif id=='kurimanju' and not require('scene_art').draw('assets/visits/mushroom_tea.png',500,358,250,70) then
            -- 盘子和杯子放在桌面上（桌沿 y=343 以下），不悬在桌后草地上
            -- 盘子、烤香菇、杯子都用小游戏里已有的真图（R2-06），不再画椭圆／白矩形
            local dish=prop('assets/minigames/plate.png')
            if dish then
                -- 盘子和沙翁那只同一画法：扁椭圆盘面（约 78×34），香菇落在盘面里
                love.graphics.setColor(1,1,1)
                Textures.draw(dish,410,360,0,78/dish:getWidth()*1.2,34/dish:getHeight(),dish:getWidth()/2,dish:getHeight())   -- 盘底 y=360：说明条（y=360 起）不盖住盘子
                -- 选完后玩家已拿走一朵在嚼，盘里剩两朵。三朵都落在盘面里（final-b：以前盘子 46 高、
                -- 香菇左右各偏 24px，两朵挂在盘沿外像浮在桌上）：后排中间一朵、前排左右两朵。
                for _,j in ipairs({2,1,3}) do
                    if not (self.eaters and self.eaters[j]) then
                        draw_prop('assets/minigames/mushroom_cooked.png',410+(j-2)*14,j==2 and 346 or 353,16)
                    end
                end
            else
                love.graphics.setColor(UI.C.white); love.graphics.ellipse('fill',410,352,42,11)
                for j=1,3 do
                    love.graphics.setColor(UI.C.bunD); love.graphics.ellipse('fill',380+j*15,347,8,5)
                end
            end
            -- 杯子只放栗子馒头一侧；三主角只接受香菇。
            if not draw_prop('assets/visit/cup.png',607,358,26) then
                love.graphics.setColor(UI.C.white); love.graphics.rectangle('fill',600,334,15,22,3,3)
                love.graphics.setColor(UI.C.ink); love.graphics.rectangle('line',600,334,15,22,3,3)
            end
        end
        if id=='shisa' then
            -- 狮萨带来的沙翁（さたぱんびん）放在桌面上；选完后盘里少一个，玩家面前是咬过的那个
            -- 选完后盘里要真的少一个（final-b：以前整张四个的盘子图不变，桌上又多一个咬过的＝五个）。
            -- 有单个沙翁图（从整盘图里抠出的前排那只）时：同一只空盘 + 逐个摆，前后都用同一套画法。
            local single,dish=prop('assets/visit/satapanbin_single.png'),prop('assets/minigames/plate.png')
            if single and dish then
                -- 盘子是道具不是角色：横向拉宽成和原整盘图一样的扁椭圆（约 80×38），沙翁落在盘面里
                love.graphics.setColor(1,1,1)
                Textures.draw(dish,430,362,0,80/dish:getWidth()*1.2,38/dish:getHeight(),dish:getWidth()/2,dish:getHeight())
                local sc=23/single:getHeight()
                -- 后排两只、前排两只；选完后前排右边那只被拿走
                for k,b in ipairs({{419,347,1},{441,347,-1},{417,355,1},{443,355,-1}}) do
                    if not (self.done and k==4) then UI.char(single,b[1],b[2],sc,b[3]) end
                end
            elseif not draw_prop('assets/visit/satapanbin_plate.png',430,362,44) then
                love.graphics.setColor(UI.C.white); love.graphics.ellipse('fill',430,352,40,10)
                love.graphics.setColor(0.80,0.52,0.25)
                for j=1,(self.done and 3 or 4) do love.graphics.circle('fill',400+j*12,344,8) end
            end
            -- 咬过的那个放在正在嚼的角色面前的桌面上（桌子前景之后画，不被挡住）
            if self.done and self.eat_x and not draw_prop('assets/visit/satapanbin_bitten.png',self.eat_x+30,366,22) then
                love.graphics.setColor(0.80,0.52,0.25); love.graphics.circle('fill',self.eat_x+30,356,9)
            end
        end
        if id=='momonga' and self.done and self.rewarded and self.sel==2 and G.img.bun then
            -- 「给一小份现有包子」：包子放在飞鼠脚边，看得见递过去了（R2-07）
            UI.char(G.img.bun,512,feet-1,30/G.img.bun:getHeight())
        end
        if id=='gift' and not draw_prop('assets/visit/gift.png',414,feet-8,62) then
            love.graphics.setColor(UI.C.pink); love.graphics.rectangle('fill',390,282,48,55,10,10)
            love.graphics.setColor(UI.C.ink); love.graphics.line(391,284,437,284)
            for j=1,4 do love.graphics.circle('line',395+j*8,303,5) end
        end
        -- 回礼：上条写礼物说明，选项写动作（以前两条都是同一段说明）
        local detail=id=='gift' and 'visit.gift.detail' or id=='kurimanju' and 'visit.food.detail'
        if detail and not self.done then UI.panel(18,360,684,32); UI.fit(L(detail),28,367,1,nil,664,'center') end
        UI.panel(18,398,684,68,0.97)
        local choice=id=='pochette' and L('visit.try',L.line(self.sel,'name')) or self.greet and L('greet.'..id..'.say') or
            L(id=='rakko' and 'visit.hi' or id=='momonga' and (self.sel==1 and 'visit.hi' or 'visit.snack') or
            id=='furuhonya' and (self.sel==1 and 'visit.book.exam' or 'visit.book.cook') or
            id=='kurimanju' and 'visit.hi' or id=='gift' and 'visit.gift.give' or 'visit.shisa.snack')
        if self.done then
            UI.textbox(self.result_args and L('visit.result.hi',L(self.result_key),unpack(self.result_args)) or L(self.result_key or 'visit.reward'),30,402,660,32,2)
            UI.fit(L('visit.done'),30,441,1,nil,660,'center')
        else
            UI.fit(L(self.greet and 'visit.hi.controls' or 'visit.controls'),30,435,1,nil,660,'center')
            UI.fit(self.error and L(self.error) or choice,30,405,2,nil,660,'center')
            if self.greet then V.draw_replies(112,self.greet.sel,id) end
        end
    end
    return self
end
return V

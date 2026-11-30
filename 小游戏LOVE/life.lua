-- 家庭的轻量入口：来访／读书／学习记录；全部为可退出的日常游戏安排。
local L,UI,V,Study,Voice,Cast=require('lang'),require('ui'),require('visits'),require('study'),require('voice'),require('cast')
local Sfx=require("sfx")
local Anim=require('anim')
local Life={}
function Life.buy(f,kind)
    local s=V.state(f); local cost=kind=='exam' and 8 or 6
    if s.books[kind] then return 'book.owned' end
    -- 书从当前照顾的那只角色的钱包付（书本身是全家的）
    if not require('economy').spend(f.pets[f.current],cost) then Sfx.play('no_money'); return 'pet.no_coins' end
    s.books[kind]=true; Sfx.play("purchase")
    return 'book.bought'
end
function Life.read(G,f,p,kind,t,done,borrowed)
    local s=V.calendar(f,t)
    local readers={}
    for _, member in ipairs(f.pets) do
        if Study.read(f,member,kind,s.day,borrowed) then readers[#readers+1]=member.char end
    end
    if #readers==0 then return nil end
    Voice.stop()
    local reads=Study.state(p).reads
    local reply=reads%3==2 and 'life.read2.2' or reads%3==0 and 'life.read3.2' or 'life.read.2'
    -- 吉伊捧着书看（自己的看书真图），小八在旁边凑过来看，乌萨奇也站在旁边（R2-04：不再画地上的白矩形空书）。
    -- 2026-10-25 起不用双人合图（两只身体比单人图大），各用自己的单人图并排。
    local t=0
    return {id="reading",update=function(_,inp)
            t=t+1/60
            if inp.a or inp.b then Sfx.play("back"); Voice.stop(); done() end
        end,
        draw=function()
            UI.image(G.img.bg_home or G.img.bg_picnic,360,240)
            UI.panel(30,22,660,92,0.97)
            UI.fit(L(kind=='exam' and 'life.read' or 'life.cook'),44,30,3,nil,632,'center')
            UI.fit(L('life.original'),44,80,1,nil,632,'center')
            if #readers<3 then
                for i,char in ipairs(readers) do
                    UI.char(G.chars[char].img,360+(i-(#readers+1)/2)*220,380,0.8)
                end
            elseif not require('scene_art').draw('assets/life/read_trio_'..kind..'.png',360,390,660,266) then
                -- 固定比例：各套单人图同按头宽校准，统一乘 0.8，不按框缩放
                local feet=380
                if Anim.draw_reading(G,300,feet,0.8,t,nil,kind=='cook' and 'cook' or nil) then
                    UI.char(G.chars[3].img,470,feet,0.8)
                else
                    love.graphics.setColor(UI.C.bunD); love.graphics.rectangle('fill',280,325,160,62,8,8)
                    love.graphics.setColor(UI.C.white); love.graphics.rectangle('fill',288,331,144,48,4,4)
                    love.graphics.setColor(UI.C.ink); love.graphics.line(360,332,360,378)
                    for i=1,3 do UI.char(G.chars[i].img,140+(i-1)*220,320,0.8) end
                end
            end
            for i,char in ipairs(readers) do
                UI.bubble(L(char==2 and reply or 'life.read.'..char),360+(i-(#readers+1)/2)*220,142,170,206)
            end
            UI.panel(35,410,650,46); UI.fit(L('visit.done'),49,422,2,nil,622,'center')
        end}
end
function Life.new(G,f,p,t,open_visit,done,save)
    -- t 可以是游戏时钟函数：菜单开着跨午夜时按当下日期读书；不再混用 os.time（与游戏时钟不一致会清掉当日来访）。
    local function clock() return type(t)=='function' and t() or t end
    V.calendar(f,clock())
    local s={id="life",sel=1}
    function s:clear_feedback() self.empty,self.needbook=nil,nil end
    function s:update(inp)
        if inp.a then Sfx.play("ok") elseif inp.b then Sfx.play("back")
        elseif inp.up or inp.down then Sfx.play("move") end
        if inp.b then self:clear_feedback(); done(); return end
        if inp.up or inp.down or inp.a then self:clear_feedback() end
        if inp.up then self.sel=(self.sel-2)%4+1 end
        if inp.down then self.sel=self.sel%4+1 end
        if inp.a then
            if self.sel==1 then
                local id=V.available(f,'home')
                if id then open_visit(id) else self.empty=true end
            elseif self.sel==4 then self.child=Study.new(G,f,p,function() self.child=nil end)
            else
                local kind=self.sel==2 and 'exam' or 'cook'
                self.child=Life.read(G,f,p,kind,clock(),function() self.child=nil end)
                self.needbook=not self.child
                save()
            end
        end
    end
    local menu_update=s.update
    function s:update(inp)
        if self.child then self:clear_feedback(); self.child:update(inp) else menu_update(self,inp) end
    end
    function s:draw()
        if self.child then self.child:draw(); return end
        UI.image(G.img.bg_home or G.img.bg_picnic,360,240)
        UI.panel(50,25,620,424,0.98)
        UI.fit(L('life.menu'),68,40,3,nil,584,'center')
        for i,key in ipairs({'life.visitor','life.read','life.cook','life.study'}) do
            local y=108+(i-1)*58
            if self.sel==i then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',74,y,572,48,8,8) end
            UI.fit(L(key),88,y+10,2,nil,544,'center')
        end
        UI.fit(L(self.needbook and 'life.needbook' or self.empty and 'life.none' or 'life.original'),74,358,1,nil,572,'center')
        UI.fit(L('option.hint'),74,405,2,nil,572,'center')
    end
    return s
end
-- 旧书摊：有 assets/bookstall.png（遮阳伞＋空白小旗＋书箱，透明底，底边＝箱子底）就画真图，
-- 真图的小旗留白（标题栏已写「古本屋·旧书摊」）；缺图时用图形占位：遮阳伞、古本旗与三纸箱。
local stall_img
function Life.bookstall()
    if stall_img==nil then
        stall_img=false
        if love.filesystem.getInfo('assets/bookstall.png','file') then
            local ok,img=pcall(require('textures').image,'assets/bookstall.png'); if ok then stall_img=img end
        end
    end
    if stall_img then
        -- 占位图形范围 x 35–340、y 103–292：真图按宽 305 等比放进去，底边对齐 292
        local sc=math.min(305/stall_img:getWidth(),190/stall_img:getHeight())
        require('daytime').apply_prop(1,1,1)   -- 书摊是场景道具：跟背景一样按时段变暗（g7）
        require('textures').draw(stall_img,188,292,0,sc,sc,stall_img:getWidth()/2,stall_img:getHeight())
        if not Cast.draw_act('furuhonya','books',535,356,0.65) then Cast.draw('furuhonya',535,356,nil,nil,0.65) end   -- 有整理书动作图就播
        return
    end
    love.graphics.setColor(UI.C.bunD); love.graphics.rectangle('fill',100,156,8,120)
    love.graphics.setColor(UI.C.pink); love.graphics.polygon('fill',40,158,105,103,170,158)
    love.graphics.setColor(UI.C.ink); love.graphics.line(208,110,208,271)
    love.graphics.setColor(UI.C.white); love.graphics.rectangle('fill',211,110,80,72)
    UI.fit(L('book.flag'),216,127,2,nil,70,'center')
    for i=1,3 do
        local x=35+(i-1)*103
        love.graphics.setColor(UI.C.bunD); love.graphics.rectangle('fill',x,254,91,38,4,4)
        for j=1,5 do love.graphics.setColor(j%2==0 and UI.C.blue or UI.C.green); love.graphics.rectangle('fill',x+8+(j-1)*15,234,10,36) end
    end
    -- 古本屋站在书箱右边的草地上（同一比例尺），不站在书箱顶上悬空
    Cast.draw('furuhonya',535,356,nil,nil,0.65)
end
return Life

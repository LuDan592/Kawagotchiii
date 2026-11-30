local Textures = require("textures")
local Backdrop = require("backdrop")
-- 所有操作、分类题、时间和数值为游戏改编；无失败时限、无生活物资扣款。
local L,UI,Cast,Study,Voice=require('lang'),require('ui'),require('cast'),require('study'),require('voice')
local Sfx=require("sfx")
local M={art={}}
local names={'grass_counter','grass_normal','grass_check','grass_bag','reward_bag','grass_trays',
    'lemon_room','lemon_blank','lemon_labelled','label','lemon_tray','lemon_basket',
    'rou_counter','bowl','noodles','vegetables','meat','garlic','seasoning','order_card',
    'grill_rest','pan','mushroom_top','mushroom_gills','mushroom_cooked','plate','cups',
    'grass_bag_tied','label_outline','rou_steam_1','rou_steam_2','rou_steam_3',
    'kurimanju_watch','kurimanju_chew','kurimanju_sigh'}
M.CHAR_SCALE=0.65
M.FEET={grass=390,lemon=427,rou=390,grill=386}
M.PAN={x=330,y=210,rx=62,ry=26}
M.MUSHROOMS={{314,202},{346,202},{330,220}}
function M.load()
    local paths={}
    for _,name in ipairs(names) do paths[name]='assets/minigames/'..name..'.png' end
    M.art=Textures.lazy_images(paths)
end
local function art(name,x,y,w,h)
    local img=M.art[name]
    if not img then return false end
    UI.char(img,x,y,math.min(w/img:getWidth(),h/img:getHeight())); return true
end
local function leaf(kind,x,y,w)
    if art(kind==1 and 'grass_normal' or 'grass_check',x,y,w,w) then return end
    love.graphics.setColor(kind==1 and UI.C.green or UI.C.blue)
    love.graphics.ellipse('fill',x,y-w/2,w/3,w/2)
    love.graphics.setColor(UI.C.ink); love.graphics.line(x,y,x,y-w)
    if kind==2 then love.graphics.circle('line',x,y-w/2,w/5) end
end
function M.jobs(f)
    local n=0; for _,p in ipairs(f.pets) do n=n+Study.state(p).weeds end; return n
end
function M.new(G,f,p,kind,done,on_result)
    assert(kind=='grass' or kind=='lemon' or kind=='rou' or kind=='grill')
    Voice.stop()
    local s={kind=kind,sel=1,step=1,bowls=0,stage=1,offset=-80,labels={},history={},
        sample=kind=='grass',paused=false,complete=false,help=false,closed=false,flipped={0,0,0},plated={}}
    local patterns={{1,2,3,4},{2,1,4,3},{1,2,4,3}}
    s.cards={1,2,2,1,2,1}
    function s:expected() return patterns[self.bowls+1][self.stage] end
    function s:settle()
        if self.result then return end
        local st= require('visits').state(f)
        local coins,happy,food=0,0,0
        if kind=='grass' then
            coins=2+(st.cards.grass and 0 or 1); happy=3
            Study.record(p,'grass_sample'); Study.record(p,'grass_review')
        elseif kind=='lemon' then
            coins,happy=3,2; Study.record(p,'lemon'); Study.record(p,'lemon_break')
        elseif kind=='rou' then
            happy,food=5,10; Study.record(p,'rou_order'); Study.record(p,'rou_topping')
        else happy,food=3,8; Study.record(p,'rest') end
        st.cards[kind]=true
        require('economy').earn(p,coins)   -- 单人打工：进做事的这只角色的钱包
        p.happy=math.min(100,p.happy+happy); p.hunger=math.min(100,p.hunger+food)
        p.stats['mini_'..kind]=(p.stats['mini_'..kind] or 0)+1
        self.result={coins=coins,happy=happy,food=food}
        if on_result then on_result() end
    end
    function s:close()
        if self.closed then return end
        self.closed=true
        done(self.result)
    end
    function s:update(inp)
        if self.closed then return end
        self.tick=(self.tick or 0)+1
        if self.chew and self.chew>0 then self.chew=self.chew-1 end
        if inp.left or inp.right then Sfx.play("move") end
        if inp.b then Sfx.play("back") end
        if inp.down then Sfx.play("menu_open") end
        if self.complete then
            if kind=='grass' and inp.a and not inp.b and not self.recall then self.recall=true
            elseif inp.a or inp.b then self:close() end
            return
        end
        if self.paused then
            if inp.b then Sfx.play("menu_close"); self:close()
            elseif inp.a then self.paused=false; Sfx.play("menu_close") end; return
        end
        if inp.down then self.paused=true; return end
        if self.sample then if inp.a then self.sample=false; Study.record(p,'grass_sample') end; return end
        if self.rest then if inp.a then self.rest=false; self.offset=-80 end; return end
        -- 给成功动作留0.45秒反馈，避免连发A在一眨眼内刷完整份工作。
        -- 移动、提示、撤回和退出始终响应；只有下一次确认等待当前动作。
        -- B 的提示/撤回独占这一帧，避免 A+B 同时把提示直接确认为答案/装盘。
        local confirm=inp.a and not inp.b and self.tick>=(self.accept_tick or 0)
        local previous_step,previous_stage=self.step,self.stage
        if kind=='grass' then
            if inp.left or inp.right then self.sel=3-self.sel; self.help=false end
            if inp.b then self.help=true end
            if confirm then
                if self.sel==self.cards[self.step] then
                    Sfx.play("weed_pull")
                    self.step=self.step+1; self.help=false; self.complete=self.step>6
                else self.help=true; Sfx.play("wrong") end
            end
        elseif kind=='lemon' then
            if inp.left or inp.right then self.offset=math.max(-100,math.min(100,self.offset+(inp.left and -10 or 10))); self.help=false end
            if inp.b then
                if self.step>1 then self.step=self.step-1; self.labels[self.step]=nil end
                self.offset=-80; self.help=true
            end
            if confirm then
                if math.abs(self.offset)<=30 then
                    Sfx.play("label")
                    self.labels[self.step]=self.offset; self.step=self.step+1; self.help=false
                    if self.step==4 then self.rest=true; Study.record(p,'lemon_break') end
                    self.complete=self.step>6; self.offset=-80
                else self.help=true; Sfx.play("wrong") end
            end
        elseif kind=='rou' then
            local base=self.stage<=2 and 0 or 2
            if inp.left or inp.right then self.sel=base+((self.sel-base)%2+1); self.help=false end
            if inp.b then
                local previous=table.remove(self.history)
                if previous then self.bowls,self.stage,self.sel=previous[1],previous[2],previous[3] end
                self.help=true; return
            end
            if confirm then
                if self.sel==self:expected() then
                    Sfx.play(self.stage<=2 and "noodles" or "topping")
                    self.history[#self.history+1]={self.bowls,self.stage,self.sel}
                    self.stage=self.stage+1; self.help=false
                    if self.stage>4 then self.bowls=self.bowls+1; self.stage=1 end
                    self.complete=self.bowls==3
                    self.sel=self.stage<=2 and 1 or 3
                else self.help=true; Sfx.play("wrong") end
            end
        else
            for i=1,3 do if self.flipped[i]>0 then self.flipped[i]=math.min(3,self.flipped[i]+1/60) end end
            if inp.left or inp.right then self.sel=(self.sel-1+(inp.left and -1 or 1))%3+1 end
            if inp.left or inp.right then self.help=false end
            if inp.b then
                self.help=true
                if self.flipped[self.sel]==0 then Sfx.play("grill_flip") end
                self.flipped[self.sel]=3
            end
            if confirm and not self.plated[self.sel] then
                if self.flipped[self.sel]==0 then Sfx.play("grill_flip"); self.flipped[self.sel]=1/60
                elseif self.flipped[self.sel]>=3 then self.plated[self.sel]=true; self.chew=45; Sfx.play("topping")
                else Sfx.play("wrong") end -- 还没烤熟：提示里写了「熟了再按 A」
            end
            self.complete=self.plated[1] and self.plated[2] and self.plated[3] or false
        end
        if self.step~=previous_step or self.stage~=previous_stage then self.accept_tick=self.tick+27 end
        if self.complete then self:settle(); Sfx.play("stamp") end
    end
    function s:controls_key()
        return self.paused and 'mini.pause' or self.complete and (kind=='grass' and (self.recall and 'mini.grass.recall_done' or 'mini.grass.recall') or 'mini.done')
            or self.sample and 'mini.controls.sample' or self.rest and 'mini.controls.rest' or 'mini.controls.'..kind
    end
    function s:draw()
        local bg=kind=='rou' and 'bg_ramen' or kind=='grass' and 'bg_board' or 'bg_picnic'
        local art_key=({grass='grass_counter',lemon='lemon_room',rou='rou_counter',grill='grill_rest'})[kind]
        local outdoor_key=({grass='mg_grass',grill='mg_grill'})[kind]   -- 草地摊位/烤蘑菇空地：整张图是户外白天，按时段换图（fix-feastnight）
        if outdoor_key and M.art[art_key] then
            Backdrop.draw(outdoor_key,nil,M.art[art_key])
        else
            Backdrop.draw_image(G.img[bg] or G.img.bg_picnic)   -- 按时段（g7）
            art(art_key,360,480,720,480)
        end
        UI.panel(16,14,688,86,0.98)
        UI.fit(L('mini.'..kind),30,22,3,nil,660,'center')
        UI.fit(L('life.original'),30,69,1,nil,660,'center')
        -- 主角和搭档同一比例尺（头宽已校准），不按框各自缩放
        local c=G.chars[p.char]; UI.char(c.img,kind=="grill" and 112 or 80,M.FEET[kind],M.CHAR_SCALE)
        local cast=kind=='grass' and 'grass_yoroi' or kind=='rou' and 'shisa' or kind=='grill' and 'kurimanju'
        local kuri=kind=='grill' and M.art[self.complete and 'kurimanju_sigh' or (self.chew or 0)>0 and 'kurimanju_chew' or 'kurimanju_watch']
        if kuri then
            -- 小游戏三张 240×280，身体宽≈240；按基础立绘同口径（身体宽 124×CHAR_SCALE）固定比例画
            UI.char(kuri,635,M.FEET[kind],M.CHAR_SCALE*124/240)
        elseif cast then Cast.draw(cast,kind=='rou' and 666 or 635,kind=='rou' and 410 or M.FEET[kind],nil,nil,M.CHAR_SCALE) end
        -- 工坊前排凳子在玩家前方：脚落在桌前地板，凳面遮住脚底。
        if kind=='lemon' and M.art.lemon_room then UI.front(M.art.lemon_room,{{0,416,166,64}}) end
        UI.panel(154,118,kind=="rou" and 400 or 412,244,0.96)
        local hint
        if kind=='grass' then
            art(self.complete and M.art.grass_bag_tied and 'grass_bag_tied' or 'grass_bag',90,228,95,100)
            if self.complete then art('reward_bag',625,144,70,70) end
            if self.sample then
                leaf(1,260,260,65); leaf(2,455,260,65)
                UI.fit(L('mini.grass.normal'),168,278,1,nil,184,'center')
                UI.fit(L('mini.grass.check'),360,278,1,nil,194,'center')
                hint='mini.grass.sample'
            else
                leaf(self.cards[math.min(self.step,6)],360,252,80)
                -- 每个分类格：上面写名字，下面放各自那只框（整张两框图按格子裁开居中）。
                -- 以前整张图画在两格中间，名字压在框上、英文/日文更长时直接盖住框（2026-10-24 录像）
                local trays=M.art.grass_trays
                for i=1,2 do
                    local x0=172+(i-1)*195
                    if not trays then UI.panel(x0-4,258,185,86) end
                    if self.sel==i then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x0,258,177,84,8,8) end
                    UI.fit(L(i==1 and 'mini.grass.normal' or 'mini.grass.check'),x0+6,262,1,nil,165,'center')
                    if trays then
                        -- 两框图里左框中心 x≈140、右框≈260（共 400 宽）；只裁出本格那一只
                        local k,cx=0.58,x0+88.5
                        love.graphics.push('all'); love.graphics.setScissor(cx-33,286,66,58)
                        love.graphics.setColor(1,1,1)
                        Textures.draw(trays,cx-((i==1 and 140 or 260)-200)*k,343,0,k,k,200,100)
                        love.graphics.pop()
                    end
                end
                hint=self.help and 'mini.grass.hint' or 'mini.no_timer'
            end
        elseif kind=='lemon' then
            art('lemon_tray',360,352,350,56); art('lemon_basket',625,230,98,80)
            if not art(self.complete and 'lemon_labelled' or 'lemon_blank',360,292,245,150) then
                love.graphics.setColor(UI.C.yellow); love.graphics.ellipse('fill',360,230,120,62)
            end
            if not self.complete and not self.rest then
            if not art('label_outline',360,254,84,52) then
                love.graphics.setColor(1,1,1,0.8); love.graphics.rectangle('line',325,210,70,40,6,6)
            end
            if not art('label',360+self.offset,250,70,40) then
                love.graphics.setColor(UI.C.white); love.graphics.rectangle('fill',325+self.offset,210,70,40,6,6)
                love.graphics.setColor(UI.C.ink); love.graphics.rectangle('line',325+self.offset,210,70,40,6,6)
            end
            end
            UI.fit(L('mini.progress',math.min(self.step-1,6),6),170,306,2,nil,380,'center')
            hint=self.rest and 'mini.lemon.break' or 'mini.lemon.hint'
        elseif kind=='rou' then
            local expected=self.complete and 1 or self:expected()
            UI.fit(L(self.stage<=2 and 'mini.rou.order' or 'mini.rou.serve'),172,128,1,nil,364,'center')   -- 面板 154–554，两侧各留 18px，不贴边框（final-b）
            -- 订单卡下移 7px：以前卡片上沿压住上一行说明文字
            -- 400×96 原图按高64等比，实际宽266.7；文字绑定真实内框。
            if not art('order_card',360,215,267,64) then UI.panel(227,151,266,64) end
            UI.textbox(L('mini.rou.card',L(({'mini.rou.garlic','mini.rou.rich','mini.rou.veg','mini.rou.meat'})[expected])),242,158,236,48,2)
            if not art('bowl',360,281,160,65) then
                love.graphics.setColor(UI.C.bunD); love.graphics.arc('fill',360,228,68,0,math.pi)
            end
            if not art('noodles',360,248,136,36) then
                love.graphics.setColor(UI.C.yellow); love.graphics.ellipse('fill',360,228,68,18)
            end
            art('rou_steam_'..(math.floor((self.tick or 0)/10)%3+1),360,246,40,40)
            for _,action in ipairs(self.history) do
                if action[1]==self.bowls or self.complete and action[1]==2 then
                    local ingredient=action[3]
                    if ingredient==1 then
                        -- 选择图的蒜碟不进碗；加入的是落在面上的蒜末。
                        for j=1,13 do
                            love.graphics.setColor(j%3==0 and {0.88,0.77,0.48} or {1,0.94,0.72})
                            love.graphics.rectangle('fill',341+(j*11)%31,225+(j*7)%11,3,2)
                        end
                    elseif ingredient==2 then
                        -- 浓味酱汁只改变汤色，壶留在配料素材中。
                        love.graphics.setColor(0.42,0.21,0.08,0.32)
                        love.graphics.ellipse('fill',360,231,36,8)
                    elseif not art(ingredient==3 and 'vegetables' or 'meat',330+ingredient*10,241,42,30) then
                        love.graphics.setColor(ingredient==3 and UI.C.green or ingredient==4 and UI.C.pink or UI.C.white)
                        love.graphics.ellipse('fill',330+ingredient*12,225,ingredient==3 and 25 or 12,10)
                    end
                end
            end
            for j=1,2 do
                local i=j+(self.stage<=2 and 0 or 2); local x=167+(j-1)*196
                -- 三碗都做完后不再高亮下一份配料（以前完成页仍黄底选着「蒜」，像还要继续加）
                if self.sel==i and not self.complete then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x,295,188,42,8,8) end
                UI.fit(L(({'mini.rou.garlic','mini.rou.rich','mini.rou.veg','mini.rou.meat'})[i]),x+4,305,2,nil,180,'center')
            end
            -- 两位店员并排站柜台前的地板，和主角固定同比例。
            Cast.draw('ramen_yoroi',590,413,nil,nil,M.CHAR_SCALE)
            hint=self.help and 'mini.rou.hint' or 'mini.no_timer'
        else
            if not art('pan',360,310,375,150) then
                love.graphics.setColor(UI.C.ink); love.graphics.ellipse('fill',360,245,180,65)
            end
            if not art('plate',625,223,100,50) then
                love.graphics.setColor(UI.C.white); love.graphics.ellipse('fill',625,210,45,15)
            end
            art('cups',90,223,85,50)
            -- 装盘后沿用烤熟香菇的真图（缩小摆进盘心），不再换成棕色椭圆（R2-24）
            for i=1,3 do if self.plated[i] then
                local px,py=625+(i-2)*22,210+(i==2 and -5 or 0)
                if not art('mushroom_cooked',px,py,30,24) then
                    love.graphics.setColor(UI.C.bunD); love.graphics.ellipse('fill',px,py-6,9,6)
                end
            end end
            for i=1,3 do
                local x,y=M.MUSHROOMS[i][1],M.MUSHROOMS[i][2]
                if not self.plated[i] then
                    local name=self.flipped[i]>=3 and 'mushroom_cooked' or self.flipped[i]>0 and 'mushroom_gills' or 'mushroom_top'
                    if not art(name,x,y+13,36,26) then
                        love.graphics.setColor(self.flipped[i]>=3 and UI.C.bunD or UI.C.white)
                        love.graphics.ellipse('fill',x,y,20,13)
                        love.graphics.setColor(UI.C.ink); love.graphics.line(x-10,y,x+10,y)
                    end
                end
                if i==self.sel and not self.complete and not self.plated[i] then love.graphics.setColor(UI.C.yellow); love.graphics.ellipse('line',x,y,19,14) end
            end
            hint=self.help and 'mini.grill.hint' or self.flipped[self.sel]>=3 and 'mini.grill.plate' or self.flipped[self.sel]==0 and 'mini.grill.flip' or 'mini.grill.wait'
        end
        if kind=='grass' or kind=='rou' or kind=='grill' then
            local n=kind=='grass' and math.min(self.step-1,6) or kind=='rou' and self.bowls or 0
            if kind=='grill' then for i=1,3 do if self.plated[i] then n=n+1 end end end
            -- 进度数字在背景上会压到木板描边（草袋复核），垫一块浅底保证可读。
            love.graphics.setColor(1,1,1,0.9); love.graphics.rectangle('fill',318,365,84,30,8,8)
            UI.fit(L('mini.progress',n,kind=='grass' and 6 or 3),20,365,2,nil,680,'center')
        end
        -- 首次提示（按键说明深色框）显示时，这两条说明让位：连底板一起不画，不留空白条（final-b）
        if not self.paused and not self.complete and not G.tip_on then UI.panel(154,397,412,34,0.98) end
        if not G.tip_on then UI.panel(16,436,688,34,0.98) end
        if not G.tip_on then
            if not self.paused and not self.complete then UI.fit(L(hint),164,404,1,nil,392,'center') end
        end
        if not G.tip_on then UI.fit(L(self:controls_key()),28,444,1,nil,664,'center') end
        if self.recall then UI.fit(L('mini.grass.memory'),164,130,1,nil,392,'center') end
    end
    return s
end
return M

-- 当前官方资格只展示，不随游戏练习升级。记录与奖励均为游戏设计。
local L, UI, Voice = require('lang'), require('ui'), require('voice')
local Sfx=require("sfx")
local Study = { grades={5,5,2}, notes={'exam_book','cookbook','together','grass_window','grass_sample',
    'grass_review','lemon','lemon_break','rou_order','rou_topping','weapons','rest'} }
function Study.state(p)
    if type(p.stats.study)~='table' then p.stats.study={} end
    local s=p.stats.study
    s.reads=math.max(0,tonumber(s.reads) or 0); s.weeds=math.max(0,tonumber(s.weeds) or tonumber(p.stats.weed_jobs) or 0)
    if type(s.notes)~='table' then s.notes={} end
    return s
end
function Study.weed(p)
    local s=Study.state(p)
    s.weeds=s.weeds+1; p.stats.weed_jobs=s.weeds
    Study.record(p,'grass_window')
end
function Study.count(p)
    local s,n=Study.state(p),0
    for _,key in ipairs(Study.notes) do if s.notes[key]==true then n=n+1 end end
    return n
end
function Study.record(p,key)
    local s=Study.state(p); s.notes[key]=true
    if Study.count(p)==12 and not s.sticker then s.sticker=true; Sfx.play("stamp"); p.happy=math.min(100,p.happy+5) end
end
function Study.read(f,p,kind,day,borrowed)
    if p.sleeping or (not borrowed and not f.life.books[kind]) then return false end
    local s=Study.state(p); s.reads=s.reads+1
    Study.record(p,kind=='exam' and 'exam_book' or 'cookbook'); Study.record(p,'together')
    if not borrowed and s.daily_read~=day then s.daily_read=day; p.happy=math.min(100,p.happy+3) end
    return true
end
-- 三道回顾题只涉及已经展示的内容；错误给提示，无倒计时或扣款。
function Study.new(G,f,p,done)
    local questions={}
    local s=Study.state(p)
    if s.notes.grass_window then questions[#questions+1]={'grass',2} end
    if s.notes.exam_book then questions[#questions+1]={'book',1} end
    if s.notes.grass_sample then questions[#questions+1]={'check',2} end
    return {id="study",q=questions,step=1,sel=1,help=false,update=function(self,inp)
        local answering=#self.q>0 and self.step<=#self.q
        -- 答错不能和答对一样响「确认」声（2026-10-24 前两者同音）。
        if inp.a then Sfx.play((answering and self.sel~=self.q[self.step][2]) and "wrong" or "ok")
        elseif inp.b then Sfx.play("back")
        elseif inp.left or inp.right then Sfx.play("move") end
        if inp.b then done(); return end
        if not answering then if inp.a then done() end; return end
        if inp.left or inp.right then self.sel=3-self.sel; self.help=false end
        if inp.a then
            if self.sel==self.q[self.step][2] then self.step=self.step+1; self.sel=1; self.help=false
            else self.help=true end
        end
    end,draw=function(self)
        UI.image(G.img.bg_home or G.img.bg_picnic,360,240)
        UI.panel(32,22,656,432,0.98)
        UI.fit(L('study.title'),52,36,3,nil,616,'center')
        UI.fit(L('study.official'),52,84,1,nil,616,'center')
        for i=1,3 do UI.fit(L('study.grade',L.line(i,'name'),Study.grades[i]),64,112+(i-1)*26,2,nil,592,'left') end
        UI.fit(L('study.progress',s.reads,s.weeds,Study.count(p)),64,200,2,nil,592,'center')
        if s.sticker then UI.fit(L('study.sticker'),64,230,1,UI.C.red,592,'center') end
        local q=self.q[self.step]
        if q then
            UI.fit(L('quiz.'..q[1]),52,274,2,nil,616,'center')
            for i=1,2 do
                local x=54+(i-1)*312
                if i==self.sel then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x,315,300,44,8,8) end
                UI.fit(L('quiz.'..q[1]..'.'..i),x+8,325,2,nil,284,'center')
            end
            if self.help then UI.fit(L('quiz.hint.'..q[1]),52,372,1,UI.C.red,616,'center') end
        else UI.fit(L(#self.q==0 and 'quiz.locked' or 'quiz.done'),52,290,2,nil,616,'center') end
        UI.fit(L('quiz.controls'),52,417,1,nil,616,'center')
    end}
end
return Study

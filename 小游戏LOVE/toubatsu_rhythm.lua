-- 单人讨伐的固定节拍（60 Hz 逻辑帧，与暂停一同停止）。数值/招式为游戏改编。
-- 不分析或假装同步 BGM；节拍条和提示音共用这一时钟。
local R={}
R.__index=R
R.DIFFICULTIES={
    {id='easy',bpm=72,perfect=8,good=15,gap=4,opening=4,hp=5},
    {id='normal',bpm=96,perfect=5,good=10,gap=3,opening=2,hp=4},
    {id='hard',bpm=120,perfect=3,good=7,gap=2,opening=2,hp=3},
}
-- 同一张表登记所有怪物的等级、速度和普通/困难招式；简单统一单击。
R.MONSTERS={
    bug={level=1,tempo=0,normal={'strike'},hard={'strike','double','feint'}},
    antlion={level=2,tempo=2,normal={'strike','double'},hard={'double','feint','strike'}},
    bird={level=3,tempo=6,normal={'double','strike'},hard={'double','feint','triple'}},
    pink_bug={level=2,tempo=4,normal={'strike','double'},hard={'strike','feint','double'}},
    amiabura={level=2,tempo=-2,normal={'double','strike'},hard={'double','strike','feint'}},
    cream={level=2,tempo=-4,normal={'strike','double'},hard={'strike','feint','triple'}},
    mimic_rabbit={level=3,tempo=8,normal={'strike','double'},hard={'double','feint','triple'}},
}
function R.difficulty(value)
    local n=tonumber(value)
    return n and n%1==0 and n>=1 and n<=3 and n or 1
end
function R.grade(offset,difficulty)
    local d=R.DIFFICULTIES[R.difficulty(difficulty)]
    local delta=math.abs(offset)
    return delta<=d.perfect and 'perfect' or delta<=d.good and 'good' or 'miss'
end
function R.new(id,difficulty,stage,bonus)
    local self=setmetatable({profile=assert(R.MONSTERS[id]),difficulty=R.difficulty(difficulty),clock=0,move_index=0},R)
    self.config={}
    for k,v in pairs(R.DIFFICULTIES[self.difficulty]) do self.config[k]=v end
    self.config.perfect=self.config.perfect+(bonus or 0)
    self.config.good=self.config.good+(bonus or 0)
    self.period=math.floor(3600/(self.config.bpm+self.profile.tempo+(stage==2 and 6 or 0))+.5)
    self.bpm=math.floor(3600/self.period+.5)
    self.pattern=self.difficulty==1 and {'strike'} or self.profile[self.difficulty==2 and 'normal' or 'hard']
    self:next_move(self.config.opening*self.period)
    return self
end
function R:next_move(at)
    self.move_index=self.move_index%#self.pattern+1
    self.move=self.pattern[self.move_index]
    self.remaining=self.move=='triple' and 3 or self.move=='double' and 2 or 1
    self.at,self.attempted,self.judged=at,false,false
end
function R:warning()
    return self.clock>=self.at-self.period and self.clock<=self.at+self.config.good
end
function R:telegraph()
    -- 连击的下一招从上一击拍点开始预告，不等上一击的晚按窗口结束。
    local at=self.at+(self.remaining>1 and self.clock>=self.at and self.period or 0)
    if self.clock>=at-self.period and self.clock<at then return at end
end
function R:step(dodge)
    self.clock=self.clock+1
    local event={beat=self.clock%self.period==0,
        warning=self.clock==self.at-self.period or self.clock==self.at and self.remaining>1,
        strike=self.clock==self.at and self.move~='feint',feint=self.clock==self.at and self.move=='feint'}
    -- 每次预兆只有一次判定机会。提前乱按不会在窗口内自动补判。
    if dodge and self:warning() and not self.attempted then
        self.attempted=true
        if self.move~='feint' then
            local delta=math.abs(self.clock-self.at)
            local grade=delta<=self.config.perfect and 'perfect' or delta<=self.config.good and 'good' or 'miss'
            if grade~='miss' then self.judged=true; event.grade=grade
            else event.early=true end
        end
    end
    -- 给晚按留完窗口，再结算没躲；最后一帧仍可成功。
    if self.clock>self.at+self.config.good then
        if not self.judged and self.move~='feint' then event.grade='miss' end
        if self.remaining>1 then
            self.remaining=self.remaining-1
            self.at,self.attempted,self.judged=self.at+self.period,false,false
        else self:next_move(self.at+self.config.gap*self.period) end
    end
    return event
end
return R

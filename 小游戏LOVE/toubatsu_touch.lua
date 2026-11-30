-- 在画布内显示；网站外部覆盖层若发方向键/X，同样走现有键盘入口。
local UI,L=require('ui'),require('lang')
local M={buttons={
    {key='left',label='←'}, {key='right',label='→'}, {key='b',label='B'},
    {key='a',label='A'}, {key='down',label='rpg.cmd.escape'},
}}
function M.key(x,y,sw,sh)
    local scale=math.min(sw/UI.W,sh/UI.H)
    x=(x-(sw-UI.W*scale)/2)/scale
    y=(y-(sh-UI.H*scale)/2)/scale
    if y<443 or y>475 then return end
    for i,b in ipairs(M.buttons) do
        local left=24+(i-1)*136
        if x>=left and x<=left+128 then return b.key end
    end
end
function M.draw()
    for i,b in ipairs(M.buttons) do
        local x=24+(i-1)*136
        love.graphics.setColor(.98,.94,.83,.98); love.graphics.rectangle('fill',x,443,128,32,5)
        love.graphics.setColor(.65,.57,.42); love.graphics.rectangle('line',x,443,128,32,5)
        UI.fit(b.label:find('.',1,true) and L(b.label) or b.label,x+8,449,1,nil,112,'center')
    end
end
return M

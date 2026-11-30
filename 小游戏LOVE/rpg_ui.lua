local UI,L,R,Tex=require('ui'),require('lang'),require('rpg'),require('textures')
local V={colours={{1,.7,.65},{1,.86,.55},{.7,.84,1},{.72,1,.76},{.9,.75,1}}}
function V.icon(kind,x,y,size)
 local i=1; for n,k in ipairs(R.KINDS) do if kind==k then i=n end end
 love.graphics.push('all'); love.graphics.translate(x,y); love.graphics.scale(size/20)
 love.graphics.setLineWidth(2); love.graphics.setColor(V.colours[i])
 if kind=='stamina' then
  love.graphics.circle('fill',-4,-3,5); love.graphics.circle('fill',4,-3,5); love.graphics.polygon('fill',-9,-2,9,-2,0,10)
 elseif kind=='attack' then love.graphics.line(-7,8,7,-8); love.graphics.line(-7,-1,1,6); love.graphics.circle('fill',8,-9,2)
 elseif kind=='defense' then love.graphics.polygon('fill',-9,-8,9,-8,7,4,0,10,-7,4)
 elseif kind=='speed' then love.graphics.polygon('fill',-8,-9,8,-3,-1,1,8,8,-8,3,0,-1)
 else love.graphics.circle('fill',-4,-3,6); love.graphics.circle('fill',4,-3,6); love.graphics.rectangle('fill',-6,-3,12,9); love.graphics.setColor(UI.C.ink); love.graphics.line(0,-8,0,8) end
 love.graphics.pop()
end
function V.book(kind,tier,read,x,y,size)
 local im=V.book_image
 if not im then im=Tex.image('assets/rpg/book_base.png');V.book_image=im end
 if not im then return end -- 元数据只读一次，掌机状态页不逐格反复读取 SD 卡。
 local tint=V.colours[({stamina=1,attack=2,defense=3,speed=4,intellect=5})[kind]]
 love.graphics.push('all'); love.graphics.setColor(read and tint[1] or .62,read and tint[2] or .62,read and tint[3] or .62)
 Tex.draw(im,x,y,0,size/im:getWidth(),size/im:getWidth(),im:getWidth()/2,im:getHeight()/2)
 V.icon(kind,x,y-1,size*.25)
 for i=1,tier do love.graphics.setColor(read and UI.C.green or UI.C.ink); love.graphics.circle('fill',x-7+(i-1)*7,y+size*.29,2) end
 love.graphics.pop()
end
function V.status(G,p)
 local s,a=R.state(p),R.attributes(p)
 UI.fit(L('rpg.level',s.level,40),88,86,1,nil,220,'left')
 UI.fit(s.level==40 and L('rpg.max') or L('rpg.xp',s.xp,R.XP[s.level]),350,86,1,nil,280,'right')
 love.graphics.setColor(.8,.78,.73); love.graphics.rectangle('fill',88,115,544,8,4)
 love.graphics.setColor(UI.C.green); love.graphics.rectangle('fill',88,115,544*(s.level==40 and 1 or s.xp/R.XP[s.level]),8,4)
 -- 2026-11-02 作者「状态栏看不懂」：每排写明名字、数值、作用和旧书进度
 for i,k in ipairs(R.KINDS) do
  local y=134+(i-1)*27; V.icon(k,100,y+9,19)
  UI.fit(L('rpg.attr.'..k),114,y,1,nil,76,'left')
  love.graphics.setColor(.8,.78,.73); love.graphics.rectangle('fill',192,y+4,100,12,5)
  love.graphics.setColor(V.colours[i]); love.graphics.rectangle('fill',192,y+4,100*math.min(1,a[k]/(k=='stamina' and 190 or 100)),12,5)
  UI.fit(tostring(math.floor(a[k])),296,y,1,nil,40,'right')
  UI.fit(L('rpg.attr_desc.'..k),348,y,1,nil,186,'left')
  UI.fit(L('rpg.books_read',s.books[k]),542,y,1,nil,90,'right')
 end
 UI.fit(L('rpg.read_grid'),88,268,1,nil,544,'center')
end
return V

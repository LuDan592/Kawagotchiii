local R,L,UI,Sfx,V=require('rpg'),require('lang'),require('ui'),require('sfx'),require('rpg_ui')
local Shop={}; Shop.__index=Shop
function Shop.new(G,f,p,done,save)
 return setmetatable({id='rpg_shop',G=G,f=f,p=p,done=done,save=save,kind=1,tier=1},Shop)
end
function Shop:update(inp)
 if inp.b then self.done(); Sfx.play('back'); return end
 if inp.up then self.tier=(self.tier-2)%4+1; self.note=nil;Sfx.play('move') end
 if inp.down then self.tier=self.tier%4+1; self.note=nil;Sfx.play('move') end
 if inp.left or inp.right then
  if self.tier==4 then self.kind=self.kind<=3 and 4 or 1
  else self.kind=(self.kind-1+(inp.left and -1 or 1))%5+1 end
  self.note=nil;Sfx.play('move')
 end
 if inp.a then
  local ok,key
  if self.tier==4 then ok,key=R.supply(self.f,self.p,self.kind<=3 and 'nap' or 'patch')
  else ok,key=R.buy(self.f,self.p,R.BOOKS[(self.kind-1)*3+self.tier]) end
  self.note=key; Sfx.play(ok and 'purchase' or 'wrong'); if ok and self.save then self.save() end
 end
end
function Shop:draw()
 require('backdrop').draw_image(self.G.img.bg_picnic)
 UI.panel(14,12,692,456,.98)
 UI.fit(L('rpg.shop.title',L.line(self.p.char,'name')),28,22,2,nil,664,'center')
 UI.fit(L('rpg.shop.wallet',R.wallet(self.f,self.p).coins),28,60,1,nil,664,'center')
 local s,b=R.state(self.p),R.bonuses(self.p)
 for i,k in ipairs(R.KINDS) do
  local x=28+(i-1)*136
  V.icon(k,x+60,105,25)
  UI.fit(L('rpg.attr.'..k),x,124,1,nil,128,'center')
  UI.fit('+'..b[k],x,150,1,UI.C.green,128,'center')
  for tier=1,3 do
   local y=199+(tier-1)*47
   if i==self.kind and tier==self.tier then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x,y-9,128,42,5) end
   local book=R.BOOKS[(i-1)*3+tier]
   V.book(k,tier,tier<=s.books[k],x+25,y+9,34)
   UI.fit(tier<=s.books[k] and L('rpg.book.owned') or L('price',book.price),x+48,y-1,1,nil,76,'center')
  end
 end
 for i,id in ipairs({'nap','patch'}) do
  local x=i==1 and 30 or 366; local selected=self.tier==4 and (self.kind<=3 and i==1 or self.kind>3 and i==2)
  if selected then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',x,339,322,29,5) end
  UI.fit(L('rpg.supply.'..id,i==1 and 8 or 4),x+8,342,1,nil,306,'center')
 end
 local key=self.tier==4 and (self.kind<=3 and 'rpg.nap_help' or 'rpg.patch_help') or 'rpg.book.'..R.KINDS[self.kind]
 UI.fit(self.tier<=3 and L(key)..' · '..L('rpg.tier.'..self.tier) or L(key),30,378,2,nil,660,'center')
 UI.fit(L(self.note or 'rpg.book.help'),30,414,1,nil,660,'center')
 UI.fit(L('rpg.shop.controls'),30,442,1,nil,660,'center')
end
return Shop

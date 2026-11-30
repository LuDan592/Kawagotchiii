local Pantry, Foods, L = require('pantry'), require('foods'), require('lang')
local UI, Sfx, Textures = require('ui'), require('sfx'), require('textures')
local Shop = {}; Shop.__index = Shop
function Shop.new(c, id)
    return setmetatable({ id='food_shop', ctx=c, shop=id, sel=1, list=Pantry.catalog(id) }, Shop)
end
function Shop:update(inp)
    local c = self.ctx
    if inp.b then c.back(self.shop); Sfx.play('back'); return end
    if #self.list == 0 then return end
    if inp.up then self.sel=(self.sel-2)%#self.list+1; self.note=nil; Sfx.play('move') end
    if inp.down then self.sel=self.sel%#self.list+1; self.note=nil; Sfx.play('move') end
    if inp.a then
        local food = self.list[self.sel]
        local ok, key = Pantry.buy(c.family(), c.pet(), self.shop, food.id)
        self.note = ok and L(key, L(food.name)) or L(key)
        Sfx.play(ok and 'purchase' or 'no_money')
        if ok then c.save() end
    end
end
function Shop:draw()
    local c, family, pet = self.ctx, self.ctx.family(), self.ctx.pet()
    require('backdrop').draw_image(c.G.img[self.shop == 'cafe' and 'bg_cafe' or 'bg_ramen'])
    UI.panel(20,16,680,322,.98)
    UI.fit(L('pantry.shop.'..self.shop),36,29,2,nil,648,'center')
    UI.fit(L('pantry.wallet',L.line(pet.char,'name'),pet.coins),36,68,1,nil,648,'right')
    for i, food in ipairs(self.list) do
        local y=101+(i-1)*47
        if i == self.sel then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle('fill',32,y-4,656,43,7) end
        local icon=Foods.icon(food)
        if icon then
            local scale=math.min(38/icon:getWidth(),34/icon:getHeight())
            love.graphics.setColor(1,1,1)
            Textures.draw(icon,60,y+16,0,scale,scale,icon:getWidth()/2,icon:getHeight()/2)
        end
        UI.fit(L(food.name),88,y+2,2,nil,260,'left')
        UI.fit(L('pantry.count',Pantry.count(family,food.id)),356,y+8,1,nil,140,'right')
        UI.fit(food.cost==0 and L('pantry.free_take') or L('price',food.cost),512,y+8,1,nil,160,'right')
    end
    UI.fit(self.note or L('pantry.shop_help'),34,302,1,nil,652,'center')
    require('cast').draw(self.shop=='cafe' and 'rakko' or 'ramen_yoroi',605,438,nil,nil,.55)
    UI.panel(20,442,680,30,.97)
    UI.fit(L('pantry.controls'),32,445,1,nil,656,'center')
end
return Shop

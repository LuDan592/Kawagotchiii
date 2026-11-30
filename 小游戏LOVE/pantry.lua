-- 买回家的食物全家共用；付款只扣购买者的钱包，吃饭只扣库存。
local P = { LIMIT = 9999, SHOPS = {
    ramen = { 'bun', 'ramen', 'onigiri' },
    cafe = { 'dorayaki', 'pudding', 'hotcake', 'cake' },
} }
local known = {}
for _, ids in pairs(P.SHOPS) do for _, id in ipairs(ids) do known[id] = true end end
function P.valid(stock)
    if type(stock) ~= 'table' then return false end
    for id, n in pairs(stock) do
        if not known[id] or type(n) ~= 'number' or n ~= n or n < 0 or n > P.LIMIT or n % 1 ~= 0 then return false end
    end
    return true
end
function P.count(f, id) return f.pantry and f.pantry[id] or 0 end
function P.add(f, id, n)
    n = n or 1
    if not known[id] or type(n) ~= 'number' or n < 1 or n % 1 ~= 0 or n > P.LIMIT then return false end
    if P.count(f, id) + n > P.LIMIT then return false end
    f.pantry = f.pantry or {}; f.pantry[id] = P.count(f, id) + n
    return true
end
function P.owned(f)
    local list = {}
    for _, food in ipairs(require('foods').available()) do
        if P.count(f, food.id) > 0 then list[#list+1] = food end
    end
    return list
end
function P.catalog(shop)
    local list, Foods = {}, require('foods')
    for _, id in ipairs(P.SHOPS[shop] or {}) do
        local food = Foods[id]
        if food and Foods.ready(food) then list[#list+1] = food end
    end
    return list
end
function P.buy(f, pet, shop, id)
    local food
    for _, item in ipairs(P.catalog(shop)) do if item.id == id then food = item end end
    if not food then return false, 'pantry.unavailable' end
    if pet.sleeping then return false, 'pet.sleeping' end   -- 11-19：累了也能买外带（买东西不耗体力），只有睡着不行
    if P.count(f, id) >= P.LIMIT then return false, 'pantry.full' end
    if not require('economy').spend(pet, food.cost) then return false, 'pet.no_coins' end
    assert(P.add(f, id), 'Validated food must fit in pantry')
    return true, 'pantry.bought'
end
function P.take(f, id)
    local n = P.count(f,id)
    if n < 1 then return false end
    f.pantry[id] = n > 1 and n - 1 or nil
    return true
end
function P.eat(f, pet, food)
    if not food or P.count(f, food.id) < 1 then return false, 'pantry.empty_item' end
    local ok, key = require('pet').feed(pet, food)
    if ok then P.take(f, food.id) end
    return ok, key
end
return P

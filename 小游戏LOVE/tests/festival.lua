local Festival, Outfits, Pet, L = require("festival"), require("outfits"), require("pet"), require("lang")
local M = {}
M.__index = M
local expected = {
    halloween={
        {"ghost","mushroom","blackcat","devil","zombie","nurse"},
        {"ghost","mushroom","blackcat","zombie","nurse"},
        {"ghost","mushroom","blackcat","zombie","surgeon"},
    },
    christmas={
        {"gingerman","xmas2022","whitexmas","roastchicken"},
        {"gingerman","xmas2022","whitexmas","roastchicken"},
        {"gingerman","xmas2022","whitexmas"},
    },
    newyear={{"hakama"},{"hakama"},{"hakama"}},
    tanabata={{"tanabata"},{"tanabata"},{"tanabata"}},
}
-- g8 限定服装里标了 season 的也加进当天可穿（按登记了哪几只角色）
for _,o in ipairs(Outfits) do
    if o.season and expected[o.season] then
        for _,c in ipairs(o.chars) do table.insert(expected[o.season][c],o.id) end
    end
end
local decoration = {halloween="pumpkin,bats",christmas="lights,snow",newyear="red_charm",tanabata="stars,bamboo"}
local function sorted(t)
    local copy={}; for _,v in ipairs(t) do copy[#copy+1]=v end
    table.sort(copy); return table.concat(copy,",")
end
local function includes(t,id)
    for _,v in ipairs(t) do if v==id then return true end end
    return false
end
function M.prepare(path)
    assert(os.execute("mkdir -p '"..path:gsub("'","'\\''").."'") == 0,"Create festival capture directory")
end

-- 真实 PNG 编解码，保存在独立测试存档中并立即删除；永远不写 assets。
-- 即使给禁穿角色注入图片，chars 白名单也必须挡住上架和节日抽选。
function M.fixtures(G,log)
    local missing=0
    for char,c in ipairs(G.chars) do
        local before={}
        for _,o in ipairs(Outfits.for_char(char,c.outfit)) do before[o.id]=true end
        for _,o in ipairs(Outfits) do
            if not c.outfit[o.id] then
                assert(not before[o.id],"No image must mean no stock")
                local data=love.image.newImageData(c.file)
                local tint=({{0.9,0.62,0.75},{0.65,0.8,0.95},{0.95,0.8,0.4}})[char]
                data:mapPixel(function(x,y,r,g,b,a)
                    if y < data:getHeight()*0.45 then return r*tint[1],g*tint[2],b*tint[3],a end
                    return r,g,b,a
                end)
                local path="festival_fixture_"..char.."_"..o.id..".png"
                data:encode("png",path)
                c.outfit[o.id]=love.graphics.newImage(path)
                assert(love.filesystem.remove(path))
                missing=missing+1
            end
        end
    end
    log("temporary PNG fixtures="..missing.." (tinted base sprites, not final outfit art); missing-image stock=OK; assets untouched")
end

local function render(state)
    local g=love.graphics
    local canvas=g.newCanvas(720,480)
    local previous=g.getCanvas()
    g.push("all"); g.setCanvas(canvas); g.clear(0,0,0,0)
    state:draw("home")
    g.setCanvas(previous); g.pop()
    local data=canvas:newImageData()
    local count=0
    for y=58,135 do for x=635,710 do
        local _,_,_,a=data:getPixel(x,y)
        if a>0 then count=count+1 end
    end end
    return count,love.data.hash("sha256",data:getString())
end

function M.audit(G,log)
    local boundaries={
        {"2026-10-23",false},{"2026-10-24","halloween"},{"2026-10-31","halloween"},{"2026-11-01",false},
        {"2026-12-17",false},{"2026-12-18","christmas"},{"2026-12-25","christmas"},{"2026-12-26",false},
        {"2025-12-31",false},{"2026-01-01","newyear"},{"2026-01-07","newyear"},{"2026-01-08",false},
        {"2026-06-30",false},{"2026-07-01","tanabata"},{"2026-07-07","tanabata"},{"2026-07-08",false},
        {"2026-03-15",false},{"2026-02-30",false},{"2026-13-01",false},{"garbage",false},
    }
    for _,case in ipairs(boundaries) do
        local event=Festival.for_date(case[1]); assert((event and event.id or false)==case[2],case[1])
    end
    assert(Festival.date()==(os.getenv("CHII_DATE") or os.date("%Y-%m-%d")),"Machine-local date / CHII_DATE")
    local v3={devil={1},zombie={1,2,3},nurse={1,2},surgeon={3},tanabata={1,2,3},whitexmas={1,2,3},
        prison={1,2,3},roastchicken={1,2},acorn={1,2,3},magical={1,2,3}}
    for _,o in ipairs(Outfits) do
        if v3[o.id] then
            assert(sorted(o.chars)==sorted(v3[o.id]) and o.price>=40 and o.price<=90,"v3 metadata "..o.id)
            v3[o.id]=nil
        end
        for _,char in ipairs(o.chars) do
            for _,lang in ipairs(L.order) do assert(L.strings[lang][Outfits.key(o,char)],"Outfit translation") end
        end
    end
    assert(next(v3)==nil,"All ten v3 outfits")
    assert(L.strings.zh["outfit.tanabata.1"]=="彦星装" and L.strings.zh["outfit.tanabata.2"]=="彦星装"
        and L.strings.zh["outfit.tanabata.3"]=="織姫装")
    for _,id in ipairs({"prison","acorn","magical","pajama"}) do assert(not Festival.is_outfit(id)) end
    for _,event in ipairs(Festival.events) do
        local date=string.format("2026-%02d-%02d",event.month,event.first)
        local state=Festival.new(); state:sync(G.chars,date)
        assert(table.concat(state:decorations(),",")==decoration[event.id])
        for char=1,3 do
            local list=Festival.available(event,char,G.chars[char].outfit)
            assert(sorted(list)==sorted(expected[event.id][char]),event.id.." whitelist "..char)
            assert(#Festival.available(event,char,{})==0,"Missing images excluded")
            local p=Pet.new(char,0); p.wear="pajama"; p.wear_day="20260315"; p.owned.pajama=true
            assert(includes(list,state:wear_id(p)) and not p.owned[state.wear[char]],"Free without ownership")
            assert(p.wear=="pajama" and p.wear_day=="20260315","Ordinary wear preserved")
            local again=Festival.new(); again:sync(G.chars,date)
            assert(again.wear[char]==state.wear[char],"Same date after restart")
            assert(not state:sync(G.chars,date),"Do not reroll when returning home")
            for _,lang in ipairs(L.order) do
                local line=assert(L.strings[lang][state:line(char)])
                assert(#line>0)
                if char~=2 then assert(#line<32,"Chiikawa/Usagi use short cries") end
            end
        end
        local sleeping=Pet.new(2,0); sleeping.sleeping=true
        local roam={family={pets={Pet.new(1,0),sleeping,Pet.new(3,0)}},actors={{},{},{}}}
        state:greet(roam)
        assert(roam.actors[1].bubble and not roam.actors[2].bubble and roam.actors[3].bubble,"Do not wake sleepers")
        local missing=Festival.new(); missing:sync({{outfit={}},{outfit={}},{outfit={}}},date)
        assert(next(missing.wear)==nil,"No festival images means no borrowed wardrobe")
        local pixels,hash=render(state); assert(pixels>60,"Decoration actually rendered "..event.id)
        state.time=state.time+2
        local _,later=render(state)
        if event.id=="christmas" then assert(later~=hash,"Snow falls with time") end
        local saved=state.wear
        state:sync(G.chars,"2026-03-15")
        assert(next(state.wear)==nil and next(saved)~=nil and #state:decorations()==0 and not state:line(1))
        assert(render(state)==0,"No decorations outside festival")
    end
    -- 每天都用当日种子，样本中确实有不同抽选；允许相邻两天碰巧穿同款。
    local seen={}
    for day=24,31 do
        local state=Festival.new(); state:sync(G.chars,"2026-10-"..day); seen[state.wear[1]]=true
    end
    local n=0; for _ in pairs(seen) do n=n+1 end; assert(n>1,"Daily random choices")
    log("20 date/boundary/invalid cases; four festivals x three character whitelists; ten v3 prices/names/translations=OK")
    log("daily/restart-stable/free/ownership-preserved/missing-images/real decoration pixels/falling snow/three-language character lines=OK")
end

function M.new(ctx)
    M.audit(ctx.G,ctx.log)
    -- 节日配角饰品（g5）：数据/日期窗口/真实绘制；当天是节日就出配角总览图
    local NpcFest=require("tests.npc_festival")
    NpcFest.sheet(ctx.G,ctx.shots); NpcFest.audit(ctx.G,ctx.log)
    local state=ctx.G.festival
    local event=Festival.for_date(Festival.date())
    assert(state.day==Festival.date() and state.event==event,"Live date detection")
    for char,p in ipairs(ctx.family.pets) do
        assert(p.wear=="pajama" and next(p.owned)=="pajama" and p.coins==0)
        assert(ctx.wear_img(char)==ctx.G.chars[char].outfit[state:wear_id(p)],"Real render uses effective outfit")
        local bubble=ctx.G.roam.actors[char].bubble
        if event then
            assert(includes(expected[event.id][char],state.wear[char]))
            assert(bubble and bubble.key==state:line(char),"Entry greeting "..char)
        else assert(not bubble and not state.wear[char],"No festival greeting or free outfit in March") end
    end
    local self=setmetatable({ctx=ctx,n=0,areas={}},M)
    -- 记录真实场景 draw 路径，避免只测装饰数据而漏接家里或外出。
    local draw=state.draw
    state.draw=function(s,area) self.areas[area]=true; return draw(s,area) end
    return self
end

function M:before()
    self.n=self.n+1
    local ctx=self.ctx
    if self.n==40 then ctx.outing()
    elseif self.n==70 or self.n==100 or self.n==130 then
        local char=(self.n-70)/30+1
        local shop=ctx.shop(char)
        local seen={}
        for _,option in ipairs(shop.opts) do
            if option.outfit then
                seen[option.outfit]=true
                assert(option.festival==Festival.is_outfit(option.outfit),"Live shop badge")
            end
        end
        local function has(id) return seen[id]==true end
        assert(has("devil")== (char==1) and has("nurse")== (char~=3) and has("surgeon")== (char==3))
        assert(has("roastchicken")== (char~=3),"Canonical v3 stock")
        -- 选中节日款，截图能看到标签；不实际购买。
        for i,option in ipairs(shop.opts) do
            if option.festival then ctx.select(i); break end
        end
    elseif self.n==160 then
        ctx.home()
        for char=1,3 do
            if ctx.G.festival.event then assert(ctx.G.roam.actors[char].bubble.key==ctx.G.festival:line(char)) end
        end
    end
end

function M:after_draw()
    local ctx=self.ctx
    local names={[1]="home",[30]="home_later",[41]="outing",[71]="shop_chiikawa",[101]="shop_hachiware",[131]="shop_usagi",[161]="home_return"}
    if names[self.n] then ctx.shot(names[self.n]) end
    if self.n~=170 then return end
    assert(self.areas.home and self.areas.map and self.areas.shop,"Real home/outing/place decoration hooks")
    -- 真正走刷新路径跨午夜，包含节日前/节日中/节日后/跨年；在外出中也立即生效。
    local date=Festival.date
    for _,day in ipairs({"2026-10-24","2026-10-25","2026-11-01","2026-12-25","2026-12-26","2027-01-01","2027-01-08","2027-07-07","2027-07-08"}) do
        Festival.date=function() return day end
        ctx.tick(0)
        assert(ctx.G.festival.day==day,"Live midnight rollover")
        for char,p in ipairs(ctx.family.pets) do
            local id=ctx.G.festival:wear_id(p)
            if ctx.G.festival.event then assert(ctx.G.festival.wear[char] and not p.owned[ctx.G.festival.wear[char]])
            else assert(not id or p.owned[id],"End resumes owned-only ordinary wear") end
        end
    end
    Festival.date=date
    ctx.refresh()
    -- 节日也能正常付费买下，平日还能穿；福利不充当购买，不重复扣款。
    local shop=ctx.shop(1)
    local index,item
    for i,option in ipairs(shop.opts) do if option.outfit=="ghost" then index,item=i,Outfits[2] end end
    ctx.family.pets[1].coins=100
    local free=ctx.G.festival.wear[1]
    shop.opts[index][2]()
    assert(ctx.family.pets[1].coins==100-item.price and ctx.family.pets[2].coins==0 and ctx.family.pets[1].owned.ghost,"Live festive outfit purchase")
    if free then assert(ctx.G.festival.wear[1]==free,"Purchase does not reroll festival wardrobe") end
    -- 已买商品再选只换穿，不再次扣款。
    shop=ctx.shop(1); shop.opts[index][2]()
    assert(ctx.family.pets[1].coins==100-item.price,"Owned outfit does not charge twice")
    local loaded=ctx.reload()
    assert(loaded.pets[1].coins==100-item.price and loaded.pets[1].owned.ghost and loaded.pets[1].wear=="ghost")
    for _,p in ipairs(loaded.pets) do assert(p.festival==nil,"No borrowed outfits saved") end
    local p=loaded.pets[1]
    Pet.daily_wear(p,"20270315",{"ghost"},function() return 1 end)
    assert(p.wear=="ghost" and p.owned.ghost,"Purchased holiday outfit is wearable on an ordinary day")
    ctx.log("live "..Festival.date().." "..L.current..": effective wear/home-entry lines/shop badges/purchase/save-reload/midnight/end-restoration/home+outing rendering=OK")
    ctx.finish()
end
return M

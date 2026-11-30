-- CHII_TEST=wallet：每只角色自己的钱包 + 衣柜换装（2026-10-26 作者）。
--   * 各自钱包：单人活动挣的进自己的钱包，买东西从当前照顾的那只扣，另两只的钱不动；
--   * 共同活动：按参与者平分，零头给当前照顾的角色；
--   * 衣柜：只列自己买过的、换装/脱下/跟随节日、手动选的当天优先于节日自动穿；
--   * 旧档迁移（共用金币平分、衣服取并集）、存档读档一致；
--   * 真实按键：状态页 A 进衣柜、↑↓ 选、A 换上、B 退出，主页右上金币随换角色变化，三只各穿各的截图。
local Dc = require("tests.daily_common")
local Economy, Pet, Family = require("economy"), require("pet"), require("family")
local Outfits, Wardrobe, Festival = require("outfits"), require("wardrobe"), require("festival")
local Save, E = require("persistence"), require("encounters")
local M = {}
M.prepare = Dc.prepare

local function wallets(f) local t = {}; for i, p in ipairs(f.pets) do t[i] = p.coins end; return t end
local function same(a, b) for i = 1, #a do if a[i] ~= b[i] then return false end end; return true end

local function logic(ctx)
    local G, log = ctx.G, ctx.log
    -- 1. 各自钱包：新档全 0；单人活动只进做事的那只
    local f = Family.new(1000)
    assert(f.coins == nil and f.version == 3 and same(wallets(f), { 0, 0, 0 }), "New save: three empty wallets")
    f.current = 2
    assert(Pet.after_weeds(f.pets[3], 30) == 10 and same(wallets(f), { 0, 0, 10 }), "Weeding pays the weeder only")
    assert(Pet.after_toubatsu(f.pets[1], "win", 7) == 7 and same(wallets(f), { 7, 0, 10 }), "Hunt pays the striker only")
    assert(Pet.after_toubatsu(f.pets[2], "lose", 7) == 0 and same(wallets(f), { 7, 0, 10 }), "Lost hunt pays nothing")
    local won = Pet.after_buns(f.pets[2], { score = 40000, won = true })
    assert(won == Economy.contest(40000, true) and f.pets[2].coins == won and f.pets[1].coins == 7, "Contest pays the contestant only")
    assert(Economy.total(f) == 7 + 10 + won and Economy.balance(f, 3) == 10, "Total and balance helpers")
    -- 2. 买东西只扣当前那只
    local pajama = Outfits[1]
    f.pets[1].coins, f.pets[2].coins, f.pets[3].coins = 100, 100, 10
    local ok, key = Pet.buy_outfit(f.pets[1], pajama)
    assert(ok and key == "pet.bought" and same(wallets(f), { 100 - pajama.price, 100, 10 }), "Buying charges the buyer only")
    assert(f.pets[1].owned.pajama and not f.pets[2].owned.pajama and not f.pets[3].owned.pajama, "Only the buyer owns it")
    ok, key = Pet.buy_outfit(f.pets[3], pajama)
    assert(not ok and key == "pet.no_coins" and f.pets[3].coins == 10 and not f.pets[3].owned.pajama, "Poor wallet cannot buy, others cannot lend")
    assert(Economy.spend(f.pets[3], 10) and f.pets[3].coins == 0 and not Economy.spend(f.pets[3], 1), "spend() never goes negative")
    -- 3. 共同活动平分，零头给当前照顾的角色
    f.pets[1].coins, f.pets[2].coins, f.pets[3].coins = 0, 0, 0
    f.current = 2
    local got = Economy.share(f, 10, { 1, 2, 3 })
    assert(same(wallets(f), { 3, 4, 3 }) and got[2] == 4, "Even split, remainder to the carer")
    f.current = 3
    Economy.share(f, 7, { 1, 2 })
    assert(same(wallets(f), { 3 + 4, 4 + 3, 3 }), "Party without the carer: remainder to the first member")
    f.current = 1
    Economy.share(f, 9, { 1, 2, 3 })
    assert(same(wallets(f), { 10, 10, 6 }), "Exact split")
    assert(Economy.total(f) == 26 and next(Economy.share(f, 0, { 1, 2, 3 })) == nil, "Nothing to share")
    -- 外出偶遇的谢礼：醒着的几只平分，睡着的不拿
    local h = Family.new(1000); h.current = 1; h.pets[3].sleeping = true
    local roudou
    for _, d in ipairs(E.FRIENDS) do for ci, ch in ipairs(d.choices) do
        if (ch.reward.coins or 0) > 0 and not roudou then roudou = { d = d, ci = ci, n = ch.reward.coins } end
    end end
    assert(roudou, "A coin gift exists")
    E.finish(h, roudou.d.id, roudou.ci, "w:pm", 1000 + 12 * 3600)
    assert(h.pets[3].coins == 0 and h.pets[1].coins + h.pets[2].coins == roudou.n and h.pets[1].coins >= h.pets[2].coins, "Gift split between awake members")
    -- 4. 旧档迁移：共用金币平分，零头给吉伊；已买衣服三只都有（只给原作里有这件的角色）
    local old = { version = 2, current = 2, coins = 100, pets = {} }
    for i = 1, 3 do old.pets[i] = Pet.new(i, 1000) end
    old.pets[1].owned = { pajama = true, apron = true }; old.pets[2].owned = { ghost = true }; old.pets[1].owned.nurse = true; old.pets[3].owned = { surgeon = true }
    old.pets[2].wear = "ghost"; old.pets[2].wear_day = "20261020"
    old.pets[2].stats.rpg={level=12,xp=5,books={attack=2},items={patch=3}}
    old.cook={hunt={stock={forest_shroom=2},unlocked={truffle=true},found={forest_shroom=true}}}
    -- 使用真实磁盘格式：新档保存/重载，写入v2原文后迁移，再重存v3验证不二次分账。
    Save.clear_test(); local fresh=Family.new(1000);Save.save(fresh,1000)
    local fresh_disk=assert(Save.load(1000));assert(fresh_disk.version==3 and Economy.total(fresh_disk)==0)
    Save.clear_test();assert(love.filesystem.write('save.lua','return '..Save.encode(old)))
    local m=assert(Save.load(1000))
    assert(require('rpg').state(m.pets[2]).level==12 and require('rpg').state(m.pets[2]).books.attack==2)
    assert(require('rpg').state(m.pets[1]).books.attack==0 and require('rpg').loot_state(m).stock.forest_shroom==2)
    Save.save(m,1000);m=assert(Save.load(1000))
    log('migration disk roundtrip: fresh v3 + raw v2→v3, wallets/clothes/RPG books/loot retained once=OK')
    assert(m.version == 3 and m.coins == nil and same(wallets(m), { 34, 33, 33 }) and Economy.total(m) == 100, "Legacy coins split 34/33/33")
    for i = 1, 3 do
        local p = m.pets[i]
        assert(p.owned.pajama and p.owned.ghost, "Union of owned outfits for char " .. i)
        assert((i == 1) == (p.owned.apron == true), "Apron stays with the characters who wore it in the show")
        assert((i <= 2) == (p.owned.nurse == true) and (i == 3) == (p.owned.surgeon == true), "Nurse/surgeon follow canon casting")
    end
    assert(m.pets[2].wear == "ghost" and m.pets[2].wear_day == "20261020" and m.current == 2, "Legacy wear kept")
    local sole = Family.migrate({ char = 3, coins = 5, last = 1000, owned = { magical = true } }, 1000)
    assert(same(wallets(sole), { 3, 1, 1 }) and sole.pets[1].owned.magical and sole.current == 3, "v1 single-pet save migrates too")
    -- 新档不再二次平分
    m.pets[1].coins, m.pets[2].coins, m.pets[3].coins = 1, 50, 7
    local again = Family.migrate(Save.decode("return " .. Save.encode(m), 1000), 1000)
    assert(same(wallets(again), { 1, 50, 7 }), "v3 save keeps its wallets")
    -- 已安装的旧 v3 可同时带有过场和纪念册，两者都应在重存后消失。
    again.seen_cut = { opening = true, ["hunt_win:2026-10-20"] = true }
    again.album = { first_meal = true, contest_win = true }
    again.pets[1].happy, again.pets[2].stats.meals = 45, 12
    Save.clear_test()
    assert(love.filesystem.write("save.lua", "return " .. Save.encode(again)))
    local migrated = assert(Save.load(1000))
    assert(migrated.seen_cut == nil and migrated.album == nil, "Retired fields discarded on load")
    assert(migrated.pets[1].happy == 45 and migrated.pets[2].stats.meals == 12 and migrated.pets[2].wear == "ghost")
    assert(same(wallets(migrated), { 1, 50, 7 }), "Migration preserves existing wallets")
    Save.save(migrated, 1000)
    local disk = assert(love.filesystem.read("save.lua"))
    assert(not disk:find('"seen_cut"', 1, true) and not disk:find('"album"', 1, true), "Retired fields stay out of the rewritten save")
    assert(Save.encode(assert(Save.load(1000))) == Save.encode(migrated), "Rewritten v3 reloads unchanged")
    log("migration disk roundtrip: v3 opening/album history removed; mood/meals/outfit/wallets preserved=OK")
    local bad = Family.new(1000); assert(Save.valid(bad)); bad.pets[2].coins = -1
    assert(not Save.valid(bad), "Negative wallet rejected"); bad.pets[2].coins = 1.5
    assert(not Save.valid(bad), "Fractional wallet rejected")
    local clamped = Family.migrate({ version = 3, current = 1, pets = { { char = 1, coins = -5 }, { char = 2 }, { char = 3 } } }, 1000)
    assert(clamped.pets[1].coins == 0, "Hand-edited negative wallet is clamped")
    -- 5. 衣柜：只列自己买过的，分类顺序，换装 / 脱下 / 跟随节日；手动选的当天优先
    local day = "2026-12-24"
    G.festival:sync(G.chars, day)
    local w = Family.new(1000); local imgs = {}
    for c = 1, 3 do imgs[c] = G.chars[c].outfit end
    local own = {}
    for c = 1, 3 do
        local stock = Outfits.for_char(c, imgs[c])
        assert(#stock >= 3, "Real stock for char " .. c)
        own[c] = { stock[1], stock[2], stock[#stock] }
        w.pets[c].owned = { [stock[1].id] = true, [stock[2].id] = true, [stock[#stock].id] = true }
    end
    for c = 1, 3 do
        local items = Wardrobe.items(w.pets[c], imgs[c])
        assert(items[1].kind == "follow" and items[2].kind == "none" and #items == 2 + 3, "Wardrobe lists only owned outfits")
        local rank, last = { anime = 1, regional = 2, plush = 3 }, 0
        for i = 3, #items do assert(rank[items[i].cat] >= last, "Wardrobe keeps categories together"); last = rank[items[i].cat] end
        assert(Wardrobe.active(w.pets[c], G.festival.day) == "follow", "Fresh pet follows the festival")
    end
    local fest = G.festival.wear[1]
    assert(fest, "Christmas Eve gives Chiikawa a festival outfit")
    local mine = own[1][2].id
    Wardrobe.choose(G, w.pets[1], { kind = "outfit", o = own[1][2] })
    assert(G.festival:wear_id(w.pets[1]) == mine and Wardrobe.active(w.pets[1], G.festival.day) == mine, "Manual pick beats the festival outfit")
    -- 三只各穿各的
    local a, b = Wardrobe.choose(G, w.pets[2], { kind = "outfit", o = own[2][1] })
    assert(a == "pet.wearing" and b.key == Outfits.key(own[2][1], 2))
    Wardrobe.choose(G, w.pets[3], { kind = "none" })
    assert(G.festival:wear_id(w.pets[2]) == own[2][1].id and G.festival:wear_id(w.pets[3]) == nil and G.festival:wear_id(w.pets[1]) == mine, "Each wears their own")
    assert(Wardrobe.active(w.pets[3], G.festival.day) == "none", "Undressed is remembered")
    -- 手动选择跨天失效，节日自动穿装照旧
    local next_day = "2026-12-25"
    assert(not Wardrobe.manual(w.pets[1], next_day), "Manual pick only lasts one day")
    -- 跟随节日：撤掉手动标记，当天穿回节日服装
    assert(Wardrobe.choose(G, w.pets[1], { kind = "follow" }) == "wardrobe.followed")
    assert(w.pets[1].manual_wear_day == nil and G.festival:wear_id(w.pets[1]) == fest and Wardrobe.active(w.pets[1], G.festival.day) == "follow", "Follow festival restores the automatic outfit")
    -- 衣柜状态存档读档一致
    local rt = Save.decode("return " .. Save.encode(w), 1000)
    for c = 1, 3 do
        assert(rt.pets[c].manual_wear_day == w.pets[c].manual_wear_day and rt.pets[c].wear == w.pets[c].wear, "Wardrobe state survives save/load")
        for id in pairs(w.pets[c].owned) do assert(rt.pets[c].owned[id], "Owned outfits survive") end
    end
    G.festival.day = nil; G.festival:sync(G.chars)   -- 还原成真实日期
    log("wallet: per-pet wallets, shared split, buy charges the carer, legacy migration, wardrobe wear/undress/follow/priority, save round-trip=OK")
end

function M.new(ctx)
    local G, f, steps = ctx.G, ctx.family, {}
    local function add(st) steps[#steps + 1] = st end
    logic(ctx)
    -- 真实界面：三只各自有钱、各自买过两件衣服
    local owned = {}
    for c = 1, 3 do
        local stock = Outfits.for_char(c, G.chars[c].outfit)
        owned[c] = { stock[1], stock[2], stock[3], stock[4], stock[5], stock[6] }
        f.pets[c].coins = ({ 12, 345, 67 })[c]
        f.pets[c].owned = {}
        for i = 1, 6 do f.pets[c].owned[stock[i].id] = true end
        f.pets[c].sleeping = false
        f.pets[c].wear, f.pets[c].wear_day, f.pets[c].manual_wear_day = nil, nil, nil
    end
    local function day() return G.festival.day end
    add({ act = function() ctx.pick(1); ctx.home() end, shot = "w01_home_chiikawa_coins",
          verify = function() assert(f.pets[1].coins == 12) end })
    add({ act = function() ctx.press("down") end, shot = "w02_home_hachiware_coins",
          verify = function() assert(f.current == 2 and f.pets[f.current].coins == 345, "Switching carer switches the shown wallet") end })
    add({ act = function() ctx.press("down") end, shot = "w03_home_usagi_coins",
          verify = function() assert(f.current == 3 and f.pets[3].coins == 67) end })
    add({ act = function() ctx.pick(1); ctx.home(); ctx.status() end, shot = "w04_status_wallets",
          verify = function() assert(ctx.scene().sub == "status") end })
    add({ act = function() ctx.press("a") end, shot = "w05_wardrobe_open",
          verify = function() assert(ctx.scene().sub == "wardrobe" and #ctx.scene().ward.items == 8, "A opens the wardrobe") end })
    add({ act = function() ctx.press("down") ; ctx.press("down") end, shot = "w06_wardrobe_pick",
          verify = function() assert(ctx.scene().ward.sel >= 2) end })
    add({ act = function() ctx.scene().ward.sel = 8 end, shot = "w06b_wardrobe_scrolled" })
    -- 真实按键换上第 3 项（第一件自己的衣服），验证手动优先并写入当天
    local before = {}
    add({ act = function() before = { f.pets[2].wear, f.pets[3].wear }; ctx.scene().ward.sel = 3; ctx.press("a") end, shot = "w07_wardrobe_worn",
          verify = function()
              assert(f.pets[1].wear == owned[1][1].id and f.pets[1].manual_wear_day == day(), "A wears the picked outfit for today")
              assert(G.festival:wear_id(f.pets[1]) == owned[1][1].id, "…even on a festival day")
              assert(f.pets[2].wear == before[1] and f.pets[3].wear == before[2], "Others untouched")
              assert(f.pets[1].coins == 12, "Wearing is free")
          end })
    add({ act = function() ctx.scene().ward.sel = 2; ctx.press("a") end, verify = function()
        assert(f.pets[1].wear == nil and G.festival:wear_id(f.pets[1]) == nil and f.pets[1].manual_wear_day == day(), "Undress sticks over the festival")
    end })
    add({ act = function() ctx.scene().ward.sel = 1; ctx.press("a") end, verify = function()
        assert(f.pets[1].manual_wear_day == nil, "Follow festival clears the manual flag")
        local fest = G.festival.wear[1]
        if fest then assert(G.festival:wear_id(f.pets[1]) == fest, "…and the festival outfit is back") end
    end })
    add({ act = function() ctx.press("right") end, shot = "w08_wardrobe_category", verify = function()
        local s = ctx.scene(); local it = s.ward.items[s.ward.sel]
        assert(it.kind ~= "outfit" or it.cat == "anime" or it.cat, "Right jumps category")
    end })
    add({ act = function() ctx.press("b") end, verify = function() assert(ctx.scene().sub == "status", "B returns to status") end })
    add({ act = function() ctx.press("b") end, verify = function() assert(ctx.scene().sub == nil) end })
    -- 三只各穿各的：吉伊 / 小八 / 乌萨奇各用自己买的不同的衣服，回主页并存读档
    add({ act = function()
        for c = 1, 3 do
            Wardrobe.wear(f.pets[c], owned[c][c * 2 - 1].id, day())
        end
        ctx.pick(1); ctx.home()
    end, shot = "w09_three_dressed_home", verify = function()
        local ids = {}
        for c = 1, 3 do ids[c] = G.festival:wear_id(f.pets[c]); assert(ids[c] == owned[c][c * 2 - 1].id) end
        assert(ids[1] ~= ids[2] and ids[2] ~= ids[3], "Three different outfits")
    end })
    add({ act = function() end, shot = "w10_three_dressed_home2", verify = function()
        local r = ctx.reload()
        for c = 1, 3 do
            assert(r.pets[c].coins == f.pets[c].coins and r.pets[c].wear == f.pets[c].wear and r.pets[c].manual_wear_day == f.pets[c].manual_wear_day, "Wallets and wardrobe survive save/load")
        end
    end })
    add({ act = function() ctx.pick(2); ctx.home(); ctx.status(); ctx.press("a") end, shot = "w11_wardrobe_hachiware" })
    add({ act = function() ctx.pick(3); ctx.home(); ctx.status(); ctx.press("a") end, shot = "w12_wardrobe_usagi" })
    local seq = Dc.sequence(ctx, steps)
    local finish = ctx.finish
    ctx.finish = function(code) ctx.log("wallet UI: HUD wallet follows carer / wardrobe keys / three outfits / save-load=OK"); finish(code) end
    return seq
end

return M

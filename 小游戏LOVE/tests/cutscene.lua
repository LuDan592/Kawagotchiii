-- 删除过场后的回归，以及每日小目标、亲密度专项。
local M = {}
function M.run(ctx, log, finish)
    assert(not love.filesystem.getInfo("cutscene.lua"), "Removed comic player must not ship")
    assert(not love.filesystem.getInfo("assets/cut"), "Removed comic assets must not ship")
    -- 模拟 LÖVE 优先读取的旧存档目录仍留着开场图。
    local data = assert(love.filesystem.read("assets/bg_home.png"))
    assert(love.filesystem.createDirectory("assets/cut"))
    local made = {}
    for _, name in ipairs({ "open_1", "open_2", "open_3" }) do
        local path = "assets/cut/" .. name .. ".png"
        assert(love.filesystem.write(path, data)); made[#made + 1] = path
    end
    local ok, err = pcall(function()
        ctx.new_game()
        assert(ctx.scene().id == "home", "Choosing a language must go straight home even with old comic art")
        for _, p in ipairs(ctx.family().pets) do
            assert(p.happy == 80, "All three pets start with their usual mood")
        end
    end)
    for _, path in ipairs(made) do love.filesystem.remove(path) end
    love.filesystem.remove("assets/cut"); love.filesystem.remove("assets")
    assert(ok, err)
    -- 每日小目标（goals.lua）：同一天固定 3 个，按累计数差值算进度，完成只发一次，换天重抽，存档往返保留
    local Goals, Family = require("goals"), require("family")
    local f = Family.new(os.time())
    local a = Goals.progress(f, "2026-03-15"); assert(#a == 3, "3 goals")
    local again = Goals.progress(f, "2026-03-15"); for i = 1, 3 do assert(a[i].id == again[i].id, "Same goals same day") end
    local D; for _, d in ipairs(Goals.POOL) do if d.id == a[1].id then D = d end end
    f.pets[2].stats[D.stat] = (f.pets[2].stats[D.stat] or 0) + D.n
    local pet = f.pets[1]; local c0 = pet.coins
    local done = Goals.settle(f, "2026-03-15", pet)
    assert(done and done.id == D.id and pet.coins == c0 + D.coins, "Goal paid to current pet")
    assert(Goals.settle(f, "2026-03-15", pet) == nil and pet.coins == c0 + D.coins, "Paid only once")
    local back = Family.migrate(f, os.time())
    assert(back.goals and back.goals.day == "2026-03-15" and back.goals.list[1].paid, "Goals survive save/load")
    local b = Goals.progress(f, "2026-03-16"); assert(b[1].got == 0 and not b[1].entry.paid, "New day resets")
    -- 朋友亲密度（affinity.lua）：涨点、每日上限、升档只发一次奖励、跨档一次涨、存档往返、坏档过滤
    local Aff = require("affinity")
    local h = Family.new(os.time())
    assert(Aff.tier(h, "ode") == 0 and not Aff.known(h, "ode"), "Starts at zero")
    assert(Aff.gain(h, "nobody", 3, "2026-03-15") == 0 and not h.affinity.pts.nobody, "Unknown friend ignored")
    local c0 = h.pets[1].coins + h.pets[2].coins + h.pets[3].coins
    local m0 = (require("visits").state(h).items.mushroom or 0)
    local n1, up1 = Aff.gain(h, "ode", 3, "2026-03-15"); assert(n1 == 3 and up1 == nil and Aff.points(h, "ode") == 3, "Gain below tier 1")
    local n2, up2 = Aff.gain(h, "ode", 3, "2026-03-15"); assert(n2 == 3 and up2 == 1 and Aff.tier(h, "ode") == 1, "Reaches tier 1")
    local wallet = function() return h.pets[1].coins + h.pets[2].coins + h.pets[3].coins end
    assert(wallet() == c0, "Gift waits until the tier-up is shown")
    local n3 = Aff.gain(h, "ode", 3, "2026-03-15"); assert(n3 == 0, "Daily cap " .. Aff.DAILY_CAP)
    assert(wallet() == c0 and #h.affinity.news == 1, "No gift yet, one news")
    local n4, up4 = Aff.gain(h, "ode", 6, "2026-03-16"); assert(n4 == 6 and up4 == nil, "New day, still tier 1")
    n4, up4 = Aff.gain(h, "ode", 6, "2026-03-17"); assert(n4 == 6 and up4 == 2, "Another day, tier 2")
    assert(wallet() == c0 and #h.affinity.news == 2, "Two pending gifts")
    local hs = Family.migrate(h, os.time())   -- 存档往返用的副本（发奖前）
    local news = Aff.pop(h); assert(news.cast == "ode" and news.tier == 1 and wallet() == c0 + Aff.GIFT.ode[1].coins, "News in order, tier 1 paid on show")
    news = Aff.pop(h); assert(news.tier == 2 and Aff.pop(h) == nil, "News drained")
    assert(wallet() == c0 + Aff.GIFT.ode[1].coins + Aff.GIFT.ode[2].coins, "Tier 2 coins paid once")
    assert(require("visits").state(h).items.mushroom == m0 + 1, "Ode tier 2 also gives a mushroom")
    -- 一次涨过两档：两档回礼都发，各一次
    local k = Family.new(os.time()); k.affinity.pts.rakko = 15; k.affinity.got.rakko = 0
    local kc = k.pets[1].coins + k.pets[2].coins + k.pets[3].coins
    local _, upk = Aff.gain(k, "rakko", 5, "2026-03-15"); assert(upk == 2 and Aff.tier(k, "rakko") == 2 and k.affinity.got.rakko == 2, "Jumps two tiers")
    Aff.pop(k); Aff.pop(k); assert(k.pets[1].coins + k.pets[2].coins + k.pets[3].coins == kc + Aff.GIFT.rakko[1].coins + Aff.GIFT.rakko[2].coins, "Both gifts paid")
    -- 存档往返：点数、已发档位、当日上限、未展示的消息都保留，再涨不重发
    local back2 = Family.migrate(h, os.time()).affinity
    assert(back2.pts.ode == 18 and back2.got.ode == 2 and back2.today.ode == 6 and back2.day == "2026-03-17", "Affinity survives save")
    local r = hs; assert(#r.affinity.news == 2, "Pending news survive save")
    local r0 = r.pets[1].coins + r.pets[2].coins + r.pets[3].coins
    Aff.pop(r); Aff.pop(r); assert(r.pets[1].coins + r.pets[2].coins + r.pets[3].coins == r0 + Aff.GIFT.ode[1].coins + Aff.GIFT.ode[2].coins and Aff.pop(r) == nil, "Pending gifts paid after load, once")
    Aff.gain(r, "ode", 1, "2026-03-18"); Aff.pop(r); assert(r.pets[1].coins + r.pets[2].coins + r.pets[3].coins == r0 + Aff.GIFT.ode[1].coins + Aff.GIFT.ode[2].coins, "No gift repaid")
    -- 旧档没有 affinity、坏数据：都得到干净的空表
    local old = Family.migrate({ version = 3, current = 1, pets = {} }, os.time())
    assert(old == nil or next(old.affinity.pts) == nil, "Old save has no affinity")
    local bad = Aff.migrate({ pts = { ode = -5, rakko = "x", shisa = 7.9, fake = 9 }, got = { shisa = 9 }, news = { { cast = "ode", tier = 9 }, "x" } })
    assert(bad.pts.ode == nil and bad.pts.rakko == nil and bad.pts.fake == nil and bad.pts.shisa == 7 and bad.got.shisa == 1 and #bad.news == 0, "Bad data filtered")
    -- 真实涨点入口：来访结算（visits）、偶遇（encounters）
    local w = Family.new(os.time()); local Vv = require("visits")
    local st = Vv.state(w); st.day = "2026-03-15"; st.active = 1
    assert(Vv.finish(w, w.pets[1], "kurimanju", 1) and Aff.points(w, "kurimanju") == 4, "Visit adds points")
    assert(Vv.finish(w, w.pets[1], "gift", 1) and Aff.points(w, "pochette") == 4, "Gift visit counts for Pochette")
    local En = require("encounters")
    En.state(w, os.time()); local ef = En.finish(w, "ode", 1, nil, os.time(), 1)   -- 打招呼 → 第 1 个回复：亲密度 +4
    assert(ef and Aff.points(w, "ode") == 4, "Encounter adds points")
    local sc = Aff.show({ chars = {}, img = {} }, "ode", 1, function() end)
    assert(sc.id == "affinity_up"); sc:update({ a = true }); local closed = false
    sc = Aff.show({ chars = {}, img = {} }, "ode", 1, function() closed = true end)
    sc:update({ a = true }); assert(not closed, "Too early to skip")
    for _ = 1, math.ceil(Aff.MIN_SHOW * 60) + 1 do sc:update({}) end; sc:update({ a = true }); assert(closed, "A closes after MIN_SHOW (1.5s)")
    log("new game goes straight home with usual moods despite old comic art=OK; daily goals pick/progress/pay once/save/new day=OK; affinity gain/cap/tier once/jump/save/migrate=OK")
    finish(0)
end
return M

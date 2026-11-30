-- 朋友亲密度（2026-11-06；11-03 作者 批准「4 亲密度（只解锁对话/礼物，不做新小动作）」）。
-- 每位朋友一个数值（全家共用，因为朋友是和大家一起见的），来访互动、送吃的、一起做事会涨；
-- 分 4 档，每升一档解锁一句新台词 + 一次回礼（金币或已有的香菇）。回礼靠 got[cast] 记着已发到第几档，只发一次。
-- 不画新图、不做新动作：升档时弹一个小场景（朋友立绘 + 台词 + 回礼），台词可在「遇见过的朋友」里翻看。
local UI, L, Sfx = require("ui"), require("lang"), require("sfx")
local A = {}
A.__index = A

A.FRIENDS = { "pochette", "momonga", "kurimanju", "rakko", "shisa", "furuhonya", "ode", "roudou_yoroi" }
A.TIERS = { 6, 16, 30, 50 }          -- 到这些点数升到第 1–4 档
A.DAILY_CAP = 6                      -- 每位朋友每天最多涨 6 点，防止刷
-- 回礼：金币（全家三人平分）；奥德和栗子馒头第 2 档另送一朵香菇（已有物品 life.items.mushroom）
A.GIFT = {}
for _, c in ipairs(A.FRIENDS) do A.GIFT[c] = { { coins = 10 }, { coins = 15 }, { coins = 20 }, { coins = 30 } } end
A.GIFT.kurimanju[2].mushroom = 1
A.GIFT.ode[2].mushroom = 1

local function valid(cast) for _, c in ipairs(A.FRIENDS) do if c == cast then return true end end end
function A.state(f)
    local s = f.affinity
    if type(s) ~= "table" then s = {}; f.affinity = s end
    for _, k in ipairs({ "pts", "got", "today", "news" }) do if type(s[k]) ~= "table" then s[k] = {} end end
    return s
end
function A.points(f, cast) return math.floor(tonumber(A.state(f).pts[cast]) or 0) end
function A.tier_of(pts)
    local t = 0
    for i, need in ipairs(A.TIERS) do if pts >= need then t = i end end
    return t
end
function A.tier(f, cast) return A.tier_of(A.points(f, cast)) end
function A.known(f, cast) return A.points(f, cast) > 0 end
-- 下一档还差多少（满档返回 nil）
function A.next_need(f, cast)
    local t = A.tier(f, cast)
    return A.TIERS[t + 1] and (A.TIERS[t + 1] - A.points(f, cast)) or nil
end

-- 涨亲密度。day：当天日期字符串（每天上限用）。返回这次实际涨的点数、刚升到的档（没升档为 nil）。
function A.gain(f, cast, n, day)
    if not valid(cast) or (tonumber(n) or 0) <= 0 then return 0 end
    local s = A.state(f)
    day = day or os.date("%Y-%m-%d")
    if s.day ~= day then s.day, s.today = day, {} end
    local room = A.DAILY_CAP - (tonumber(s.today[cast]) or 0)
    n = math.min(n, math.max(0, room))
    if n <= 0 then return 0 end
    s.today[cast] = (tonumber(s.today[cast]) or 0) + n
    s.pts[cast] = A.points(f, cast) + n
    local top, tier = nil, A.tier(f, cast)
    for t = (tonumber(s.got[cast]) or 0) + 1, tier do
        -- 11-06：回礼不在涨点当下发（会混进买衣服/打工的记账），回到家展示升档时在 pop 里发
        s.got[cast] = t
        s.news[#s.news + 1] = { cast = cast, tier = t }
        top = t
    end
    return n, top
end

-- 取出一条没展示过的升档消息，同时发这一档的回礼（每条消息只取一次，所以只发一次；消息随存档保存，读档后照样发）
function A.pop(f)
    local s = A.state(f)
    local e = table.remove(s.news, 1)
    if e then
        local g = A.GIFT[e.cast] and A.GIFT[e.cast][e.tier]
        if g and g.coins then require("economy").share(f, g.coins) end
        if g and g.mushroom then
            local items = require("visits").state(f).items
            items.mushroom = (tonumber(items.mushroom) or 0) + g.mushroom
        end
    end
    return e
end

-- 存档读回：只认合法朋友、合法数字，档位不超过点数能到的
function A.migrate(saved)
    local s = { pts = {}, got = {}, today = {}, news = {} }
    if type(saved) ~= "table" then return s end
    if type(saved.day) == "string" and #saved.day <= 12 then s.day = saved.day end
    for _, c in ipairs(A.FRIENDS) do
        local p = type(saved.pts) == "table" and tonumber(saved.pts[c])
        if p and p == p and p > 0 and p < 1e6 then s.pts[c] = math.floor(p) end
        local g = type(saved.got) == "table" and tonumber(saved.got[c])
        if g and g >= 1 then s.got[c] = math.min(#A.TIERS, math.floor(g), A.tier_of(s.pts[c] or 0)) end
        local d = type(saved.today) == "table" and tonumber(saved.today[c])
        if d and d > 0 then s.today[c] = math.min(A.DAILY_CAP, math.floor(d)) end
    end
    if type(saved.news) == "table" then
        for _, e in ipairs(saved.news) do
            if type(e) == "table" and valid(e.cast) and A.GIFT[e.cast][tonumber(e.tier)] and #s.news < 12 then
                s.news[#s.news + 1] = { cast = e.cast, tier = math.floor(tonumber(e.tier)) }
            end
        end
    end
    return s
end

function A.line_key(cast, tier) return "aff." .. cast .. "." .. tier end
function A.gift_text(cast, tier)
    local g, parts = A.GIFT[cast][tier], {}
    if g.coins then parts[#parts + 1] = L("aff.gift.coins", g.coins) end
    if g.mushroom then parts[#parts + 1] = L("enc.item.mushroom", g.mushroom) end
    return table.concat(parts, L("enc.r.sep"))
end

-- 小心形：满的实心粉红，空的只描边。cx,cy 中心，r 半径
local function heart(cx, cy, r, full)
    local C = UI.C
    local function shape(mode)
        love.graphics.circle(mode, cx - r * 0.5, cy - r * 0.2, r * 0.55)
        love.graphics.circle(mode, cx + r * 0.5, cy - r * 0.2, r * 0.55)
        love.graphics.polygon(mode, cx - r * 1.02, cy, cx + r * 1.02, cy, cx, cy + r * 1.1)
    end
    if full then love.graphics.setColor(C.red or { 0.9, 0.3, 0.38 }); shape("fill")
    else love.graphics.setColor(1, 0.96, 0.94); shape("fill") end
    love.graphics.setColor(C.ink); love.graphics.setLineWidth(2)
    love.graphics.circle("line", cx - r * 0.5, cy - r * 0.2, r * 0.55)
    love.graphics.circle("line", cx + r * 0.5, cy - r * 0.2, r * 0.55)
    love.graphics.line(cx - r * 1.02, cy, cx, cy + r * 1.1, cx + r * 1.02, cy)
    -- 两个圆叠在一起的线不要穿过心里：用同色盖掉内侧的弧线
    love.graphics.setColor(full and (C.red or { 0.9, 0.3, 0.38 }) or { 1, 0.96, 0.94 })
    love.graphics.polygon("fill", cx - r * 0.85, cy - r * 0.2, cx + r * 0.85, cy - r * 0.2, cx, cy + r * 0.85)
    love.graphics.circle("fill", cx - r * 0.45, cy - r * 0.35, r * 0.4)
    love.graphics.circle("fill", cx + r * 0.45, cy - r * 0.35, r * 0.4)
    love.graphics.setColor(1, 1, 1, 1)
end
-- 一排 4 个心，水平居中在 cx
function A.draw_hearts(cx, cy, tier, r)
    r = r or 9
    local gap = r * 2.6
    for i = 1, #A.TIERS do heart(cx + (i - 2.5) * gap, cy, r, i <= tier) end
end

-- 升档场景：朋友站在右边，台词 + 回礼；A/B 关闭（至少 1.5 秒，防连按跳过）
A.MIN_SHOW = 1.5   -- 每次亲密度升档至少显示 1.5 秒。
function A.show(G, cast, tier, done)
    Sfx.play("festival_bell")
    return setmetatable({ id = "affinity_up", G = G, cast = cast, tier = tier, t = 0, done = done,
        update = A.show_update, draw = A.show_draw }, A)
end
function A.show_update(s, inp, dt)
    s.t = s.t + (dt or 1 / 60)
    if s.t > A.MIN_SHOW and (inp.a or inp.b) or s.t >= 12 then return s.done() end
end
function A.show_draw(s)
    local G, Cast = s.G, require("cast")
    local bg = G.img and (G.img.bg_home or G.img.bg_picnic)
    if bg then UI.image(bg, 360, 240) else love.graphics.setColor(0.96, 0.92, 0.84); love.graphics.rectangle("fill", 0, 0, 720, 480) end
    love.graphics.setColor(1, 1, 1, 1)
    local feet = 350
    Cast.draw(s.cast, 548, feet - 2 - math.abs(math.sin(s.t * 3)) * 3, nil, nil, 0.7)
    for i = 1, 3 do
        local c = G.chars and G.chars[i]
        if c and c.img then UI.char(c.img, 90 + (i - 1) * 122, feet, 0.7) end
    end
    UI.panel(20, 14, 680, 88, 0.97)
    UI.fit(L("aff.up", L("cast." .. s.cast)), 36, 22, 3, nil, 648, "center")
    A.draw_hearts(360, 78, s.tier, 9)
    UI.panel(18, 372, 684, 96, 0.97)
    UI.textbox(L("aff.say", L("cast." .. s.cast), L(A.line_key(s.cast, s.tier))), 30, 376, 660, 42, 2)
    UI.fit(L("aff.gift", A.gift_text(s.cast, s.tier)), 30, 420, 1, UI.C.red, 660, "center")
    UI.fit(L("aff.keys"), 30, 444, 1, nil, 660, "center")
    love.graphics.setColor(1, 1, 1, 1)
end

return A

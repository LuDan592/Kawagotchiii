-- 野外厨房（g4，2026-10-25 作者：「随机选食材，然后系统判定」）
-- 自由从食材架多选 → 判定做成哪道菜（核心食材全齐 = 这道菜；兼容配料加分；不合适的太多 = 黑暗料理）
-- → 每一步一个小游戏（搅蛋连打、倒面糊按住松开、翻面看时机、烤箱指针停绿区、切菜节奏、翻炒左右交替）
-- → 成品 → 全屏结局壁纸（成功：三只在野餐垫上开心；黑暗料理：紫色阴沉、有的晕、有的想吐），心情随之变化。
-- 只用 A/B/方向键（触屏覆盖层映射到同样的键）；所有文字在 lang.lua 的 cook.* 行。
-- 菜品原作依据见 C.DISHES 每行的 source 注释；标「游戏改编」的是 作者 点名、原作未核实做菜场面的菜。
local Textures = require("textures")
local L, UI, Sfx = require("lang"), require("ui"), require("sfx")
local Cast = require("cast")
local Backdrop, Time = require("backdrop"), require("daytime")
local C = { art = {} }

-- 食材架：6 列，行数随食材数量调整（cook2 共 29 种）
C.INGREDIENTS = {
    "egg", "flour", "milk", "butter", "sugar", "cheese",
    "bun", "patty", "lettuce", "tomato", "pasta", "ketchup",
    "sausage", "onion", "rice", "potato", "carrot", "crust",
    "soy", "scallion", "strawberry", "cream", "honey", "mushroom",
    "bread", "curry", "beef", "cornedbeef", "ice",
}
local RPG=require('rpg')
for _,id in ipairs(RPG.MATERIAL_ORDER) do C.INGREDIENTS[#C.INGREDIENTS+1]=id end
for _,id in ipairs(RPG.RARES) do C.INGREDIENTS[#C.INGREDIENTS+1]=id end
C.COLS = 6
C.MAX_PICK = 8
-- 缺图时的后备色块（只画形状，不写字）
local TINT = {
    egg={1,.97,.88}, flour={.95,.93,.88}, milk={.85,.92,1}, butter={1,.9,.5}, sugar={1,1,1}, cheese={1,.82,.3},
    bun={.86,.62,.32}, patty={.93,.55,.55}, lettuce={.45,.8,.35}, tomato={.9,.25,.2}, pasta={.98,.85,.45}, ketchup={.85,.15,.15},
    sausage={.8,.4,.35}, onion={.93,.85,.75}, rice={1,1,.97}, potato={.85,.7,.45}, carrot={.98,.55,.15}, crust={.98,.88,.6},
    soy={.3,.18,.1}, scallion={.35,.7,.3}, strawberry={.92,.2,.3}, cream={1,.98,.95}, honey={.95,.7,.2}, mushroom={.6,.42,.3},
}

-- 步骤种类 → 小游戏玩法（mash 连打 A / stir 左右交替 / hold 按住松开 / timing 看时机 / needle 指针停绿区 / rhythm 跟拍子）
C.GAME = {
    whisk="mash", knead="mash", fry="stir", toss="stir", simmer="stir",
    pour="hold", frost="hold", spread="hold", cover="hold",
    flip="timing", decorate="timing", stack="timing",
    bake="needle", grill="needle", boil="needle", steam="needle",
    chop="rhythm",
    soak="hold", roll="timing", shave="mash", chill="needle",
}
C.STEP_SFX = { whisk="timer_tick", knead="timer_tick", fry="noodles", toss="noodles", simmer="noodles",
    chop="label", flip="grill_flip", decorate="topping", stack="topping" }

-- 菜品：core 必需食材；extra 兼容配料（可加可不加，加了提高品质）；steps = {步骤, 做的时候显示, 成功后显示}
-- 显示规格：字符串 = 一张中间步骤/厨具图；表 = {厨具, 食材图标…}
C.DISHES = {
    -- 炒饭：作者 10-25 举的例子（酱油/鸡蛋/隔夜饭 + 香肠/萝卜丁/葱）。游戏改编：原作吉伊做过「コンビーフ丼」米饭料理，炒饭本身未核实。
    { id="friedrice", core={"rice","soy","egg"}, extra={"sausage","carrot","scallion","onion","mushroom"}, steps={
        {"chop", {"c_board","carrot","sausage","scallion"}, "s_board_dice"},
        {"whisk", {"c_bowl","egg"}, "s_bowl_egg"},
        {"fry", {"c_pan","rice"}, "s_pan_friedrice"} } },
    -- ホットケーキ：动画第 1 话「かためのプリン／ホットケーキ」。
    { id="hotcake", core={"egg","flour","milk"}, extra={"butter","sugar","honey"}, steps={
        {"whisk", "s_bowl_raw", "s_bowl_batter"},
        {"pour", "c_pan", "s_pan_raw"},
        {"flip", "s_pan_raw", "s_pan_cake"} } },
    -- 草莓奶油蛋糕：作者 点名。游戏改编（原作做蛋糕的场面未核实）。
    { id="cake", core={"egg","flour","sugar","cream"}, extra={"strawberry","butter","milk"}, steps={
        {"whisk", "s_bowl_raw", "s_bowl_batter"},
        {"bake", "c_oven", "s_sponge"},
        {"frost", "s_sponge", "s_cake_cream"},
        {"decorate", "s_cake_cream", "dish"} } },
    -- 披萨：作者 点名。游戏改编（原作只有「ピザまん」披萨包，第 4 话，属包子不收）。
    { id="pizza", core={"flour","tomato","cheese"}, extra={"sausage","mushroom","onion","ketchup"}, steps={
        {"knead", {"c_board","flour"}, "s_board_dough"},
        {"spread", "s_board_dough", "s_pizza_raw"},
        {"bake", "c_oven", "dish"} } },
    -- ハンバーガー：动画第 289 话「たい焼き／ハンバーガー」（2025-10-31）。
    { id="burger", core={"bun","patty"}, extra={"lettuce","tomato","cheese","onion","ketchup"}, steps={
        {"knead", {"c_board","patty"}, "s_board_patty"},
        {"grill", "c_stove", "s_pan_patty"},
        {"stack", "s_burger_base", "dish"} } },
    -- ケチャップパスタ：动画第 23 话「なんとかバニア③／ケチャップパスタ」（小八做的）。
    { id="pasta", core={"pasta","ketchup"}, extra={"sausage","onion","cheese","mushroom"}, steps={
        {"boil", {"c_pot","pasta"}, "s_pot_pasta"},
        {"chop", {"c_board","sausage","onion"}, "s_board_cut"},
        {"toss", {"c_pan","ketchup"}, "s_pan_pasta"} } },
    -- パイシチュー：动画第 3 话「イカ／パイシチュー」。
    { id="piestew", core={"milk","crust","potato"}, extra={"carrot","onion","butter","mushroom"}, steps={
        {"chop", {"c_board","potato","carrot"}, "s_board_veg"},
        {"simmer", {"c_pot","milk"}, "s_pot_stew"},
        {"cover", "s_pot_stew", "s_pie_raw"},
        {"bake", "c_oven", "dish"} } },
    -- かためのプリン：动画第 1 话「かためのプリン／ホットケーキ」。
    { id="pudding", core={"egg","milk","sugar"}, extra={"cream","strawberry","honey"}, steps={
        {"whisk", {"c_bowl","egg","milk","sugar"}, "s_bowl_custard"},
        {"pour", "s_bowl_custard", "s_cups_raw"},
        {"steam", {"c_pot"}, "dish"} } },
    -- cook2：出处按资料/料理扩充_cook2.md；食谱及操作是游戏改编，不是官方食谱。
    { id="omurice", core={"rice","egg","ketchup"}, extra={"onion","sausage","butter","cheese"}, steps={
        {"chop", {"c_board","onion","sausage"}, "s_board_dice"},
        {"fry", {"c_pan","rice","ketchup"}, "s_pan_friedrice"},
        {"whisk", {"c_bowl","egg"}, "s_bowl_egg"},
        {"roll", {"c_pan","egg"}, "dish"} } },
    { id="curry", core={"rice","potato","curry","forest_shroom"}, extra={"carrot","onion","patty","mushroom"}, steps={
        {"chop", {"c_board","potato","carrot","onion"}, "s_board_veg"},
        {"fry", {"c_pan","onion"}, {"c_pan","potato","carrot"}},
        {"simmer", {"c_pot","curry","potato"}, "dish"} } },
    { id="hamburg", core={"patty","onion","wild_herb"}, extra={"ketchup","cheese","potato","carrot"}, steps={
        {"chop", {"c_board","onion"}, "s_board_cut"},
        {"knead", {"c_bowl","patty","onion"}, "s_board_patty"},
        {"grill", "c_stove", "s_pan_patty"},
        {"spread", "s_pan_patty", "dish"} } },
    { id="octopus", core={"sausage","ketchup"}, extra={"butter","lettuce","tomato"}, steps={
        {"chop", {"c_board","sausage"}, {"c_board","sausage"}},
        {"grill", {"c_pan","sausage"}, {"c_pan","sausage"}},
        {"spread", {"c_plate","sausage"}, "dish"} } },
    { id="sukiyaki", core={"beef","soy","sugar"}, extra={"egg","scallion","mushroom","onion"}, steps={
        {"chop", {"c_board","beef","scallion","mushroom"}, "s_board_cut"},
        {"simmer", {"c_pot","beef","soy"}, {"c_pot","beef","scallion"}},
        {"whisk", {"c_bowl","egg"}, "s_bowl_egg"},
        {"stack", {"c_pot","beef"}, "dish"} } },
    { id="frenchtoast", core={"bread","egg","milk"}, extra={"butter","honey"}, steps={
        {"whisk", {"c_bowl","egg","milk"}, "s_bowl_custard"},
        {"soak", {"c_bowl","bread"}, {"c_pan","bread"}},
        {"flip", {"c_pan","bread"}, "dish"} } },
    { id="sandwich", core={"bread","lettuce","tomato"}, extra={"cheese","egg"}, steps={
        {"chop", {"c_board","bread","tomato"}, "s_board_cut"},
        {"stack", {"c_plate","bread","lettuce"}, {"c_plate","bread","tomato"}},
        {"chop", {"c_board","bread"}, "dish"} } },
    { id="tamagoyaki", core={"egg","sugar","net_seed"}, extra={"soy","scallion","cheese"}, steps={
        {"whisk", {"c_bowl","egg","sugar"}, "s_bowl_egg"},
        {"pour", "c_pan", "s_pan_raw"},
        {"roll", "s_pan_raw", "dish"} } },
    { id="sundae", core={"milk","cream","strawberry","sweet_crystal"}, extra={"sugar","honey"}, steps={
        {"chill", {"c_bowl","milk"}, "s_bowl_cream"},
        {"frost", "s_bowl_cream", {"c_bowl","cream","strawberry"}},
        {"decorate", {"c_bowl","cream"}, "dish"} } },
    { id="cornedrice", core={"rice","egg","cornedbeef"}, extra={"soy","scallion","cheese"}, steps={
        {"fry", {"c_pan","cornedbeef"}, {"c_pan","cornedbeef"}},
        {"stack", {"c_bowl","rice","cornedbeef"}, {"c_bowl","rice","cornedbeef"}},
        {"decorate", {"c_bowl","rice","egg"}, "dish"} } },
    { id="creampuff", core={"flour","egg","butter","cream"}, extra={"honey","strawberry"}, steps={
        {"whisk", {"c_bowl","flour","egg","butter"}, "s_bowl_batter"},
        {"bake", "c_oven", "s_sponge"},
        {"frost", "s_sponge", "dish"} } },
    { id="shavedice", core={"ice","strawberry","sugar"}, extra={"milk","honey"}, steps={
        {"shave", {"c_bowl","ice"}, {"c_bowl","ice"}},
        {"simmer", {"c_pot","strawberry","sugar"}, {"c_bowl","strawberry"}},
        {"pour", {"c_bowl","ice"}, "dish"} } },
}
-- 讨伐材料既可兼容旧菜，也作为四道新菜的必需材料；core/extra 不重复。
for _,d in ipairs(C.DISHES) do
    for _,id in ipairs(RPG.MATERIAL_ORDER) do
        for _,base in ipairs(d.extra) do if base==RPG.MATERIALS[id].alias then
            local core=false; for _,v in ipairs(d.core) do if v==id then core=true end end
            if not core then d.extra[#d.extra+1]=id end; break end end
    end
    for _,id in ipairs(RPG.RARES) do
        for _,base in ipairs(d.extra) do if base==RPG.ALIASES[id] then d.extra[#d.extra+1]=id; break end end
    end
end
C.DISHES[1].extra[#C.DISHES[1].extra+1]='net_seed' -- 普通酱油仍是炒饭 core；网草籽仅额外调味。
C.DARK = { id="dark", core={}, extra={}, steps={} }
C.BY_ID = { dark=C.DARK }
for i, d in ipairs(C.DISHES) do d.order = i; d.custom_hints = i > 8; C.BY_ID[d.id] = d end
function C.step_tip(d, si)
    return d.custom_hints and ("cook.hint."..d.id.."."..si) or ("cook.tip."..d.steps[si][1])
end

-- ---------------- 判定 ----------------
-- 对每道「核心食材全部放了」的菜：extra = 放了几样兼容配料，bad = 其余不合适食材数。
--   bad ≥ 2（或 bad > 核心数）→ 这道菜做不成（会煮糊）。
--   分数 = 10×核心数 + 3×兼容数 − 6×不合适数；取分数最高的；
--   平分时取 C.DISHES 里排得更前的（固定顺序，结果可复现）。同一次判定里食材总数 n 相同，
--   分数 = 16×核心 + 9×兼容 − 6n，分数相同 ⇔ 核心数、兼容数、不合适数都相同，所以只需要比表顺序；
--   代码里仍先比不合适数、核心数，作为保险。
-- 一道都做不成 → 黑暗料理「不知道是什么的煮糊了的菜」。
C.BAD_LIMIT = 2
function C.resolve(picks)
    local set, n = {}, 0
    for _, id in ipairs(picks) do if not set[id] then set[id] = true; n = n + 1 end end
    local best
    for _, d in ipairs(C.DISHES) do
        local ok = true
        for _, id in ipairs(d.core) do if not set[id] then ok = false; break end end
        if ok then
            local extra = 0
            for _, id in ipairs(d.extra) do if set[id] then extra = extra + 1 end end
            local bad = n - #d.core - extra
            if bad < C.BAD_LIMIT and bad <= #d.core then
                local r = { dish=d, extra=extra, bad=bad, score=10*#d.core + 3*extra - 6*bad }
                if not best or r.score > best.score
                    or r.score == best.score and (r.bad < best.bad
                        or r.bad == best.bad and #d.core > #best.dish.core) then
                    best = r
                end
            end
        end
    end
    return best or { dish=C.DARK, extra=0, bad=n, score=0 }
end
-- 食材本身的品质加成（0–1）：兼容配料最多算 2 样；1 样不合适扣一点。
function C.ingredient_bonus(r)
    if r.dish == C.DARK then return 0 end
    return math.max(0, math.min(r.extra, 2) / 2 - 0.35 * r.bad)
end
-- 星级 1–3：小游戏表现占 70%，食材搭配占 30%；≥0.7 三星（全部「很棒」就够），≥0.4 两星。steps = 每步得分 0（失败硬做）/1（成功）/2（很棒）
function C.stars(r, scores)
    local total, max = 0, 0
    for _, v in ipairs(scores) do total = total + v; max = max + 2 end
    local q = (max > 0 and total / max or 1) * 0.7 + C.ingredient_bonus(r) * 0.3
    return q >= 0.7 and 3 or q >= 0.4 and 2 or 1
end
-- 结局对心情/饱腹的影响（所有醒着的成员）
-- 心情和 g1 户外活动同一档（+20~22，2026-10-25 起开心 14 小时掉光）：三星 +22、两星 +20、焦了一星 +16
C.EFFECT = { {happy=16, hunger=10}, {happy=20, hunger=14}, {happy=22, hunger=18} }
C.DARK_EFFECT = { happy=-4, hunger=6 }

-- ---------------- 记录 ----------------
function C.state(f)
    local c = type(f.cook) == "table" and f.cook or {}
    f.cook = c
    for _, k in ipairs({"made", "best"}) do if type(c[k]) ~= "table" then c[k] = {} end end
    if type(c.guest_i) ~= "number" or c.guest_i < 0 or c.guest_i % 1 ~= 0 then c.guest_i = 0 end
    for id, v in pairs(c.made) do if not C.BY_ID[id] or type(v) ~= "number" or v < 0 or v % 1 ~= 0 then c.made[id] = nil end end
    for id, v in pairs(c.best) do if not C.BY_ID[id] or type(v) ~= "number" or v < 1 or v > 3 or v % 1 ~= 0 then c.best[id] = nil end end
    return c
end
function C.record(f, id, stars)
    local c = C.state(f)
    c.made[id] = (c.made[id] or 0) + 1
    if stars then c.best[id] = math.max(c.best[id] or 0, stars) end
end

-- ---------------- 来一起吃的朋友（2026-10-26 作者） ----------------
-- 每做完一道菜（成功或黑暗料理）按固定顺序轮流来 2–4 位（同一次不重复，六位轮着都会来），
-- 人数 = 2 + (已做总次数 mod 3)，下一次从上次停下的地方接着轮。
C.GUESTS = { "furuhonya", "chiikabu", "momonga", "rakko", "shisa", "kurimanju" }
C.GUEST_BONUS = 2   -- 有朋友来，成功的菜心情再 +2（g1 活动 +20~22 的小加成）
function C.pick_guests(f)
    local c = C.state(f)
    local total = 0
    for _, v in pairs(c.made) do total = total + v end
    local n = 2 + total % 3
    local at = tonumber(c.guest_i) or 0
    local list = {}
    for k = 1, n do list[k] = C.GUESTS[(at + k - 1) % #C.GUESTS + 1] end
    c.guest_i = (at + n) % #C.GUESTS
    return list
end
-- ---------------- 素材 ----------------
local SPRITES = { "c_bowl","c_whisk","c_pan","c_pot","c_stove","c_plate","c_board","c_oven","c_spatula",
    "s_bowl_raw","s_bowl_batter","s_pan_raw","s_pan_cake","s_board_dice","s_bowl_egg","s_pan_friedrice","s_sponge",
    "s_cake_cream","s_board_dough","s_pizza_raw","s_board_patty","s_pan_patty","s_pot_pasta","s_pan_pasta","s_board_cut",
    "s_board_veg","s_pot_stew","s_pie_raw","s_cups_raw","s_bowl_cream","s_bowl_custard","s_burger_base","s_burnt_pot",
    "wall_happy","wall_dark" }
function C.load()
    local names = {}
    for _, n in ipairs(SPRITES) do names[#names+1] = n end
    for _, id in ipairs(C.INGREDIENTS) do names[#names+1] = "i_"..id end
    for _, d in ipairs(C.DISHES) do names[#names+1] = "d_"..d.id end
    names[#names+1] = "d_dark"
    for _, ch in ipairs({"chiikawa","hachiware","usagi"}) do
        names[#names+1] = ch.."_dizzy"; names[#names+1] = ch.."_queasy"
    end
    local paths={cup="assets/visit/cup.png",spark="assets/minigames/correct_spark.png"}
    for _,n in ipairs(names) do paths[n]="assets/cooking/"..n..".png" end
    C.art=Textures.lazy_images(paths)
end
-- 按框等比画（道具图，不是角色）；返回是否有图
local function art(name, cx, cy, w, h, alpha, tint)
    local img = C.art[name]
    if not img and name:match('^i_') then
        local id=name:sub(3); local d=RPG.MATERIALS[id]
        local alias=d and d.alias or RPG.ALIASES[id]
        if alias then img=C.art['i_'..alias]; tint=tint or {.82,.93,.78} end
    end
    if not img then return false end
    local k = math.min(w / img:getWidth(), h / img:getHeight())
    tint = tint or {1,1,1}
    love.graphics.setColor(tint[1], tint[2], tint[3], alpha or 1)
    Textures.draw(img, cx, cy, 0, k, k, img:getWidth()/2, img:getHeight()/2)
    return true
end
C.draw_art = art
-- 本轮不出图；待协调者审图接入前，只复用已有素材。真正的同名图存在时自动优先用真图。
C.INGREDIENT_FALLBACK = { bread="i_bun", curry="i_soy", beef="i_patty", cornedbeef="i_patty", ice="i_sugar" }
local function ingredient(id, cx, cy, size)
    if art("i_"..id, cx, cy, size, size) then return end
    if C.INGREDIENT_FALLBACK[id] and art(C.INGREDIENT_FALLBACK[id], cx, cy, size, size) then return end
    local t = TINT[id] or {.8,.8,.8}
    love.graphics.setColor(t); love.graphics.circle("fill", cx, cy, size*0.32)
    love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(2); love.graphics.circle("line", cx, cy, size*0.32)
end
C.draw_ingredient = ingredient
local BASE_TINT = { c_bowl={1,1,1}, c_pan={.25,.25,.28}, c_pot={.78,.8,.84}, c_board={.8,.6,.38},
    c_oven={.6,.6,.62}, c_stove={.5,.5,.52}, c_plate={1,1,1} }
-- 显示规格：厨具/中间步骤图，或 {厨具, 食材…}；dish = 成品盘
local function visual(spec, dish, cx, cy, w, h, burnt, alpha, labelled)
    local tint = burnt and {.78,.66,.58} or nil
    if spec == "dish" then
        if dish.custom_hints and not C.art["d_"..dish.id] then
            art("c_plate", cx, cy, w, h, alpha or 1, tint)
            if labelled and not alpha then UI.fit(L("cook.dish."..dish.id), cx-w/2, cy+h*.22, 1, nil, w, "center") end
            return
        end
        if not art("d_"..dish.id, cx, cy, w, h, alpha or 1, tint) and not alpha then
            love.graphics.setColor(1,1,1); love.graphics.ellipse("fill", cx, cy+h*0.2, w*0.42, h*0.22)
            love.graphics.setColor(TINT[dish.core[1]] or {.6,.4,.3}); love.graphics.ellipse("fill", cx, cy+h*0.12, w*0.26, h*0.18)
        end
        return
    end
    local base = type(spec) == "table" and spec[1] or spec
    if alpha then art(base, cx, cy, w, h, alpha, tint); return end
    if not art(base, cx, cy, w, h, 1, tint) then
        love.graphics.setColor(BASE_TINT[base] or {.95,.88,.7})
        love.graphics.ellipse("fill", cx, cy+h*0.12, w*0.42, h*0.3)
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3)
        love.graphics.ellipse("line", cx, cy+h*0.12, w*0.42, h*0.3)
    end
    if type(spec) == "table" then
        local n = #spec - 1
        for i = 2, #spec do
            local x = cx + ((i-1) - (n+1)/2) * math.min(70, w*0.8/math.max(1,n))
            ingredient(spec[i], x, cy - h*0.02, math.min(64, h*0.42))
        end
    end
end
C.visual = visual

-- ---------------- 小游戏（每一步） ----------------
-- 全部按 60 Hz 逻辑帧计时；判定宽松（给掌机慢慢玩）。
C.TUNE = {
    mash = { need=14, frames=330, great=220 },
    stir = { need=12, frames=360, great=240 },
    hold = { speed=1/120, lo=0.58, hi=0.84, glo=0.66, ghi=0.76 },
    timing = { period=110, lo=0.38, hi=0.62, glo=0.45, ghi=0.55 },
    needle = { period=130, lo=0.52, hi=0.72, glo=0.58, ghi=0.66 },
    rhythm = { beats=4, gap=48, first=50, window=11, great=6, need=3 },
}
local function tri(t, period) local p = (t % period) / period; return p < 0.5 and p*2 or 2 - p*2 end
C.tri = tri

local Game = {}
Game.__index = Game
function C.game(kind, step) return setmetatable({ kind=kind, step=step, t=0, count=0, last=nil, gauge=0,
    pouring=false, held_seen=false, hits=0, greats=0, beat=1, judged={}, result=nil }, Game) end
-- 返回 nil（继续）或 "great"/"ok"/"fail"
function Game:update(inp)
    local T = C.TUNE[self.kind]
    self.t = self.t + 1
    local k = self.kind
    if k == "mash" then
        if inp.a then self.count = self.count + 1; Sfx.play(C.STEP_SFX[self.step] or "timer_tick") end
        if self.count >= T.need then return self.t <= T.great and "great" or "ok" end
        if self.t >= T.frames then return "fail" end
    elseif k == "stir" then
        local dir = inp.left and -1 or inp.right and 1 or nil
        if dir and dir ~= self.last then
            self.count = self.count + 1; self.last = dir; Sfx.play(C.STEP_SFX[self.step] or "noodles")
        end
        if self.count >= T.need then return self.t <= T.great and "great" or "ok" end
        if self.t >= T.frames then return "fail" end
    elseif k == "hold" then
        -- 按住 A 倒，松开停。触屏/某些输入只有按下没有「按住」时：第二次按 A 停（held_seen 判断）。
        if not self.pouring then
            if inp.a then self.pouring = true; self.pour_t = 0; Sfx.play("noodles") end
            return
        end
        self.pour_t = self.pour_t + 1
        if inp.a_down then self.held_seen = true end
        local stop = (self.held_seen and not inp.a_down) or (not self.held_seen and self.pour_t > 1 and inp.a)
        if not stop then self.gauge = self.gauge + T.speed end
        if self.gauge >= 1 then self.gauge = 1; return "fail" end
        if stop then
            local g = self.gauge
            if g >= T.glo and g <= T.ghi then return "great" end
            if g >= T.lo and g <= T.hi then return "ok" end
            return "fail"
        end
    elseif k == "timing" or k == "needle" then
        self.pos = tri(self.t, T.period)
        if inp.a then
            local g = self.pos
            if g >= T.glo and g <= T.ghi then return "great" end
            if g >= T.lo and g <= T.hi then return "ok" end
            return "fail"
        end
    elseif k == "rhythm" then
        local at = T.first + (self.beat - 1) * T.gap
        if inp.a and math.abs(self.t - at) <= T.window and not self.judged[self.beat] then
            self.judged[self.beat] = true; self.hits = self.hits + 1
            if math.abs(self.t - at) <= T.great then self.greats = self.greats + 1 end
            Sfx.play(C.STEP_SFX[self.step] or "label")
        end
        if self.t > at + T.window then
            self.beat = self.beat + 1
            if self.beat > T.beats then
                if self.hits >= T.beats and self.greats >= T.beats - 1 then return "great" end
                return self.hits >= T.need and "ok" or "fail"
            end
        end
    end
end
-- 测试/自动玩：返回这一帧该按什么才能拿「很棒」
function Game:solve()
    local T, k = C.TUNE[self.kind], self.kind
    if k == "mash" then return { a = self.t % 2 == 0 } end
    if k == "stir" then return { left = self.t % 2 == 0, right = self.t % 2 == 1 } end
    if k == "hold" then
        if not self.pouring then return { a = true, a_down = true } end
        return { a_down = self.gauge + T.speed < (T.glo + T.ghi) / 2 }
    end
    if k == "timing" or k == "needle" then
        local nxt = tri(self.t + 1, T.period)
        return { a = math.abs(nxt - (T.glo + T.ghi)/2) < 0.02 }
    end
    if k == "rhythm" then return { a = self.t + 1 == T.first + (self.beat - 1) * T.gap } end
    return {}
end

-- ---------------- 场景 ----------------
-- mode："shelf"（做饭）或 "book"（料理图鉴）。done(result)：result=nil 表示什么也没做就离开。
-- opts.wear(char) → 服装立绘或 nil；opts.react(char,event) 播原声
function C.new(G, f, p, mode, done, opts)
    opts = opts or {}
    C.state(f)
    local s = { id="cooking", G=G, f=f, p=p, mode=mode, done=done, opts=opts, phase=mode=="book" and "book" or "shelf",
        cur=1, picks={}, book_sel=1, tick=0, bg=G.img.bg_kitchen or G.img.bg_picnic, closed=false }
    return setmetatable(s, { __index = C.Scene })
end
C.Scene = {}
local Scene = C.Scene
function Scene:picked(id) for i, v in ipairs(self.picks) do if v == id then return i end end end
function Scene:close(result)
    if self.closed then return end
    self.closed = true
    self.done(result)
end
function Scene:toast(key, ...) self.note, self.note_t, self.note_args = key, 150, {...} end
function Scene:start_cooking()
    if #self.picks < 2 then Sfx.play("wrong"); self:toast("cook.need_two"); return end
    local r = C.resolve(self.picks)
    self.res, self.dish, self.scores, self.si = r, r.dish, {}, 1
    self.phase, self.started = "step", false
    Sfx.play("ok")
    if r.dish == C.DARK then self.sub = "ready" else self:begin_step() end
end
function Scene:begin_play()
    if not self.started then
        if not RPG.consume(self.f,self.picks) then
            self.phase = "shelf"; self:toast('rpg.ingredient.locked'); Sfx.play('wrong'); return
        end
        self.p.energy = math.max(0, self.p.energy - 5)
        self.started = true
        if self.opts.save then self.opts.save() end
    end
    if self.dish == C.DARK then self.phase, self.t = "smoke", 0; Sfx.play("scared")
    else self.sub = "play"; Sfx.play("go") end
end
function Scene:begin_step()
    local st = self.dish.steps[self.si]
    self.sub, self.game = "ready", C.game(C.GAME[st[1]], st[1])
end
function Scene:finish_dish()
    self.stars = nil
    if self.dish ~= C.DARK then self.stars = C.stars(self.res, self.scores) end
    self.burnt = false
    for _, v in ipairs(self.scores) do if v == 0 then self.burnt = true end end
    C.record(self.f, self.dish.id, self.stars)
    -- 每日小目标「做一道菜」在菜做完后计数，黑暗料理也算。
    self.p.stats.cook = (self.p.stats.cook or 0) + 1
    self.phase, self.t = "plate", 0
    if self.opts.save then self.opts.save() end
    Sfx.play(self.dish == C.DARK and "contest_lose" or "new_plate")
end
-- 结局：所有醒着的成员一起吃，心情/饱腹按星级（黑暗料理：心情小降、饱腹小升）
function Scene:apply()
    if self.applied then return end
    self.applied = true
    local e = self.dish == C.DARK and C.DARK_EFFECT or C.EFFECT[self.stars]
    self.guests = C.pick_guests(self.f)
    if self.dish ~= C.DARK and #self.guests > 0 then
        e = { happy = e.happy + C.GUEST_BONUS, hunger = e.hunger }
    end
    local members = {}
    for i, q in ipairs(self.f.pets) do
        if not q.sleeping then
            q.happy = math.max(0, math.min(100, q.happy + e.happy))
            q.hunger = math.max(0, math.min(100, q.hunger + e.hunger))
            q.stats.meals = (q.stats.meals or 0) + 1
            members[#members+1] = i
        end
    end
    require("economy").share(self.f,e.coins or 0,members)
    self.members = members
    self.effect = e
    -- 黑暗料理：一只想吐（按次数轮换，固定可复现），其余晕。只在有「想吐」图的成员里轮
    -- （2026-10-26 起三只的想吐图都是在 idle_1 上改像素做的，嘴保留各自特征，见 工具/g4b_想吐.py）。
    local made = C.state(self.f).made.dark or 1
    local can = {}
    for _, i in ipairs(members) do if C.art[L.characters[i] .. "_queasy"] then can[#can+1] = i end end
    if #can == 0 then can = members end
    self.queasy = can[(made - 1) % math.max(1, #can) + 1]
    if self.opts.save then self.opts.save() end
end
function Scene:update(inp)
    if self.closed then return end
    self.tick = self.tick + 1
    if self.note_t then self.note_t = self.note_t - 1; if self.note_t <= 0 then self.note, self.note_t = nil, nil end end
    local ph = self.phase
    if ph == "shelf" then
        if inp.b then Sfx.play("back"); self:close(nil); return end
        local n = #C.INGREDIENTS
        local rows = math.ceil(n / C.COLS)
        local cur = self.cur
        if cur > n then -- 「开始做菜」按钮
            if inp.up then self.cur = math.min(n, (rows-1)*C.COLS + 1 + (self.btn_col or 0)); Sfx.play("move") end
            if inp.a then self:start_cooking(); return end
        else
            local col, row = (cur - 1) % C.COLS, math.floor((cur - 1) / C.COLS)
            local cols = math.min(C.COLS, n-row*C.COLS)
            if inp.left then self.cur = row*C.COLS + (col - 1) % cols + 1; Sfx.play("move") end
            if inp.right then self.cur = row*C.COLS + (col + 1) % cols + 1; Sfx.play("move") end
            if inp.up and row > 0 then self.cur = cur - C.COLS; Sfx.play("move") end
            if inp.down then
                if row < rows - 1 then self.cur = math.min(n, cur + C.COLS) else self.btn_col = col; self.cur = n + 1 end
                Sfx.play("move")
            end
            if inp.a then
                local id = C.INGREDIENTS[cur]
                local at = self:picked(id)
                if at then table.remove(self.picks, at); Sfx.play("back")
                elseif not RPG.available(self.f,id) then Sfx.play('wrong'); self:toast('rpg.ingredient.locked')
                elseif #self.picks >= C.MAX_PICK then Sfx.play("wrong"); self:toast("cook.full", C.MAX_PICK)
                else self.picks[#self.picks+1] = id; Sfx.play("topping") end
            end
        end
        if inp.r1 then self.phase, self.from_shelf = "book", true; Sfx.play("menu_open"); return end
    elseif ph == "book" then
        local n = #C.DISHES + 1
        if inp.up then self.book_sel = (self.book_sel - 2) % n + 1; Sfx.play("move") end
        if inp.down then self.book_sel = self.book_sel % n + 1; Sfx.play("move") end
        if inp.left then self.book_sel = math.max(1,self.book_sel-C.BOOK_ROWS); Sfx.play("move") end
        if inp.right then self.book_sel = math.min(n,self.book_sel+C.BOOK_ROWS); Sfx.play("move") end
        if inp.b or inp.r1 then
            Sfx.play("menu_close")
            if self.from_shelf then self.phase = "shelf" else self:close(nil) end
        end
    elseif ph == "step" then
        if self.confirm then
            if inp.b then Sfx.play("back"); self:close(nil)
            elseif inp.a then self.confirm = false; Sfx.play("menu_close") end
            return
        end
        if self.sub == "ready" then
            if inp.b then self.confirm = true; Sfx.play("menu_open")
            elseif inp.a then self:begin_play() end
        elseif self.sub == "play" then
            if inp.b then self.confirm = true; Sfx.play("menu_open"); return end
            local res = self.game:update(inp)
            if res then
                self.sub, self.outcome, self.wait = "result", res, 24
                Sfx.play(res == "fail" and "wrong" or res == "great" and "portion_done" or "stamp")
            end
        elseif self.sub == "result" then
            self.wait = math.max(0, self.wait - 1)
            if self.wait > 0 then return end
            local go
            if self.outcome == "fail" then
                if inp.a and not inp.b then self:begin_step(); self.sub = "play"; Sfx.play("go"); return end
                if inp.b then self.scores[self.si] = 0; go = true; Sfx.play("menu_close") end
            elseif inp.a or inp.b then
                self.scores[self.si] = self.outcome == "great" and 2 or 1; go = true; Sfx.play("ok")
            end
            if go then
                self.si = self.si + 1
                if self.si > #self.dish.steps then self:finish_dish() else self:begin_step() end
            end
        end
    elseif ph == "smoke" then
        self.t = self.t + 1
        if self.t == 40 then Sfx.play("wrong") end
        if self.t >= 110 or (self.t > 20 and (inp.a or inp.b)) then self:finish_dish() end
    elseif ph == "plate" then
        self.t = self.t + 1
        if self.t > 20 and (inp.a or inp.b) then
            self:apply()
            self.phase, self.t = "wall", 0
            Sfx.play(self.dish == C.DARK and "scared" or "champion_cheer")
            if self.opts.react then
                if self.dish == C.DARK then self.opts.react(self.p.char, "scared")
                else self.opts.react(self.p.char, "meal") end
            end
        end
    elseif ph == "wall" then
        self.t = self.t + 1
        if self.dish ~= C.DARK and self.t % 54 == 18 and self.t < 240 then Sfx.play("meal_bite") end
        if self.t > 30 and (inp.a or inp.b) then
            Sfx.play("ok")
            self:close({ dish=self.dish.id, stars=self.stars, happy=self.effect.happy, hunger=self.effect.hunger,
                dark=self.dish == C.DARK })
        end
    end
end

-- 当前屏幕底部操作说明
function Scene:controls_key()
    local ph = self.phase
    if ph == "shelf" then return self.cur > #C.INGREDIENTS and "cook.controls.button" or "cook.controls.shelf" end
    if ph == "book" then return "cook.controls.book" end
    if ph == "step" then
        if self.confirm then return "cook.controls.confirm" end
        if self.sub == "ready" then return "cook.controls.ready" end
        if self.sub == "result" then return self.outcome == "fail" and "cook.controls.fail" or "cook.controls.next" end
        return "cook.play."..self.game.kind
    end
    if ph == "smoke" then return "cook.controls.wait" end
    return "cook.controls.next"
end

-- ---------------- 绘制 ----------------
local function dish_name(d) return L("cook.dish."..d.id) end
local function star_row(n, cx, y, size)
    for i = 1, 3 do
        local x = cx + (i - 2) * size * 1.25
        love.graphics.setColor(i <= n and UI.C.yellow or {1,1,1,0.75})
        local pts = {}
        for k = 0, 9 do
            local r = k % 2 == 0 and size/2 or size/4.6
            local a = -math.pi/2 + k * math.pi / 5
            pts[#pts+1] = x + math.cos(a)*r; pts[#pts+1] = y + math.sin(a)*r
        end
        love.graphics.polygon("fill", pts)
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(2); love.graphics.polygon("line", pts)
    end
end
C.star_row = star_row
local function bottom(s)
    if s.G.tip_on then return end
    UI.panel(16, 436, 688, 34, 0.98)
    UI.fit(L(s:controls_key()), 28, 444, 1, nil, 664, "center")
end
local function note(s)
    -- 盖在食材格中间（格子里只有图标没有字），不压「开始做菜」按钮和右侧文字
    if s.note then UI.notice(L(s.note, unpack(s.note_args or {})), 200, 400, 246) end
end
local function background(s, dim)
    -- 野外厨房跟外出地点同一套时段图（黄昏/夜晚，backdrop.lua）；同时设好角色调色，做饭的那只跟着光线
    Backdrop.draw_image(s.bg)
    if dim then
        -- 衬底的米白薄层乘上道具调色：夜里是偏蓝的暗薄层，不会把夜景洗成灰白
        local t = Time.prop or { 1, 1, 1 }
        love.graphics.setColor(t[1], 0.98 * t[2], 0.92 * t[3], dim); love.graphics.rectangle("fill", 0, 0, 720, 480)
    end
end

function Scene:draw_shelf()
    background(self, 0.35)
    UI.panel(16, 14, 688, 58, 0.98)
    UI.fit(L("cook.shelf.title"), 30, 20, 3, nil, 470, "left")
    UI.fit(L("cook.shelf.count", #self.picks, C.MAX_PICK), 510, 28, 2, nil, 180, "right")
    -- 食材格
    local rows = math.ceil(#C.INGREDIENTS / C.COLS)
    local x0, y0, cw, ch = 28, 84, 74, math.floor(272 / rows)
    UI.panel(16, 78, 460, rows * ch + 16, 0.96)
    for i, id in ipairs(C.INGREDIENTS) do
        local col, row = (i - 1) % C.COLS, math.floor((i - 1) / C.COLS)
        local x, y = x0 + col * cw, y0 + row * ch
        if self:picked(id) then
            love.graphics.setColor(1, 0.9, 0.55); love.graphics.rectangle("fill", x + 2, y + 2, cw - 4, ch - 4, 8, 8)
        end
        ingredient(id, x + cw / 2, y + ch / 2, math.min(56,ch-8))
        if not RPG.available(self.f,id) then
            love.graphics.setColor(.2,.2,.2,.45); love.graphics.rectangle('fill',x+4,y+4,cw-8,ch-8,6)
        end
        if self:picked(id) then
            love.graphics.setColor(UI.C.green); love.graphics.circle("fill", x + cw - 12, y + 12, 9)
            love.graphics.setColor(1, 1, 1); love.graphics.setLineWidth(3)
            love.graphics.line(x + cw - 17, y + 12, x + cw - 13, y + 16, x + cw - 7, y + 8)
        end
        if i == self.cur then
            love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(4)
            love.graphics.rectangle("line", x + 1, y + 1, cw - 2, ch - 2, 9, 9)
        end
    end
    -- 开始按钮
    local on = self.cur > #C.INGREDIENTS
    local by = y0 + rows * ch + 18
    if on then
        love.graphics.setColor(UI.C.yellow); love.graphics.rectangle("fill", 16, by, 460, 44, 12, 12)
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3); love.graphics.rectangle("line", 16, by, 460, 44, 12, 12)
    else UI.panel(16, by, 460, 44, 0.96) end
    UI.fit(L("cook.shelf.start"), 30, by + 8, 2, nil, 432, "center")
    -- 右侧：光标上的食材 + 已放进锅的
    UI.panel(488, 78, 216, 334, 0.96)
    local id = C.INGREDIENTS[self.cur]
    if id then
        ingredient(id, 596, 128, 76)
        UI.fit(L("cook.ing."..id), 500, 166, 2, nil, 192, "center")
        if RPG.MATERIALS[id] then UI.fit(L('rpg.stock',RPG.loot_state(self.f).stock[id]),500,194,1,nil,192,'center')
        elseif RPG.ALIASES[id] then UI.fit(L(RPG.available(self.f,id) and 'rpg.unlocked' or 'rpg.locked'),500,194,1,nil,192,'center') end
    else
        UI.textbox(L("cook.shelf.ready_hint"), 494, 90, 204, 112, 1)
    end
    UI.fit(L("cook.shelf.in_pot"), 500, 222, 1, nil, 192, "center")
    for i, pid in ipairs(self.picks) do
        local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
        ingredient(pid, 518 + col * 52, 274 + row * 56, 46)
    end
    if #self.picks == 0 then UI.textbox(L("cook.shelf.empty"), 500, 240, 192, 60, 1) end
    UI.fit(L("cook.shelf.book"), 500, 378, 1, nil, 192, "center")
    note(self); bottom(self)
end

C.BOOK_ROWS = 8
-- 光标始终在可见的 8 行内；按左右翻一页，↑↓循环选择。
function C.book_range(sel, n)
    local first = math.min(math.max(1, sel-C.BOOK_ROWS+1), math.max(1,n-C.BOOK_ROWS+1))
    return first, math.min(n,first+C.BOOK_ROWS-1)
end
function Scene:draw_book()
    background(self, 0.45)
    UI.panel(16, 14, 688, 58, 0.98)
    UI.fit(L("cook.book.title"), 30, 22, 3, nil, 490, "center")
    UI.fit(L("cook.book.position", self.book_sel, #C.DISHES+1), 530, 28, 1, nil, 160, "right")
    local c = C.state(self.f)
    local list = {}
    for _, d in ipairs(C.DISHES) do list[#list+1] = d end
    list[#list+1] = C.DARK
    UI.panel(16, 80, 280, 348, 0.97)
    local first, last = C.book_range(self.book_sel, #list)
    for i = first,last do
        local d = list[i]
        local y = 88 + (i - first) * 37
        if i == self.book_sel then
            love.graphics.setColor(UI.C.yellow); love.graphics.rectangle("fill", 24, y - 1, 264, 34, 8, 8)
        end
        local known = (c.made[d.id] or 0) > 0
        UI.fit(known and dish_name(d) or L("cook.book.unknown"), 34, y + 4, 1, nil, 200, "left")
        if known then UI.fit("×"..c.made[d.id], 236, y + 4, 1, nil, 44, "right") end
    end
    UI.fit(L("cook.book.scroll"), 30, 396, 1, nil, 252, "center")
    local d = list[self.book_sel]
    local known = (c.made[d.id] or 0) > 0
    UI.panel(306, 80, 398, 348, 0.97)
    if known then
        visual("dish", d, 505, 146, 200, 110)
        UI.fit(dish_name(d), 318, 206, 2, nil, 374, "center")
        if c.best[d.id] then star_row(c.best[d.id], 505, 258, 20) end
    else
        art("c_plate", 505, 160, 200, 110)
        UI.fit("?", 318, 125, 4, {0.45,0.4,0.36}, 374, "center")
        UI.fit(L("cook.book.unknown"), 318, 216, 1, nil, 374, "center")
    end
    if known and d == C.DARK then
        UI.textbox(L("cook.book.dark_note"), 318, 280, 374, 100, 1)
    elseif known then
        -- 作者 10-26：做过一次才显示食材与出处；未解锁连黑暗料理说明也隐藏。
        UI.fit(L("cook.book.core"), 318, 282, 1, nil, 100, "left")
        for i, id in ipairs(d.core) do ingredient(id, 438 + (i - 1) * 48, 294, 42) end
        UI.fit(L("cook.book.extra"), 318, 334, 1, nil, 100, "left")
        for i, id in ipairs(d.extra) do ingredient(id, 438 + (i - 1) * 48, 346, 42) end
        UI.fit(L("cook.src."..d.id), 318, 388, 1, {0.4,0.36,0.32}, 374, "center")
    end
    bottom(self)
end

-- 小游戏的指示部件（在中间面板下方 y≈300–340）
function Scene:draw_game()
    local g, T = self.game, C.TUNE[self.game.kind]
    local k = g.kind
    local x, y, w = 200, 312, 320
    local function bar(fill, color)
        love.graphics.setColor(1, 1, 1); love.graphics.rectangle("fill", x, y, w, 22, 8, 8)
        local fw = w * math.max(0, math.min(1, fill))
        if fw >= 16 then love.graphics.setColor(color or UI.C.green); love.graphics.rectangle("fill", x, y, fw, 22, 8, 8) end
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3); love.graphics.rectangle("line", x, y, w, 22, 8, 8)
    end
    local function zone(lo, hi, glo, ghi)
        love.graphics.setColor(0.98, 0.96, 0.9); love.graphics.rectangle("fill", x, y, w, 22, 8, 8)
        love.graphics.setColor(0.6, 0.88, 0.55); love.graphics.rectangle("fill", x + w * lo, y, w * (hi - lo), 22)
        love.graphics.setColor(0.3, 0.72, 0.36); love.graphics.rectangle("fill", x + w * glo, y, w * (ghi - glo), 22)
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3); love.graphics.rectangle("line", x, y, w, 22, 8, 8)
    end
    if k == "mash" or k == "stir" then
        bar(g.count / T.need)
        local left = math.max(0, T.frames - g.t) / T.frames
        if left > 0.02 then love.graphics.setColor(UI.C.blue); love.graphics.rectangle("fill", x, y + 28, w * left, 6, 3, 3) end
    elseif k == "hold" then
        zone(T.lo, T.hi, T.glo, T.ghi)
        if g.gauge > 0.04 then love.graphics.setColor(0.98, 0.85, 0.45, 0.9); love.graphics.rectangle("fill", x + 3, y + 4, (w - 6) * g.gauge, 14, 5, 5) end
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3)
        love.graphics.line(x + w * g.gauge, y - 6, x + w * g.gauge, y + 28)
    elseif k == "timing" then
        zone(T.lo, T.hi, T.glo, T.ghi)
        local pos = g.pos or 0
        love.graphics.setColor(UI.C.ink); love.graphics.polygon("fill", x + w*pos - 9, y - 12, x + w*pos + 9, y - 12, x + w*pos, y + 2)
    elseif k == "needle" then
        -- 半圆表盘：左 0 → 右 1
        local cx, cy, r = 360, y + 30, 46
        love.graphics.setColor(0.98, 0.96, 0.9); love.graphics.arc("fill", cx, cy, r, math.pi, 2*math.pi)
        love.graphics.setColor(0.6, 0.88, 0.55); love.graphics.arc("fill", cx, cy, r, math.pi + math.pi*T.lo, math.pi + math.pi*T.hi)
        love.graphics.setColor(0.3, 0.72, 0.36); love.graphics.arc("fill", cx, cy, r, math.pi + math.pi*T.glo, math.pi + math.pi*T.ghi)
        love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3); love.graphics.arc("line", "closed", cx, cy, r, math.pi, 2*math.pi)
        local a = math.pi + math.pi * (g.pos or 0)
        love.graphics.setColor(UI.C.red); love.graphics.setLineWidth(4)
        love.graphics.line(cx, cy, cx + math.cos(a) * (r - 6), cy + math.sin(a) * (r - 6))
        love.graphics.setColor(UI.C.ink); love.graphics.circle("fill", cx, cy, 5)
    elseif k == "rhythm" then
        -- 四拍：每个圆圈缩到实心圈时按 A
        for b = 1, T.beats do
            local bx = x + 40 + (b - 1) * 80
            local at = T.first + (b - 1) * T.gap
            local done = g.judged[b]
            love.graphics.setColor(done and UI.C.green or b < g.beat and {0.8,0.75,0.7} or {1,1,1})
            love.graphics.circle("fill", bx, y + 11, 13)
            love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(3); love.graphics.circle("line", bx, y + 11, 13)
            local d = at - g.t
            if b == g.beat and d > -T.window and d < T.gap then
                love.graphics.setColor(UI.C.red); love.graphics.setLineWidth(3)
                love.graphics.circle("line", bx, y + 11, 13 + math.max(0, d) * 0.6)
            end
        end
    end
end

local function draw_confirm()
    love.graphics.setColor(0, 0, 0, 0.35); love.graphics.rectangle("fill", 0, 0, 720, 480)
    UI.panel(160, 160, 400, 130, 0.99)
    UI.textbox(L("cook.confirm"), 176, 170, 368, 110, 2)
end

function Scene:draw_step()
    background(self, 0.3)
    if self.dish == C.DARK then
        UI.panel(150, 184, 420, 76, 0.96)
        UI.fit(L("cook.ready"), 166, 210, 2, nil, 388, "center")
        if self.confirm then draw_confirm() end
        bottom(self)
        return
    end
    local d, st = self.dish, self.dish.steps[self.si]
    UI.panel(16, 14, 688, 58, 0.98)
    UI.fit(L("cook.step.title", dish_name(d), self.si, #d.steps, L("cook.step."..st[1])), 30, 24, 2, nil, 660, "center")
    -- 做饭的这只站在左边地上（和小游戏同比例 0.65）
    local c = self.G.chars[self.p.char]
    local wear = self.opts.wear and self.opts.wear(self.p.char)
    UI.char(wear or c.img, 82, 398, 0.65)
    UI.panel(150, 82, 420, 270, 0.96)
    local done = self.sub == "result" and self.outcome ~= "fail"
    local spec = done and st[3] or st[2]
    -- 在做的那一步：工具轻轻晃（搅拌/翻炒/切），成功后换成下一阶段的图
    local wob = (self.sub == "play" and (self.game.kind == "mash" or self.game.kind == "stir")) and math.sin(self.tick * 0.6) * 3 or 0
    visual(spec, d, 360 + wob, 196, 300, 176, false, nil, true)
    -- 进行中：下一阶段的图按进度慢慢显出来（搅着搅着变面糊、倒着倒着锅里有饼）
    if self.sub == "play" then
        local g, T = self.game, C.TUNE[self.game.kind]
        local prog = (g.kind == "mash" or g.kind == "stir") and g.count / T.need
            or g.kind == "hold" and g.gauge / ((T.glo + T.ghi) / 2) or 0
        if prog > 0 then visual(st[3], d, 360 + wob, 196, 300, 176, false, math.min(1, prog) * 0.9) end
    end
    if self.sub == "play" or self.sub == "ready" then
        if self.game.kind == "mash" and st[1] == "whisk" then art("c_whisk", 452 + wob * 2, 160, 60, 80) end
        if self.game.kind == "stir" then art("c_spatula", 448 - wob * 2, 160, 60, 80) end
    end
    if self.sub == "play" then self:draw_game()
    elseif self.sub == "ready" then UI.fit(L("cook.ready"), 166, 310, 2, nil, 388, "center")
    else
        local key = self.outcome == "great" and "cook.great" or self.outcome == "ok" and "cook.ok" or "cook.fail"
        UI.fit(L(key), 166, 298, 3, self.outcome == "fail" and UI.C.red or UI.C.ink, 388, "center")
    end
    -- 右侧步骤清单
    UI.panel(582, 82, 122, 270, 0.96)
    for i, s2 in ipairs(d.steps) do
        local yy = 96 + (i - 1) * 46
        local sc = self.scores[i]
        love.graphics.setColor(i == self.si and UI.C.yellow or sc and UI.C.green or {0.9,0.88,0.84})
        love.graphics.rectangle("fill", 592, yy, 102, 38, 8, 8)
        UI.fit(L("cook.step."..s2[1]), 598, yy + 9, 1, nil, 90, "center")
    end
    -- 每一步的简短教学
    if not self.G.tip_on then
        UI.panel(150, 360, 554, 66, 0.98)
        UI.textbox(L(self.sub == "result" and self.outcome == "fail" and "cook.fail_hint" or C.step_tip(d,self.si)), 162, 364, 530, 58, 1)
    end
    if self.confirm then draw_confirm() end
    bottom(self)
end

-- 烧糊：锅抖动冒紫烟
local function smoke(t, cx, cy, spread, n)
    for i = 1, n do
        local ph = ((t * 0.9 + i * 37) % 120) / 120
        local x = cx + math.sin(i * 1.7 + t * 0.03) * spread * (0.3 + ph)
        local y = cy - ph * 170
        love.graphics.setColor(0.36 + 0.1 * (i % 3), 0.22, 0.45, 0.3 * (1 - ph))
        love.graphics.circle("fill", x, y, 10 + ph * 16)
    end
end
function Scene:draw_smoke()
    background(self, 0.2)
    love.graphics.setColor(0.3, 0.15, 0.4, math.min(0.35, self.t / 200)); love.graphics.rectangle("fill", 0, 0, 720, 480)
    UI.panel(16, 14, 688, 58, 0.98)
    UI.fit(L("cook.smoke"), 30, 24, 2, nil, 660, "center")
    local shake = math.sin(self.t * 1.3) * math.min(6, self.t / 8)
    if not art("s_burnt_pot", 360 + shake, 280, 300, 200) then
        love.graphics.setColor(0.15, 0.13, 0.15); love.graphics.ellipse("fill", 360 + shake, 300, 130, 60)
    end
    smoke(self.t, 360, 230, 50, 7)
    bottom(self)
end

function Scene:draw_plate()
    background(self, 0.3)
    local d = self.dish
    UI.panel(120, 40, 480, 360, 0.97)
    UI.fit(L(d == C.DARK and "cook.plate.dark" or "cook.plate.done"), 136, 54, 2, nil, 448, "center")
    visual("dish", d, 360, 200, 300, 200, self.burnt)
    UI.fit(dish_name(d), 136, 306, 3, nil, 448, "center")
    if self.stars then star_row(self.stars, 360, 368, 30) end
    bottom(self)
end

-- 结局壁纸：GPT 背景 + 每只各自的单人图（不画多人合图，规则 19），中间是这盘菜
local HAPPY = { chiikawa="act_happy_hop", hachiware="act_stretch", usagi="act_proud" }
local GLOOM_FALLBACK = { chiikawa="act_shiver", hachiware="act_daze", usagi="idle" }
C.WALL_X = { 170, 360, 550 }
C.WALL_FEET = { 424, 366, 424 }   -- 中间那只站后一点（菜盘在它前面挡住下半身，不是站在盘上）
C.WALL_SCALE = 0.8
C.WALL_SCALE_GUESTS = 0.72
-- 结局壁纸站位（有朋友时）。back = 后排（脚在野餐垫远端），front = 前排；trio[1..3] = 左/中/右
-- 后排 x 避开中间那只的头（300–420），左右两只的头在后排脚下面，互不压脸。
C.BACK_SLOTS = { {235, 324}, {485, 324}, {92, 326}, {628, 326} }
function C.wall_layout(guests, dark)
    local out = { back = {}, front = {}, trio = {}, dish = { 360, 386, 200, 104 } }
    for k = 1, 3 do out.trio[k] = { C.WALL_X[k], C.WALL_FEET[k] } end
    if #guests == 0 then return out end
    out.trio = { {170, 424}, {360, 364}, {550, 424} }
    out.dish = { 360, 394, 184, 96 }
    local free = { 1, 2, 3, 4 }
    local function take(i)
        for k, v in ipairs(free) do if v == i then table.remove(free, k); return C.BACK_SLOTS[i] end end
        local s = table.remove(free, 1); return C.BACK_SLOTS[s]
    end
    local placed = {}
    -- 狮萨当帮手：站菜后面右边那格；飞鼠想被注意：成功时坐到菜右前方
    for _, id in ipairs(guests) do
        if id == "shisa" then local s = take(2); placed[id] = { id = id, x = s[1], feet = s[2] } end
        if id == "momonga" and not dark then placed[id] = { id = id, x = 456, feet = 430, front = true } end
    end
    for _, id in ipairs(guests) do
        if not placed[id] then local s = take(nil); placed[id] = { id = id, x = s[1], feet = s[2] } end
    end
    for _, id in ipairs(guests) do
        local g = placed[id]
        table.insert(g.front and out.front or out.back, g)
    end
    table.sort(out.back, function(a, b) return a.feet < b.feet or a.feet == b.feet and a.x < b.x end)
    return out
end
-- 汗滴（程序画的小水滴：蓝色 + 深色描边），只给朋友用
function C.sweat(x, y, scale)
    local s = math.max(0.6, scale)
    love.graphics.setColor(0.55, 0.78, 0.98)
    love.graphics.polygon("fill", x, y - 9 * s, x - 4.5 * s, y, x + 4.5 * s, y)
    love.graphics.circle("fill", x, y + 1 * s, 4.6 * s)
    love.graphics.setColor(UI.C.ink); love.graphics.setLineWidth(1.5)
    love.graphics.line(x, y - 9 * s, x - 4.6 * s, y + 0.5 * s)
    love.graphics.line(x, y - 9 * s, x + 4.6 * s, y + 0.5 * s)
    love.graphics.arc("line", "open", x, y + 1 * s, 4.6 * s, 0, math.pi)
    love.graphics.setColor(1, 1, 1, 0.9); love.graphics.circle("fill", x - 1.6 * s, y, 1.2 * s)
end
function Scene:member_image(i)
    local c = self.G.chars[i]
    local name = L.characters[i]
    local wear = self.opts.wear and self.opts.wear(i)
    if self.dish == C.DARK then
        -- 11-07 作者：宴会画面要穿着玩家选的衣服；穿衣时用服装立绘（和朋友一样整体发青 + 一滴汗表示难受），不换成没穿衣的晕眩图
        if wear then return wear, false, true end
        local key = name .. (i == self.queasy and "_queasy" or "_dizzy")
        if C.art[key] then return C.art[key], true end
        local clip = c.anim[GLOOM_FALLBACK[name]]
        if wear then return wear end
        if clip and clip.real then return clip.frames[math.floor(self.t / 8) % #clip.frames + 1] end
        return c.img
    end
    if wear then return wear end
    local clip = c.anim[HAPPY[name]]
    if clip and clip.real then return clip.frames[math.floor(self.t / 7 + i * 3) % #clip.frames + 1] end
    return c.img
end
function Scene:draw_wall()
    local dark = self.dish == C.DARK
    local bg = C.art[dark and "wall_dark" or "wall_happy"]
    -- 宴会在野餐垫上：跟游戏时段（日出/白天/黄昏/夜晚）换壁纸，同时设好角色调色（fix-feastnight）
    if bg then Backdrop.draw(dark and "wall_dark" or "wall_happy", nil, bg)
    else
        background(self, 0)
        if dark then love.graphics.setColor(0.28, 0.12, 0.38, 0.55) else love.graphics.setColor(1, 0.85, 0.9, 0.35) end
        love.graphics.rectangle("fill", 0, 0, 720, 480)
    end
    if dark and not bg then smoke(self.t, 360, 300, 260, 16) end   -- 有 GPT 背景时烟已画在图里
    -- 站位（2026-10-26 加朋友）：后排朋友站在野餐垫远端（脚在垫上），三只在前排中间，
    -- 当前照顾的这只在菜后面，菜在前；飞鼠（成功时）坐到菜旁边最前面，狮萨站在菜后当帮手。
    -- 所有人同一个比例（来访同规则：素材都按头宽校准过），有朋友时整体缩到 0.72 放得下。
    local guests = self.guests or {}
    local scale = #guests > 0 and C.WALL_SCALE_GUESTS or C.WALL_SCALE
    local layout = C.wall_layout(guests, dark)
    local others = {}
    for i = 1, 3 do if i ~= self.p.char then others[#others+1] = i end end
    local order = { others[1], self.p.char, others[2] }
    local present = {}
    for _, i in ipairs(self.members or {}) do present[i] = true end
    local function guest(g)
        local bob = (not dark) and -math.abs(math.sin(self.t * 0.12 + g.x)) * 3 or 0
        love.graphics.setColor(0, 0, 0, 0.12); love.graphics.ellipse("fill", g.x, g.feet + 2, 44, 8)
        Cast.draw(g.id, g.x, g.feet + bob, nil, nil, scale)
        local img = Cast.images[g.id]
        if dark and img then
            -- 黑暗料理：朋友不改脸（嘴保持原样），只整体淡淡发青 + 一滴汗
            love.graphics.setColor(0.55, 0.9, 0.55, 0.22)
            Textures.draw(img, g.x, g.feet + bob, 0, scale, scale, img:getWidth() / 2, img:getHeight())
            C.sweat(g.x + img:getWidth() * scale * 0.3, g.feet + bob - img:getHeight() * scale * 0.8, scale)
        end
        if g.id == "kurimanju" and C.art.cup and img then
            -- 栗子馒头拿着自己的杯子（来访用的同一个杯子图），在身体右前方手的高度
            local cw = img:getWidth() * scale * 0.3
            local k = cw / C.art.cup:getWidth()
            Time.apply(1, 1, 1)
            Textures.draw(C.art.cup, g.x + img:getWidth() * scale * 0.3, g.feet + bob - img:getHeight() * scale * 0.2,
                0, k, k, C.art.cup:getWidth() / 2, C.art.cup:getHeight())
        end
    end
    local function trio(slot, i)
        if not present[i] then return end
        local img, _, dressed_dark = self:member_image(i)
        local x, feet = layout.trio[slot][1], layout.trio[slot][2]
        local rot = 0
        if dark then rot = math.sin(self.t * 0.08 + slot) * 0.035 end
        local bob = (not dark) and -math.abs(math.sin(self.t * 0.12 + slot)) * 4 or 0
        love.graphics.setColor(0, 0, 0, 0.12); love.graphics.ellipse("fill", x, feet + 2, 52 * scale / C.WALL_SCALE, 9)
        Time.apply(1, 1, 1)
        Textures.draw(img, x, feet + bob, rot, scale, scale, img:getWidth() / 2, img:getHeight())
        if dressed_dark then
            love.graphics.setColor(0.55, 0.9, 0.55, 0.22)
            Textures.draw(img, x, feet + bob, rot, scale, scale, img:getWidth() / 2, img:getHeight())
            C.sweat(x + img:getWidth() * scale * 0.3, feet + bob - img:getHeight() * scale * 0.8, scale)
        end
    end
    for _, g in ipairs(layout.back) do guest(g) end
    trio(2, order[2])
    visual("dish", self.dish, layout.dish[1], layout.dish[2], layout.dish[3], layout.dish[4], self.burnt)
    trio(1, order[1]); trio(3, order[3])
    for _, g in ipairs(layout.front) do guest(g) end
    if not dark and C.art.spark then
        for k = 1, (#guests > 0 and 4 or 6) do   -- 有朋友名单那行字时，标题旁两颗闪光不画（会压到字框）
            local a = (math.sin(self.t * 0.1 + k * 1.9) + 1) / 2
            -- 闪光只在天空和两侧边缘，不压角色的脸
            local sx, sy = ({ 60, 660, 52, 668, 250, 470 })[k], ({ 120, 110, 250, 240, 96, 90 })[k]
            love.graphics.setColor(1, 1, 1, 0.35 + 0.65 * a)
            local s = (18 + 10 * a) / C.art.spark:getWidth()
            Textures.draw(C.art.spark, sx, sy, self.t * 0.02 + k, s, s, C.art.spark:getWidth() / 2, C.art.spark:getHeight() / 2)
        end
    end
    -- 标题牌和心情
    UI.panel(170, 14, 380, 54, 0.95)
    UI.fit(L(dark and "cook.wall.dark" or "cook.wall.happy", dish_name(self.dish)), 182, 24, 2, nil, 356, "center")
    if self.stars then star_row(self.stars, 360, 86, 22) end
    if #guests > 0 then
        local names = {}
        for k, id in ipairs(guests) do names[k] = (L("cast." .. id):gsub("（.-）", "")) end   -- 「古本屋（小螃蟹）」只写古本屋
        local key = (dark and "cook.guests_dark." or "cook.guests.") .. #guests
        local text = L(key, unpack(names))
        local font = UI.font[1]
        local w = math.min(560, font:getWidth(text) + 36)
        UI.panel(360 - w / 2, 102, w, 32, 0.92)
        UI.fit(text, 360 - w / 2 + 14, 108, 1, nil, w - 28, "center")
    end
    if not self.G.tip_on then
        UI.panel(120, 436, 480, 34, 0.96)
        local e = self.effect or {}
        UI.fit(L(dark and "cook.wall.effect_dark" or "cook.wall.effect", e.happy or 0, e.hunger or 0), 130, 444, 1, nil, 460, "center")
    end
end

function Scene:draw()
    local ph = self.phase
    if ph == "shelf" then self:draw_shelf()
    elseif ph == "book" then self:draw_book()
    elseif ph == "step" then self:draw_step()
    elseif ph == "smoke" then self:draw_smoke()
    elseif ph == "plate" then self:draw_plate()
    else self:draw_wall() end
end

-- 外出入口在 outings.lua 的 kitchen 地点（c.cook("shelf"/"book")）
return C

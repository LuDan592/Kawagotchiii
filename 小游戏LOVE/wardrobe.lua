-- 衣柜（2026-10-26 作者：「买好的衣服可以在家就能单独给不同的角色在状态栏换上」）。
-- 家里的状态页按 A 打开：列出当前照顾的这只角色自己买过的服装，按「原作 / 地区限定 / 公仔限定」分类
-- （←→ 切换，样式同服装店的分类条），可以单独换上或脱下；三只各穿各的。
--   * 手动选过的衣服当天优先（p.manual_wear_day = 今天，festival:wear_id 认它），不会被节日自动穿装覆盖；
--   * 「跟随节日」一行：撤掉手动标记，恢复节日/每日自动换装；
--   * 隔天手动标记自然失效，仍回到自动规则（和服装店换装一致）。
local L, UI = require("lang"), require("ui")
local Outfits, Pet = require("outfits"), require("pet")
local W = {}

-- 选项表：每项 { kind = "follow"|"none"|"outfit", cat = "none"|分类, o = 服装 }
-- 前两行固定（跟随节日、不穿），后面是这只角色已拥有的服装（原作 → 地区限定 → 公仔限定）
function W.items(p, imgs)
    local list = { { kind = "follow", cat = "none" }, { kind = "none", cat = "none" } }
    for _, o in ipairs(Outfits.for_char(p.char, imgs or {})) do
        if p.owned and p.owned[o.id] then list[#list + 1] = { kind = "outfit", cat = o.category, o = o } end
    end
    return list
end

function W.manual(p, day) return p.manual_wear_day ~= nil and p.manual_wear_day == day end

-- 现在选中的是哪一项（打勾用）
function W.active(p, day)
    if not W.manual(p, day) then return "follow" end
    return p.wear or "none"
end

-- 手动穿上 / 脱下：当天优先于节日自动穿装
-- 脱下时 wear_day 记成今天（和服装店「今天不换装」一样）：Pet.daily_wear 把「wear 和 wear_day 都空」当成今天还没定，
-- 回家（Home.new → apply_daily_wear）时会再随机抽一件已买的衣服穿上。
function W.wear(p, id, day)
    p.wear, p.wear_day = id, (id == nil and day) and (day:gsub("-", "")) or nil
    p.manual_wear_day = day
end
-- 跟随节日：清掉手动标记，当天按节日/每日规则重新自动穿（G.festival 已 sync 过今天）
function W.follow(G, p)
    p.manual_wear_day, p.wear, p.wear_day = nil, nil, nil
    local list = {}
    for _, o in ipairs(Outfits.for_char(p.char, G.chars[p.char].outfit or {})) do list[#list + 1] = o.id end
    Pet.daily_wear(p, (G.festival.day:gsub("-", "")), list, function(n) return love.math.random(n) end)
end

-- 选中一项：返回 toast 键和参数
function W.choose(G, p, item)
    local day = G.festival.day
    if item.kind == "follow" then W.follow(G, p); return "wardrobe.followed"
    elseif item.kind == "none" then W.wear(p, nil, day); return "pet.undressed"
    else W.wear(p, item.o.id, day); return "pet.wearing", { key = Outfits.key(item.o, p.char) } end
end

-- 状态页进入衣柜时的状态
function W.new(G, p)
    local s = { items = W.items(p, G.chars[p.char].outfit), sel = 1 }
    local act = W.active(p, G.festival.day)
    for i, it in ipairs(s.items) do
        if it.kind == act or (it.kind == "outfit" and it.o.id == act) then s.sel = i end
    end
    return s
end

local VISIBLE = 6
function W.update(G, p, s, inp, Sfx, save, toast)
    local n = #s.items
    if inp.up then s.sel = (s.sel - 2) % n + 1; Sfx.play("move") end
    if inp.down then s.sel = s.sel % n + 1; Sfx.play("move") end
    if inp.left or inp.right then
        local Outing = G.outing   -- 同服装店：跳到上/下一个分类的第一件
        local j = Outing and Outing.shop_jump(s.items, s.sel, inp.left and -1 or 1)
        if j then s.sel = j; Sfx.play("move") end
    end
    if inp.a then
        Sfx.play("outfit")
        local key, arg = W.choose(G, p, s.items[s.sel])
        save(); toast(key, arg)
    end
    if inp.b then Sfx.play("menu_close"); return "close" end
end

local function label(G, p, it)
    if it.kind == "follow" then return L("wardrobe.follow") end
    if it.kind == "none" then return L("option.no_outfit") end
    return Outfits.name(it.o, p.char)
end

function W.draw(G, p, s)
    UI.panel(60, 56, 600, 348, 0.97)
    UI.fit(L("wardrobe.title", L.line(p.char, "name")), 80, 64, 3, nil, 560, "center")
    -- 分类页签（沿用服装店样式：←→ 小格 + 各分类件数，当前分类高亮）
    local Outing = G.outing
    local secs, cur = {}, nil
    for _, sec in ipairs(Outing.shop_sections(s.items)) do
        if sec.cat ~= "none" then secs[#secs + 1] = sec; if s.sel >= sec.first and s.sel < sec.first + sec.n then cur = #secs end end
    end
    if #secs > 0 then
        local hw, x0, tw = 32, 80, 370
        UI.fit(L("shop.cat.hint"), x0, 113, 1, { 0.45, 0.4, 0.38 }, hw, "center")
        local cw = (tw - hw - 4) / #secs
        for i, sec in ipairs(secs) do
            local tx = x0 + hw + 2 + (i - 1) * cw
            if i == cur then love.graphics.setColor(UI.C.yellow); love.graphics.rectangle("fill", tx, 110, cw - 4, 28, 6, 6) end
            UI.fit(L("shop.cat." .. sec.cat, sec.n), tx + 3, 113, 1, nil, cw - 10, "center")
        end
    end
    -- 列表（最多 6 行，选中项滚动进视野）
    local top = math.max(1, math.min(s.sel - 2, #s.items - VISIBLE + 1))
    local act = W.active(p, G.festival.day)
    -- 先画选中条再写字：下一行的高亮条不会盖住上一行字的下伸笔画
    local sel_row = s.sel - top + 1
    if sel_row >= 1 and sel_row <= VISIBLE then
        love.graphics.setColor(UI.C.yellow); love.graphics.rectangle("fill", 80, 148 + (sel_row - 1) * 30 - 2, 370, 29, 8, 8)
    end
    for row = 1, VISIBLE do
        local it = s.items[top + row - 1]
        if not it then break end
        local y = 148 + (row - 1) * 30
        UI.fit(label(G, p, it), 90, y, 2, nil, 290, "left")
        if it.kind == act or (it.kind == "outfit" and it.o.id == act) then UI.fit(L("wardrobe.on"), 380, y + 2, 1, UI.C.red, 66, "right") end
    end
    if #s.items == 2 then UI.fit(L("wardrobe.empty"), 80, 336, 1, nil, 370, "left") end
    -- 右边：选中那一项穿上后的样子
    local it = s.items[s.sel]
    local c = G.chars[p.char]
    local img = c.img
    if it.kind == "outfit" then img = c.outfit[it.o.id] or img
    elseif it.kind == "follow" then
        local id = G.festival.wear[p.char]
        img = id and c.outfit[id] or (p.wear and not W.manual(p, G.festival.day) and c.outfit[p.wear]) or img
    end
    if img then
        local k = math.min(230 / img:getHeight(), 170 / img:getWidth())
        UI.char(img, 555, 338, k)
    end
    UI.fit(L("wardrobe.hint"), 80, 372, 1, nil, 560, "center")
end

return W

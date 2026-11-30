-- 服装目录体检（g8）：每个 id 唯一、分类合法、登记的每只角色都有图、三语名字/地区/系列标签齐全、
-- 节日自动穿的季节 id 存在；商店分类跳转（←→）在真实分类顺序上来回不丢。
local Outfits, L, Festival = require("outfits"), require("lang"), require("festival")
local M = {}
local EN = { "chiikawa", "hachiware", "usagi" }

function M.audit(G, log, jump)
    local seen, cats, n = {}, { anime = 0, regional = 0, plush = 0 }, 0
    local valid_cat = { anime = true, regional = true, plush = true }
    local seasons = {}
    for _, e in ipairs(Festival.events) do seasons[e.id] = true end
    for _, o in ipairs(Outfits) do
        assert(not seen[o.id], "Duplicate outfit id " .. o.id); seen[o.id] = true
        assert(valid_cat[o.category], "Outfit category " .. o.id .. "=" .. tostring(o.category))
        assert(type(o.price) == "number" and o.price > 0, "Outfit price " .. o.id)
        assert(#o.chars > 0, "Outfit characters " .. o.id)
        if o.category == "regional" then assert(o.region, "Regional outfit needs a region: " .. o.id) end
        if o.category == "plush" then assert(o.series, "Plush outfit needs a series: " .. o.id) end
        if o.season then assert(seasons[o.season], "Unknown festival season " .. o.season .. " on " .. o.id) end
        cats[o.category] = cats[o.category] + 1
        for _, c in ipairs(o.chars) do
            local f = "assets/outfit/" .. EN[c] .. "_" .. o.id .. ".png"
            assert(love.filesystem.getInfo(f), "Listed outfit image missing: " .. f)
            assert(G.chars[c].outfit[o.id], "Outfit texture loaded: " .. f)
            for _, code in ipairs(L.order) do
                assert(L.strings[code][Outfits.key(o, c)], "Outfit name " .. code .. "/" .. Outfits.key(o, c))
            end
            n = n + 1
        end
        local tag = Outfits.tag(o)
        if tag then for _, code in ipairs(L.order) do assert(L.strings[code][tag], "Outfit tag " .. code .. "/" .. tag) end end
    end
    for _, cat in ipairs(Outfits.CATS) do
        for _, code in ipairs(L.order) do assert(L.strings[code]["shop.cat." .. cat], "Shop category name " .. cat) end
    end
    -- 商店顺序：原作 → 地区 → 公仔，同类连续；←→ 跳到每类第一件，绕一圈回到原处
    for c = 1, 3 do
        local stock = Outfits.for_char(c, G.chars[c].outfit)
        local opts, rank, last = {}, { anime = 1, regional = 2, plush = 3 }, 0
        for _, o in ipairs(stock) do
            assert(rank[o.category] >= last, "Shop keeps categories together"); last = rank[o.category]
            opts[#opts + 1] = { cat = o.category }
        end
        opts[#opts + 1] = { cat = "none" }
        if jump then
            local sel, visited = 1, 0
            repeat
                local j = jump(opts, sel, 1); if not j then break end
                assert(j == 1 or opts[j].cat ~= opts[j - 1].cat, "Jump lands on a category start")
                sel = j; visited = visited + 1
            until sel == 1 or visited > 10
            assert(sel == 1, "Category jump cycles back to the first item")
            local back = jump(opts, 1, -1)
            assert(back and opts[back].cat == "none", "Left from first item goes to the usual-look row")
        end
    end
    log(string.format("outfits catalogue: anime=%d regional=%d plush=%d ids, %d character images; names/tags/categories/jump=OK",
        cats.anime, cats.regional, cats.plush, n))
end

-- CHII_TEST=outfits：真实外出菜单进服装店，←→ 跳到每个分类截图、买一件限定服装，再回家三只穿限定服装截图。
local Dc = require("tests.daily_common")
M.prepare = Dc.prepare
function M.new(ctx)
    local f, steps = ctx.family, {}
    local function add(st) steps[#steps + 1] = st end
    for _, q in ipairs(f.pets) do q.coins = 99999 end
    -- CHII_OUTFIT_SHOTS=id1,id2,...：只截图——服装店里光标逐件停在这些服装上（审新服装用）
    local only = os.getenv("CHII_OUTFIT_SHOTS")
    if only then
        local want = {}
        for id in only:gmatch("[^,]+") do want[id] = true end
        for c = 1, 3 do
            add({ act = function() ctx.pick(c); ctx.place("shop") end })
            local stock = Outfits.for_char(c, ctx.G.chars[c].outfit)
            for i, o in ipairs(stock) do
                if want[o.id] then
                    add({ act = function() ctx.scene().osel = i end,
                          shot = "ns_" .. c .. "_" .. o.id, verify = function()
                        local s = ctx.scene(); assert(s.place.opts[s.osel].outfit == o.id, "cursor on " .. o.id)
                    end })
                end
            end
            add({ act = function() ctx.press("b") end })
        end
        return Dc.sequence(ctx, steps)
    end
    for c = 1, 3 do
        local stock = Outfits.for_char(c, ctx.G.chars[c].outfit)
        local ltd = {}
        for _, o in ipairs(stock) do if o.category ~= "anime" then ltd[#ltd + 1] = o end end
        add({ act = function() ctx.pick(c); ctx.place("shop") end, shot = "o" .. c .. "_shop_anime",
              verify = function() assert(ctx.scene().place.shop and ctx.scene().osel == 1) end })
        local seen = {}
        for _, o in ipairs(ltd) do
            if not seen[o.category] then
                seen[o.category] = true
                add({ act = function() ctx.press("right") end, shot = "o" .. c .. "_shop_" .. o.category, verify = function()
                    local s = ctx.scene(); local opt = s.place.opts[s.osel]
                    assert(opt.cat == o.category, "Right jumps to " .. o.category .. " (got " .. tostring(opt.cat) .. ")")
                end })
                if o == ltd[1] then
                    add({ act = function() ctx.press("a") end, shot = "o" .. c .. "_shop_bought", verify = function()
                        assert(f.pets[c].owned[o.id] and f.pets[c].wear == o.id, "Bought limited outfit " .. o.id)
                    end })
                end
            end
        end
        add({ act = function() ctx.press("right") end, verify = function()
            local s = ctx.scene(); assert(s.place.opts[s.osel].cat == "none", "Right reaches usual look")
        end })
        add({ act = function() ctx.press("right") end, verify = function()
            assert(ctx.scene().osel == 1, "Right wraps to the first item")
        end })
    end
    -- 2026-11-03 作者：外出里 L1/R1 换角色；服装店光标停在哪件就预览哪件，不买不改存档，离开就换回
    local G, before = ctx.G, {}
    add({ act = function()
        for c = 1, 3 do before[c] = { wear = f.pets[c].wear, owned = 0 }; for _ in pairs(f.pets[c].owned or {}) do before[c].owned = before[c].owned + 1 end end
        ctx.pick(1); ctx.place("shop")
    end })
    add({ act = function() ctx.press("down") end, shot = "o_preview_1", verify = function()
        local s = ctx.scene(); local o = s.place.opts[s.osel]
        assert(s.osel == 2 and o.outfit, "Cursor on an outfit")
        assert(G.roam.wear(1) == G.chars[1].outfit[o.outfit], "Selected outfit previews on Chiikawa")
        assert(f.pets[1].wear == before[1].wear, "Preview does not change saved wear")
    end })
    add({ act = function() ctx.press("r1") end, shot = "o_preview_switch", verify = function()
        local s = ctx.scene(); local o = s.place.opts[s.osel]
        assert(f.current == 2 and s.place.shop, "R1 switches to Hachiware inside the shop")
        assert(G.roam.wear(2) == (o.outfit and G.chars[2].outfit[o.outfit] or nil), "Preview follows the new character")
        local n = 0; for _ in pairs(f.pets[2].owned or {}) do n = n + 1 end
        assert(n == before[2].owned and f.pets[2].wear == before[2].wear, "Switching does not buy or wear")
    end })
    add({ act = function() ctx.press("l1") end, verify = function()
        assert(f.current == 1 and ctx.scene().place.shop, "L1 switches back")
    end })
    add({ act = function() ctx.press("b") end, verify = function()
        assert(not ctx.scene().place, "B leaves the shop")
        local id = G.festival:wear_id(f.pets[1])
        assert(G.roam.wear(1) == (id and G.chars[1].outfit[id] or nil), "Leaving the shop restores the real outfit")
    end })
    add({ act = function() ctx.press("r1") end, verify = function()
        assert(f.current == 2 and not ctx.scene().place, "R1 also switches on the outing map")
    end })
    add({ act = function()
        for c = 1, 3 do
            local p = f.pets[c]
            if p.wear then p.manual_wear_day = ctx.G.festival.day end
            p.sleeping = false
        end
        ctx.home()
    end, shot = "o_home_wearing" })
    add({ act = function() end, shot = "o_home_wearing2" })
    local seq = Dc.sequence(ctx, steps)
    local finish = ctx.finish
    ctx.finish = function(code) ctx.log("outfits shop/category jump/purchase/preview/L1-R1 switch/home wear=OK"); finish(code) end
    return seq
end

return M

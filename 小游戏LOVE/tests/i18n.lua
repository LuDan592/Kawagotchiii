-- 所有 CHII_TEST 模式都检查：完整翻译、格式参数一致、实际 LÖVE 字体无缺字。
local M = {}

function M.audit(L, UI, log)
    local utf8 = require("utf8")
    local Pet, Outfits = require("pet"), require("outfits")
    local count = 0
    local function signature(s)
        local out = {}
        for spec in s:gmatch("%%([sd])") do out[#out + 1] = spec end
        return table.concat(out)
    end
    for key, zh in pairs(L.strings.zh) do
        count = count + 1
        for _, code in ipairs(L.order) do
            local s = assert(L.strings[code][key], code .. "/" .. key)
            assert(signature(s) == signature(zh), "Format mismatch: " .. code .. "/" .. key)
            for _, point in utf8.codes(s) do
                if point >= 32 then
                    assert(UI.fonts_for(code)[2]:hasGlyphs(utf8.char(point)),
                        string.format("Missing glyph U+%04X in %s/%s", point, code, key))
                end
            end
        end
    end
    local official={['char.1.name']={'ちいかわ','Chiikawa'},['char.2.name']={'ハチワレ','Hachiware'},
        ['char.3.name']={'うさぎ','Usagi'},['cast.momonga']={'モモンガ','Momonga'},
        ['cast.kurimanju']={'くりまんじゅう','Kurimanju'},['cast.rakko']={'ラッコ','Rakko'},
        ['cast.shisa']={'シーサー','Shisa'},['cast.furuhonya']={'古本屋','Furuhonya'},
        ['cast.pochette']={'ポシェットの鎧さん','Pochette no Yoroi-san'},
        ['cast.ramen_yoroi']={'ラーメンの鎧さん','Ramen no Yoroi-san'},
        ['cast.roudou_yoroi']={'労働の鎧さん','Roudou no Yoroi-san'}}
    for key,pair in pairs(official) do
        assert(L.strings.ja[key]==pair[1] and L.strings.en[key]==pair[2],'Official character name: '..key)
    end
    for _, code in ipairs(L.order) do assert(UI.fonts_for(code)[2]:hasGlyphs("♥←→↑↓…～！"), "Missing UI symbol: " .. code) end
    -- 语言纯度（不论是否显示）：英文不夹中日文，中文不夹假名；原作短引和语言名本身除外。
    local allow={zh={'エリアE'},en={'中文','日本語'}}
    for key in pairs(L.strings.zh) do
        for _,code in ipairs({'zh','en'}) do
            local s=L.strings[code][key]
            for _,frag in ipairs(allow[code]) do s=s:gsub(frag,'') end
            for _,c in utf8.codes(s) do
                local kana,han=c>=0x3040 and c<=0x30ff,c>=0x4e00 and c<=0x9fff
                assert(not (code=='en' and (kana or han)) and not (code=='zh' and kana),
                    string.format('Mixed language in %s/%s: %s',code,key,L.strings[code][key]))
            end
        end
    end
    local previous = L.current
    assert(L.set(nil) == "zh" and L.set("invalid") == "zh", "Legacy language default")
    for _, code in ipairs(L.order) do
        assert(L.set(code) == code)
        assert(L("app.title") == "Kawagotchiii", "Display title must match in all languages: " .. code)
        assert(UI.font[2] == UI.fonts_for(code)[2] and UI.font_variant_current == (code == "ja" and "ja" or "zh_hans"),
            "Font must follow language: " .. code)
        assert(L.cycle(1) and L.cycle(-1) == code, "Language cycle")
        for char = 1, 3 do
            for _, mood in ipairs({ "name", "hello", "happy", "hungry", "dirty", "tired", "bored", "sleep" }) do
                assert(L.line(char, mood) ~= "", "Missing character line")
            end
        end
    end
    L.set(previous)
    local p = Pet.new(1, 0)
    p.coins = 100
    local ok, key = Pet.buy_outfit(p, Outfits[1])
    assert(ok and key == "pet.bought" and p.coins == 70 and p.wear == "pajama")
    ok, key = Pet.buy_outfit(p, Outfits[1])
    assert(not ok and key == "pet.owned" and p.coins == 70)
    p.coins = 0
    ok, key = Pet.buy_outfit(p, Outfits[2])
    assert(not ok and key == "pet.no_coins" and not p.owned.ghost)
    log(string.format("i18n keys=%d languages=3 glyphs=OK formats=OK symbols=OK purity=OK", count))
end

return M

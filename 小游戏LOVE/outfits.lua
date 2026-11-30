-- 服装（按原作实际穿过的款式，见 资料/官方设定调研.md 第 2、5.1 节）
-- chars：哪几只在原作里穿过（1 吉伊卡哇 2 小八 3 乌萨奇）；每只的款式不同的，名字按角色区分
-- 图片：assets/outfit/<角色文件名>_<id>.png，没有图的不上架
local L = require("lang")
local O = {
    { id = "pajama",    price = 30, chars = { 1, 2, 3 } },
    { id = "ghost",     price = 35, chars = { 1, 2, 3 } },
    { id = "apron",     price = 30, chars = { 1 } },
    { id = "raincoat",  variant = true, price = 40, chars = { 1, 2, 3 } },
    { id = "mushroom",  variant = true, price = 45, chars = { 1, 2, 3 } },
    { id = "octopus",   price = 50, chars = { 1, 2, 3 } },
    { id = "blackcat",  price = 50, chars = { 1, 2, 3 } },
    { id = "gingerman", price = 55, chars = { 1, 2, 3 } },
    { id = "xmas2022",  variant = true, price = 60, chars = { 1, 2, 3 } },
    { id = "hakama",    price = 80, chars = { 1, 2, 3 } },
    { id = "devil",     price = 65, chars = { 1 } },
    { id = "zombie",    price = 60, chars = { 1, 2, 3 } },
    { id = "nurse",     price = 55, chars = { 1, 2 } },
    { id = "surgeon",   price = 55, chars = { 3 } },
    { id = "tanabata",  variant = true, price = 80, chars = { 1, 2, 3 } },
    { id = "whitexmas", price = 75, chars = { 1, 2, 3 } },
    { id = "prison",    price = 40, chars = { 1, 2, 3 } },
    { id = "roastchicken", price = 60, chars = { 1, 2 } },
    { id = "acorn",     price = 45, chars = { 1, 2, 3 } },
    { id = "magical",   price = 90, chars = { 1, 2, 3 } },
}

-- 素材里的中文名 → id（给整理图片的脚本用）
O.SRC = {
    ["睡衣"] = "pajama", ["幽灵服"] = "ghost", ["围裙"] = "apron", ["雨衣"] = "raincoat",
    ["蘑菇"] = "mushroom", ["章鱼服"] = "octopus", ["黑猫服"] = "blackcat",
    ["姜饼人"] = "gingerman", ["圣诞2022"] = "xmas2022", ["纹付袴"] = "hakama",
    ["小恶魔"] = "devil", ["丧尸"] = "zombie", ["护士"] = "nurse", ["手术医生"] = "surgeon",
    ["七夕"] = "tanabata", ["彦星装"] = "tanabata", ["織姫装"] = "tanabata",
    ["白圣诞"] = "whitexmas", ["囚服"] = "prison", ["烤鸡腿"] = "roastchicken",
    ["橡果帽"] = "acorn", ["魔法少女"] = "magical",
}

function O.key(o, char)
    return "outfit." .. o.id .. (o.variant and ("." .. char) or "")
end

function O.name(o, char)
    return L(O.key(o, char))
end

-- 分类（商店里 ←→ 切换）：anime 原作动画/漫画；regional 官方地区限定（ご当地）；plush 官方公仔/玩偶限定
O.CATS = { "anime", "regional", "plush" }
local CAT_ORDER = { anime = 1, regional = 2, plush = 3 }
for _, o in ipairs(O) do o.category = o.category or "anime" end
for _, o in ipairs(require("outfits_ltd")) do O[#O + 1] = o end

-- 某只角色能买的（官方出过 + 已经有图），按 原作 → 地区限定 → 公仔限定 排，同类保持登记顺序
function O.for_char(char, imgs)
    local list = {}
    for i, o in ipairs(O) do
        for _, c in ipairs(o.chars) do
            if c == char and imgs[o.id] then list[#list + 1] = { o, i } end
        end
    end
    table.sort(list, function(a, b)
        local ca, cb = CAT_ORDER[a[1].category], CAT_ORDER[b[1].category]
        if ca ~= cb then return ca < cb end
        return a[2] < b[2]
    end)
    for i, e in ipairs(list) do list[i] = e[1] end
    return list
end

-- 商品行右侧的小标签：地区限定写地区，公仔限定写系列（lang 键）
function O.tag(o)
    return o.region and ("region." .. o.region) or o.series and ("series." .. o.series) or nil
end

return O

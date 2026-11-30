-- 节日配角饰品（g5）：数据、真实绘制路径、日期窗口；并按当天节日出一张配角总览图。
local N = require("npc_festival")
local Festival = require("festival")
local Cast = require("cast")
local Textures = require("textures")
local UI = require("ui")
local M = {}

-- 每张配角图在游戏里的最大显示比例（来访在家 0.9；比赛 0.82；狮萨上菜 0.82×0.85；小游戏栗子馒头 0.65×124/240）
local function game_scale(path)
    if path:find("contest/server_shisa") then return 0.82 * 0.85 end
    if path:find("contest/") or path:find("toubatsu/") then return 0.82 end
    if path:find("minigames/") then return 0.65 * 124 / 240 end
    if path:find("ode%.png") then return 0.82 * 0.85 end          -- 只在比赛观众席
    if path:find("yoroi") and not path:find("pochette") or path:find("shopkeeper") then return 0.7 end  -- 店员 0.65、观众 0.7
    return 0.9
end

local function sorted_paths()
    local list = {}
    for p in pairs(N.anchors) do list[#list + 1] = p end
    table.sort(list)
    return list
end

-- 画一张配角图到小画布上，数饰品可能出现的头顶以上区域的不透明像素
local function head_pixels(path, id)
    local g = love.graphics
    local img = assert(Textures.image(path), path)
    local a = N.anchors[path]
    local c = g.newCanvas(300, 300)
    N.force = id or false
    g.push("all"); g.setCanvas(c); g.clear(0, 0, 0, 0)
    UI.char(img, 150, 280, 1)
    g.pop()
    N.force = nil
    local data = c:newImageData()
    local top = 280 - img:getHeight() + a.top
    local n = 0
    for y = 0, math.max(0, math.floor(top + a.w * 0.2)) do
        for x = 0, 299 do
            local _, _, _, al = data:getPixel(x, y)
            if al > 0.5 then n = n + 1 end
        end
    end
    return n
end

function M.audit(G, log)
    local paths = sorted_paths()
    assert(#paths >= 50, "All drawn NPC images have head anchors")
    for _, p in ipairs(paths) do
        local a = N.anchors[p]
        local img = assert(Textures.image(p), "Anchor image exists " .. p)
        assert(a.cx > 0 and a.cx < img:getWidth() and a.top >= 0 and a.top < img:getHeight() * 0.5 and a.w > 20, "Anchor inside head " .. p)
    end
    -- 屏幕上画过的每个配角 id 都有锚点（cast 立绘、店员）；没画过的哥布林/吉伊卡布不需要
    for _, id in ipairs({"momonga", "kurimanju", "rakko", "shisa", "furuhonya", "ode", "ramen_yoroi", "roudou_yoroi", "pochette", "grass_yoroi"}) do
        local img = assert(Cast.images[id], id)
        assert(N.anchors[img.path], "Anchor for cast " .. id)
    end
    assert(N.anchors["assets/shopkeeper.png"], "Shop armor-san anchor")
    for id, spec in pairs(N.PINS) do
        assert(love.filesystem.getInfo(spec.path, "file"), "Pin art " .. spec.path)
        assert(Festival.for_date(({halloween = "2026-10-31", christmas = "2026-12-24", newyear = "2027-01-01", tanabata = "2026-07-07"})[id]).id == id)
    end
    -- g5b：每张有锚点的配角图在四个节日都有东西戴（帽子层或发夹）
    for _, e in ipairs(Festival.events) do
        for _, p in ipairs(paths) do assert(N.style(p, e.id), "Every NPC image dressed " .. p .. " " .. e.id) end
    end
    -- 戴帽子的配角：万圣节和圣诞都有真戴上的帽子层，帽子层不往下盖到眼睛（基准立绘里眼睛线以上）
    local EYE = {rakko = 0.36, shisa = 0.27, furuhonya = 0.30, kurimanju = 0.36, momonga = 0.36}
    for npc, base in pairs(N.BASE) do
        local B = N.anchors[base]
        for _, id in ipairs({"christmas", "halloween"}) do
            local h = assert(N.hats[npc] and N.hats[npc][id], "Worn hat layer " .. npc .. " " .. id)
            local img = assert(Textures.image(h.path), h.path)
            local bottom = h.y0 + img:getHeight() * h.scale
            assert(bottom <= B.top + EYE[npc] * B.w + 1.5, "Hat stays above the eyes " .. npc .. " " .. id .. " " .. bottom)
            assert(h.y0 < B.top, "Hat covers the crown " .. npc .. " " .. id)
        end
    end
    -- 头盔/帽子/头巾的配角万圣节、圣诞别发夹，不叠第二顶帽子
    for _, p in ipairs({"assets/cast/ode.png", "assets/cast/ramen_yoroi.png", "assets/shopkeeper.png", "assets/contest/server_shisa_3.png"}) do
        assert(N.style(p, "christmas").kind == "pin" and N.style(p, "halloween").kind == "pin", "Pin, not a stacked hat " .. p)
    end
    -- 和主角节日装同一窗口：前一天/后一天没有，第一天/最后一天有
    local probe = "assets/cast/kurimanju.png"
    for _, e in ipairs(Festival.events) do
        local function at(m, d)
            local real = Festival.date
            Festival.date = function() return string.format("2026-%02d-%02d", m, d) end
            N.force = nil; N.reset()
            local p = N.place(probe, 0, 0, 0, 1, 1, 62, 133)
            Festival.date = real; N.reset()
            return p ~= nil
        end
        assert(at(e.month, e.first) and at(e.month, e.last), "Accessory on festival edges " .. e.id)
        assert(not at(e.month, e.last + 1), "No accessory after " .. e.id)
        if e.first > 1 then assert(not at(e.month, e.first - 1), "No accessory before " .. e.id) end
    end
    -- 真实绘制：节日时头顶以上多出饰品像素，平日完全没有；左右翻转也跟着翻
    for _, p in ipairs({"assets/cast/kurimanju.png", "assets/cast/roudou_yoroi.png", "assets/contest/rakko_eat_5.png", "assets/shopkeeper.png"}) do
        local plain = head_pixels(p, nil)
        for _, id in ipairs({"christmas", "halloween"}) do
            local n = head_pixels(p, id)
            assert(n > plain + 15, "Festival accessory drawn at the head " .. p .. " " .. id .. " " .. n .. "/" .. plain)
        end
    end
    N.force = "christmas"
    local a = N.place("assets/contest/server_shisa_1.png", 100, 300, 0, 0.7, 0.7, 69, 173)
    local b = N.place("assets/contest/server_shisa_1.png", 100, 300, 0, -0.7, 0.7, 69, 173)
    assert(a and b and math.abs((a.x - 100) + (b.x - 100)) < 0.01 and a.flip == 1 and b.flip == -1, "Mirrored server keeps pin on head")
    N.force = "newyear"
    assert(N.place("assets/cast/chiikawa_missing.png", 0, 0) == nil and N.place(probe, 0, 0, 0, 1, 1, 0, 0) ~= nil)
    N.force = false
    assert(N.place(probe, 0, 0) == nil, "No accessory outside festivals")
    N.force = nil
    log("npc festival accessories: " .. #paths .. " anchors / 4 festivals / date windows / real draw / mirror / ordinary day=OK")
end

-- 当天节日的配角总览：每张图按游戏内最大比例画在背景上，写到 shots/npc_<节日>.png
function M.sheet(G, shots)
    local id = N.event_id()
    if not id or not shots then return end
    local g = love.graphics
    local paths = sorted_paths()
    local cols, tw, th = 10, 160, 280
    local rows = math.ceil(#paths / cols)
    local c = g.newCanvas(cols * tw, rows * th)
    g.push("all"); g.setCanvas(c); g.clear(0.93, 0.89, 0.8, 1)
    for i, p in ipairs(paths) do
        local x, y = ((i - 1) % cols) * tw, math.floor((i - 1) / cols) * th
        g.setColor(((i + math.floor((i - 1) / cols)) % 2 == 0) and {0.86, 0.9, 0.82} or {0.95, 0.9, 0.82})
        g.rectangle("fill", x, y, tw, th)
        local img = Textures.image(p)
        local s = game_scale(p)
        UI.char(img, x + tw / 2, y + th - 8, s, p:find("server_shisa_[2468]") and -1 or nil)
        g.setColor(0.2, 0.2, 0.2)
        g.print((p:match("([^/]+)%.png$")), x + 2, y + 2, 0, 0.8, 0.8)
    end
    g.pop()
    local f = assert(io.open(shots .. "/npc_" .. id .. ".png", "wb"))
    f:write(c:newImageData():encode("png"):getString()); f:close()
end
return M

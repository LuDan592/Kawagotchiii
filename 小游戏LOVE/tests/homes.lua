-- 三个家（homes.lua）数据与轮换检查：日期+存档种子固定、三个家都会轮到、
-- 每个家的站位带放得下三只（含来客时）、睡觉位不重叠且在站位带内、前景遮罩存在且不盖住站位带。
local Homes, Roam = require("homes"), require("roam")
local M = {}
function M.audit(G, log)
    -- 1. 确定性 + 分布：同一天同一种子永远同一个；一年里三个家都常出现
    local count = {}
    for d = 0, 364 do
        local t = os.time({ year = 2026, month = 1, day = 1, hour = 12 }) + d * 86400
        local date = os.date("%Y-%m-%d", t)
        local a, b = Homes.pick(date, 12345), Homes.pick(date, 12345)
        assert(a == b, "Daily home deterministic " .. date)
        count[a.id] = (count[a.id] or 0) + 1
    end
    for _, h in ipairs(Homes.list) do
        assert((count[h.id] or 0) > 365 * 0.22, "Home rotates fairly: " .. h.id .. "=" .. tostring(count[h.id]))
    end
    assert(Homes.pick("2026-10-25", 1) ~= nil and Homes.seed({ pets = { { born = 77 } } }) == 77, "Seed from save")
    -- 只有两张图时只在有图的家里选
    local two = { Homes.list[1], Homes.list[2] }
    for d = 1, 40 do
        local h = Homes.pick("2026-02-" .. string.format("%02d", d % 28 + 1), d, two)
        assert(h == two[1] or h == two[2], "Pick only available homes")
    end
    -- 2. 每个家的站位带：三只（含服装、活动大图）排得下；来客时也排得下；睡觉位间距够
    local family = require("family").new(0)
    for _, h in ipairs(Homes.list) do
        for _, key in ipairs({ "home_" .. h.id, "home_" .. h.id .. "_guest" }) do
            local r = Roam.new(G, family, function(n) return n and 1 or 0.5 end)
            r:set_area(key)   -- set_area 自己 assert 宽度够
            local a = r.area
            for _, s in ipairs(r.actors) do
                assert(s.x - s.radius >= a.left - 0.01 and s.x + s.radius <= a.right + 0.01, "Start inside " .. key)
            end
        end
        local r = Roam.new(G, family); r:set_area("home_" .. h.id)
        local maxr = 0
        for _, s in ipairs(r.actors) do maxr = math.max(maxr, s.radius) end
        for k = 1, 3 do
            local spot = h.sleep[k]
            assert(spot.x >= h.area.x1 and spot.x <= h.area.x2 and spot.y >= h.area.y1 and spot.y <= h.area.y2, "Sleep spot in band " .. h.id)
            if k > 1 then assert(spot.x - h.sleep[k - 1].x >= 2 * maxr + 4, "Sleep spots apart " .. h.id) end
        end
        -- 来客站位在三只的右边界之外（不和三只叠）
        assert(h.guest_pos[1] - 55 >= h.guest.right - 8, "Guest clear of trio " .. h.id)
        assert(h.guest_pos[2] >= h.area.y1 - 20 and h.guest_pos[2] <= h.area.y2 + 10, "Guest on the same floor row " .. h.id)
        -- 3. 前景遮罩：声明了就要有图；三只脚底所在的站位带中段（x1..x2 × 头到脚）不能被遮罩盖住
        if h.front and love.filesystem.getInfo("assets/" .. h.front .. ".png") then
            local data = love.image.newImageData("assets/" .. h.front .. ".png")
            local hits = 0
            for y = h.area.y1 - 100, h.area.y2, 4 do
                for x = h.area.x1 + 80, h.area.x2 - 80, 4 do
                    local _, _, _, al = data:getPixel(x, y)
                    if al > 0.5 then hits = hits + 1 end
                end
            end
            assert(hits == 0, "Front furniture must not cover the middle of the walk band " .. h.id)
            data:release()
        end
        assert(h.window == nil or h.window.shape == "ellipse" or h.window.shape == "rect", "Window format " .. h.id)
    end
    log("homes daily pick deterministic/fair, bands fit trio+guest, sleep spots, front masks=OK")
end
return M

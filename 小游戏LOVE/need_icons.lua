-- 状态小图标（2026-11-04；11-03 作者：心情不改脸，改成头顶冒小图标）。
-- 某项需求很低时，角色头顶冒一个小对话泡，里面一个简单图标；只显示最急的一项，轻轻上下浮。
-- 饿＝小饭碗、脏＝水滴、困＝Z、不开心＝小乌云。睡着时不显示。
local N = {}
N.LOW = 25
function N.pick(p)
    if p.sleeping then return nil end
    local best, kind = N.LOW, nil
    for _, k in ipairs({ { "hunger", "bowl" }, { "clean", "drop" }, { "energy", "zzz" }, { "happy", "cloud" } }) do
        local v = tonumber(p[k[1]]) or 100
        if v < best then best, kind = v, k[2] end
    end
    return kind
end
local INK = { 0.24, 0.2, 0.2 }
local function icon(kind, x, y)
    local g = love.graphics
    if kind == "bowl" then
        -- 一碗白饭：上面白色饭团鼓起，下面红色碗
        g.setColor(1, 1, 1); g.arc("fill", x, y - 1, 7, math.pi, 2 * math.pi)
        g.setColor(INK); g.setLineWidth(1.2); g.arc("line", "open", x, y - 1, 7, math.pi, 2 * math.pi)
        g.setColor(0.86, 0.3, 0.28); g.arc("fill", x, y - 1, 8, 0, math.pi)
        g.setColor(INK); g.arc("line", "open", x, y - 1, 8, 0, math.pi); g.line(x - 8, y - 1, x + 8, y - 1)
    elseif kind == "drop" then
        g.setColor(0.55, 0.78, 0.95); g.polygon("fill", x, y - 9, x - 5, y, x + 5, y); g.circle("fill", x, y + 1, 5)
        g.setColor(INK); g.setLineWidth(1.2); g.circle("line", x, y + 1, 5)
    elseif kind == "zzz" then
        g.setColor(0.35, 0.4, 0.7); g.setLineWidth(2)
        g.line(x - 6, y - 6, x + 3, y - 6, x - 6, y + 3, x + 3, y + 3)
        g.setLineWidth(1.5); g.line(x + 3, y - 10, x + 8, y - 10, x + 3, y - 5, x + 8, y - 5)
    else
        g.setColor(0.7, 0.72, 0.8); g.circle("fill", x - 4, y, 5); g.circle("fill", x + 3, y - 2, 6); g.circle("fill", x + 7, y + 1, 4)
        g.setColor(0.45, 0.6, 0.9); g.rectangle("fill", x - 3, y + 6, 1.5, 3); g.rectangle("fill", x + 3, y + 7, 1.5, 3)
    end
end
-- roam：G.roam；family.pets 对应 roam.actors
function N.draw(roam, family, t)
    if not (roam and roam.actors and family) then return end
    t = t or love.timer.getTime()
    for i, s in ipairs(roam.actors) do
        local p = family.pets[i]
        local kind = p and N.pick(p)
        if kind and s.x and s.y and s.height then
            -- 头顶右边（s.height 是最大画布高，脸大约在 0.7 处），不碰上方提示条和左上面板
            local x = s.x + 40
            local y = s.y - s.height * 0.78 + math.sin(t * 2.2 + i) * 2
            if x < 250 and y < 268 then y = 268 end   -- 别钻到左上状态栏/小目标面板下面
            love.graphics.push(); love.graphics.translate(x, y); love.graphics.scale(1.35)
            love.graphics.setColor(1, 1, 1, 0.97); love.graphics.circle("fill", 0, 0, 13)
            love.graphics.polygon("fill", -7, 8, -2, 12, -14, 17)
            love.graphics.setColor(INK); love.graphics.setLineWidth(1.5); love.graphics.circle("line", 0, 0, 13)
            icon(kind, 0, 0)
            love.graphics.pop()
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end
return N

-- 触屏虚拟键：每个键触发正确动作、多点同按、按住、滑动换方向；掌机永不绘制；各屏幕布局不压游戏画面。
local Touch = require("touch")
local M = {}

local EXPECT = { a = "a", b = "b", x = "x", y = false, start = "start", back = "start",
                 leftshoulder = "l1", rightshoulder = "r1",
                 dpup = "up", dpdown = "down", dpleft = "left", dpright = "right" }

local function center(L, id)
    for _, c in ipairs(L.controls) do
        if c.id == id then
            if c.shape == "circle" then return c.x, c.y end
            return c.x + c.w / 2, c.y + c.h / 2
        end
        if c.shape == "dpad" and id:match("^dp") then
            local v = ({ dpup = { 0, -1 }, dpdown = { 0, 1 }, dpleft = { -1, 0 }, dpright = { 1, 0 } })[id]
            return c.x + v[1] * c.arm * 0.7, c.y + v[2] * c.arm * 0.7
        end
    end
    error("No control " .. id)
end

local function count_draw_calls(fn)
    local g, n, saved = love.graphics, 0, {}
    for _, k in ipairs({ "rectangle", "circle", "polygon", "print", "line" }) do
        saved[k] = g[k]; g[k] = function(...) n = n + 1; return saved[k](...) end
    end
    local ok, err = pcall(fn)
    for k, f in pairs(saved) do g[k] = f end
    assert(ok, err)
    return n
end

local function rects_overlap(ax, ay, aw, ah, bx, by, bw, bh)
    return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end

function M.run(ctx)
    local input, touch = ctx.input, ctx.G.touch
    local function clear() for k in pairs(input()) do input()[k] = nil end end

    -- 0) 试玩版金币（trial.lua，只在安卓 APK 包里有 trial.flag）：有标记→三只补到 99999（高于的不动），
    --    无标记→原样不变；开发目录/网页/掌机包里没有标记文件。
    do
        local Trial, Family = require("trial"), require("family")
        assert(not Trial.enabled(), "trial.flag must not exist outside the Android build")
        local fresh = Trial.apply(Family.new(os.time()), true)
        for _, p in ipairs(fresh.pets) do assert(p.coins == 99999, "Trial new save coins " .. tostring(p.coins)) end
        local old = Family.new(os.time()); old.pets[1].coins, old.pets[2].coins, old.pets[3].coins = 12, 99999, 123456
        Trial.apply(old, true)
        assert(old.pets[1].coins == 99999 and old.pets[2].coins == 99999 and old.pets[3].coins == 123456, "Trial top-up only raises")
        local plain = Family.new(os.time()); local before = {}
        for i, p in ipairs(plain.pets) do before[i] = p.coins end
        Trial.apply(plain, false); Trial.apply(plain)   -- 显式关闭、以及按真实标记（不存在）
        for i, p in ipairs(plain.pets) do assert(p.coins == before[i], "No flag must leave coins unchanged") end
        assert(Trial.apply(nil, true) == nil, "No save stays nil")
        ctx.log("touch: trial coins with flag=99999, without flag unchanged")
    end

    -- 1) 掌机：收到触摸也不启用、不画任何东西；Linux 桌面默认不启用；网页/iOS 默认启用。
    local handheld = Touch.new({ os = "Linux", handheld = true })
    handheld:pressed(1, 100, 100)
    assert(not handheld.enabled, "Handheld must never enable touch overlay")
    local n = count_draw_calls(function() assert(handheld:draw() == false) end)
    assert(n == 0, "Overlay drew on handheld: " .. n)
    local gx, gy, s = handheld:game_rect(640, 480, 720, 480)
    assert(math.abs(s - 640 / 720) < 1e-9 and gx == 0 and math.abs(gy - (480 - 480 * s) / 2) < 1e-9, "Handheld blit unchanged")
    assert(not Touch.new({ os = "Linux", handheld = false }).enabled, "Desktop Linux starts without overlay")
    assert(Touch.new({ os = "Web", handheld = false }).enabled and Touch.new({ os = "iOS", handheld = false }).enabled)
    assert(not Touch.new({ os = "Web", handheld = true }).enabled, "PortMaster flag wins")
    ctx.log("handheld never enables or draws overlay; web/iOS enable; blit unchanged=OK")

    -- 2) 正式实例：Mac 上先不启用，收到第一次触摸才启用。
    assert(not touch.enabled, "Mac test run starts without overlay")
    assert(count_draw_calls(function() touch:draw() end) == 0)
    clear()
    local L = Touch.layout(love.graphics.getDimensions())
    for id, want in pairs(EXPECT) do
        local x, y = center(L, id)
        assert(Touch.hit(L, x, y) == id, "Hit test " .. id)
        clear()
        love.touchpressed("t-" .. id, x, y, 0, 0, 1)
        assert(touch.enabled, "First touch enables overlay")
        local got = {}
        for k in pairs(input()) do got[#got + 1] = k end
        if want then
            assert(#got == 1 and input()[want], ("%s -> %s, got {%s}"):format(id, want, table.concat(got, ",")))
        else
            assert(#got == 0, id .. " should not map to a game action, got " .. table.concat(got, ","))
        end
        assert(touch:is_down(id), "Pressed state for feedback " .. id)
        love.touchreleased("t-" .. id, x, y, 0, 0, 1)
        assert(not touch:is_down(id), "Released " .. id)
    end
    ctx.log("every virtual button emits its gamepad action (X = meet friend, Y unmapped)=OK")

    -- 3) 多点：按住右 + 按 A 同时生效；按住 A 期间 a_held 一直为真（比赛「按住 A 连吃」）。
    clear()
    local rx, ry = center(L, "dpright")
    local ax, ay = center(L, "a")
    love.touchpressed(1, rx, ry, 0, 0, 1)
    love.touchpressed(2, ax, ay, 0, 0, 1)
    assert(input().right and input().a, "Multi-touch D-pad + A")
    assert(ctx.G.a_held(), "Held A counts as a_down")
    clear()
    for _ = 1, 30 do touch:update(1 / 60) end
    assert(ctx.G.a_held() and touch:is_down("dpright"), "Hold persists across frames")
    assert(not input().a, "Holding does not repeat the press edge")
    -- 4) 不松手滑到左：松开右、按下左。
    local lx, ly = center(L, "dpleft")
    love.touchmoved(1, lx, ly, 0, 0, 1)
    assert(input().left and touch:is_down("dpleft") and not touch:is_down("dpright"), "Slide changes D-pad direction")
    love.touchreleased(2, ax, ay, 0, 0, 1)
    assert(not ctx.G.a_held() and touch:is_down("dpleft"), "Releasing A keeps D-pad held")
    love.touchreleased(1, lx, ly, 0, 0, 1)
    assert(next(touch.down) == nil, "All released")
    -- 5) 两根手指按同一个键：一根松开仍算按住。
    love.touchpressed(5, ax, ay, 0, 0, 1); love.touchpressed(6, ax + 2, ay, 0, 0, 1)
    love.touchreleased(5, ax, ay, 0, 0, 1)
    assert(ctx.G.a_held(), "Second finger still holds A")
    love.touchreleased(6, ax, ay, 0, 0, 1)
    assert(not ctx.G.a_held())
    clear()
    ctx.log("multi-touch, hold-A, slide between directions, two fingers on one key=OK")

    -- 6) 布局：iPhone 横/竖、iPad 横/竖、本窗口；按键都在屏内且不压游戏画面，横屏放两侧、竖屏放下方。
    local screens = { { "iPhone 横", 844, 390, "side" }, { "iPhone 竖", 390, 844, "below" },
                      { "iPhone SE 横", 667, 375, "side" }, { "iPhone SE 竖", 375, 667, "below" },
                      { "iPad 横", 1180, 820 }, { "iPad 竖", 820, 1180, "below" },
                      { "iPad mini 竖", 744, 1133, "below" }, { "window", 720, 480 } }
    for _, sc in ipairs(screens) do
        local name, sw, sh, mode = sc[1], sc[2], sc[3], sc[4]
        local LL = Touch.layout(sw, sh)
        if mode then assert(LL.mode == mode, name .. " mode " .. LL.mode) end
        assert(LL.gx >= -1e-6 and LL.gy >= -1e-6 and LL.gx + LL.gw <= sw + 1e-6 and LL.gy + LL.gh <= sh + 1e-6, name .. " game inside screen")
        for _, c in ipairs(LL.controls) do
            local x, y, w, h
            if c.shape == "pill" then x, y, w, h = c.x, c.y, c.w, c.h
            else x, y, w, h = c.x - c.r, c.y - c.r, 2 * c.r, 2 * c.r end
            assert(x >= 0 and y >= 0 and x + w <= sw + 1e-6 and y + h <= sh + 1e-6, name .. " " .. c.id .. " inside screen")
            assert(not rects_overlap(x, y, w, h, LL.gx, LL.gy, LL.gw, LL.gh), name .. " " .. c.id .. " overlaps game")
        end
        ctx.log(("%s %dx%d mode=%s game=%.0fx%.0f scale=%.2f"):format(name, sw, sh, LL.mode, LL.gw, LL.gh, LL.s))
    end
    ctx.log("layouts keep controls on screen and off the game picture=OK")

    -- 7) 启用后真的画出来。
    assert(count_draw_calls(function() assert(touch:draw() == true) end) > 20, "Overlay draws when enabled")
    ctx.finish(0)
end

return M

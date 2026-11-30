-- CHII_TEST=daytime（g7）：时段函数、每个地点的时段素材、跨时段交叉淡化、四个时段的各地截图。
-- 截图 day_<地点>_<时段>.png 由 工具/时段总览.py 拼成总览图。
local C = require('tests.daily_common')
local Time, Backdrop = require('daytime'), require('backdrop')
local Outings, Outdoor, Toubatsu = require('outings'), require('outdoor'), require('toubatsu')
local D = { prepare = C.prepare }

-- 2026-03-15（测试固定日期附近）某个钟点的 unix 时间
local function at(h, m, s) return os.time({ year = 2026, month = 3, day = 15, hour = h, min = m or 0, sec = s or 0 }) end
D.HOURS = { dawn = 6, day = 12, dusk = 17, night = 21 }

local function file(path) return love.filesystem.getInfo(path, 'file') ~= nil end
local function dims(path)
    local d = love.image.newImageData(path)
    return d:getWidth(), d:getHeight()
end

-- 1. 时段函数：每个整点 + 每个边界前后一秒
function D.periods(log)
    local expect = {}
    for h = 0, 23 do
        expect[h] = (h >= 19 or h < 5) and 'night' or h < 7 and 'dawn' or h < 16 and 'day' or 'dusk'
        assert(Time.period(at(h)) == expect[h], 'period at ' .. h)
        assert(Time.period(at(h, 59, 59)) == expect[h], 'period at ' .. h .. ':59:59')
        assert(Outdoor.is_night(at(h)) == (expect[h] == 'night'), 'stars use the same night rule at ' .. h)
    end
    for p, h in pairs(Time.STARTS) do
        assert(Time.period(at(h)) == p, 'boundary ' .. p)
        assert(Time.period(at(h) - 1) ~= p, 'just before ' .. p)
    end
    assert(math.abs(Time.hour(at(18, 30)) - 18.5) < 1e-6)
    -- 看星星：18:59 还不行，19:00 可以（g1 定的「19 点后」）
    local stars = Outdoor.find('stars')
    local f = require('family').new(at(12))
    for _, p in ipairs(f.pets) do p.energy = 80 end
    assert(Outdoor.blocked(stars, f, f.pets[1], at(18, 59, 59)) == 'outdoor.night_only')
    assert(Outdoor.blocked(stars, f, f.pets[1], at(19)) == nil)
    assert(Outdoor.blocked(stars, f, f.pets[1], at(21, 59, 59)) == nil)
    assert(Outdoor.blocked(stars, f, f.pets[1], at(22)) == 'outdoor.night_only')
    assert(Outdoor.blocked(stars, f, f.pets[1], at(4, 59)) == 'outdoor.night_only')
    assert(Outdoor.blocked(stars, f, f.pets[1], at(5)) == 'outdoor.night_only')
    -- 角色调色（fix-nighttint 2026-10-26）：每通道最多降 10%，通道之间差 ≤ 10%（不偏成紫/橙）；
    -- 白仍是白（最暗通道 ≥ 0.90）；乌萨奇的黄（253,245,200）调色后「红-蓝」差至少留 60%（不变灰）
    for p, c in pairs(Time.CHAR_TINT) do
        for i = 1, 3 do assert(c[i] >= 0.90 and c[i] <= 1, 'tint ' .. p) end
        assert(math.max(c[1], c[2], c[3]) - math.min(c[1], c[2], c[3]) <= 0.10 + 1e-9, 'tint hue shift ' .. p)
        local gap = (253 * c[1] - 200 * c[3]) / (253 - 200)
        assert(gap >= 0.60, string.format('usagi yellow keeps %.0f%% of its yellow at %s', gap * 100, p))
    end
    assert(Time.CHAR_TINT.night[3] > Time.CHAR_TINT.night[1], 'night is slightly cool')
    log('daytime periods=OK (dawn 5-7, day 7-16, dusk 16-19, night 19-5; stars 19-22)')
end

-- 2. 素材：每个外出地点 / 讨伐 / 户外活动 / 小游戏 / 来访用到的背景都登记了时段，图都在、尺寸对
D.EXTRA_OUTDOOR = { 'wall_happy', 'wall_dark', 'mg_grass', 'mg_grill' }
D.NOT_MINE = { bg_cave = true, bg_home = true }   -- 家（g2/g3 负责）
-- 暂时只有乘色后备的户外背景（合并时补登记的，等出图）：必须登记为户外、后备色能画出来，但不要求图文件
D.FALLBACK_ONLY = { bg_rice = true }   -- bg_kitchen 已有图（fix-nighttint 2026-10-26）；bg_rice 11-03 新地点，时段图待出
function D.assets(G, log)
    local keys = {}
    for _, p in ipairs(Outings.PLACES) do keys[p.bg] = 'place.' .. p.id end
    for _, tg in ipairs(Toubatsu.TARGETS) do keys[tg.bg] = 'toubatsu.' .. tg.id end
    for _, d in ipairs(Outdoor.ACTIVITIES) do keys[d.bg] = 'outdoor.' .. d.id end
    for _, k in ipairs({ 'bg_picnic', 'bg_board', 'bg_weeds', 'bg_ramen', 'bg_rou' }) do keys[k] = keys[k] or 'scene' end
    -- fix-feastnight：这些整张户外图（煮饭宴会壁纸、草地摊位/烤蘑菇小游戏）必须登记时段，图都在
    for _, k in ipairs(D.EXTRA_OUTDOOR) do keys[k] = 'fix-feastnight' end
    local n = 0
    for key, where in pairs(keys) do
        if not D.NOT_MINE[key] then
            local out, ind = Backdrop.OUTDOOR[key], Backdrop.INDOOR[key]
            assert(out or ind, 'background without time-of-day entry: ' .. key .. ' (' .. where .. ')')
            if out and D.FALLBACK_ONLY[key] then
                assert(out.fallback, key .. ' is listed as fallback-only but not marked fallback in backdrop.lua')
                for _, p in ipairs({ 'dawn', 'dusk', 'night' }) do
                    assert(Backdrop.variant(key, p) == nil and Backdrop.FALLBACK[p], 'fallback tint ' .. key .. ' ' .. p)
                end
                log('daytime fallback-only (no art yet): ' .. key .. ' (' .. where .. ')')
            elseif out then
                for _, p in ipairs({ 'dawn', 'dusk', 'night' }) do
                    local path = out[p] or ('assets/time/' .. key .. '_' .. p .. '.png')
                    assert(file(path), 'missing ' .. path)
                    local w, h = dims(path)
                    assert(w == 720 and h == 480, path .. ' must be 720x480')
                    assert(Backdrop.variant(key, p), 'variant loads ' .. key .. ' ' .. p)
                end
            else
                for i = 1, #ind.windows do
                    for _, p in ipairs({ 'dawn', 'dusk', 'night' }) do
                        assert(file('assets/time/' .. key .. '_win' .. i .. '_' .. p .. '.png'), 'window patch ' .. key .. i .. p)
                    end
                end
            end
            n = n + 1
        end
    end
    assert(Backdrop.key_of(G.img.bg_picnic) == 'bg_picnic' and Backdrop.key_of(G.img.bg_forest) == 'bg_forest')
    assert(Backdrop.key_of(G.contest.bg) == 'bg_rou' and Backdrop.key_of(G.img.bg_home) == nil)
    log('daytime assets=OK (' .. n .. ' backgrounds)')
end

-- 3. 淡化逻辑：跨时段 2 秒线性淡化；刚进入地点直接显示不淡入
function D.fade_logic(log)
    Backdrop.reset()
    local s = Backdrop.state('bg_forest', at(15, 59, 59))
    assert(s.from == 'day' and s.to == 'day' and s.k == 1)
    Backdrop.update(0.1)
    s = Backdrop.state('bg_forest', at(16))
    assert(s.from == 'day' and s.to == 'dusk' and s.k == 0, 'fade starts')
    -- 每帧都在画（每 0.1 秒看一次），1 秒时一半
    local last = 0
    for i = 1, 10 do
        Backdrop.update(0.1); s = Backdrop.state('bg_forest', at(16, 0, 1))
        assert(s.k > last, 'fade advances every frame'); last = s.k
    end
    assert(math.abs(s.k - 0.5) < 1e-6 and s.from == 'day', 'half way after 1 s')
    local t1 = Backdrop.tint('bg_forest', at(16, 0, 1))
    assert(math.abs(t1[3] - (1 + Time.CHAR_TINT.dusk[3]) / 2) < 1e-6, 'character tint fades too')
    for i = 1, 11 do Backdrop.update(0.1); s = Backdrop.state('bg_forest', at(16, 0, 2)) end
    assert(s.k == 1 and s.from == 'dusk' and s.to == 'dusk', 'fade done after 2 s')
    Backdrop.update(0.6)   -- 离开过（0.5 秒没画）再进来：直接显示新时段
    s = Backdrop.state('bg_forest', at(21))
    assert(s.from == 'night' and s.to == 'night' and s.k == 1, 'entering a place does not fade')
    assert(Backdrop.tint('bg_ramen', at(21)) == nil, 'indoor: no character tint')
    Backdrop.reset()
    log('daytime fade logic=OK')
end

function D.new(ctx)
    require('season').off = true   -- 11-06：本测试比对时段光线的精确像素，季节色调/粒子另有 layout 用例测
    for k, v in pairs(ctx.daytime or {}) do ctx[k] = ctx[k] or v end
    D.periods(ctx.log)
    D.assets(ctx.G, ctx.log)
    D.fade_logic(ctx.log)
    local f = ctx.family
    local steps = {}
    local function awake() for _, p in ipairs(f.pets) do p.sleeping=false;p.energy=90;p.needs_rest=nil;p.last=ctx.now() end end
    -- 4. 每处 × 四个时段截图（角色在场）
    local SCENES = {
        { 'rest', function() ctx.place('rest') end },
        { 'books', function() ctx.place('books') end },
        { 'work', function() ctx.place('work') end },
        { 'meadow', function() ctx.place('meadow') end },
        { 'picnic', function() ctx.outdoor('picnic') end },
        { 'weeds', function() ctx.weeds() end },
        { 'sandpit', function() ctx.toubatsu('antlion') end },
        { 'forest_fight', function() ctx.toubatsu('bug') end },
        { 'shop', function() ctx.place('shop') end },
        { 'ramen', function() ctx.place('ramen') end },
    }
    -- 常规回归只拍 3 处（户外草地 / 讨伐沙坑 / 室内手作店）× 4 时段；CHII_DAYTIME_SHEET=1 时拍全部做总览图
    local FULL = os.getenv('CHII_DAYTIME_SHEET') == '1'
    local QUICK = { meadow = true, sandpit = true, shop = true, rest = true, picnic = true }   -- 休息点（作者 网页版 21 点实测）+ 野餐活动也常规拍
    for _, sc in ipairs(SCENES) do if FULL or QUICK[sc[1]] then
        for _, p in ipairs(Time.PERIODS) do
            steps[#steps + 1] = { act = function()
                ctx.clock(at(D.HOURS[p], 10)); awake(); Backdrop.reset(); sc[2]()
            end }
            steps[#steps + 1] = { shot = 'day_' .. sc[1] .. '_' .. p, verify = function()
                assert(Time.period(ctx.now()) == p)
            end }
        end
    end end
    -- 4b. 野外厨房（fix-nighttint）：地点菜单和做饭食材架都用时段图，做饭时角色调色跟着时段
    for _, p in ipairs(Time.PERIODS) do
        steps[#steps + 1] = { act = function()
            ctx.clock(at(D.HOURS[p], 10)); awake(); Backdrop.reset(); ctx.place('kitchen')
        end }
        steps[#steps + 1] = { shot = 'day_kitchen_' .. p, verify = function()
            assert(ctx.scene().place and ctx.scene().place.name == 'place.kitchen')
            if p ~= 'day' then assert(Backdrop.variant('bg_kitchen', p), 'kitchen has ' .. p .. ' art') end
        end }
        steps[#steps + 1] = { act = function() ctx.option(1); ctx.press('a') end }
        steps[#steps + 1] = { shot = 'day_cook_' .. p, verify = function()
            local s = ctx.scene()
            assert(s.id == 'cooking' and s.phase == 'shelf', 'cooking shelf open')
            local st = Backdrop.state('bg_kitchen', ctx.now())
            assert(st.to == p, 'cooking screen uses the ' .. p .. ' backdrop')
            local t = Time.ambient
            for i = 1, 3 do assert(t and math.abs(t[i] - Time.CHAR_TINT[p][i]) < 1e-6, 'cooking character tint ' .. p) end
        end }
    end
    -- 4c. fix-feastnight（2026-10-26 作者：晚上煮好饭「大家一起吃」还是白天蓝天）：宴会（开心/黑暗）、户外偶遇、
    -- 草地摊位/烤蘑菇小游戏 四个时段都用对应背景、角色调色跟时段。宴会再读天空像素和该时段的图逐像素一致。
    local Study = require('study')
    local function px(path, x, y)
        local r, g, b = love.image.newImageData(path):getPixel(x, y); return r, g, b
    end
    local function same(a, b, what)
        for i = 1, 3 do assert(math.abs(a[i] - b[i]) < 0.02, what .. string.format(' channel %d: %.3f vs %.3f', i, a[i], b[i])) end
    end
    for _, dark in ipairs({ false, true }) do
        local key = dark and 'wall_dark' or 'wall_happy'
        for _, p in ipairs(Time.PERIODS) do
            steps[#steps + 1] = { act = function()
                ctx.clock(at(D.HOURS[p], 10)); awake(); Backdrop.reset(); ctx.feast(dark)
            end }
            steps[#steps + 1] = { shot = 'day_feast_' .. (dark and 'dark' or 'happy') .. '_' .. p, verify = function()
                local st = Backdrop.state(key, ctx.now())
                assert(st.to == p and st.from == p, 'feast ' .. key .. ' uses the ' .. p .. ' wallpaper')
                local t = Time.ambient
                for i = 1, 3 do assert(t and math.abs(t[i] - Time.CHAR_TINT[p][i]) < 1e-6, 'feast character tint ' .. key .. ' ' .. p) end
                if p ~= 'day' then assert(Backdrop.variant(key, p, ctx.G.img.bg_picnic), key .. ' has ' .. p .. ' art') end
                local path = p == 'day' and ('assets/cooking/' .. key .. '.png') or ('assets/time/' .. key .. '_' .. p .. '.png')
                local cr, cg, cb = ctx.canvas():newImageData():getPixel(200, 76)
                local er, eg, eb = px(path, 200, 76)
                same({ cr, cg, cb }, { er, eg, eb }, 'feast sky pixel ' .. key .. ' ' .. p)
            end }
        end
    end
    local SCENES2 = {
        { 'mg_grass', 'mg_grass', function() ctx.place('work'); ctx.option(3); ctx.press('a') end, function() return ctx.scene().kind == 'grass' end },
        { 'mg_grill', 'mg_grill', function() ctx.place('rest'); ctx.option(2); ctx.press('a') end, function() return ctx.scene().kind == 'grill' end },
        { 'enc_meadow', 'bg_forest', function() ctx.encounter('meadow') end, function() return ctx.scene().id == 'encounter' end },
        { 'enc_books', 'bg_picnic', function() ctx.encounter('books') end, function() return ctx.scene().id == 'encounter' end },
    }
    steps[#steps + 1] = { act = function() for _ = 1, 3 do Study.weed(f.pets[1]) end end }
    for _, sc in ipairs(SCENES2) do
        for _, p in ipairs(Time.PERIODS) do
            steps[#steps + 1] = { act = function()
                ctx.clock(at(D.HOURS[p], 10)); awake(); Backdrop.reset(); sc[3]()
            end }
            steps[#steps + 1] = { shot = 'day_' .. sc[1] .. '_' .. p, verify = function()
                assert(sc[4](), sc[1] .. ' scene opened')
                local st = Backdrop.state(sc[2], ctx.now())
                assert(st.to == p and st.from == p, sc[1] .. ' uses the ' .. p .. ' backdrop')
                local t = Time.ambient
                for i = 1, 3 do assert(t and math.abs(t[i] - Time.CHAR_TINT[p][i]) < 1e-6, sc[1] .. ' character tint ' .. p) end
            end }
        end
    end
    -- 5. 真实主循环里的交叉淡化：原っぱ 15:30 → 16:30，读天空像素，应在白天图和黄昏图之间按 k 线性过渡
    local day_px = love.image.newImageData('assets/bg_forest.png')
    local dusk_px = love.image.newImageData('assets/time/bg_forest_dusk.png')
    local PX, PY = 360, 100   -- 两个面板之间露出的天空
    local seen = {}
    local function check(label)
        local s = Backdrop.state('bg_forest', ctx.now())
        local img = ctx.canvas():newImageData()
        local r, g, b = img:getPixel(PX, PY)
        local r1, g1, b1 = day_px:getPixel(PX, PY)
        local r2, g2, b2 = dusk_px:getPixel(PX, PY)
        -- 黄昏图的权重：还在白天＝0，淡化中＝k，淡完＝1
        local k = s.to ~= 'dusk' and 0 or s.from == 'dusk' and 1 or s.k
        local er, eg, eb = r1 + (r2 - r1) * k, g1 + (g2 - g1) * k, b1 + (b2 - b1) * k
        local err = math.max(math.abs(r - er), math.abs(g - eg), math.abs(b - eb))
        assert(err < 0.03, string.format('%s: sky pixel %.3f %.3f %.3f expected %.3f %.3f %.3f (k=%.2f)', label, r, g, b, er, eg, eb, k))
        seen[#seen + 1] = k
        ctx.log(string.format('daytime crossfade %s k=%.2f err=%.3f', label, k, err))
    end
    steps[#steps + 1] = { act = function() ctx.clock(at(15, 30)); awake(); Backdrop.reset(); ctx.place('meadow') end }
    steps[#steps + 1] = { verify = function() check('day') end }
    steps[#steps + 1] = { act = function() ctx.clock(at(16, 30)) end, verify = function() check('start') end, shot = 'fade_0' }
    for i = 1, 6 do steps[#steps + 1] = {} end
    steps[#steps + 1] = { verify = function() check('mid') end, shot = 'fade_mid' }
    for i = 1, 8 do steps[#steps + 1] = {} end
    steps[#steps + 1] = { verify = function()
        check('end')
        assert(seen[1] == 0 and seen[2] < 0.15 and seen[3] > 0.35 and seen[3] < 0.75 and seen[4] == 1, 'crossfade runs ~2 s, no pop')
        for i = 2, #seen do assert(seen[i] >= seen[i - 1], 'monotonic fade') end
    end, shot = 'fade_end' }
    steps[#steps+1]={act=function() ctx.clock(at(21));awake();ctx.place('kitchen') end}
    steps[#steps+1]={act=function() ctx.clock(at(22)) end,verify=function()
        assert(ctx.scene().id=='home' and require('family').all_asleep(f),'22:00 sends outdoor family home to sleep')
    end,shot='rpg_22_sleep_home'}
    steps[#steps+1]={act=function() ctx.clock(os.time({year=2026,month=3,day=16,hour=6})) end,verify=function()
        for _,p in ipairs(f.pets) do assert(not p.sleeping and p.energy==100,'06:00 wakes and refills family') end
    end,shot='rpg_06_wake_home'}
    steps[#steps+1]={act=function()
        ctx.clock(os.time({year=2026,month=3,day=16,hour=21}));awake();ctx.place('kitchen')
    end}
    steps[#steps+1]={act=function() ctx.press('start') end,verify=function() assert(ctx.paused(),'pause opens') end}
    steps[#steps+1]={act=function() ctx.clock(os.time({year=2026,month=3,day=16,hour=22})) end,verify=function()
        assert(ctx.paused() and ctx.scene().id=='home' and require('family').all_asleep(f),'22:00 schedule also applies while paused')
    end}
    steps[#steps+1]={act=function() ctx.clock(os.time({year=2026,month=3,day=17,hour=6})) end,verify=function()
        for _,p in ipairs(f.pets) do assert(not p.sleeping and p.energy==100,'06:00 schedule applies while paused') end
    end}
    steps[#steps+1]={act=function() ctx.press('start') end}
    return C.sequence(ctx, steps)
end
return D

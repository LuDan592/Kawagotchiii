-- 「离开期间」汇总卡片（2026-11-09 作者 真机 1.5：「你不在的 48 小时里…」一闪而过、后面几个画面没看清）。
-- 玩家确认离线汇总后，再回家展示等候的亲密度升档。
-- 现在：离开超过 1 小时回家时先停在这张卡片上，列出每只的状态和等着领的庆祝，玩家按 A 才关；
-- 关掉以后由家里的庆祝流程一个一个放（每个全屏画面至少显示 1.5 秒才接受按键）。
local UI, L, Sfx = require("ui"), require("lang"), require("sfx")
local Aff, Pet = require("affinity"), require("pet")
local A = {}
A.__index = A
A.HOLD = 0.8          -- 卡片出现后这段时间内按键无效，防止点开始/连按直接跳过
A.MIN_AWAY = 3600     -- 离开多久以上才出卡片（秒）
A.CAP = 48 * 3600     -- 与 Pet.advance 的补算上限一致

function A.snapshot(f)
    local out = { pets = {} }
    for i, p in ipairs(f.pets) do out.pets[i] = { hunger = p.hunger, clean = p.clean, happy = p.happy, energy = p.energy } end
    return out
end

-- 统计回家后待展示的亲密度升档次数。
function A.pending(f)
    return #Aff.state(f).news
end

function A.new(G, f, before, elapsed, done)
    local friends = A.pending(f)
    return setmetatable({ id = "away_report", G = G, f = f, before = before, elapsed = elapsed, friends = friends,
        t = 0, done = done, update = A.update, draw = A.draw }, A)
end

function A.update(s, inp, dt)
    s.t = s.t + (dt or 1 / 60)
    if s.t > A.HOLD and (inp.a or inp.b) then Sfx.play("ok"); return s.done() end
end

-- 一只的状态一句话：睡着 / 最低的一项需求 / 没事
local function status(p)
    if p.sleeping then return "need.sleep" end
    local key, lowest = Pet.worst(p)
    if lowest < 30 then return "need." .. key end
    return "away.fine"
end
function A.status_key(p) return status(p) end

function A.draw(s)
    local G = s.G
    local bg = G.img and (G.img.bg_home or G.img.bg_picnic)
    if bg then UI.image(bg, 360, 240) else love.graphics.setColor(0.96, 0.92, 0.84); love.graphics.rectangle("fill", 0, 0, 720, 480) end
    love.graphics.setColor(0.08, 0.07, 0.1, 0.45); love.graphics.rectangle("fill", 0, 0, 720, 480)
    UI.panel(30, 16, 660, 448, 0.97)
    local hours = math.floor(s.elapsed / 3600)
    UI.fit(L("home.away", hours), 50, 28, 3, nil, 620, "center")
    local y = 76
    for i, p in ipairs(s.f.pets) do
        local c = G.chars and G.chars[i]
        if c and c.img then UI.char(c.img, 92, y + 64, 0.36) end
        UI.fit(L("away.pet", L.line(p.char, "name"), L(status(p))), 150, y + 8, 2, nil, 520, "left")
        local b = s.before and s.before.pets[i]
        if b then
            -- 饱腹、开心、干净、精力：离开前 → 现在
            local line = L("away.stats", math.floor(b.hunger + .5), math.floor(p.hunger + .5), math.floor(b.happy + .5), math.floor(p.happy + .5),
                math.floor(b.clean + .5), math.floor(p.clean + .5))
            UI.fit(line, 150, y + 42, 1, { 0.45, 0.4, 0.38 }, 520, "left")
        end
        y = y + 80
    end
    local ey = 322
    if s.elapsed >= A.CAP then UI.fit(L("away.cap"), 50, ey, 1, { 0.45, 0.4, 0.38 }, 620, "center"); ey = ey + 26 end
    if s.friends > 0 then UI.fit(L("away.friends", s.friends), 50, ey, 2, UI.C.red, 620, "center"); ey = ey + 30 end
    UI.fit(L("away.keys"), 50, 428, 2, s.t > A.HOLD and UI.C.ink or { 0.6, 0.57, 0.55 }, 620, "center")   -- 0.8 秒内按键无效，字先显灰
    love.graphics.setColor(1, 1, 1, 1)
end

return A

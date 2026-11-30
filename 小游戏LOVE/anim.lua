local Textures = require("textures")
local Time = require("daytime")
-- 脚底中心为锚点；播放时钟使用秒，与显示器刷新率、素材帧数无关。
local Motion, Particles = require("motion"), require("particles")
local Activities = require("activities")
local Anim, Player = {}, {}
Player.__index = Player
Anim.FPS = { idle=8, walk=12, run=16, eat=10, ramen=10, contest=14, attack=16, sleep=4, hold=7 }
-- hold＝通用「空手捧在胸前吃」8 帧（食物由 foods.lua 按帧画进手里），播 Foods.HOLD_PASSES 遍＝咬几口
Anim.ACTIONS = { "idle", "walk", "run", "eat", "hold", "ramen", "contest", "attack", "sleep" }
Anim.MEAL = { eat=true, ramen=true, hold=true }
Anim.BLEND = 3/60
local ONCE = { eat=true, ramen=true, contest=true, attack=true, hold=true }
-- 攻击片段里「武器刺中」那一帧（按帧数登记）；旧 6 帧短片段默认第 5 帧。
-- 小八 22 帧 = 8 关键帧 + 每段补 2 帧，第 5 关键帧（刺出）落在第 13 帧。
Anim.ATTACK_HIT = { hachiware = { [22] = 13 }, chiikawa = { [20] = 13, [22] = 13 }, usagi = { [8] = 5 } }
-- A2b：吉伊／乌萨奇真实攻击序列已按排除武器后的纯头整套等比校准到约 120px。
-- 不再叠加旧的 0.85 / 1.24 补偿，否则会二次缩放。ready/strike 后备没有改尺寸，保留原补偿。
-- real=assets/anim 真图，fallback=ready/strike；后续换图须重新实测纯头。
Anim.ATTACK_FIX = { chiikawa = { real = 1 }, usagi = { real = 1, fallback = 1.15 } }
-- 原图朝向：默认所有动作图朝右（向左走时翻转）。乌萨奇跑步图是朝左画的（脸偏左、耳朵往右后飘），
-- 不登记就会往右跑时脸朝左＝倒着跑（2026-10-25 作者 发现）。穿衣时用正面服装图，不受影响。
Anim.NATIVE_FACE = { usagi = { run = -1 } }
-- 睡觉真图（盖被侧躺）三只画得大小不一：按腮红间距/头宽和各自 idle_1 比，吉伊 0.71、小八 0.68、乌萨奇 0.86，
-- 并排睡时乌萨奇的头比另两只大约 20%（2026-10-25 终审 A）。显示时把吉伊/小八放大到和乌萨奇同一比例，不改原图。
Anim.SLEEP_FIX = { chiikawa = 1.2, hachiware = 1.25 }
-- 睡觉只用其中几帧（2026-10-25 作者：乌萨奇睡觉一直蠕动）：乌萨奇 4 张睡觉图是分别画的，
-- 不透明面积差 6.5%、和第 1 张有 15–32% 像素不同，4 fps 一秒换一轮＝身体一直扭。只留最干净的第 3 张，
-- 呼吸交给统一的慢速上下起伏（Player:draw，睡觉时约 4 秒一次、1px），和吉伊/小八一样安静。
Anim.SLEEP_PICK = { usagi = { 3 } }
Anim.SLEEP_BREATH = 1.5   -- 睡觉呼吸角速度（弧度/秒）：约 4.2 秒一呼一吸

local function load_frames(prefix)
    local frames, n = {}, 1
    while love.filesystem.getInfo(prefix..n..".png", "file") do
        local img=Textures.image(prefix..n..".png")
        if not img then break end
        if frames[1] then
            assert(img:getWidth()==frames[1]:getWidth() and img:getHeight()==frames[1]:getHeight(),
                "Animation canvas mismatch: "..prefix..n..".png")
        end
        frames[n],n=img,n+1
    end
    return frames
end

-- 「一起看书」：吉伊播自己的看书真图（手里就是书），小八用待机图站在旁边朝书微倾，同一比例、不重叠。
-- 2026-10-25 起不再用双人合图（合图里两只身体比单人图大）。返回 false＝吉伊没有看书真图，调用方自己画后备。
-- book="cook"：一起翻料理书时换成料理书封面（同一套看教材帧，只把绿色检定教材封面换成橙色，
-- assets/anim/cookbook/；以前料理书也画成带除草嫩芽的绿色检定教材，final-b）。
local cook_frames
local function cookbook(n)
    if cook_frames==nil then
        cook_frames={}
        for i=1,n do
            local path="assets/anim/cookbook/chiikawa_act_study_cook_"..i..".png"
            if not love.filesystem.getInfo(path,"file") then cook_frames=false; break end
            local ok,img=pcall(Textures.image,path)
            if not (ok and img) then cook_frames=false; break end
            cook_frames[i]=img
        end
    end
    return cook_frames or nil
end
function Anim.draw_reading(G, cx, feet, scale, t, tint, book)
    local study, idle = G.chars[1].anim.act_study, G.chars[2].anim.idle
    if not (study and study.real) then return false end
    local index = Anim.activity_frame(study, "loop", t)
    local a = study.frames[index]
    local cook = book == "cook" and cookbook(#study.frames)
    if cook and cook[index] then a = cook[index] end
    local b = idle.frames[math.floor(t*Anim.FPS.idle) % #idle.frames + 1]
    Textures.request({a, b})
    local gap = (a:getWidth()+b:getWidth())/2*scale + 4
    tint = tint or {1,1,1}
    love.graphics.setColor(tint[1], tint[2], tint[3], 1)
    Textures.draw(a, cx-gap/2, feet, 0, scale, scale, a:getWidth()/2, a:getHeight())
    Textures.draw(b, cx+gap/2, feet, -0.05, scale, scale, b:getWidth()/2, b:getHeight())
    return true, cx-gap/2, cx+gap/2
end

-- 个别动作按自定帧序播（起/循环/收各一段，帧号可重复＝停顿）。
-- 小八拍照（2026-10-25 终审 A）：原循环 3→6 直接从「看相机屏幕」跳回「举起按快门」像闪帧；
-- 改成每次换姿势都经过第 8 帧（相机在胸前），看屏幕和开心各停一会儿。
Anim.SEQUENCE = {
    hachiware = { act_camera = { start={1,2}, loop={2,3,4,4,8,5,5,6,6,7,7,8}, finish={8,1} } },
}
-- 连续编号图的首尾各两帧只播放一次，中间循环；旧 1–4 帧也能完整播放。
function Anim.activity_frame(clip, phase, t)
    local n=#clip.frames
    if not clip.real then return math.floor(t*clip.fps)%math.max(1,n)+1 end
    local seq=clip.seq
    if seq then
        local k=math.floor(t*clip.fps)
        local part=phase=="start" and seq.start or phase=="finish" and seq.finish or seq.loop
        local i=phase=="loop" and k%#part+1 or math.min(#part,k+1)
        return math.min(n,part[i])
    end
    local edge=n>=5 and 2 or 1
    if phase=="start" then return math.min(edge,math.floor(t*clip.fps)+1)
    elseif phase=="finish" then return math.min(n,n-edge+1+math.floor(t*clip.fps)) end
    local first,last=math.min(n,edge+1),math.max(edge+1,n-edge)
    last=math.min(n,last)
    return first+math.floor(t*clip.fps)%(last-first+1)
end

function Anim.load(c, name, root)
    c.anim = {}
    for _, action in ipairs(Anim.ACTIONS) do
        c.anim[action] = Textures.lazy_value(function()
            local frames, n = {}, 1
            while true do
                local path = (root or "assets/anim") .. "/" .. name .. "_" .. action .. "_" .. n .. ".png"
                if not love.filesystem.getInfo(path, "file") then break end
                local img = Textures.image(path)
                if not img then break end
                if n > 1 then
                    assert(img:getWidth() == frames[1]:getWidth() and img:getHeight() == frames[1]:getHeight(),
                        "Animation canvas mismatch: " .. path)
                end
                frames[n], n = img, n+1
            end
            local real = #frames > 0
            local retired = not real and name == "hachiware" and action == "eat"
            if not real then
                local bite, chew = c.bite or c.img, c.chew or c.img
                if retired then
                    -- 小八原版吃包子到返工上限后撤下；整张待机图后备，避开旧两帧坏嘴。
                    local still = c.anim.idle.frames[1]
                    -- 保留原片段的 2.2 秒时长，所有位置都引用同一张完整图。
                    for i = 1, 22 do frames[i] = still end
                elseif action == "eat" then
                    frames = { c.eat1 or bite, c.eat1 or bite, c.eat2 or chew,
                        c.eat2 or chew, c.eat1 or bite, c.eat2 or chew }
                elseif action == "ramen" or action == "contest" then
                    -- 拉面缺帧时使用空手咬嚼，不能借用手拿包子的 eat。
                    frames = { bite, bite, chew, chew }
                elseif action == "attack" then
                    frames = { c.ready or c.img, c.ready or c.img, c.ready or c.img,
                        c.strike or c.img, c.strike or c.img, c.ready or c.img }
                elseif action == "sleep" then frames = { c.img, c.img }
                elseif action == "hold" then frames = c.anim.eat.frames
                -- 缺跑步图时用走路真图（快放），不让静止立绘在地上平移
                elseif action == "run" and c.anim.walk.real then frames = c.anim.walk.frames
                elseif action == "walk" or action == "run" then frames = c.anim.idle.frames
                else frames = { c.img, c.img, c.img, c.img } end
            end
            if real and action == "sleep" and Anim.SLEEP_PICK[name] then
                local pick = {}
                for _, k in ipairs(Anim.SLEEP_PICK[name]) do pick[#pick+1] = frames[k] end
                frames = pick
            end
            local base_n = #frames
            if real and action == "hold" then
                -- 捧手吃：同一套 8 帧连播几遍，每遍咬一口（食物阶段见 foods.lua F.stage）
                local passes = require("foods").HOLD_PASSES
                local all = {}
                for _ = 1, passes do for _, img in ipairs(frames) do all[#all+1] = img end end
                frames = all
            end
            local result = { frames=frames, real=real, fps=Anim.FPS[action], base=base_n, retired=retired or nil }
            if action == "attack" then
                result.hit = (Anim.ATTACK_HIT[name] or {})[#frames] or math.min(5, #frames)
                result.fix = (Anim.ATTACK_FIX[name] or {})[real and "real" or "fallback"] or 1
            end
            return result
        end)
    end
    c.native_face=Anim.NATIVE_FACE[name] or {}
    c.hands_key=name   -- foods.lua F.HANDS 的键
    c.sleep_fix=c.anim.sleep.real and Anim.SLEEP_FIX[name] or 1
    c.activity_root=root or "assets/anim"
    -- 角色名使用资源文件的英文名，不依赖语言或数组位置。
    local char=({chiikawa=1,hachiware=2,usagi=3})[name]
    for _,def in ipairs(char and Activities.solo[char] or {}) do
        local action="act_"..def.id
        c.anim[action]=Textures.lazy_value(function()
            local frames=load_frames(c.activity_root.."/"..name.."_"..action.."_")
            local real=#frames>0
            if not real and def.alias and c.anim["act_"..def.alias] and c.anim["act_"..def.alias].real then
                frames=c.anim["act_"..def.alias].frames; real=true
            end
            local fallback=c.anim.idle.frames
            -- 跑着喊缺专用图：借本角色的跑步真图（含原图朝向），不用待机图原地滑（2026-10-25 终审 A）
            if not real and def.motion=="run" and c.anim.run.real then
                fallback=c.anim.run.frames
                c.native_face=c.native_face or {}
            end
            local result={frames=real and frames or fallback,real=real,fps=def.fps,motion=def.motion,borrow=(fallback~=c.anim.idle.frames) and "run" or nil,
                seq=real and (Anim.SEQUENCE[name] or {})[action] or nil}
            if result.borrow and c.native_face.run then
                -- 不改共享的 NATIVE_FACE 表，复制一份本角色的
                local nf={}; for k,v in pairs(c.native_face) do nf[k]=v end
                nf[action]=c.native_face.run; c.native_face=nf
            end
            return result
        end)
        Anim.FPS[action]=def.fps
    end
    return c.anim
end

-- 服装动作套（资料/服装动作规范.md）：assets/anim/outfit/<角色>_<服装>_<动作>_N.png，动作 = walk/run/hold/sit/hop。
-- 按服装图建索引（Player:draw 只拿得到服装图）：c.outfit_sets[服装图][动作] = { frames, base, key }；
-- c.outfit_clips[服装图] = { walk=true, ... }（给 activities.lua 判断能做哪些活动）。
-- hold 和不穿衣的 hold 一样连播 HOLD_PASSES 遍，手的位置在 food_hands.lua 的「角色_服装」键下。
Anim.OUTFIT_CLIPS = { "walk", "run", "hold", "sit", "hop" }
-- 11-18：这五套小八服装所有日常动作（含吃饭）统一用立绘整体动。
local standing_outfits = {
    hachiware = { hokkaido_bear = true, roastchicken = true, hz_lotus = true, hanbok = true, inari_fox = true },
}
function Anim.load_outfit_sets(c, name)
    c.outfit_sets, c.outfit_clips, c.outfit_hold = {}, {}, {}
    c.outfit_proc = c.outfit_proc or {}
    c.outfit_standing = {}
    for id, img in pairs(c.outfit or {}) do
        if standing_outfits[name] and standing_outfits[name][id] then
            c.outfit_standing[img], c.outfit_proc[img] = true, true
        end
        for _, clip in ipairs(Anim.OUTFIT_CLIPS) do
            local prefix="assets/anim/outfit/"..name.."_"..id.."_"..clip.."_"
            -- 活动选择只需要知道是否有这套动作，不读几百套动作的全部 PNG header。
            if not c.outfit_standing[img] and love.filesystem.getInfo(prefix.."1.png", "file") then
                c.outfit_sets[img] = c.outfit_sets[img] or {}
                c.outfit_sets[img][clip] = Textures.lazy_value(function()
                    local frames=load_frames(prefix)
                    local base=#frames
                    if clip == "hold" then
                        local all={}
                        for _=1,require("foods").HOLD_PASSES do for _,f in ipairs(frames) do all[#all+1]=f end end
                        frames=all
                    end
                    return {frames=frames, key=name.."_"..id, id=id, base=base}
                end)
                c.outfit_clips[img] = c.outfit_clips[img] or {}
                c.outfit_clips[img][clip] = true
                if clip == "hold" then c.outfit_hold[img] = c.outfit_sets[img][clip] end
            end
        end
    end
end
Anim.load_outfit_hold = Anim.load_outfit_sets   -- 旧名
-- 当前动作对应哪套服装动作（nil＝没有对应、用服装立绘）
function Anim.dressed_clip(c, action)
    if action == "walk" or action == "run" or action == "hold" then return action end
    if action == "eat" or action == "ramen" then return "hold" end
    local clip = c.anim[action]
    return clip and clip.motion and Activities.DRESSED_CLIP[clip.motion] or nil
end

function Anim.frame(c, action, index, no_prefetch)
    local frames = c.anim[action].frames
    if not no_prefetch then Textures.request(frames) end
    return frames[math.max(1, math.min(math.floor(index or 1), #frames))]
end
function Anim.duration(c, action) return #c.anim[action].frames / c.anim[action].fps end

function Anim.new(c, phase)
    local p = setmetatable({ c=c, action="idle", index=1, elapsed=0, age=1,
        clock=0, phase=phase or 0, blend=Anim.BLEND, facing=1, face_target=1,
        turn=0.1, idle_amount=1, particles=Particles.new(), emit_t=0 }, Player)
    p:update(phase or 0)
    return p
end
-- 心情表情（life2）：assets/anim/mood/<角色>_<档>_<idle|walk>_N.png，只改了眉/嘴/泪，画布和位置同原图（工具/life2_心情.py）。
-- 档：1 开心、2 普通（原图）、3 低落、4 很难过；乌萨奇 3、4 档是「无所谓」脸（闭嘴 / 闭着的小波浪嘴 + 一滴汗），不哭。
Anim.MOOD_NAME = { [1] = "happy", [3] = "low", [4] = "sad" }
Anim.MOOD_ON = {}   -- 空表＝不按心情换脸（11-03 作者 定，别再打开）
local mood_cache = {}
function Anim.mood_frames(c, tier, action)
    local name = Anim.MOOD_NAME[tier]
    if not (name and c.hands_key) then return nil end
    local key = c.hands_key .. "_" .. name .. "_" .. action
    if mood_cache[key] == nil then
        local frames = load_frames("assets/anim/mood/" .. key .. "_")
        mood_cache[key] = #frames > 0 and frames or false
    end
    return mood_cache[key] or nil
end
-- 互动用表情帧：笑到流泪 laugh、满脸油 greasy（assets/anim/mood/<角色>_<名>_N.png）
function Anim.extra(c, name)
    local key = c.hands_key .. "_x_" .. name
    if mood_cache[key] == nil then
        local frames = load_frames("assets/anim/mood/" .. c.hands_key .. "_" .. name .. "_")
        mood_cache[key] = #frames > 0 and frames or false
    end
    return mood_cache[key] or nil
end
function Player:image(index)
    if self.override then return self.override end
    local tier = self.mood_force or self.mood
    -- 11-03 作者 定：「把哭的表情去掉吧 在家还是普通动作吧……即使状态显示饥饿或不开心 也不体现在脸上」。
    -- 心情不再改脸：MOOD_ON 保持空表，家里永远用原图（mood 数值仍照算，只影响行为不影响表情）
    if tier and tier ~= 2 and Anim.MOOD_ON[(self.c.hands_key or "") .. "_" .. (Anim.MOOD_NAME[tier] or "")]
        and (self.action == "idle" or self.action == "walk") then
        local frames = Anim.mood_frames(self.c, tier, self.action)
        local base = self.c.anim[self.action].frames
        if frames and #frames == #base then
            Textures.request(frames)
            return frames[math.max(1, math.min(math.floor(index or self.index), #frames))]
        end
    end
    return Anim.frame(self.c, self.action, index or self.index, true)
end
function Player:play(action, restart, controlled)
    assert(self.c.anim[action], "Unknown animation: " .. tostring(action))
    if self.action == action and not restart then return end
    self.previous = self.last_image or self:image()
    self.previous_action = self.action
    self.action, self.index, self.elapsed, self.age, self.blend = action, 1, 0, 0, 0
    self.controlled, self.pending, self.hold = controlled, 0, 0
    self.emit_t, self.last_image = 0, nil
end

-- 比赛每次 A 推进一步，快按排队到 14 fps；不会反复重置到第一张。
function Player:advance(action)
    if self.action ~= action then self:play(action, true, "input")
    else self.pending = self.pending + 1 end
    self.hold = 0.45
end

function Player:set_facing(face)
    face = face < 0 and -1 or 1
    if face == self.face_target then return end
    self.face_target, self.facing, self.turn = face, face, 0
end

function Player:update(dt)
    assert(dt >= 0, "Animation dt must be nonnegative")
    self.clock, self.age = self.clock+dt, self.age+dt
    self.blend = math.min(Anim.BLEND, self.blend+dt)
    self.turn = math.min(0.1, self.turn+dt)
    -- 正面微侧图直接翻向，最多轻压 4%；不插入侧面或经过零宽度。
    self.facing = self.face_target*(1-0.04*math.sin(math.pi*self.turn/0.1))
    local idle = self.action == "idle" or self.action == "sleep"
    self.idle_amount = Motion.follow(self.idle_amount, idle and 1 or 0, 16, dt)
    self.particles:update(dt)
    if self.action == "eat" or self.action == "ramen" or self.action == "contest" then
        self.emit_t = self.emit_t + dt
        while self.emit_t >= 0.22 do
            self.emit_t = self.emit_t - 0.22
            -- 从头顶上方冒出（原来在 0.72 身高处生成，正好落在额头/眼睛上，像脸上的脏点，2026-10-25 终审 A）
            self.particles:emit("meal", 0, -self:image():getHeight()-4)
        end
    end
    if self.controlled == "timeline" then return end
    self.elapsed = self.elapsed + dt
    if self.controlled == "input" then
        local step = 1/Anim.FPS[self.action]
        while self.pending > 0 and self.elapsed+1e-9 >= step do
            self.elapsed, self.pending = self.elapsed-step, self.pending-1
            self.index = self.index % #self.c.anim[self.action].frames + 1
        end
        self.elapsed = math.min(step, self.elapsed)
        self.hold = self.hold-dt
        if self.hold <= 0 and self.pending == 0 then self:play("idle") end
        return
    end
    while self.elapsed+1e-9 >= 1/Anim.FPS[self.action] do
        self.elapsed = math.max(0, self.elapsed-1/Anim.FPS[self.action])
        self.index = self.index+1
        if self.index > #self.c.anim[self.action].frames then
            if ONCE[self.action] then
                local rest = self.elapsed
                self:play("idle")
                self.elapsed, self.age, self.blend = rest, rest, math.min(Anim.BLEND, rest)
            else self.index = 1 end
        end
    end
end

-- 转身翻转：不压到 0 宽（最窄保留 35%），过零时直接换方向，避免人一瞬间消失
function Anim.face_scale(f)
    local m = math.abs(f)
    if m < 0.35 then m = 0.35 end
    return (f < 0 and -1 or 1) * m
end

-- 所有动作切换都直接换帧：交叉淡化会让两张姿势各半透明叠成残影
-- （2026-10-24 录像：待机→发抖那一帧吉伊卡哇半透明重影），像素动画直接切最干净。
function Player:crossfades() return false end

function Player:breath() return math.sin(self.clock*3 + self.phase*9) end

-- 穿衣吃饭（2026-10-25 作者：在家吃饭没有吃的动作）：以前吃饭时整段画静止的服装立绘，节日（万圣节）三只都穿着衣服，
-- 所以看起来完全没在吃。现在：这件衣服有自己的捧手吃帧（assets/anim/outfit/<角色>_<服装>_hold_N.png）就用它；
-- 没有就按 Anim.DRESSED_MEAL 选后备：
--   "undressed" = 吃饭那几秒换回不穿衣的真吃帧（像睡觉盖被一样），吃完再穿回去；
--   "outfit"    = 服装立绘 + 轻微咀嚼起伏 + 食物画在胸前。
Anim.DRESSED_MEAL = os.getenv("CHII_DRESSED_MEAL") or "undressed"   -- 11-06 作者 定：缺捧手吃帧的服装吃饭时换回原版真吃帧（五官一定对），吃完穿回；环境变量只给对比截图用

Anim.DRESSED_FOOD_LIFT = { chiikawa = 0.13, hachiware = 0.12, usagi = 0.06 }

-- 穿衣时这个动作有没有服装动作套（walk/run/hold/sit/hop），有就返回那一套
function Player:meal_frames(outfit)
    if not (outfit and self.c.outfit_sets and self.c.outfit_sets[outfit]) then return nil end
    if self.action == "sleep" or self.action == "idle" then return nil end
    -- 吃包子/拉面的专用真图（不穿衣的）不借给服装；穿衣吃饭由 Foods.action 选 hold
    if self.action == "eat" or self.action == "ramen" then return nil end
    local clip = Anim.dressed_clip(self.c, self.action)
    local set = clip and self.c.outfit_sets[outfit][clip]
    -- 延迟读取时文件可能已损坏/被移走；空序列仍走原立绘后备，不能对 0 取模。
    if set and #set.frames == 0 then return nil end
    if set and clip == "hold" and not require("foods").HANDS[set.key] then return nil end
    return set
end

function Player:draw(cx, by, scale, flip, outfit, tint, index, motion)
    local img = self:image(index)
    local moving = self.action == "walk" or self.action == "run"
    local meal = Anim.MEAL[self.action]
    local retired_meal = meal and self.c.anim[self.action].retired
    -- 穿衣睡觉：有真睡觉图（盖被侧躺闭眼）就用真图，衣服在被子里不用画；以前拿站立服装图压暗，
    -- 看着像睁眼站着睡（2026-10-25 协调者定，终审 A）。只有缺睡觉图时才退回服装立绘。醒来后照常穿着。
    local sleep_art = self.action=="sleep" and self.c.anim.sleep.real
    local outfit_set = self:meal_frames(outfit)
    local meal_art = meal and self.c.anim[self.action].real
    local standing_meal = meal and outfit and self.c.outfit_standing and self.c.outfit_standing[outfit]
    local dressed_meal = meal and outfit and not outfit_set and (standing_meal or Anim.DRESSED_MEAL == "outfit" or not meal_art)
    local dressed = (self.action == "idle" or moving or dressed_meal or (self.action=="sleep" and not sleep_art) or self.action:match("^act_")) and outfit
    local hands_key = self.c.hands_key
    local idx = math.floor(index or self.index)
    if outfit_set then
        local frames = outfit_set.frames
        img = frames[(idx-1) % #frames + 1]
        Textures.request(frames)
        hands_key = outfit_set.key
    elseif dressed then img = outfit
    else Textures.request(self.c.anim[self.action].frames) end
    motion, scale = motion or {}, scale or 1
    if self.action=="sleep" and not dressed then scale=scale*(self.c.sleep_fix or 1) end
    local native = (not dressed and self.c.native_face and self.c.native_face[self.action]) or 1
    if self.action == "sleep" and not dressed then
        -- 睡觉：慢呼吸（约 4 秒一次、上下 1px），三只一样
        by = by + math.sin(self.clock*Anim.SLEEP_BREATH + self.phase*9)*1.0
    else
        by = by + self:breath()*1.4*self.idle_amount
    end
    local rotation = motion.rotation or 0
    if standing_meal then
        by = by - math.floor(0.5 + math.sin(self.age * 9)^2 * 3)
    elseif dressed_meal then
        by = by - math.sin(self.clock * 9)^2 * 1.2
    end
    if moving and not motion.gait then
        local phase = self.clock*(self.action == "run" and 22 or 10)
        by = by - math.sin(phase)^2*2
        rotation = rotation + math.sin(phase)*0.018
    end
    cx, by = cx+(motion.dx or 0), by+(motion.dy or 0)
    tint = tint or Time.ambient or {1,1,1}   -- 户外时段光线（daytime.lua），没传 tint 时跟背景走
    local k = Motion.inout(math.min(1, self.blend/Anim.BLEND))
    local sx = scale*Anim.face_scale((flip or self.facing)*native*(motion.sx or 1))
    local sy = scale*(motion.sy or 1)
    -- 不对称的正面头套不能随行走镜像，否则龙井茶的壶嘴和手柄会互换。
    if (dressed or outfit_set) and self.c.outfit_no_mirror and self.c.outfit_no_mirror[outfit] then sx=math.abs(sx) end
    if motion.pixel then
        -- 程序动作：位置和缩放后的尺寸都落在整数像素上，最近邻感觉、不糊
        local W, H = img:getWidth(), img:getHeight()
        cx, by = math.floor(cx+0.5), math.floor(by+0.5)
        sx = (sx < 0 and -1 or 1)*math.max(1, math.floor(W*math.abs(sx)+0.5))/W
        sy = (sy < 0 and -1 or 1)*math.max(1, math.floor(H*math.abs(sy)+0.5))/H
    end
    local function draw(image, alpha)
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha*(motion.alpha or 1))
        -- 固定比例：不按框缩放（2026-10-22 规则），各套图已按头宽校准
        Textures.draw(image, cx, by, rotation, sx, sy, image:getWidth()/2, image:getHeight())
    end
    local fading = self:crossfades()
    if fading then draw(self.previous, 1-k) end
    draw(img, fading and k or 1)
    self.last_image = img
    -- 手里的食物：捧手吃（通用或服装专用）按帧画进手心；穿衣后备（服装立绘）画在胸前
    local food = self.food
    if food and (self.action == "hold" or (dressed and meal) or retired_meal) then
        local Foods = require("foods")
        if (dressed and not outfit_set) or retired_meal then
            local stage = math.min(3, 1 + math.floor(3 * self.age / math.max(0.1, self.meal_len or 2)))
            -- 食物底边在脚上方一点（肚子前），宽 0.28 身宽：顶边低于嘴，不挡脸（2026-10-25 对比截图；
            -- 乌萨奇服装图含长耳，嘴在更低的比例处）
            local lift = Anim.DRESSED_FOOD_LIFT[self.c.hands_key] or 0.12
            Foods.draw_food(food, stage, cx, by - img:getHeight()*lift*math.abs(sy),
                img:getWidth()*0.28*math.abs(sy)*(food.size or 1), sx < 0, motion.alpha)
        else
            Foods.draw_in_hands(food, Foods.HANDS[hands_key or ""], img, idx, outfit_set and outfit_set.base or self.c.anim.hold.base or 8,
                cx, by, sx, sy, motion.alpha)
        end
    end
    self.particles:draw(cx, by, scale)
end

return Anim

-- 所有音量档位为 0～10；只用两个流式 Source，绝不整首解码到内存。
local Voice, Sfx = require("voice"), require("sfx")
local Bgm = { FADE = 0.5, MIX_GAIN = 0.35 }
local defaults = { bgm = 7, sfx = 8, voice = 10 }
local levels = {}
local settings, path, scene, sleeping, target, elapsed
local slots, duck = {}, 1

local function level(value, fallback)
    local n = tonumber(value)
    if not n or n ~= n or math.abs(n) == math.huge then return fallback end
    return math.max(0, math.min(10, math.floor(n + 0.5)))
end

local function mix()
    duck = math.min(Voice.volume > 0 and Voice.busy() and 0.4 or 1, Sfx.duck())
    for _, slot in pairs(slots) do
        slot.source:setVolume(Bgm.MIX_GAIN * (levels.bgm or defaults.bgm) / 10 * slot.gain * duck)
    end
end

Sfx.on_activity = mix

-- 实时读取家庭存档字段，方便设置菜单直接改字段或调用 set_volume。
function Bgm.apply_settings(saved)
    settings = saved
    for channel, fallback in pairs(defaults) do
        local key = channel .. "_volume"
        local value = level(saved and saved[key], fallback)
        if saved then saved[key] = value end
        if levels[channel] ~= value then
            levels[channel] = value
            if channel == "sfx" then Sfx.set_volume(value / 10)
            elseif channel == "voice" then Voice.set_volume(value / 10) end
        end
    end
    mix()
end

-- channel = "bgm" / "sfx" / "voice"，value = 0～10；同时回写已绑定的存档表。
-- 菜单完成后照常调用游戏 save() 即可持久化。
function Bgm.set_volume(channel, value)
    if not defaults[channel] then return false end
    value = level(value)
    if not value then return false end
    levels[channel] = value
    if settings then settings[channel .. "_volume"] = value end
    if channel == "sfx" then Sfx.set_volume(value / 10)
    elseif channel == "voice" then Voice.set_volume(value / 10) end
    mix()
    return true
end

function Bgm.stop()
    for _, slot in pairs(slots) do slot.source:stop(); slot.source:release() end
    slots, scene, sleeping, target, elapsed = {}, nil, nil, nil, 0
end

-- path 仅供测试缺失/损坏素材；正常游戏只需传家庭存档（首次运行可为 nil）。
function Bgm.load(saved, file)
    Bgm.stop()
    path = file or "assets/bgm/bgm_hitorigotsu_loop.ogg"
    Voice.set_activity_callback(mix)
    Bgm.apply_settings(saved)
end

function Bgm.set_scene(name, asleep)
    asleep = asleep == true
    if scene == name and sleeping == asleep then return slots[target] ~= nil end
    local pitch = (name == "contest" or name == "toubatsu") and 1.25 or 1
    local current = slots[target]
    if current and current.pitch == pitch then
        -- 同一首、同速度（家里↔外出↔小游戏↔读书、入睡/醒来）只调电平：
        -- 另开一条流再交叉淡化，两份同曲会相差一个混音周期，淡化中段听起来像回声。
        scene, sleeping, elapsed = name, asleep, 0
        for i, item in pairs(slots) do
            item.from, item.to = item.gain, i == target and (asleep and 0.3 or 1) or 0
        end
        mix()
        return true
    end
    local next_slot = target == 1 and 2 or 1
    local slot = slots[next_slot]
    if not slot then
        if not path or not love.filesystem.getInfo(path, "file") then return false end
        local ok, source = pcall(love.audio.newSource, path, "stream")
        if not ok then return false end
        source:setLooping(true)
        source:setVolume(0)
        -- 同一首曲子延续小节位置，避免每进一个场景都从头播放。
        local old = slots[target]
        if old then source:seek(old.source:tell("seconds") % source:getDuration("seconds"), "seconds") end
        slot = { source = source, gain = 0 }
        slots[next_slot] = slot
    end
    scene, sleeping, target, elapsed = name, asleep, next_slot, 0
    slot.source:setPitch(pitch); slot.pitch = pitch
    slot.source:play()
    -- 快速切换时从当前混音电平反向淡化，仍然最多保留两个 Source。
    for i, item in pairs(slots) do
        item.from, item.to = item.gain, i == target and (asleep and 0.3 or 1) or 0
    end
    mix()
    return true
end

function Bgm.update(dt)
    elapsed = math.min(Bgm.FADE, (elapsed or 0) + math.max(0, dt))
    local t = elapsed / Bgm.FADE
    for i, slot in pairs(slots) do
        slot.gain = slot.from + (slot.to - slot.from) * t
        if t == 1 and i ~= target then
            slot.source:stop(); slot.source:release(); slots[i] = nil
        elseif not slot.source:isPlaying() then
            slot.source:play() -- 恢复被测试或系统暂停的流；正常循环由 OpenAL 完成。
        end
    end
    mix() -- 自然播完的原声由 isPlaying 检出，下一帧自动恢复 BGM。
end

-- 只返回数值快照，供 CHII_TEST=audio 核验真实 OpenAL Source。
function Bgm.inspect()
    local state = { scene = scene, sleeping = sleeping, duck = duck, sources = {}, volumes = {} }
    for channel, value in pairs(levels) do state.volumes[channel] = value end
    for i, slot in pairs(slots) do
        local source = slot.source
        state.sources[#state.sources + 1] = { target = i == target, gain = slot.gain,
            volume = source:getVolume(), pitch = source:getPitch(), playing = source:isPlaying(),
            looping = source:isLooping(), kind = source:getType(), position = source:tell("seconds") }
    end
    return state
end

return Bgm

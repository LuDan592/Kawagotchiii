-- 家庭级偏好；旧档补默认值，不改变原有比赛字段。
-- 三路音量统一存为 bgm_volume / sfx_volume / voice_volume（0～10，Bgm 每帧实时读取）；
-- 兼容 cx2 早期存档里的 settings.bgm / settings.sfx / settings.voice。
local S = { CHANNELS = {"bgm", "sfx", "voice"}, defaults = { bgm = 7, sfx = 8, voice = 10, tips = true } }
local function level(value)
    local n = tonumber(value)
    if not n or n ~= n or n == math.huge or n == -math.huge then return nil end
    return math.max(0, math.min(10, math.floor(n + 0.5)))
end
function S.migrate(f, saved)
    saved = saved or f
    local old = type(saved.settings) == "table" and saved.settings or {}
    local seen = saved.ui_seen
    for _, key in ipairs(S.CHANNELS) do
        f[key .. "_volume"] = level(saved[key .. "_volume"]) or level(old[key]) or S.defaults[key]
    end
    f.settings = { tips = old.tips ~= false }
    f.ui_seen = {}
    if type(seen) == "table" then
        for k, v in pairs(seen) do
            if type(k) == "string" and v == true then f.ui_seen[k] = true end
        end
    end
    return f.settings
end
function S.get(f)
    if not f.settings or not f.ui_seen or not f.bgm_volume then S.migrate(f) end
    return f.settings
end
function S.volume(f, key)
    S.get(f)
    return f[key .. "_volume"]
end
-- 设置菜单调整音量：经 Bgm.set_volume 立即生效并回写到绑定的存档表。
function S.set_volume(f, key, value)
    local Bgm = require("bgm")
    Bgm.apply_settings(f)
    return Bgm.set_volume(key, value)
end
function S.apply(f)
    S.get(f)
    require("bgm").apply_settings(f)
end
return S

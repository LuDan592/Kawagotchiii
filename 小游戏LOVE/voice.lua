-- 原声可选：manifest 和文件缺失、损坏都静默跳过。root 可注入测试目录。
-- MIX_GAIN：原声素材按 -16 LUFS 交付、峰值近 -1.5 dBTP；满档直出会比音效响 11 dB，
-- 和音效、BGM 同时响时还会超满幅削波。留 6 dB 余量后原声仍比音效高约 5 dB（2026-10-24 实测）。
-- 逐条增益：manifest.gain_db（工具/voice_gain.py 量 EBU R128 生成，目标 -16.5 LUFS、真峰值 ≤ -1 dBTP）
-- 乘在 MIX_GAIN 上，三只响度一致（±1 LU）；增益在 -0.6～+1.1 dB，峰值最高 -1.0 dBTP（原素材最热 -1.5），
-- MIX_GAIN 的 6 dB 余量不动，tests/audio.lua 按增益后的峰值核对叠加不削波。
local Voice = { volume = 1, MIX_GAIN = 0.5 }
local root, manifest, cache, playing, gains = "assets/voice", {}, {}, {}, {}
local bags, last_file = setmetatable({}, {__mode = "k"}), {}
function Voice.last_file(char) return last_file[char] end
function Voice.gain(file)
    local db = tonumber(gains[file]) or 0
    return 10 ^ (math.max(-12, math.min(6, db)) / 20)
end
local function level(path) return Voice.volume * Voice.MIX_GAIN * Voice.gain(path:match("[^/]+$")) end
local activity_callback

function Voice.set_activity_callback(callback) activity_callback = callback end
local function notify() if activity_callback then activity_callback() end end

function Voice.set_volume(volume)
    Voice.volume = math.max(0, math.min(1, volume))
    for path, source in pairs(cache) do if source then source:setVolume(level(path)) end end
    notify()
end
local paused = {}
function Voice.pause()
    for char, source in pairs(playing) do
        if source:isPlaying() then source:pause(); paused[char]=source end
    end
    notify()
end
function Voice.resume()
    for char, source in pairs(paused) do if playing[char]==source then source:play() end end
    paused = {}
    notify()
end

function Voice.stop(char)
    if char then
        paused[char] = nil
        if playing[char] then playing[char]:stop() end
        playing[char] = nil
    else
        paused = {}
        for _, source in pairs(playing) do source:stop() end
        playing = {}
    end
    notify()
end

function Voice.load(path)
    Voice.stop()
    for _, source in pairs(cache) do if source then source:release() end end
    root, manifest, cache, gains = path or "assets/voice", {}, {}, {}
    bags, last_file = setmetatable({}, {__mode = "k"}), {}
    if not love.filesystem.getInfo(root .. "/manifest.lua", "file") then return end
    local ok, chunk = pcall(love.filesystem.load, root .. "/manifest.lua")
    if not ok or not chunk then return end
    -- manifest 只是一张数据表，不需要游戏或系统 API。
    setfenv(chunk, {})
    local valid, data = pcall(chunk)
    if valid and type(data) == "table" then
        manifest = data
        if type(data.gain_db) == "table" then gains = data.gain_db end
    end
end

function Voice.busy(char)
    if not char then
        for _, source in pairs(playing) do if source:isPlaying() then return true end end
        return false
    end
    return playing[char] and playing[char]:isPlaying() or false
end

function Voice.play(char, key, interrupt)
    if Voice.busy(char) and not interrupt then return false end
    local group = char ~= "gain_db" and char ~= "retired" and manifest[char]
    local list = type(group) == "table" and group[key]
    if type(list) ~= "table" or #list == 0 then return false end
    -- 同一 key 的片段也走洗牌袋：轮完再重洗，且不和这只上一次播的文件相同（2026-11-09 防重复）。
    local bag = bags[list]
    if not bag or bag.i > #bag.order then
        local order = {}
        for i = 1, #list do order[i] = i end
        for i = #order, 2, -1 do local j = love.math.random(i); order[i], order[j] = order[j], order[i] end
        bag = {order = order, i = 1}
        bags[list] = bag
    end
    if #list > 1 and list[bag.order[bag.i]] == last_file[char] then
        local j = bag.i < #bag.order and bag.i + 1 or 1
        bag.order[bag.i], bag.order[j] = bag.order[j], bag.order[bag.i]
    end
    local first = bag.order[bag.i]
    bag.i = bag.i + 1
    for offset = 0, #list - 1 do
        local file = list[(first + offset - 1) % #list + 1]
        if type(file) == "string" and file:match("^[%w_%-]+%.ogg$") then
            local path = root .. "/" .. file
            if cache[path] == nil then
                cache[path] = false
                if love.filesystem.getInfo(path, "file") then
                    local ok, source = pcall(love.audio.newSource, path, "static")
                    if ok then cache[path] = source end
                end
            end
            local source = cache[path]
            if source then
                Voice.stop(char)
                source:setVolume(level(path))
                source:play()
                playing[char] = source
                last_file[char] = file
                notify()
                return true, source:getDuration(), file
            end
        end
    end
    return false
end

return Voice

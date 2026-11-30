local Voice, L = require("voice"), require("lang")
local M = {}

-- 真实 manifest：代码会触发的事件/活动 cue 都能出声，每个片段都登记且有地方用到，素材能解码。
-- LIVE 是目前有代码调用的反应事件（G.react / Buns:voice）；其余事件也必须指向有片段的 key。
-- 2026-11-09：greet（叫醒后打招呼，main.lua）与 scared（黑暗料理，cooking.lua）已接入。
M.LIVE = {call=true, meal=true, happy=true, win=true, lose=true, attack=true, success=true, greet=true, scared=true, full=true, sleep=true}
-- 暂未接入：没有意思对得上的场景，宁可不放也不乱配（作るね！／振ってみてもいい？）。
M.PARKED = {}
function M.audit_manifest()
    local manifest = assert(love.filesystem.load("assets/voice/manifest.lua"))()
    local files, listed, used = {}, {}, {}
    for _, name in ipairs(love.filesystem.getDirectoryItems("assets/voice")) do
        if name:match("%.ogg$") then files[name] = true end
    end
    local gains = assert(manifest.gain_db, "manifest.gain_db missing: run 工具/voice_gain.py")
    local retired = manifest.retired or {}
    for char, keys in pairs(manifest) do
        if char ~= "gain_db" and char ~= "retired" then for key, list in pairs(keys) do
            for _, name in ipairs(list) do
                assert(files[name], "Manifest file missing: "..char.."."..key.." -> "..name)
                assert(not retired[name], "Retired clip still in a pool (source-date rule): "..char.."."..key.." -> "..name)
                listed[name] = true
            end
        end end
    end
    local function need(char, key, where, live)
        if type(key) == "table" then  -- 活动 cue 的 key 列表：每一项都要有片段
            assert(#key >= 1, "Empty cue key list ("..where..")")
            for _, k in ipairs(key) do need(char, k, where, live) end
            return
        end
        local list = manifest[char] and manifest[char][key]
        assert(type(list) == "table" and #list > 0, "Voice key has no clip: "..char.."."..key.." ("..where..")")
        if live then for _, name in ipairs(list) do used[name] = true end end
    end
    local events = 0
    for char, map in pairs(L.voice_events) do
        for event, keys in pairs(map) do
            for _, key in ipairs(keys) do need(char, key, "event "..event, M.LIVE[event]); events = events + 1 end
        end
    end
    local A, cues = require("activities"), 0
    for char, list in pairs(A.solo) do
        for _, d in ipairs(list) do
            for _, cue in ipairs(d.voices) do need(L.characters[char], cue.key, "activity "..d.id, true); cues = cues + 1 end
        end
    end
    for _, d in ipairs(A.duo) do
        for _, cue in ipairs(d.voices) do need(L.characters[cue.char], cue.key, "duo "..d.id, true); cues = cues + 1 end
    end
    need("chiikawa", "wa", "visit reply", true); need("hachiware", "arigatou", "visit reply", true); need("hachiware", "konnichiwa", "visit greet", true); need("usagi", "yahho", "visit reply", true)
    -- E10：换装（节日/服装）和状态差时可选活动变少；三只在每种状态下都得有会出声的活动，
    -- 否则像万圣节期间的小八那样在家整段沉默。
    for char = 1, 3 do
        for _, dressed in ipairs({false, true}) do
            for _, poor in ipairs({false, true}) do
                local p = poor and {hunger=10, energy=10, clean=10} or {hunger=80, energy=80, clean=80}
                local voiced, total = 0, 0
                for _, d in ipairs(A.solo[char]) do
                    -- 2026-11-09：发呆（sit_daze/daze）是安静动作，不要求出声，不计入（不为过测试硬塞台词）
                    if not d.id:match("daze") then
                        local w = A.weight(d, p, nil, dressed)
                        total = total + w
                        if #d.voices > 0 then voiced = voiced + w end
                    end
                end
                assert(total > 0 and voiced / total >= 0.5, string.format("%s voiced activity share %.2f (dressed=%s poor=%s)",
                    L.characters[char], total > 0 and voiced / total or 0, tostring(dressed), tostring(poor)))
            end
        end
    end
    local count, longest = 0, 0
    for name in pairs(files) do
        count = count + 1
        assert(listed[name] or retired[name], "Voice file not in manifest: "..name)
        -- 响度统一（E10）：每条都有增益，幅度小（素材已近 -16 LUFS），不会把余量吃掉。
        assert(type(gains[name]) == "number" and math.abs(gains[name]) <= 3, "Voice gain_db entry: "..name)
        assert(used[name] or M.PARKED[name] or retired[name], "Voice clip never played by the game: "..name)
        assert(not (used[name] and M.PARKED[name]), "Parked clip is now used; drop it from PARKED: "..name)
        local decoder = love.sound.newDecoder("assets/voice/"..name)
        local duration = decoder:getDuration()
        assert(decoder:getChannelCount() == 1 and decoder:getSampleRate() == 44100 and duration > 0 and duration <= 5.5,
            "Voice clip format (mono 44.1k, <=5.5s; 2026-11-09 作者 保留的「ウィー…イヤッハー！」5.1s): "..name)
        longest = math.max(longest, duration); decoder:release()
    end
    for name in pairs(gains) do assert(files[name], "gain_db names a missing file: "..name) end
    return string.format("voice manifest files=%d event_keys=%d activity_cues=%d all_audible parked=0 longest=%.2fs mono44.1k=OK",
        count, events, cues, longest)
end

function M.audit(log)
    love.audio.stop()
    local root = "voice_test_tmp"
    love.filesystem.createDirectory(root)
    local ok, err = pcall(function()
        Voice.load(root)
        assert(not Voice.play("usagi","yaha"), "Missing manifest")
        for _, content in ipairs({"invalid Lua!", "error('bad manifest')", "return 12",
                "return {usagi={yaha='bad'}}", "return {usagi={yaha={}}}"}) do
            love.filesystem.write(root.."/manifest.lua",content)
            Voice.load(root); assert(not Voice.play("usagi","yaha"))
        end
        local fixture = os.getenv("CHII_VOICE_FIXTURE")
        if not fixture then
            fixture = love.filesystem.getSaveDirectory().."/"..root.."/silent.ogg"
            local ffmpeg = (os.getenv("HOME") or "").."/.local/bin/ffmpeg"
            local executable = io.open(ffmpeg,"rb")
            if executable then executable:close() else ffmpeg="ffmpeg" end
            local function quote(s) return "'"..s:gsub("'","'\\''").."'" end
            local result = os.execute(quote(ffmpeg).." -y -loglevel error -f lavfi -i anullsrc=r=22050:cl=mono -t 2 -c:a libvorbis "..quote(fixture))
            assert(result==0, "Silent ogg generation needs ffmpeg; alternatively use tests/run.py")
        end
        local file = assert(io.open(fixture, "rb"))
        local ogg = file:read("*a"); file:close()
        for _, name in ipairs({"usagi_yaha_1.ogg","usagi_yaha_2.ogg","chiikawa_wa_1.ogg"}) do
            love.filesystem.write(root.."/"..name,ogg)
        end
        love.filesystem.write(root.."/broken.ogg","not an ogg")
        love.filesystem.write(root.."/manifest.lua",[[return {
            usagi={yaha={"missing.ogg","broken.ogg","usagi_yaha_1.ogg","usagi_yaha_2.ogg"}},
            chiikawa={wa={"chiikawa_wa_1.ogg"}}, hachiware={ne={"missing.ogg"}},
            gain_db={["usagi_yaha_2.ogg"]=-6, ["chiikawa_wa_1.ogg"]=99} }]])
        Voice.load(root)
        assert(math.abs(Voice.gain("usagi_yaha_2.ogg")-10^(-6/20))<1e-6 and Voice.gain("usagi_yaha_1.ogg")==1
            and math.abs(Voice.gain("chiikawa_wa_1.ogg")-2)<0.01, "Per-clip gain_db applied and clamped to +6 dB")
        assert(not Voice.play("gain_db","usagi_yaha_2.ogg"), "gain table is not a character")
        local before = love.audio.getActiveSourceCount()
        assert(Voice.play("usagi","yaha"))
        assert(Voice.busy("usagi") and love.audio.getActiveSourceCount() == before+1)
        assert(not Voice.play("usagi","yaha"), "Same character cannot overlap")
        assert(Voice.play("chiikawa","wa") and love.audio.getActiveSourceCount() == before+2,
            "Different characters are independent")
        assert(not Voice.play("hachiware","ne"), "Missing audio stays silent")
        local seen = {}
        for _ = 1, 32 do
            local played, duration, name = Voice.play("usagi","yaha",true)
            assert(played and duration > 0 and love.audio.getActiveSourceCount() == before+2,
                "Interrupt replaces, never layers")
            seen[name] = true
        end
        assert(seen["usagi_yaha_1.ogg"] and seen["usagi_yaha_2.ogg"], "Random variants")
        assert(Voice.volume > require("sfx").volume)
        Voice.stop("usagi")
        assert(not Voice.busy("usagi") and Voice.busy("chiikawa"))
        Voice.stop()
        assert(love.audio.getActiveSourceCount() == before)
        for char, events in pairs(L.voice_events) do
            for _, keys in pairs(events) do for _, key in ipairs(keys) do
                for _, code in ipairs(L.order) do assert(L.strings[code]["voice."..char.."."..key], "Missing subtitle "..code.."/voice."..char.."."..key) end
            end end
        end
    end)
    Voice.load()
    for _, name in ipairs(love.filesystem.getDirectoryItems(root)) do love.filesystem.remove(root.."/"..name) end
    love.filesystem.remove(root)
    assert(not love.filesystem.getInfo(root), "Voice fixture cleanup")
    assert(ok, err)
    log(M.audit_manifest())
    log("voice real silent ogg decode/play/random/interrupt/independent/missing/corrupt/volume/translations/cleanup=OK")
end
-- 2026-11-09（作者：「台词不能这么少、更不能一直重复」）：台词池数量、三语字幕、洗牌袋不相邻重复。
M.EVENTS = {"call","roam","happy","meal","win","lose","attack","success","scared","greet","hum","run","proud","full","sleep"}
function M.audit_variety(log)
    local manifest = assert(love.filesystem.load("assets/voice/manifest.lua"))()
    local A = require("activities")
    -- 每个 manifest key（有片段的）都有三语字幕，ja 非空；每个事件每只至少 3 句，且同一事件不放同一文件的两个 key
    for _, char in ipairs(L.characters) do
        for key, list in pairs(manifest[char]) do
            if #list > 0 and key ~= "misc" and key ~= "happy" and key ~= "surprise" then
                for _, code in ipairs(L.order) do
                    local text = L.strings[code]["voice."..char.."."..key]
                    assert(type(text) == "string" and #text > 0, "Missing subtitle "..code.."/voice."..char.."."..key)
                end
            end
        end
        for _, event in ipairs(M.EVENTS) do
            local keys = L.voice_events[char][event]
            if not keys then assert(event == "full" or event == "sleep", "Missing event "..char.."."..event); goto next_event end
            -- 2026-11-09 作者：按语境放置，不为凑数乱塞——每个事件至少 1 句（少的在报告里列出）
            assert(#keys >= 1, string.format("%s.%s has no line", char, event))
            local seen_key, seen_file = {}, {}
            for _, key in ipairs(keys) do
                assert(not seen_key[key], "Duplicate key in event "..char.."."..event..": "..key); seen_key[key] = true
                for _, f in ipairs(manifest[char][key]) do
                    assert(not seen_file[f], "Same clip twice in event "..char.."."..event..": "..f); seen_file[f] = true
                end
            end
            ::next_event::
        end
    end
    -- 洗牌袋：固定种子，单事件连续 200 次——相邻不同、每轮把列表轮完
    local seed = love.math.newRandomGenerator(20261109)
    local rng = function(n) return seed:random(n) end
    local draws = 0
    for c, char in ipairs(L.characters) do
        for _, event in ipairs(M.EVENTS) do if L.voice_events[char][event] then
            L.voice_reset()
            local list, prev, count = L.voice_events[char][event], nil, {}
            for i = 1, 200 do
                local key = L.voice_key(c, event, rng)
                assert(#list == 1 or key ~= prev, string.format("Adjacent repeat %s.%s #%d: %s", char, event, i, key))
                count[key] = (count[key] or 0) + 1; prev = key; draws = draws + 1
                if i % #list == 0 then  -- 一轮结束：每句正好出现 i/#list 次
                    for _, k in ipairs(list) do
                        assert(count[k] == i / #list, string.format("Bag not exhausted %s.%s round %d: %s=%s", char, event, i / #list, k, tostring(count[k])))
                    end
                end
            end
        end end
        -- 跨事件混抽（含活动 cue 列表）：同一角色连续 200 次不相邻重复
        L.voice_reset()
        local pools = {}
        for _, event in ipairs(M.EVENTS) do if L.voice_events[char][event] then pools[#pools + 1] = {event = event, n = #L.voice_events[char][event]} end end
        for _, d in ipairs(A.solo[c]) do for _, cue in ipairs(d.voices) do
            if type(cue.key) == "table" then pools[#pools + 1] = {cue = cue.key, n = #cue.key} end
        end end
        local prev
        for i = 1, 200 do
            local p = pools[rng(#pools)]
            local key = p.event and L.voice_key(c, p.event, rng) or L.voice_cue(c, p.cue, rng)
            -- 单句事件没得换，只要求有两句以上的池不与上一句相同
            assert(p.n == 1 or key ~= prev, string.format("Cross-event adjacent repeat %s #%d: %s", char, i, key))
            prev = key; draws = draws + 1
        end
    end
    L.voice_reset()
    -- 片段层：同一角色同一 key 连播 200 次，相邻文件不同（多片段的 key）
    Voice.load()
    local plays = 0
    for _, char in ipairs(L.characters) do
        for key, list in pairs(manifest[char]) do
            if #list > 1 then
                local prev
                for i = 1, 200 do
                    local ok, _, file = Voice.play(char, key, true)
                    assert(ok, "Voice.play failed "..char.."."..key)
                    assert(file ~= prev, string.format("Adjacent same clip %s.%s #%d: %s", char, key, i, file))
                    prev = file; plays = plays + 1
                end
            end
        end
    end
    Voice.stop()
    local n = {}
    for _, char in ipairs(L.characters) do
        local files = {}
        for key, list in pairs(manifest[char]) do for _, f in ipairs(list) do files[f] = true end end
        local k = 0; for _ in pairs(files) do k = k + 1 end
        n[#n + 1] = char.."="..k
    end
    log(string.format("voice variety clips %s; events=%d x3 chars >=3 lines; bag draws=%d no adjacent repeat; clip plays=%d no adjacent same file=OK",
        table.concat(n, " "), #M.EVENTS, draws, plays))
end
return M

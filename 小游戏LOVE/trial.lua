-- 试玩版金币（2026-11-06 作者：在 Fold8 上试买所有东西）。
-- 只有安卓 APK 构建（android/build_apk.py）会往包根目录写 trial.flag；网页版、掌机版、电脑版都没有这个文件，
-- 因而 Trial.apply 原样返回、行为不变。存档目录里同名文件不算（只认游戏包自带的），玩家没法自己造出来。
-- 有标记时：新存档三只各 99999；旧存档每次启动（读档）把低于 99999 的钱包补到 99999，高于的不动。
local Trial = { COINS = 99999, FLAG = "trial.flag" }

function Trial.enabled()
    local fs = love.filesystem
    if not (fs and fs.getInfo(Trial.FLAG, "file")) then return false end
    local real = fs.getRealDirectory and fs.getRealDirectory(Trial.FLAG)
    return real ~= nil and real ~= fs.getSaveDirectory()
end

-- enabled 省略时读包里的标记；测试直接传 true/false。
function Trial.apply(f, enabled)
    if enabled == nil then enabled = Trial.enabled() end
    if not (f and enabled) then return f end
    for _, p in ipairs(f.pets or {}) do
        if (tonumber(p.coins) or 0) < Trial.COINS then p.coins = Trial.COINS end
    end
    return f
end

return Trial

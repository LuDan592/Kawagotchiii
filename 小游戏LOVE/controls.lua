-- SDL a/b 是映射后的名称，不一定等于掌机键帽。
-- muOS 当前内置手柄：实体 A=b2、B=b3（SDL 从 0 计数）。
-- Retro: a:b2,b:b3；Modern: a:b3,b:b2。
-- 来源和旧系统的验证范围见 port/真机安装说明.md。
local Controls = {}
local swap = os.getenv("CHII_SWAP_AB")

function Controls.faceButton(joystick, button)
    if button ~= "a" and button ~= "b" then return button end
    local swapped = swap == "1"
    if swap == nil and os.getenv("CHII_PORTMASTER") == "1" then
        local guid = joystick:getGUID():lower()
        -- 仅识别 muOS 自定义设备 GUID，外接 Xbox 等手柄保持 SDL 默认。
        if guid:sub(1, 16) == "060000006d750000" then
            local atype, aindex = joystick:getGamepadMapping("a")
            local btype, bindex = joystick:getGamepadMapping("b")
            swapped = atype == "button" and aindex == 4 and btype == "button" and bindex == 3
        end
    end
    if swapped then return button == "a" and "b" or "a" end
    return button
end

return Controls

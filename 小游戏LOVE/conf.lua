function love.conf(t)
    t.identity = "chiikawa_pet"
    t.version = "11.5"
    t.window.title = require("lang")("app.title")
    t.window.width = 720
    t.window.height = 480
    -- PortMaster 使用屏幕原生大小；Mac 开发与自动测试仍开普通窗口。
    -- desktop 全屏不会尝试把 640×480 屏幕切成 720×480 显示模式。
    if os.getenv("CHII_PORTMASTER") == "1" then
        t.window.width = 0
        t.window.height = 0
        t.window.fullscreen = true
        t.window.fullscreentype = "desktop"
        t.window.borderless = true
    end
    -- 专项每次update固定推进1/60秒；离线逐帧录制无需等待显示器同步。
    t.window.vsync = (os.getenv("CHII_TEST") == "contest" or os.getenv("CHII_TEST") == "perf" or os.getenv("CHII_TEST") == "playbot" or os.getenv("CHII_TEST") == "layout" or os.getenv("CHII_TEST") == "text" or os.getenv("CHII_TEST") == "life2") and 0 or 1
    -- CHII_MINIMIZE=1：启动即最小化，不弹到前台（life/home2/cutscene 可用；layout/text 最小化会超时，要正常窗口）
    if os.getenv("CHII_MINIMIZE") == "1" then t.window.minimized = true; t.window.vsync = 0 end
    t.modules.physics = false
    t.modules.video = false
end

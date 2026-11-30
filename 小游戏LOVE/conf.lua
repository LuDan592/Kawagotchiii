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
    -- 网页版（love.js 11.4，iPhone/iPad Safari）：画布跟随浏览器大小，按键画在两侧/下方；
    -- 版本号写成运行时版本，免得 11.4 弹「为 11.5 制作」的提示框。掌机与 Mac 不受影响。
    if love._os == "Web" then
        t.version = love._version or "11.4"
        t.window.resizable = true
        t.window.highdpi = true
        t.window.vsync = 1
    end
    -- 安卓/iOS：沉浸式全屏（SDL 隐藏状态栏和导航栏，从边缘滑出后会自动再隐藏）。
    if love._os == "Android" or love._os == "iOS" then
        t.window.fullscreen = true
    end
    -- CHII_MINIMIZE=1：启动即最小化，不弹到前台（life/home2/cutscene 可用；layout/text 最小化会超时，要正常窗口）
    if os.getenv("CHII_MINIMIZE") == "1" then t.window.minimized = true; t.window.vsync = 0 end
    t.modules.physics = false
    t.modules.video = false
end

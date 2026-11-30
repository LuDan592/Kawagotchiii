local Textures = require("textures")
local Time = require("daytime")
-- 公用绘制：字体、面板、描边字、角色、状态条
local UI = {}
UI.W, UI.H = 720, 480
local outlines, outline_count, outline_bytes, outline_tick = {}, 0, 0, 0
local OUTLINE_LIMIT, OUTLINE_BYTES = 32, 8 * 1024 * 1024

UI.C = {
    ink    = { 0.16, 0.13, 0.12 },
    white  = { 1, 1, 1 },
    yellow = { 0.98, 0.78, 0.25 },
    green  = { 0.30, 0.78, 0.42 },
    red    = { 0.88, 0.27, 0.27 },
    blue   = { 0.45, 0.68, 0.92 },
    pink   = { 0.96, 0.60, 0.70 },
    bunD   = { 0.80, 0.60, 0.38 },
}

-- 最小字号 18px，在 640×480 等比画面仍为 16px。
-- 日文用融合像素字体 ja 版（日本字形，如「戦」「込」「収」），中文/英文用 zh_hans 版。
UI.FONT_FILES = {
    zh_hans = "assets/font/fusion-pixel-12px-zh_hans.ttf",
    ja = "assets/font/fusion-pixel-12px-ja.ttf",
}
UI.FONT_SIZES = { 1, 2, 3, 4, 6 }
function UI.font_variant(code) return code == "ja" and "ja" or "zh_hans" end
-- 五个字号共用一份字体文件数据：newFont(路径) 每次都会把 7 MB 的中文字体整份读进内存，
-- 五份约多占 30 MB（1GB 掌机上实测 RSS 差约 35 MB）。每个字体文件只读一份，用到才读：
-- 一直玩中文/英文就不会读 ja 版。
UI.font_data = UI.font_data or {}
local font_sets = {}
function UI.fonts_for(code)
    local variant = UI.font_variant(code)
    if not font_sets[variant] then
        UI.font_data[variant] = UI.font_data[variant] or love.filesystem.newFileData(UI.FONT_FILES[variant])
        local set = {}
        for _, k in ipairs(UI.FONT_SIZES) do
            local f = love.graphics.newFont(UI.font_data[variant], k == 1 and 18 or 12 * k)
            f:setFilter("nearest", "nearest")
            set[k] = f
        end
        font_sets[variant] = set
    end
    return font_sets[variant]
end
-- 换语言（标题选语言、设置里左右切换、读档）都经 Lang.set → 这里，UI.font 内容随之换成对应字体。
function UI.set_language(code)
    local set = UI.fonts_for(code)
    UI.font_variant_current = UI.font_variant(code)
    for _, k in ipairs(UI.FONT_SIZES) do UI.font[k] = set[k] end
end
-- UI.load 时存档语言还没套上（main 随后才 set_language），所以第一次真正取字号时才按当时语言读字体，
-- 日文玩家不会先白读一份 zh_hans。
function UI.load()
    local L = require("lang")
    UI.font = UI.font or setmetatable({}, { __index = function(t, k)
        UI.set_language(L.current)
        return rawget(t, k)
    end })
    L.on_change = UI.set_language
end

-- 中日文折行禁则：句读、右括号、长音等不放在行首（「、ギチギチと鳴く。」这种行首逗号）。
-- 把上一行最后一个字挪下来；挪完超宽再把本行末字推到下一行。只在需要折行时生效。
UI.NO_LINE_START = "、。，．！？）」』】〕・ーぁぃぅぇぉっゃゅょァィゥェォッャュョ…：；,.!?)%"
local function forbidden_start(line)
    local first = line:match("^[%z\1-\127\194-\244][\128-\191]*")
    return first and first ~= " " and UI.NO_LINE_START:find(first, 1, true) ~= nil
end
local function last_char(line) return line:match("[%z\1-\127\194-\244][\128-\191]*$") end
function UI.kinsoku(s, size, w)
    if not w or s:find("\n") or not s:find("[\227-\239]") then return s end
    local font = UI.font[size or 2]
    local _, lines = font:getWrap(s, w)
    if #lines < 2 then return s end
    local changed = false
    for i = 2, #lines + 1 do
        if not lines[i] then break end
        local guard = 0
        while forbidden_start(lines[i]) and #lines[i - 1] > 0 and guard < 4 do
            local c = last_char(lines[i - 1])
            lines[i - 1], lines[i] = lines[i - 1]:sub(1, -#c - 1), c .. lines[i]
            changed, guard = true, guard + 1
        end
        while font:getWidth(lines[i]) > w and #lines[i] > 0 do
            local c = last_char(lines[i])
            lines[i] = lines[i]:sub(1, -#c - 1)
            lines[i + 1] = c .. (lines[i + 1] or "")
            changed = true
        end
    end
    return changed and table.concat(lines, "\n") or s
end

function UI.text(s, x, y, size, color, w, align)
    s = UI.kinsoku(s, size, w)
    love.graphics.setFont(UI.font[size or 2])
    love.graphics.setColor(color or UI.C.ink)
    love.graphics.printf(s, x, y, w or UI.W, align or "left")
end

-- 有边界的单行文字：缩到可读下限后滚动，避免长译文挤出按钮／面板。
function UI.fit(s, x, y, size, color, w, align)
    local font = UI.font[size or 2]
    local scale = math.max(18 / font:getHeight(), math.min(1, w / math.max(1, font:getWidth(s))))
    -- 长译文保留可读字号；单行往返滚动，两端停顿，不挤出按钮或面板。
    local overflow = math.max(0, font:getWidth(s)*scale-w)
    local old_scissor
    if overflow > 0 then
        old_scissor = {love.graphics.getScissor()}
        local sx,sy=love.graphics.transformPoint(x,y-4)
        local ex,ey=love.graphics.transformPoint(x+w,y+font:getHeight()+12)
        love.graphics.intersectScissor(sx,sy,ex-sx,ey-sy)
    end
    love.graphics.push()
    love.graphics.translate(x, y + (font:getHeight() * (1 - scale)) / 2)
    love.graphics.scale(scale, scale)
    local offset = 0
    if overflow>0 then
        local travel=overflow/28
        local t=(UI.clock or 0)%(travel*2+2.4)
        offset = t<1.2 and 0 or t<1.2+travel and (t-1.2)*28
            or t<2.4+travel and overflow or overflow-(t-2.4-travel)*28
    end
    UI.text(s, -offset/scale, 0, size, color, overflow>0 and font:getWidth(s) or w / scale, overflow>0 and "left" or align)
    love.graphics.pop()
    if old_scissor then love.graphics.setScissor(unpack(old_scissor)) end
end

-- 卡片里的多行文字。字号只降到18px；按最终内框换行并垂直居中。
function UI.textbox(s,x,y,w,h,size,color,align,single)
    size=size or 2
    local font=UI.font[size]
    if single then UI.fit(s,x,y+(h-font:getHeight())/2,size,color,w,align or "center"); return end
    local _,lines=font:getWrap(s,w)
    if #lines*font:getHeight()*font:getLineHeight()>h then size=1; font=UI.font[1]; _,lines=font:getWrap(s,w) end
    -- Fusion Pixel 的18px字形行盒高24px；窄木牌压缩行距，字形本身不缩小。
    local step=math.max(18,math.min(font:getHeight()*font:getLineHeight(),h/math.max(1,#lines)))
    local top=y+math.max(0,(h-step*#lines)/2)+(step-font:getHeight())/2
    for i,line in ipairs(lines) do UI.text(line,x,top+(i-1)*step,size,color,w,align or 'center') end
end

-- 兼容旧读书／来访场景的接口。角色只播精确绑定的原声，头顶不画对白。
function UI.bubble() end

-- 系统提示（买到东西、金币不够等）：画面下方一条，不放在角色头顶
-- maxw：放在顶部 HUD 之间时限制宽度（自动换行），避开左右两侧面板。
-- 顶部横条：家里状态面板（x≤224）和右侧金币/菜单面板（x≥555）之间。
UI.TOP_NOTICE_Y, UI.TOP_NOTICE_W, UI.TOP_NOTICE_X = 76, 320, 390
function UI.notice(s, y, maxw, cx, size)
    size=size or 2
    local font = UI.font[size]
    local w = math.min(maxw or (UI.W - 40), math.max(200, font:getWidth(s) + 40))
    local tw = w - 32
    local _, lines = font:getWrap(s, tw)
    -- 一行放不下时优先在句读（！。，、!）后断开：两句各占一行，不把词从中间切开
    -- 「A · B」这类说明折成两行时在分隔点处断开并去掉分隔点，不让「·」挂在行尾（2026-10-24 三语检查）
    if #lines >= 2 and not s:find("\n") then
        local best, bestw
        for _, sep in ipairs({ " · ", "・" }) do
            local start = 1
            while true do
                local a0, a1 = s:find(sep, start, true)
                if not a0 then break end
                local a, b = s:sub(1, a0 - 1), s:sub(a1 + 1)
                local m = math.max(font:getWidth(a), font:getWidth(b))
                if m <= tw and (not bestw or m < bestw) then best, bestw = a .. "\n" .. b, m end
                start = a1 + 1
            end
            if best then break end
        end
        if best then s, tw, w = best, math.max(bestw, 168), math.max(bestw, 168) + 32; _, lines = font:getWrap(s, tw) end
    end
    if #lines == 2 and not s:find("\n") then
        local utf8 = require("utf8")
        local best, bestw
        for p, c in utf8.codes(s) do
            local ch = utf8.char(c)
            if ch == "！" or ch == "!" or ch == "。" or ch == "，" or ch == "、" or ch == "," then
                local cut = p + #ch
                local a, b = s:sub(1, cut - 1), s:sub(cut):gsub("^%s+", "")
                local m = math.max(font:getWidth(a), font:getWidth(b))
                if b ~= "" and m <= tw and (not bestw or m < bestw) then best, bestw = a .. "\n" .. b, m end
            end
        end
        if best then s, tw, w = best, math.max(bestw, 168), math.max(bestw, 168) + 32; _, lines = font:getWrap(s, tw) end
    end
    -- 折行时把各行宽度拉匀：不留单独一个「啦」挂在第二行（2026-10-24 宣传录像），框宽跟着收窄
    if #lines > 1 and not s:find("\n") then
        local lo, hi = math.floor(font:getWidth(s) / #lines), tw
        while lo < hi do
            local mid = math.floor((lo + hi) / 2)
            local _, l = font:getWrap(s, mid)
            if #l <= #lines then hi = mid else lo = mid + 1 end
        end
        tw = math.max(hi, 168); w = tw + 32
        _, lines = font:getWrap(s, tw)
    end
    local h = 14 + #lines*font:getHeight()
    local x = (cx or UI.W / 2) - w / 2
    y = y or 360
    y = math.min(y, UI.H-h-12)
    love.graphics.setColor(0.16, 0.13, 0.12, 0.82)
    love.graphics.rectangle("fill", x, y, w, h, 10, 10)
    UI.text(s, x + 16, y + 7, size, UI.C.white, tw, "center")
end

-- 8×8 像素图标：不依赖外部图片，不绘制角色五官。
local icons = {
    food={"........","..####..",".######.","########","########",".######.","..####..","........"},
    play={".##..##.","########","#......#","#.#..#.#","#......#","###..###","##....##","........"},
    bath={"..#..#..",".#..#...","........","########","#......#",".######.","..#..#..","........"},
    sleep={"...##...","..##....",".##.....",".##...#.",".###.##.","..####..","...##...","........"},
    outing={"..####..","..#..#..","########","#......#","#......#","#......#","########","........"},
    status={"..####..",".######.",".######.","..####..","...##...",".######.","########","........"},
}
function UI.icon(name,cx,y)
    love.graphics.setColor(UI.C.ink)
    for row,line in ipairs(icons[name] or icons.status) do
        for col=1,#line do if line:sub(col,col)=="#" then love.graphics.rectangle("fill",cx-8+(col-1)*2,y+(row-1)*2,2,2) end end
    end
end

function UI.center(s, y, size, color)
    UI.text(s, 0, y, size, color, UI.W, "center")
end

-- 白字黑边（保持原来的圆形整数偏移描边）。
local function draw_outline(s, x, y, size, color, w, align)
    love.graphics.setFont(UI.font[size])
    local r = (size >= 4) and 3 or 2
    love.graphics.setColor(UI.C.ink)
    for dx = -r, r do for dy = -r, r do
        if (dx ~= 0 or dy ~= 0) and dx * dx + dy * dy <= r * r + 1 then
            love.graphics.printf(s, x + dx, y + dy, w or UI.W, align or "center")
        end
    end end
    love.graphics.setColor(color or UI.C.white)
    love.graphics.printf(s, x, y, w or UI.W, align or "center")
end

-- 相同文字只描边一次。计时/分数等动态文字也有 LRU 上限，避免显存一直增长。
function UI.outlined(s, x, y, size, color, w, align)
    color, w, align = color or UI.C.white, w or UI.W, align or "center"
    local key = table.concat({ s, size, w, align, color[1], color[2], color[3], color[4] or 1 }, "\0")
    outline_tick = outline_tick + 1
    local entry = outlines[key]
    if not entry then
        local font = UI.font[size]
        local _, lines = font:getWrap(s, w)
        local r = size >= 4 and 3 or 2
        local cw = math.ceil(w + 2 * r)
        local ch = math.ceil(font:getHeight() * font:getLineHeight() * #lines + 2 * r)
        local bytes = cw * ch * 4
        if bytes > OUTLINE_BYTES then return draw_outline(s, x, y, size, color, w, align) end
        while outline_count >= OUTLINE_LIMIT or outline_bytes + bytes > OUTLINE_BYTES do
            local oldest_key, oldest
            for k, v in pairs(outlines) do
                if not oldest or v.used < oldest.used then oldest_key, oldest = k, v end
            end
            oldest.canvas:release()
            outlines[oldest_key] = nil
            outline_count, outline_bytes = outline_count - 1, outline_bytes - oldest.bytes
        end
        -- 网页版 WebGL1 不一定报告 rgba8 可作画布，退回默认格式（与主画布相同）。
        local fmt = love.graphics.getCanvasFormats()["rgba8"] and "rgba8" or "normal"
        local image = love.graphics.newCanvas(cw, ch, { format = fmt, dpiscale = 1 })
        image:setFilter("nearest", "nearest")
        love.graphics.push("all")
        love.graphics.setCanvas(image)
        love.graphics.origin()
        love.graphics.setScissor()
        love.graphics.setShader()
        love.graphics.clear(0, 0, 0, 0)
        love.graphics.setBlendMode("alpha", "alphamultiply")
        draw_outline(s, r, r, size, color, w, align)
        love.graphics.pop()
        entry = { canvas = image, r = r, bytes = bytes }
        outlines[key] = entry
        outline_count, outline_bytes = outline_count + 1, outline_bytes + bytes
    end
    entry.used = outline_tick
    local mode, alpha = love.graphics.getBlendMode()
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(entry.canvas, x - entry.r, y - entry.r)
    love.graphics.setBlendMode(mode, alpha)
    -- 保留原函数绘制后的字体／颜色状态，其他调用方无需适配缓存。
    love.graphics.setFont(UI.font[size])
    love.graphics.setColor(color)
end

function UI.panel(x, y, w, h, alpha)
    love.graphics.setColor(1, 1, 1, alpha or 0.82)
    love.graphics.rectangle("fill", x, y, w, h, 12, 12)
    love.graphics.setColor(UI.C.ink)
    love.graphics.setLineWidth(3)
    love.graphics.rectangle("line", x, y, w, h, 12, 12)
end

-- 角色：cx 水平中心，by 脚底 y
function UI.char(img, cx, by, scale, sx_flip)
    scale = scale or 1
    Time.apply(1, 1, 1)   -- 户外按时段轻微调色（Time.ambient，Backdrop.draw 设置），室内/家里是 nil 不变
    Textures.draw(img, cx, by, 0, scale * (sx_flip or 1), scale, img:getWidth() / 2, img:getHeight())
end

-- 野餐背景（bg.png）前景有一张横贯全宽的木桌，桌沿在 y=343。站在桌后的角色画完后，
-- 把桌沿以下的背景再盖一遍，脚被桌子挡住；不然脚底落在桌面上＝站在桌上（作者 最不喜欢）。
UI.PICNIC_TABLE_Y = 343
-- 把背景里指定的矩形区域（前景家具）重画一遍盖住角色；rects = {{x,y,w,h},…}
function UI.front(bg, rects)
    if not bg then return end
    -- 时段背景（外出地点）：重画同一时段/同一淡化进度的图层，夜里不会盖出一块白天的桌子
    local Backdrop = require("backdrop")
    local key = Backdrop.key_of(bg)
    if key then return Backdrop.front(key, nil, rects, bg) end
    for _, r in ipairs(rects) do
        love.graphics.push("all")
        love.graphics.setScissor(r[1], r[2], r[3], r[4])
        UI.image(bg, UI.W / 2, UI.H / 2)
        love.graphics.pop()
    end
end
function UI.picnic_front(bg) UI.front(bg, {{0, UI.PICNIC_TABLE_Y, UI.W, UI.H - UI.PICNIC_TABLE_Y}}) end
-- 手作店：店里三只站在左陈列桌前面的地板上（脚 y≈430），只有更靠前的篮子（x<52）挡住；
-- 地图预览也站在柜台前地板，只重画两侧篮子；由 Outing.draw 传入对应前景。
UI.SHOP_FRONT = {{0, 352, 52, 128}, {562, 312, 158, 92}, {628, 404, 92, 76}}

function UI.image(img, cx, cy, scale)
    scale = scale or 1
    love.graphics.setColor(1, 1, 1)
    Textures.draw(img, cx, cy, 0, scale, scale, img:getWidth() / 2, img:getHeight() / 2)
end

-- 状态条：标签 + 条
function UI.bar(label, v, x, y, color)
    UI.fit(label, x, y, 1, nil, 74, "left")
    local bx, bw, bh = x + 80, 96, 16
    love.graphics.setColor(1, 1, 1)
    love.graphics.rectangle("fill", bx, y + 5, bw, bh, 4, 4)
    love.graphics.setColor(v < 25 and UI.C.red or color)
    love.graphics.rectangle("fill", bx, y + 5, bw * v / 100, bh, 4, 4)
    love.graphics.setColor(UI.C.ink)
    love.graphics.setLineWidth(2)
    love.graphics.rectangle("line", bx, y + 5, bw, bh, 4, 4)
end

return UI

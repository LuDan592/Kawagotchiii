-- 标题、全局暂停/设置、转场和首次提示。游戏场景保持自己的输入与结算逻辑。
local UI, L, Anim = require("ui"), require("lang"), require("anim")
local Backdrop = require("backdrop")
local Settings, Sfx, Voice = require("settings"), require("sfx"), require("voice")
local I = {}; I.__index = I
I.FADE = 0.25 -- 整个转场：0.125 秒淡出，再 0.125 秒淡入。
local rows = {"bgm", "sfx", "voice", "language", "hold", "tips"}
function I.new(ctx)
    local self = setmetatable({ctx=ctx, temporary={}, tip_t=0, clock=0}, I)
    Settings.migrate(self.temporary)
    self.old_frame = love.graphics.newCanvas(UI.W, UI.H)
    self.old_frame:setFilter("linear", "linear")
    return self
end
function I:profile() return self.ctx.family() or self.temporary end
function I:clear_hint() self.tip,self.tip_t=nil,0 end
function I:adopt(f)
    f.settings, f.ui_seen = self.temporary.settings, self.temporary.ui_seen
    for _, key in ipairs(Settings.CHANNELS) do f[key.."_volume"] = Settings.volume(self.temporary, key) end
    f.contest_hold = self.temporary.contest_hold == true
    Settings.apply(f)
end
function I:title()
    Voice.stop()
    self:clear_hint()
    local s = {id="title", idle={}}
    for i, c in ipairs(self.ctx.G.chars) do s.idle[i] = Anim.new(c, (i-1)*0.39) end
    function s:animate(dt) for _, a in ipairs(self.idle) do a:update(dt) end end
    function s:update(inp)
        if inp.a then Sfx.play("ok"); self.enter() end
    end
    s.enter = function() self.ctx.enter() end
    function s:draw()
        Backdrop.draw_image(self.bg)   -- 标题画面也跟着时段（g7）
        UI.panel(60, 24, 600, 76, 0.96)
        UI.fit(L("app.title"), 80, 40, 3, nil, 560, "center")
        -- 标题背景是野餐图：三只站在前景木桌后面，脚被桌沿挡住（以前脚踩在桌面上）
        for i, a in ipairs(self.idle) do
            a:draw(180+(i-1)*180,356,require("buns").CHAR_SCALE)
        end
        UI.picnic_front(self.bg)
        UI.panel(145, 354, 430, 60, 0.97)
        UI.fit(L(self.has_save() and "title.continue" or "title.start"),165,370,2,nil,390,"center")
        UI.panel(72,430,576,36,0.96)
        local os_name = love.system and love.system.getOS()
        UI.fit(L((os_name == "Android" or os_name == "iOS") and "ui.start_hint_mobile" or "ui.start_hint"),90,435,1,nil,540,"center")
    end
    s.bg, s.has_save = self.ctx.G.img.bg_picnic, function() return self.ctx.family() ~= nil end
    return s
end
function I:transition(canvas)
    love.graphics.push("all")
    love.graphics.setCanvas(self.old_frame)
    love.graphics.origin(); love.graphics.setScissor(); love.graphics.setShader()
    love.graphics.clear(0,0,0,1)
    love.graphics.setColor(1,1,1)
    love.graphics.draw(canvas)
    love.graphics.pop()
    self.fade = 0
    self:clear_hint() -- 换场景时上一处的提示随之消失，不带进下一个场景
end
function I:busy() return self.fade ~= nil end
function I:tip_visible() return self.tip_t>0 and not self.menu and not self:busy() end
function I:update(dt)
    self.clock = self.clock + dt
    UI.clock = self.clock
    if self.fade then
        self.fade = self.fade + dt
        if self.fade >= I.FADE-1e-9 then self.fade = nil end
    elseif not self.menu then
        self.tip_t = math.max(0,self.tip_t-dt)
        if self.tip_t==0 then self.tip=nil end
    end
end
function I:hint(key)
    if not key then return false end
    local f = self:profile()
    if not Settings.get(f).tips or f.ui_seen[key] then return false end
    f.ui_seen[key] = true
    self.tip, self.tip_t = key, 5
    self.ctx.save()
    return true
end
function I:resume()
    self.menu = nil
    Sfx.play("menu_close")
    Voice.resume()
    self.ctx.clear_held()
end
function I:input(inp)
    if inp.start then
        if self.menu then self:resume(); Sfx.play("back")
        else
            self.menu, self.sel = "pause", 1
            self:clear_hint()
            self.ctx.clear_held(); Voice.pause(); Sfx.stop(); Sfx.play("menu_open")
        end
        return true
    end
    if not self.menu then return false end
    if inp.b then
        if self.menu=="settings" then self.menu="pause"; self.sel=2; Sfx.play("menu_close") else self:resume() end
        Sfx.play("back"); return true
    end
    local count = self.menu=="settings" and #rows or 4
    if inp.up then self.sel=(self.sel-2)%count+1; Sfx.play("move") end
    if inp.down then self.sel=self.sel%count+1; Sfx.play("move") end
    if self.menu=="pause" then
        if inp.a then
            Sfx.play("ok")
            if self.sel==1 then self:resume()
            elseif self.sel==2 then self.menu="settings"; self.sel=1; Sfx.play("menu_open")
            elseif self.sel==3 or love.system.getOS()=="Web" then
                -- 网页里退出会让画面卡死在最后一帧：存档后回标题，关页面即可离开。存档失败就留在菜单。
                if self.ctx.save() then self.menu=nil; Voice.stop(); self.ctx.clear_held(); self.ctx.title() end
            elseif self.ctx.save() then love.event.quit() end
        end
    elseif inp.left or inp.right or inp.a then
        local f, delta = self:profile(), inp.left and -1 or 1
        local settings, key = Settings.get(f), rows[self.sel]
        if key=="language" then self.ctx.language(L.cycle(delta))
        elseif key=="hold" then
            f.contest_hold = not f.contest_hold
            self.ctx.hold(f.contest_hold)
        elseif key=="tips" then settings.tips=not settings.tips; self:clear_hint()
        else Settings.set_volume(f,key,Settings.volume(f,key)+delta) end
        if key~="bgm" and key~="sfx" and key~="voice" then Settings.apply(f) end
        self.ctx.save(); Sfx.play("move")
    end
    return true
end
function I:draw(tip_in_scene)
    if self.menu then
        love.graphics.setColor(0.12,0.10,0.10,0.62)
        love.graphics.rectangle("fill",0,0,UI.W,UI.H)
        local settings = self.menu=="settings"
        UI.panel(92,32,536,416,0.99)
        UI.fit(L(settings and "pause.settings" or "pause.title"),116,48,3,nil,488,"center")
        local f = self:profile()
        for i=1,(settings and #rows or 4) do
            local y = 110+(i-1)*(settings and 43 or 65)
            if i==self.sel then
                love.graphics.setColor(UI.C.yellow)
                love.graphics.rectangle("fill",110,y-3,500,settings and 39 or 54,8,8)
            end
            if settings then
                local key, s = rows[i], Settings.get(f)
                local value = key=="language" and L("language."..L.current)
                    or key=="hold" and L(f.contest_hold and "ui.on" or "ui.off")
                    or key=="tips" and L(s.tips and "ui.on" or "ui.off")
                    or L("settings.level",Settings.volume(f,key))
                UI.fit(L("settings."..key),126,y+5,2,nil,304,"left")
                UI.fit(value,446,y+5,2,nil,146,"right")
            else
                UI.fit(L(({"pause.resume","pause.settings","pause.title_back","pause.quit"})[i]),126,y+11,2,nil,468,"center")
            end
        end
        UI.fit(L(settings and "settings.controls" or "pause.controls"),116,405,1,nil,488,"center")
    elseif not tip_in_scene and self:tip_visible() then
        -- 首次提示统一在顶部中间横条（HUD 面板之间），不压角色、名字和底部按钮条。
        local y,w,cx,size=UI.TOP_NOTICE_Y,UI.TOP_NOTICE_W,UI.TOP_NOTICE_X,2
        if self.ctx.tip_place then
            local py,pw,pcx,psize=self.ctx.tip_place()
            if py then y,w,cx,size=py,pw,pcx,psize or 2 end
        end
        UI.notice(self.ctx.tip_text and self.ctx.tip_text() or L(self.tip),y,w,cx,size)
    end
    if self.fade then
        local t = self.fade / I.FADE
        if t<0.5 then
            love.graphics.setColor(1,1,1); love.graphics.draw(self.old_frame)
        end
        love.graphics.setColor(0.10,0.08,0.07,t<0.5 and t*2 or (1-t)*2)
        love.graphics.rectangle("fill",0,0,UI.W,UI.H)
    end
end
return I

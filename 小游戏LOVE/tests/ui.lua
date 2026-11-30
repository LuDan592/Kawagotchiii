local M={prepare=require("tests.daily_common").prepare}
local L,UI,Family,Settings=require("lang"),require("ui"),require("family"),require("settings")
local function audit(ctx)
    local old=Family.migrate({char=2,coins=23,contest_hold=true},123)
    assert(old.current==2 and old.coins==nil and old.pets[1].coins+old.pets[2].coins+old.pets[3].coins==23 and old.contest_hold)
    assert(old.bgm_volume==7 and old.sfx_volume==8 and old.voice_volume==10 and old.settings.tips)
    -- cx2 早期存档 settings.bgm/sfx/voice 迁移到统一的 *_volume 字段。
    local f=Family.migrate({settings={bgm=-2,sfx=90,voice="bad",tips=false},ui_seen={["tip.food"]=true,bad=2}},0)
    assert(f.bgm_volume==0 and f.sfx_volume==10 and f.voice_volume==10 and not f.settings.tips)
    assert(f.settings.bgm==nil,"Legacy nested volume keys are not kept")
    local both=Family.migrate({bgm_volume=3,settings={bgm=9,sfx=4}},0)
    assert(both.bgm_volume==3 and both.sfx_volume==4 and both.voice_volume==10,"Unified field wins over legacy")
    assert(f.ui_seen["tip.food"] and not f.ui_seen.bad)
    assert(UI.font[1]:getHeight()*640/720>=16,"Handheld minimum text size")
    local Voice=require("voice")
    require("sfx").stop(); Voice.load()
    -- 11.5 没有枚举音源接口；记录真正经 newSource 解码创建的那一个。
    local source, new_source = nil, love.audio.newSource
    love.audio.newSource=function(...)
        source=new_source(...)
        return source
    end
    local played=Voice.play("usagi","yaha",true)
    love.audio.newSource=new_source
    if played then
        assert(source,"Real voice source")
        local volume=Voice.volume
        Voice.pause(); assert(not Voice.busy("usagi"),"Paused voice is silent")
        Voice.set_volume(0); Voice.resume()
        assert(Voice.busy("usagi") and source:getVolume()==0,"Live mute applies to resumed voice")
        Voice.set_volume(volume); Voice.stop()
        ctx.log("real voice source pause/resume/live mute=OK")
    end
    ctx.log("legacy settings migration/clamp/independent preferences/16px handheld minimum=OK")
end
function M.new(ctx)
    audit(ctx)
    local s={n=0,pending=nil}
    local function wait(n) for _=1,n or 1 do coroutine.yield() end end
    local function press(key,n) ctx.press(key); wait(n or 20) end
    local function snap(name) s.pending=name; wait() end
    local function settle() while ctx.ui:busy() do wait() end; wait(2) end
    local function pause()
        love.keypressed("escape"); love.keyreleased("escape"); wait(2)
        assert(ctx.ui.menu=="pause")
    end
    local function settings()
        pause(); press("down",2); press("a",2); assert(ctx.ui.menu=="settings")
    end
    local co=coroutine.create(function()
        assert(ctx.scene().id=="title" and not ctx.family(),"UI starts with no family; check shared-save test concurrency")
        local clocks={}
        for i,a in ipairs(ctx.scene().idle) do clocks[i]=a.clock end
        wait(20)
        for i,a in ipairs(ctx.scene().idle) do
            assert(a.clock>clocks[i] and a.action=="idle")
            for _,img in ipairs(a.c.anim.idle.frames) do
                local k=require("buns").CHAR_SCALE
                assert(img:getWidth()*k<176 and 326-img:getHeight()*k>105,"Uncropped fixed-scale title art")
            end
        end
        snap("01_title_new")
        settings(); press("right",2)
        assert(ctx.ui.temporary.bgm_volume==8 and require("bgm").inspect().volumes.bgm==8)
        press("start",2); assert(not ctx.ui.menu)
        ctx.press("a"); wait(1)
        assert(ctx.ui:busy() and ctx.scene().id~="title")
        local fade_start=s.n-1
        wait(3); snap("02_fade_out"); wait(5); snap("03_fade_in"); settle()
        assert(s.n-fade_start==17,"15 fixed frames of fade plus two stable frames")
        snap("04_language")
        settings(); for _=1,3 do press("down",1) end
        local initial=L.current
        press("right",1); local changed=L.current
        press("start",2); assert(changed~=initial and L.current==changed,"Settings language survives first-run picker")
        settings(); for _=1,3 do press("down",1) end
        press("left",1); press("start",2)
        press("a"); settle()
        local f=assert(ctx.family()); assert(f.bgm_volume==8 and f.lang==L.current)
        snap("05_home_icons")
        settings(); snap("06_settings")
        for _=1,12 do press("left",1) end
        local music=require("bgm").inspect()
        assert(f.bgm_volume==0 and music.volumes.bgm==0 and #music.sources>0,"Live BGM mute")
        for _,src in ipairs(music.sources) do assert(src.volume==0) end
        for _=1,12 do press("right",1) end
        music=require("bgm").inspect()
        assert(f.bgm_volume==10 and music.volumes.bgm==10)
        for _,src in ipairs(music.sources) do assert(src.target==false or src.volume>0) end
        press("down",1)
        for _=1,12 do press("left",1) end
        assert(f.sfx_volume==0 and require("sfx").volume==0)
        for _=1,7 do press("right",1) end
        press("down",1)
        for _=1,12 do press("left",1) end
        assert(f.voice_volume==0 and require("voice").volume==0)
        for _=1,9 do press("right",1) end
        press("down",1)
        local language=L.current
        local function font_follows()  -- 设置里换语言当场换字体：日文 ja 字形，中英 zh_hans
            assert(UI.font[2]==UI.fonts_for(L.current)[2] and UI.font_variant_current==(L.current=="ja" and "ja" or "zh_hans"),
                "Settings language switch must swap font: "..L.current)
        end
        font_follows()
        press("right",1); assert(L.current~=language and love.window.getTitle()==L("app.title")); font_follows()
        press("right",1); font_follows(); press("left",1); font_follows()
        press("left",1); assert(L.current==language); font_follows()
        press("down",1); press("a",1); assert(f.contest_hold)
        local loaded=ctx.reload()
        assert(loaded.contest_hold and loaded.lang==language and loaded.bgm_volume==10 and loaded.sfx_volume==7 and loaded.voice_volume==9)
        snap("07_settings_saved")
        press("start",2)
        ctx.menu(1); press("a",2)
        assert(ctx.ui.tip=="tip.food" and f.ui_seen["tip.food"])
        snap("08_food_tip"); press("b",2)
        ctx.ui.tip_t=0; press("a",2); assert(ctx.ui.tip_t==0,"Tip only once")
        press("b",2)
        ctx.menu("outing"); press("a"); settle()
        assert(f.ui_seen["tip.outing"]); snap("09_outing_tip")
        press("a"); settle(); snap("10_work")
        press("a"); settle(); assert(f.ui_seen["tip.weeds"])
        snap("11_weeds_tip")
        pause(); local game=ctx.scene(); local at=game.f
        local hunger=f.pets[1].hunger; local clock=ctx.G.anims[1].clock
        wait(65)
        assert(game.f==at and f.pets[1].hunger==hunger and ctx.G.anims[1].clock==clock,"Pause freezes world and timers")
        snap("12_pause")
        press("down",1); press("down",1); press("a"); settle()
        assert(ctx.scene().id=="title" and ctx.family()==f); snap("13_title_continue")
        press("a"); settle(); assert(ctx.scene().id=="home" and ctx.family()==f)
        -- 比赛在拉面店「郎」：地图 → 拉面店 → 参加大胃王比赛（2026-10-25 去掉主页「玩耍」）
        ctx.place(2); press("a"); settle(); ctx.option(2); press("a"); settle(); assert(f.ui_seen["tip.contest"])
        press("a",150); settle(); snap("14_contest")
        local contest=ctx.scene(); local elapsed=contest.elapsed
        local pad={getID=function() return 91 end}
        love.gamepadpressed(pad,"start"); love.gamepadreleased(pad,"start"); wait(3)
        assert(ctx.ui.menu=="pause")
        wait(30); assert(contest.elapsed==elapsed,"START does not eat or run contest clock")
        press("down",1); press("a",1)
        for _=1,4 do press("down",1) end
        press("a",1); assert(not f.contest_hold and not contest.options.hold_to_eat)
        press("start",2); ctx.home(); wait(20); settle()
        ctx.hunt(); wait(20); settle(); snap("15_hunt_jobs")
        press("a"); settle(); assert(not f.ui_seen["tip.hunt"] and ctx.ui.tip~="tip.hunt","Hunt has its own control bar"); snap("16_hunt_tip")
        for _,kind in ipairs({"grass","lemon","rou","grill"}) do
            ctx.mini(kind); wait(20); settle()
            assert(f.ui_seen["tip."..kind]); snap("17_mini_"..kind)
            pause(); local state=ctx.scene(); local step=state.step
            wait(20); assert(state.step==step)
            press("start",2)
        end
        ctx.home(); wait(20); settle()
        settings(); for _=1,5 do press("down",1) end
        press("a",1); assert(not f.settings.tips)
        f.ui_seen["tip.food"]=nil
        press("start",2); ctx.menu(1); press("a",2)
        assert(not f.ui_seen["tip.food"] and ctx.ui.tip_t==0,"Disabled tips stay unseen")
        press("b",2)
        settings(); for _=1,5 do press("down",1) end
        press("a",1); press("start",2); ctx.menu(1); press("a",2)
        assert(f.ui_seen["tip.food"],"Re-enabled tips show on next feature entry")
        local re=ctx.reload(); assert(re.settings.tips and re.ui_seen["tip.food"])
        ctx.ui.tip_t=0
        -- 把主要现有界面也纳入真正 640×480 窗口截图。
        press("b",2); ctx.menu("status"); press("a",2); snap("18_status")
        press("a"); settle(); snap("19_study")
        for i=2,ctx.place_count() do ctx.place(i); wait(20); settle(); press("a"); settle(); snap("20_place_"..i) end
        ctx.home(); wait(20); settle()
        press("b"); settle(); snap("21_visitors_books")
        require("visits").state(f).books.exam=true
        press("down",2); press("a"); settle()
        assert(ctx.scene().child,"Nested reading view")
        snap("22_read_together")
        press("b"); settle(); assert(not ctx.scene().child)
        ctx.home(); wait(20); settle(); ctx.menu("outing")
        ctx.press("a"); wait(3); assert(ctx.ui:busy())
        press("start",2); assert(ctx.ui.menu=="pause" and not ctx.ui:busy(),"START during fade")
        press("start",2)
        -- cx_bug：掌机 A/B 几乎同时按下时，取消必须优先，不能退出菜单后还付款/喂食。
        ctx.home(); wait(20); settle()
        local wallet,hunger,meals=f.pets[f.current].coins,f.pets[1].hunger,f.pets[1].stats.meals
        f.pets[f.current].coins,f.pets[1].hunger=100,50
        assert(require("pantry").buy(f,f.pets[f.current],"ramen","bun"))
        ctx.menu("food"); press("a"); press("right",2)
        ctx.press("a"); ctx.press("b"); wait(20)
        assert(ctx.scene().id=="home" and not ctx.scene().sub and f.pets[f.current].coins==100 and f.pets[1].stats.meals==meals and require("pantry").count(f,"bun")==1,
            "A+B cancels food without eating or charging")
        ctx.menu("status"); press("a")
        ctx.press("a"); ctx.press("b"); wait(20)
        assert(ctx.scene().id=="home" and not ctx.scene().sub,"A+B closes status without entering study")
        ctx.place(3); press("a"); settle()
        local outfit=ctx.scene().place.opts[1].outfit
        ctx.press("a"); ctx.press("b"); wait(20)
        assert(ctx.scene().id=="outing" and not ctx.scene().place and f.pets[f.current].coins==100 and not f.pets[1].owned[outfit],
            "A+B cancels shop without purchasing")
        ctx.press("a"); ctx.press("b"); wait(20)
        assert(ctx.scene().id=="home","A+B on map only returns home")
        f.pets[f.current].coins,f.pets[1].hunger=wallet,hunger
        ctx.log("PASS A+B: food/shop/map cancellation has no side effects")
        pause()
        for _=1,3 do press("down",1) end
        local quit,original=false,love.event.quit
        love.event.quit=function() quit=true end
        press("a",1); love.event.quit=original
        assert(quit and ctx.reload().settings.tips,"Save and quit persists before exit")
        ctx.log("title/new/continue/idle/fixed-scale art/0.25s fade/keyboard+START/global pause/live volume/0..10/language/hold/tips/save+reload/save+quit=OK")
        ctx.log("640x480 real window; 720x480 canvas letterboxed at 8/9; all primary menus and six minigames captured")
        ctx.finish(0)
    end)
    function s:before()
        self.n=self.n+1
        assert(self.n<7000,"UI test timeout")
        if coroutine.status(co)=="dead" then return end
        local ok,err=coroutine.resume(co); assert(ok,debug.traceback(co,tostring(err)))
    end
    function s:after_draw()
        if self.pending then
            local name=self.pending; self.pending=nil
            ctx.shot(name)
            love.graphics.captureScreenshot(function(data)
                assert(data:getWidth()==640 and data:getHeight()==480)
            end)
        end
    end
    return s
end
return M

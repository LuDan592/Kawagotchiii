-- 三语文字专项（CHII_TEST=text）：在布局检查的真实绘制之上，再量每一次文字绘制。
-- 只观察，不改坐标/字号。检查项：
--   text_scroll        UI.fit 缩到最小可读字号仍放不下，只能来回滚动＝画面上被截断
--   text_wrap_overflow printf 折行后仍有一行比给定宽度宽（单词/长串不能断开）
--   text_widow         折成多行时最后一行只剩 1–2 个字（「啦」「it」挂在下一行）
--   text_glyph         当前字体里没有的字（会显示成空白/豆腐块）
--   text_kinsoku       中日文折行后行首是「、。）」ー」等禁则字
--   text_cramped       上下两行文字贴在一起（间隙 <2px）
--   text_mixed         英文界面出现中日文、中文界面出现假名（原作短引除外）
-- 另记录每个 lang.lua 键是否真的在画面上出现过（text_coverage），未出现的键列在报告里。
local utf8=require('utf8')
local Geo=require('tests.layout.geometry')
local T={}
-- 刻意保留的原文：原作台词短引、品牌名、语言名本身。
local ALLOW_MIXED={
    zh={'エリアE'},
    en={'中文','日本語'},
}
local function allowed(lang,s)
    for _,frag in ipairs(ALLOW_MIXED[lang] or {}) do s=s:gsub(frag:gsub('%p','%%%0'),'') end
    return s
end
local function mixed(lang,s)
    s=allowed(lang,s)
    for _,c in utf8.codes(s) do
        local kana=c>=0x3040 and c<=0x30ff
        local han=c>=0x4e00 and c<=0x9fff
        if lang=='en' and (kana or han) then return utf8.char(c) end
        if lang=='zh' and kana then return utf8.char(c) end
    end
end
local function chars(s) local n=0; for _,c in utf8.codes(s) do if c>32 and not utf8.char(c):match('^%p$') and c~=0x3002 and c~=0xff01 and c~=0x2026 and c~=0xff1f and c~=0xff0c then n=n+1 end end; return n end

function T.install(observer)
    local UI,L=require('ui'),require('lang')
    observer.text_keys={}
    observer.modal_cut=true
    local get=L.get
    local translated={}
    local function drawn(s)
        for key in pairs(translated[s] or {}) do observer.text_keys[key]=true end
    end
    -- 提示可能在 update/场景准备时就翻译好；实际画出缓存文案时也须记入覆盖。
    L.get=function(key,...)
        local value=get(key,...)
        if type(value)=='string' then
            translated[value]=translated[value] or {}
            translated[value][key]=true
        end
        if observer.active then observer.text_keys[key]=true end
        return value
    end
    local lang=function() return L.current end
    local function issue(code,s,box,detail)
        observer:add({kind='text_issue',code=code,label=s,box=box or Geo.rect(0,0,0,0),detail=detail,alpha=1})
    end
    local fit,text=UI.fit,UI.text
    UI.fit=function(s,x,y,size,color,w,align)
        if observer.active and s~='' then
            drawn(s)
            local font=UI.font[size or 2]
            local width=font:getWidth(s)
            local scale=math.max(18/font:getHeight(),math.min(1,w/math.max(1,width)))
            if width*scale>w+.5 then
                issue('text_scroll',s,Geo.bounds(Geo.transform(),Geo.rect(x,y,w,font:getHeight())),
                    string.format('needs %dpx at min size, box %dpx (size %d)',math.ceil(width*scale),w,size or 2))
            end
            observer.in_fit=true
        end
        local out=fit(s,x,y,size,color,w,align); observer.in_fit=nil
        return out
    end
    local function check(s,size,w)
            local font=UI.font[size or 2]
            if not font:hasGlyphs((s:gsub('[%c]',''))) then
                local missing={}
                for _,c in utf8.codes(s) do if c>=32 and not font:hasGlyphs(utf8.char(c)) then missing[#missing+1]=string.format('U+%04X',c) end end
                issue('text_glyph',s,nil,table.concat(missing,' '))
            end
            local bad=mixed(lang(),s)
            if bad then issue('text_mixed',s,nil,'contains '..bad) end
            if not observer.in_fit then
                local raw_s=s
                s=UI.kinsoku(s,size,w)
                local _,lines=font:getWrap(s,w or UI.W)
                for i=2,#lines do
                    local first=lines[i]:match('^[%z\1-\127\194-\244][\128-\191]*')
                    if first and first~=' ' and UI.NO_LINE_START:find(first,1,true) then
                        issue('text_kinsoku',raw_s,nil,'line starts with "'..first..'"')
                    end
                end
                for _,line in ipairs(lines) do
                    line=line:gsub('%s+$','')   -- 折行处的空格不显示，不算宽度
                    if font:getWidth(line)>(w or UI.W)+.5 then
                        issue('text_wrap_overflow',s,nil,string.format('line "%s" %dpx > %dpx',line,font:getWidth(line),w or UI.W))
                    end
                end
                if #lines>1 and not s:find('\n') and chars(lines[#lines])<=2 then
                    issue('text_widow',s,nil,'last line "'..lines[#lines]..'"')
                end
            end
    end
    UI.text=function(s,x,y,size,color,w,align)
        if observer.active and s~='' then drawn(s); check(s,size,w) end
        return text(s,x,y,size,color,w,align)
    end
    local outlined=UI.outlined
    UI.outlined=function(s,x,y,size,color,w,align)
        if observer.active and s~='' then drawn(s); check(s,size,w) end
        return outlined(s,x,y,size,color,w,align)
    end
end

-- 不会出现在画面上的键（头顶对白/气泡已停用、缺图后备、保留未用）。其余每个键都必须在本专项里真的画出来过。
T.DEAD={
    -- 头顶不写字：角色台词、原声字幕、节日问候、读书回复只用于原声与数据
    prefix={'char%.%d%.(hello|happy|hungry|dirty|tired|bored|sleep)','voice%.','festival%.(halloween|christmas|newyear|tanabata)%.','life%.read2%.','life%.read3%.'},
    keys={['life.read.1']=true,['life.read.2']=true,['life.read.3']=true,['visit.thanks']=true,['visit.reply.2']=true,
        ['visit.gift.line']=true,['visit.momonga.line']=true,['visit.momonga.snack']=true,['visit.kurimanju.line']=true,
        ['visit.rakko.line']=true,['visit.rakko.rest']=true,['visit.furuhonya.line']=true,['visit.pochette.line']=true,
        -- 只在缺图后备画法里出现（素材齐全时不画）
        ['book.flag']=true,['buns.missing']=true,
        -- 保留未用 / 游戏屏蔽
        ['free']=true, -- 家中直接取食已改为外带；店铺使用 pantry.free_take，生产代码不再引用 free。
        ['buns.care']=true,['buns.player']=true,['home.sleep']=true,['hunt.hit']=true,['hunt.last_hit']=true,
        ['need.hungry']=true,['need.dirty']=true,['need.tired']=true,['need.bored']=true,['need.sleep']=true,
        ['reward']=true,['select.title']=true,['select.hint']=true,['tip.hunt']=true,
        -- cx1：小游戏首次提示改显示本玩法按键说明（mini.controls.<kind>，main.lua tip_text），tip.<小游戏> 不再画；
        -- 来访结算总有 result_key，visit.reward 只是后备
        ['tip.grass']=true,['tip.lemon']=true,['tip.rou']=true,['tip.grill']=true,['visit.reward']=true},
}
function T.dead(key)
    if T.DEAD.keys[key] then return true end
    if key:match('^cast%.') then return true end   -- 配角名只在缺立绘的后备框里写
    -- 商店分类名：这一类目前没有上架的服装（如公仔限定全部下架重画中）就不会显示
    -- 拜访地点（11-03）：背景图还没画好的地点不在地图上，它的地点名和选项文字暂时不会显示
    for _,pl in ipairs(require('outings').PLACES_ALL or {}) do
        if pl.needs_bg and not love.filesystem.getInfo('assets/'..pl.bg..'.png') and (key=='place.'..pl.id or key:match('^'..pl.id..'%.')) then return true end
    end
    -- 服装名 / 地区名：对应服装暂未上架（等重画，名字先留着）就不会显示
    local oid=key:match('^outfit%.([%w_]+)$')
    if oid then
        for _,o in ipairs(require('outfits')) do if o.id==oid then return false end end
        return true
    end
    local region=key:match('^region%.([%w_]+)$')
    if region then
        for _,o in ipairs(require('outfits')) do if o.region==region then return false end end
        return true
    end
    local cat=key:match('^shop%.cat%.(%a+)$')
    if cat and cat~='hint' then
        for _,o in ipairs(require('outfits')) do if o.category==cat then return false end end
        return true
    end
    for _,pattern in ipairs(T.DEAD.prefix) do
        local base,alts=pattern:match('^(.-)%((.-)%)(.*)$')
        if base then
            for alt in alts:gmatch('[^|]+') do if key:match('^'..base..alt) then return true end end
        elseif key:match('^'..pattern) then return true end
    end
    return false
end
function T.coverage(observer)
    local L=require('lang')
    local seen,unseen,total,keys=0,{},0,{}
    for key in pairs(L.strings.zh) do
        total=total+1
        if observer.text_keys[key] then seen=seen+1; keys[#keys+1]=key elseif not T.dead(key) then unseen[#unseen+1]=key end
    end
    table.sort(unseen)
    table.sort(keys)
    return {seen=seen,total=total,unseen=unseen,keys=keys}
end

T.CODES={text_on_border=true,text_kinsoku=true,text_cramped=true,text_offscreen=true,text_outside_panel=true,text_overlap=true,text_obscured=true,name_obscured=true,
    text_scroll=true,text_wrap_overflow=true,text_widow=true,text_glyph=true,text_mixed=true,panel_offscreen=true}
return T

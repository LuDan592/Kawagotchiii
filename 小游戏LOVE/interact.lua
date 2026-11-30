-- 家里随机角色互动短动画（life2，2026-10-26 作者：「平时多一些角色互动，比如乌萨奇欺负吉伊，动画结束恢复平时走路」）。
-- 出处：资料/官方互动与料理.md 第 1 部分（电视动画各话；「游戏化日常演出，不是逐帧复刻」，动作分拍是按博客文字拆的）。
-- 做法（规则 19）：不用两只挤在一张图里的合图。每只角色播自己已验收的单人动作（走路/待机/捧手/拍照/发抖含泪/开心蹦…）
-- 或「在 idle/walk 上只改眉嘴泪」的表情帧（工具/life2_心情.py），再加简单位移 + 道具 + 拟声字幕；演完各自 wait()，恢复平时走路。
--
-- 一个互动 = { id, roles（角色序号，1 吉伊 2 小八 3 乌萨奇）, len（秒）, pose(c,t), props(c,t), cap, voices, fx, need（缺这些图就不触发）}
--   pose(c,t) 返回 {[role]={x=相对锚点的屏幕偏移, face=±1, clip, frame/fps/ph+pt, extra(表情帧名), mood(强制档位), food, dy, rot}}
--   两人互动：role 1 是主动方（走过去的），role 2 是被动方，x=0；c.dir = 主动方在被动方的哪一侧（+1 右）。
--   三人互动：c.side[role] = 该角色相对中间那位的方向；def.middle = 必须站在中间的角色（按当前站位顺序判定，不让谁穿过谁）。
local Foods = require("foods")
local I = {}

local function pw(t, pts)   -- 分段线性（走路匀速）
    if t <= pts[1][1] then return pts[1][2] end
    for k = 2, #pts do
        if t <= pts[k][1] then
            local a, b = pts[k-1], pts[k]
            return a[2] + (b[2]-a[2]) * (t-a[1]) / math.max(1e-6, b[1]-a[1])
        end
    end
    return pts[#pts][2]
end
local function ease(t, t0, t1, a, b)
    if t <= t0 then return a elseif t >= t1 then return b end
    local u = (t-t0)/(t1-t0); u = u*u*(3-2*u)
    return a + (b-a)*u
end
I.pw, I.ease = pw, ease

-- 沿轴走动的角色：dist(t) 变小＝走过去（面向搭档），变大＝走开（背对），不动＝待机面向搭档
local function walker(c, dist, t, rest)
    local d0, d1 = dist(t-0.06), dist(t+0.06)
    local spec = rest or {}
    local d = dist(t)
    if math.abs(d1-d0) > 0.5 then
        spec.clip, spec.fps = "walk", 12
        spec.face = (d1 < d0) and -c.dir or c.dir
    else
        spec.clip = spec.clip or "idle"
        spec.face = spec.face or -c.dir
    end
    spec.x = c.dir * d
    return spec
end

I.list = {}
local function def(d) I.list[#I.list+1] = d; I.list[d.id] = d; return d end

-- ① 乌萨奇给吉伊盖奶酪片（第 134 话「スライズチーズ」）：乌萨奇面无表情，吉伊被盖住后啃开来吃
def{ id="cheese", order={2,1,3}, roles={3,1}, len=12.5, need={"cheese_1","cheese_2","cheese_3"},
    cap={ {1.0,3.4,"sc.cheese.1"}, {4.4,6.2,"sc.cheese.2"}, {6.4,10.4,"sc.cheese.3"}, {10.6,12.3,"sc.cheese.4"} },
    voices={ {at=9.0,char=3,key="yaha"}, {at=5.0,char=1,key="wa"} },
    sfx={ {at=4.7,name="portion_done"}, {at=6.8,name="bite"}, {at=8.2,name="bite"}, {at=9.6,name="bite"} },
    pose=function(c, t)
        local far = c.touch * 2.0
        local dist = function(u) return pw(u, {{0,far},{1.0,far},{3.4,150},{9.4,150},{10.8,far}}) end
        local U = walker(c, dist, t)
        if t > 3.4 and t < 9.4 then U.clip, U.mood = "idle", 3 end          -- 面无表情（闭嘴）
        if t > 3.4 and t < 4.4 then U.clip, U.frame, U.fps = "hold", 1, nil end
        local C = { x = 0, face = c.dir, clip = "idle" }
        if t > 4.7 and t < 6.6 then C.dx = math.sin(t*40) * 2.2 end         -- 被压住扑腾
        if t >= 6.6 and t < 10.6 then
            C.clip, C.food = "hold", "cheese"; C.frame = math.min(16, 1 + math.floor((t-6.6) / 4.0 * 15.99))
        elseif t >= 10.6 then C.clip = "idle" end
        return { U, C }
    end,
    props=function(c, t)
        -- 奶酪片只盖住吉伊头顶一角（布局检查：任何角色被遮挡不得超过 15%，所以不整片罩住，改成「啪」地落在头上、歪歪斜着）
        local out = {}
        local U, C = c.pos[1], c.pos[2]
        local h1, h2 = c.hgt[1], c.hgt[2]
        local held_x, held_y = U.x + U.face * h1 * 0.36, U.y - h1 * 0.34
        local land_x, land_y, land_w = C.x - c.dir * 4, C.y - h2 * 0.86, h2 * 0.5
        if t < 4.2 and t > 1.0 then   -- 乌萨奇从胸前侧伸手举着奶酪片
            local lift = ease(t, 3.4, 4.0, 0, 14)
            out[#out+1] = { img="cheese_1", x=held_x, y=held_y - lift, w=h1*0.34, over=true }
        elseif t >= 4.2 and t < 4.9 then  -- 飞过去
            local u = (t-4.2) / 0.7
            local x = held_x + (land_x - held_x) * u
            local y = (held_y - 14) + (land_y - (held_y - 14)) * u - math.sin(u*math.pi) * 36
            out[#out+1] = { img="cheese_1", x=x, y=y, w=h1*0.34 + (land_w - h1*0.34) * u, rot=u*0.35, over=true }
        elseif t >= 4.9 and t < 6.6 then  -- 落在头顶，吉伊扑腾
            out[#out+1] = { img="cheese_1", x=land_x + (C.dx or 0), y=land_y, w=land_w, rot=0.35 + math.sin(t*30) * 0.04, over=true }
        end
        return out
    end,
}

-- ② 吉伊扑向香肠满脸油，乌萨奇拿番茄酱回来涂在自己那根上吃（第 135 话「たこウィンナー」；游戏里用普通香肠，章鱼香肠图到位后换）
def{ id="sausage", order={2,1,3}, roles={3,1}, len=15, need={"sausage_1","sausage_2","sausage_3","ketchup"},
    cap={ {1.2,3.0,"sc.sausage.1"}, {5.6,8.0,"sc.sausage.2"}, {8.3,11.8,"sc.sausage.3"}, {12.0,14.6,"sc.sausage.4"} },
    voices={ {at=1.8,char=1,key="un"}, {at=9.6,char=3,key="yaha"} },
    sfx={ {at=2.9,name="bite"}, {at=6.3,name="new_plate"}, {at=9.0,name="bite"}, {at=10.3,name="bite"} },
    pose=function(c, t)
        local far = c.touch * 2.0
        local dist = function(u) return pw(u, {{0,190},{2.0,190},{3.6,far},{5.2,far},{7.0,200},{12.8,200},{14.2,far}}) end
        local U = walker(c, dist, t)
        if t > 7.0 and t < 12.8 then U.clip = "idle" end
        if t >= 8.4 and t < 12.8 then   -- 咬一口：捧手吃
            U.clip, U.food = "hold", "sausage"; U.frame = math.min(16, 1 + math.floor((t-8.4) / 4.4 * 15.99))
        end
        -- 吉伊：走到盘子（在两人之间偏吉伊一侧），抱起香肠吃，然后满脸油
        local toward = ease(t, 1.2, 2.2, 0, 34)
        local C = { x = c.dir * toward, face = c.dir, clip = (t > 1.2 and t < 2.2) and "walk" or "idle", fps = 12 }
        if t >= 2.2 and t < 5.6 then
            C.clip, C.food = "hold", "sausage"; C.frame = math.min(16, 1 + math.floor((t-2.2) / 3.4 * 15.99))
        elseif t >= 5.6 then C.clip, C.extra = "idle", "greasy"; C.dy = 0 end
        return { U, C }
    end,
    props=function(c, t)
        local out = {}
        local U, C = c.pos[1], c.pos[2]
        if t < 2.2 then   -- 香肠放在吉伊面前的地上
            out[#out+1] = { img="sausage_1", x=c.anchor + c.dir*34, y=C.y + 4, w=c.hgt[2]*0.55 }
        end
        -- 乌萨奇带着番茄酱瓶回来
        if t > 5.2 and t < 7.0 then
            out[#out+1] = { img="ketchup", x=U.x + U.face*c.hgt[1]*0.24, y=U.y - c.hgt[1]*0.22, w=c.hgt[1]*0.22, over=true }
        elseif t >= 7.0 and t < 8.4 then   -- 挤酱：瓶口朝下，酱线落到手里的香肠上
            local k = (t-7.0)/1.4
            out[#out+1] = { img="ketchup", x=U.x + U.face*c.hgt[1]*0.24, y=U.y - c.hgt[1]*0.30, w=c.hgt[1]*0.22, rot=U.face*(2.2), over=true }
            out[#out+1] = { sauce=true, x=U.x + U.face*c.hgt[1]*0.30, y=U.y - c.hgt[1]*0.30, to=U.y - c.hgt[1]*0.22, k=k, over=true }
        end
        return out
    end,
}

-- ⑤ 小八拍照，乌萨奇乱入，三个人笑（第 79 话「試し撮り」/第 216 话）。吉伊在中间
def{ id="photo", order={2,1,3}, roles={1,2,3}, middle=1, len=11, need={},
    cap={ {1.2,3.4,"sc.photo.1"}, {3.6,5.8,"sc.photo.2"}, {6.6,10.6,"sc.photo.3"} },
    voices={ {at=1.2,char=2,key="neenee"}, {at=4.3,char=3,key="yaha"}, {at=6.8,char=2,key="koreii"}, {at=7.2,char=1,key="un"} },
    sfx={ {at=1.4,name="ok"}, {at=2.9,name="ok"}, {at=4.4,name="ok"}, {at=5.9,name="ok"} },
    pose=function(c, t)
        local sH, sU = c.side[2], c.side[3]
        local gap = c.touch * 1.12
        -- 小八：先走到位，举相机（真图 act_camera：起 → 循环（第 3 帧按快门）→ 收）
        local H = { x = sH * ease(t, 0, 1.0, c.touch*1.5, gap*1.2), face = -sH, clip = "idle" }
        if t > 0 and t < 1.0 then H.clip, H.fps = "walk", 12 end
        if t >= 1.0 and t < 6.6 then
            H.clip = "act_camera"; H.ph = t < 1.25 and "start" or "loop"; H.pt = t < 1.25 and (t-1.0) or (t-1.25)
        elseif t >= 6.6 then H.clip, H.extra = "idle", "laugh"; H.dy = -math.abs(math.sin((t-6.6)*7)) * 3 end
        -- 吉伊：站定比开心（happy_hop 的举手帧）
        local C = { x = 0, face = sH, clip = "idle" }
        if t >= 1.6 and t < 6.6 then C.clip, C.ph, C.pt = "act_happy_hop", "loop", t - 1.6 end
        if t >= 6.6 then C.clip, C.extra = "idle", "laugh"; C.dy = -math.abs(math.sin((t-6.6)*7 + 1)) * 3 end
        -- 乌萨奇：从远处冲进来（run），站到吉伊另一侧，叉腰得意（act_proud）
        local ux = pw(t, {{0,c.touch*1.95},{3.1,c.touch*1.95},{4.0,gap},{11,gap}})
        local U = { x = sU * ux, face = -sU, clip = "idle" }
        if t > 3.1 and t < 4.0 then U.clip, U.fps = "run", 16
        elseif t >= 4.0 and t < 10.2 then U.clip, U.ph, U.pt = "act_proud", (t < 4.4 and "start" or "loop"), (t < 4.4 and t-4.0 or t-4.4) end
        return { [1] = C, [2] = H, [3] = U }
    end,
    props=function(c, t) return {} end,
}

-- ⑥ 吉伊哭，小八走过来安慰（第 185 话「夜の出来事④」、第 56 话「泣いちゃった」）
def{ id="comfort", order={2,1,3}, roles={2,1}, len=11, need={},
    cap={ {0.6,3.4,"sc.comfort.1"}, {3.8,7.0,"sc.comfort.2"}, {7.4,10.6,"sc.comfort.3"} },
    voices={ {at=0.2,char=1,key="wa"}, {at=3.9,char=2,key="ne"}, {at=7.6,char=1,key="un"}, {at=8.6,char=2,key="koreii"} },
    sfx={ {at=7.6,name="ok"} },
    pose=function(c, t)
        local far = c.touch * 2.0
        local dist = function(u) return pw(u, {{0,far},{1.2,far},{3.4,c.touch*1.06},{11,c.touch*1.06}}) end
        local H = walker(c, dist, t)
        local C = { x = 0, face = c.dir, clip = "act_shiver", ph = "loop", pt = t * 0.6 }   -- 哭：发抖帧里含泪的那套，放慢
        if t >= 3.4 and t < 7.0 then   -- 小八轻轻拍背：身体朝吉伊微倾 + 一下一下上下；吉伊换成「很难过」的哭脸待机，慢慢止住
            H.clip, H.rot, H.mood = "idle", c.dir * 0.05, 1
            H.dy = -math.abs(math.sin((t-3.4) * 4.4)) * 2
            C.clip, C.ph, C.mood = "idle", nil, 4
        elseif t >= 7.0 and t < 8.4 then   -- 止住了，眉头还皱着
            H.clip, H.mood = "idle", 1
            C.clip, C.ph, C.mood = "idle", nil, 3
        elseif t >= 8.4 then               -- 破涕为笑
            H.clip, H.mood = "idle", 1
            C.clip, C.ph, C.pt = "act_happy_hop", "loop", t - 8.4
        end
        return { H, C }
    end,
    fx=function(c, t, emit)
        if t > 3.6 and t < 7.0 and math.floor(t * 2.2) ~= math.floor((t - 0.016) * 2.2) then
            emit("heart", c.pos[2].x, c.pos[2].y - c.hgt[2] * 1.02)
        end
    end,
}

-- ⑦ 小八和吉伊的饭团撞车，笑到流泪（第 170 话「ピクニック③」）
def{ id="onigiri", order={2,1,3}, roles={2,1}, len=13, need={},
    cap={ {1.0,2.8,"sc.onigiri.1"}, {3.0,4.6,"sc.onigiri.2"}, {4.8,9.4,"sc.onigiri.3"}, {9.6,12.6,"sc.onigiri.4"} },
    voices={ {at=1.3,char=2,key="ne"}, {at=5.0,char=2,key="koreii"}, {at=5.6,char=1,key="un"} },
    sfx={ {at=3.6,name="jump"}, {at=9.8,name="bite"}, {at=11.0,name="bite"} },
    pose=function(c, t)
        local far = c.touch * 1.9
        local dist = function(u) return pw(u, {{0,far},{1.0,far},{2.6,far*0.92},{3.2,far*0.92},{3.6,c.touch*0.98},{4.0,c.touch*1.16},{13,c.touch*1.2}}) end
        local H = walker(c, dist, t)
        local C = { x = 0, face = c.dir, clip = "idle" }
        -- 各拿一个饭团（捧手）：小八先拿，吉伊随后从小包里拿出来
        if t >= 1.0 and t < 4.6 then H.clip, H.food = "hold", "onigiri"; H.frame = 1 + math.min(2, math.floor((t-1.0) * 1.2)) end
        if t >= 2.2 and t < 4.6 then C.clip, C.food = "hold", "onigiri"; C.frame = 1 + math.min(2, math.floor((t-2.2) * 1.2)) end
        if t >= 3.2 and t < 4.0 then H.rot = c.dir * 0.12; C.rot = -c.dir * 0.12 end     -- 撞上
        if t >= 4.6 and t < 9.6 then   -- 笑到流泪
            H.clip, H.extra, H.dy = "idle", "laugh", -math.abs(math.sin(t*7)) * 3
            C.clip, C.extra, C.dy = "idle", "laugh", -math.abs(math.sin(t*7 + 1.3)) * 3
        end
        if t >= 9.6 then   -- 缓过来，一起吃饭团
            H.clip, H.food = "hold", "onigiri"; H.frame = math.min(16, 4 + math.floor((t-9.6)/3.0*11))
            C.clip, C.food = "hold", "onigiri"; C.frame = math.min(16, 4 + math.floor((t-9.9)/3.0*11))
        end
        return { H, C }
    end,
    props=function(c, t) return {} end,
}

-- ⑧ 乌萨奇挠吉伊痒痒，吉伊「プルプル」反击（第 200 话「コース料理①」、第 69 话）
def{ id="tickle", order={1,3,2}, roles={3,1}, len=11.5, need={},
    cap={ {1.0,3.0,"sc.tickle.1"}, {3.2,7.0,"sc.tickle.2"}, {7.2,9.4,"sc.tickle.3"}, {9.6,11.2,"sc.tickle.4"} },
    voices={ {at=3.4,char=1,key="un"}, {at=7.5,char=1,key="wa"}, {at=9.8,char=3,key="yaha"} },
    sfx={ {at=3.3,name="chew"}, {at=4.2,name="chew"}, {at=5.1,name="chew"}, {at=6.0,name="chew"}, {at=7.4,name="scared"} },
    pose=function(c, t)
        local far = c.touch * 2.0
        local dist = function(u) return pw(u, {{0,far},{1.0,far},{3.0,c.touch*1.05},{7.4,c.touch*1.05},{8.0,c.touch*1.4},{11.5,c.touch*1.4}}) end
        local U = walker(c, dist, t)
        local C = { x = 0, face = c.dir, clip = "idle" }
        if t >= 3.0 and t < 7.4 then
            U.clip, U.frame = "hold", 3 + math.floor(t * 8) % 2   -- 两手在胸前一下一下挠（捧手帧，不拿东西）
            U.dx = math.sin(t * 38) * 1.8
            C.clip, C.extra, C.dy = "idle", "laugh", -math.abs(math.sin(t * 9)) * 3
            C.rot = math.sin(t * 30) * 0.03
        elseif t >= 7.4 and t < 9.4 then  -- 吉伊反击：整个人高频发抖，乌萨奇被抖开
            C.clip, C.extra = "idle", nil; C.mood = 3
            C.dx = math.sin(t * 52) * 3.2
            U.clip = "idle"; U.mood = 3
        elseif t >= 9.4 then
            C.clip = "idle"; U.clip = "idle"; U.mood = 3; C.mood = 2
        end
        return { U, C }
    end,
    fx=function(c, t, emit)
        if t >= 3.4 and t < 7.0 and math.floor(t * 4) ~= math.floor((t - 0.016) * 4) then
            emit("star", c.pos[2].x, c.pos[2].y - c.hgt[2] * 0.9)
        end
    end,
}

-- ③ 乌萨奇撕胶带、递气泡膜（第 181 话「缶クッキー」）——需要道具图（饼干罐、胶带、气泡膜），GPT 出图审过再开
def{ id="bubble", order={1,3,2}, roles={3,1}, len=14, need={"tin","tape","bubble_wrap"},
    cap={ {1.0,3.2,"sc.bubble.1"}, {3.4,5.6,"sc.bubble.2"}, {5.8,8.4,"sc.bubble.3"}, {8.6,13.6,"sc.bubble.4"} },
    voices={ {at=3.6,char=1,key="wa"}, {at=8.7,char=1,key="un"}, {at=10.0,char=3,key="yahho"} },
    sfx={ {at=3.4,name="bite"}, {at=9.6,name="portion_done"}, {at=10.2,name="portion_done"}, {at=10.8,name="portion_done"}, {at=11.4,name="portion_done"} },
    pose=function(c, t)
        local far = c.touch * 2.0
        local dist = function(u) return pw(u, {{0,far},{1.0,far},{3.0,c.touch*1.1},{12.5,c.touch*1.1},{13.8,c.touch*1.5}}) end
        local U = walker(c, dist, t)
        local C = { x = 0, face = c.dir, clip = "idle" }
        if t < 3.4 then C.clip, C.food = "hold", "tin"; C.frame = 1
        elseif t < 5.8 then C.clip, C.ph, C.pt = "act_shiver", "loop", t * 0.6
        elseif t < 8.6 then C.clip, C.mood = "idle", 4
        else C.clip, C.ph, C.pt = "act_happy_hop", "loop", t - 8.6 end
        if t >= 3.0 and t < 12.5 then U.clip = "idle" end
        if t >= 6.0 and t < 8.4 then U.clip, U.frame = "hold", 1 end
        if t >= 9.6 and t < 12.2 then U.clip, U.frame, U.dx = "hold", 3 + math.floor(t * 8) % 2, 0 end
        return { U, C }
    end,
    props=function(c, t)
        local out = {}
        local U, C = c.pos[1], c.pos[2]
        if t < 3.4 then out[#out+1] = { img="tin", x=C.x + C.face*c.hgt[2]*0.02, y=C.y - c.hgt[2]*0.12, w=c.hgt[2]*0.5, over=true }
        elseif t < 5.8 then
            out[#out+1] = { img="tin", x=C.x, y=C.y - c.hgt[2]*0.05, w=c.hgt[2]*0.5, over=true }
            out[#out+1] = { img="tape", x=U.x + U.face*c.hgt[1]*0.22, y=U.y - c.hgt[1]*0.25, w=c.hgt[1]*0.3, over=true }
        elseif t < 8.6 then
            out[#out+1] = { img="bubble_wrap", x=U.x + U.face*c.hgt[1]*0.24, y=U.y - c.hgt[1]*0.2 - ease(t, 6.0, 8.2, 0, 10), w=c.hgt[1]*0.6, over=true }
        elseif t < 12.2 then
            out[#out+1] = { img="bubble_wrap", x=C.x, y=C.y - c.hgt[2]*0.16, w=c.hgt[2]*0.62, over=true }
        end
        return out
    end,
}

-- ④ 三只猜拳抢最后一颗零食，乌萨奇赢，大家发现盒里还有（第 216 话）——需要零食盒和猜拳手势图
def{ id="rps", order={1,2,3}, roles={1,2,3}, len=14, need={"snack_box","snack_loose","rps_rock","rps_paper","rps_scissors"},
    cap={ {0.8,3.0,"sc.rps.1"}, {3.2,6.0,"sc.rps.2"}, {6.2,8.6,"sc.rps.3"}, {8.8,13.6,"sc.rps.4"} },
    voices={ {at=3.4,char=2,key="ne"}, {at=6.4,char=3,key="yahho"}, {at=8.9,char=1,key="un"} },
    sfx={ {at=3.3,name="ok"}, {at=6.3,name="win"}, {at=10.0,name="bite"}, {at=11.0,name="bite"}, {at=12.0,name="bite"} },
    pose=function(c, t)
        local gap = c.touch * 1.12
        local specs = {}
        for role = 1, 3 do
            local sp = { x = c.side[role] * gap * (t < 0.6 and ease(t, 0, 0.6, 1.4, 1) or 1), face = c.face_in[role], clip = "idle" }
            if role == 3 and t >= 6.2 and t < 8.8 then sp.clip, sp.ph, sp.pt = "act_proud", "loop", t - 6.2 end
            if t >= 9.0 then sp.clip, sp.food = "hold", "snack"; sp.frame = math.min(16, 1 + math.floor((t - 9.0 + role * 0.3) / 4.0 * 15.99)) end
            specs[role] = sp
        end
        return specs
    end,
    props=function(c, t)
        local out = {}
        local m = c.pos[c.mid_role]
        if t < 9.0 then out[#out+1] = { img = t < 6.2 and "snack_box" or "snack_loose", x=m.x, y=m.y + 6, w=c.hgt[1]*0.5 } end
        if t >= 3.0 and t < 6.0 then   -- 猜拳：每人头侧一个手势；第一轮三个人出得不一样（平局），第二轮乌萨奇出石头赢
            local picks = { "rps_rock", "rps_paper", "rps_scissors" }
            for role = 1, 3 do
                local p = c.pos[role]
                local pick = t < 4.5 and role or (role == 3 and 1 or 3)
                out[#out+1] = { img = picks[pick], x=p.x + c.face_in[role]*c.hgt[role]*0.3, y=p.y - c.hgt[role]*0.42, w=c.hgt[role]*0.26, over=true }
            end
        end
        return out
    end,
}

-- 收尾：最后 1.6 秒两两拉开到「平时走路」的间距（radius 之和），边走边拉开，演完各自恢复走路时不会叠在一起也不会瞬移。
I.SETTLE = 1.6
function I.poses(def, c, t)
    local poses = def.pose(c, t)
    local n = #def.roles
    local u = (t - (def.len - I.SETTLE)) / I.SETTLE
    if u <= 0 then return poses end
    u = math.min(1, u); u = u * u * (3 - 2 * u)
    local pivot = n == 2 and 2 or c.mid_role
    local px = poses[pivot].x
    for role = 1, n do
        if role ~= pivot then
            local sp = poses[role]
            local d = sp.x - px
            local side = d >= 0 and 1 or -1
            local want = math.max(math.abs(d), c.rest)
            local nd = math.abs(d) + (want - math.abs(d)) * u
            if want - math.abs(d) > 1 then
                sp.x = px + side * nd
                if u < 1 then sp.clip, sp.frame, sp.ph, sp.extra, sp.food, sp.fps, sp.dy, sp.rot = "walk", nil, nil, nil, nil, 12, nil, nil; sp.face = side end
            end
        end
    end
    return poses
end

-- ================= 接进 Roam =================
local Textures, Anim, UI, L, Sfx = require("textures"), require("anim"), require("ui"), require("lang"), require("sfx")
local Activities = require("activities")

-- 互动里用的「捧在手里的东西」：和 foods.lua 的食物同一套画法（三阶段，咬一口换一阶段）
local pseudo = {}
local function pseudo_food(key)
    if key == "onigiri" then return Foods.onigiri end
    if not pseudo[key] then
        local map = {
            cheese  = { "assets/scene/cheese_1.png", "assets/scene/cheese_2.png", "assets/scene/cheese_3.png", 1.5 },
            sausage = { "assets/scene/sausage_1.png", "assets/scene/sausage_2.png", "assets/scene/sausage_3.png", 1.3 },
            tin     = { "assets/scene/tin.png", "assets/scene/tin.png", "assets/scene/tin.png", 1.4 },
            snack   = { "assets/scene/snack_loose.png", "assets/scene/snack_loose.png", "assets/scene/snack_loose.png", 1.0 },
        }
        local m = map[key]
        pseudo[key] = m and { id = "sc_" .. key, style = "hand", stages = { m[1], m[2], m[3] }, size = m[4] } or false
    end
    return pseudo[key] or nil
end

local images = Textures.lazy_images(setmetatable({}, {__index=function(_,name) return "assets/scene/"..name..".png" end}))
I.images = images
local have = {}
function I.has(name)
    if have[name] == nil then have[name] = love.filesystem.getInfo("assets/scene/" .. name .. ".png", "file") ~= nil end
    return have[name]
end
function I.ready(def)
    for _, n in ipairs(def.need or {}) do if not I.has(n) then return false end end
    return true
end

local function moving(s) return s.state=="walk" or s.state=="run" end
local function idle(s) return s.state=="idle" and not s.locked and not s.duo and not s.scn end
local function home_area(key) return key and key:match("^home") and not key:match("_guest$") end

function I.install(Roam)
    local sc_dt_cooldown = { 60, 110 }   -- 两次互动之间的冷却（秒，游戏内时间）
    -- 参与者的画布宽/高（按各自 idle 第 1 帧）和显示比例
    local function geometry(self, def)
        local scale = self.area.scale
        local c = { scale = scale, hgt = {}, pos = {}, w = {} }
        for role, ch in ipairs(def.roles) do
            local img = self.G.chars[ch].anim.idle.frames[1]
            c.w[role], c.hgt[role] = img:getWidth() * scale, img:getHeight() * scale
        end
        local sum = 0; for _, w in ipairs(c.w) do sum = sum + w end
        c.touch = sum / #c.w * 0.93
        return c
    end

    -- 能不能现在开始这个互动；可以就返回上下文 c 和锚点
    function Roam:scene_plan(def, force)
        if not force and not I.ready(def) then self.plan_why="r1"; return end
        local a = self.area
        local members, c = {}, geometry(self, def)
        for role, ch in ipairs(def.roles) do
            local s = self.actors[ch]
            members[role] = s
            if self:dressed(ch) or self.family.pets[ch].sleeping then self.plan_why="r2"; return end
            if not force and (not idle(s) or s.locked) then self.plan_why="r3"; return end
        end
        local n = #members
        c.members = members
        if n == 2 then
            if not self:adjacent(members[1], members[2]) then self.plan_why="r4"; return end
            c.dir = members[1].x > members[2].x and 1 or -1
        else
            local sorted = { 1, 2, 3 }
            table.sort(sorted, function(i, j) return members[i].x < members[j].x end)
            c.mid_role = def.middle or sorted[2]
            if sorted[2] ~= c.mid_role then self.plan_why="r5"; return end
            c.side, c.face_in = {}, {}
            for k, role in ipairs(sorted) do c.side[role] = k - 2; c.face_in[role] = k == 1 and 1 or k == 3 and -1 or 1 end
        end
        -- 逐时刻摊开看占多宽，锚点要让整段都在站位带里
        local mn, mx = math.huge, -math.huge
        local rr = 0; for _, m in ipairs(members) do rr = math.max(rr, m.radius) end
        c.rest = members[1].radius + members[2].radius + 6
        c.anchor, c.pos = 0, {}
        for role = 1, n do c.pos[role] = { x = 0, y = 0, face = 1 } end
        for k = 0, math.floor(def.len * 4) do
            local ok, poses = pcall(I.poses, def, c, k / 4)
            if not ok then error("scene " .. def.id .. " pose(" .. k / 4 .. "): " .. tostring(poses)) end
            for role = 1, n do
                local x = poses[role].x + (poses[role].dx or 0)
                mn, mx = math.min(mn, x), math.max(mx, x)
            end
        end
        local r = 0; for _, s in ipairs(members) do r = math.max(r, s.radius) end
        local lo, hi = math.max(a.x1, a.left + r) - mn, math.min(a.x2, a.right - r) - mx
        if hi < lo then self.plan_why="r6"; return end
        local want = n == 2 and members[2].x or (members[1].x + members[2].x + members[3].x) / 3
        c.anchor = math.max(lo, math.min(hi, want))
        -- 旁观的那只不能站在互动区间里
        for _, o in ipairs(self.actors) do
            local inside = false
            for _, s in ipairs(members) do if s == o then inside = true end end
            if not inside and o.x > c.anchor + mn - (o.radius + r) * 0.85 and o.x < c.anchor + mx + (o.radius + r) * 0.85 then self.plan_why="r7"; return end
        end
        return c
    end

    function Roam:scene_start(def, c)
        local sc = { def = def, c = c, members = c.members, state = "meeting", age = 0, wait = 0, cue = 1, sfx = 1, items = {} }
        self.scene = sc
        local poses = def.pose(c, 0)
        for role, s in ipairs(sc.members) do
            s.scn, s.activity, s.duo = sc, nil, nil
            s.role = role
            s.running, s.loop, s.depart = nil, nil, nil
            self:travel(s, c.anchor + poses[role].x, s.y, false)
        end
        return sc
    end

    function Roam:scene_end(sc, completed)
        if self.scene ~= sc then return end
        self.scene = nil
        self.scene_cd = sc_dt_cooldown[1] + self.rng() * (sc_dt_cooldown[2] - sc_dt_cooldown[1])
        self.scene_last = sc.def.id
        if completed then
            self.stats.scenes = (self.stats.scenes or 0) + 1
            self.stats.scene_ids = self.stats.scene_ids or {}
            self.stats.scene_ids[sc.def.id] = (self.stats.scene_ids[sc.def.id] or 0) + 1
        end
        for _, s in ipairs(sc.members) do
            local anim = self.G.anims[s.id]
            anim.override, anim.mood_force, anim.controlled = nil, nil, nil
            if anim.food == s.scn_food then anim.food = nil end
            s.scn_food, s.spec = nil, nil
            -- 站位是演出摆的，落点和邻居保持隔得开；然后各自恢复平时走路
            self:wait(s)
            s.timer = 0.3 + self.rng() * 0.9
        end
        -- 落点按从左到右排好间距（演出收尾已留够；万一不够就轻轻推开）
        local order = {}
        for i, s in ipairs(self.actors) do order[i] = s end
        table.sort(order, function(p, q) return p.x < q.x end)
        for k = 2, #order do
            local gap = order[k-1].radius + order[k].radius + 4
            if order[k].x - order[k-1].x < gap then order[k].x = order[k-1].x + gap end
        end
        for k = #order - 1, 1, -1 do
            local lo, hi = self:limits(order[k])
            order[k].x = math.max(lo - 400, math.min(order[k].x, order[k+1].x - order[k].radius - order[k+1].radius - 4))
        end
        for _, s in ipairs(self.actors) do
            local lo, hi = math.max(self.area.x1, self.area.left + s.radius), math.min(self.area.x2, self.area.right - s.radius)
            s.x = math.max(lo, math.min(hi, s.x))
        end
    end

    -- 每帧：会合 → 演出 → 收尾
    function Roam:step_scene(dt)
        local sc = self.scene
        if not sc then return end
        local def, c = sc.def, sc.c
        for _, s in ipairs(sc.members) do
            if s.locked or self.family.pets[s.id].sleeping or self:dressed(s.id) or s.scn ~= sc then
                self:scene_end(sc, false); return
            end
        end
        if sc.state == "meeting" then
            sc.wait = sc.wait + dt
            local arrived = true
            for _, s in ipairs(sc.members) do if moving(s) then arrived = false end end
            if arrived then
                sc.state, sc.age = "playing", 0
                self.stats.scene_starts = (self.stats.scene_starts or 0) + 1
                for _, s in ipairs(sc.members) do s.state = "scene" end
            elseif sc.wait > 14 then self:scene_end(sc, false); return end
            return
        end
        sc.age = sc.age + dt
        local t = sc.age
        if t >= def.len then self:scene_end(sc, true); return end
        local poses = I.poses(def, c, t)
        local a = self.area
        for role, s in ipairs(sc.members) do
            local sp = poses[role]
            local off = s.offset or { dx = 0, dy = 0 }
            s.spec = sp
            s.x = math.max(a.left + s.radius * 0.3, math.min(a.right - s.radius * 0.3, c.anchor + sp.x))
            s.face = sp.face or s.face
            c.pos[role].x, c.pos[role].y, c.pos[role].face = s.x + (sp.dx or 0), s.y, s.face
            c.pos[role].dx = sp.dx
        end
        -- 原声 / 音效 / 字幕 / 粒子 / 道具
        local v = def.voices or {}
        while v[sc.cue] and t >= v[sc.cue].at do local cue = v[sc.cue]; sc.cue = sc.cue + 1; local who = def.roles[cue.role] or cue.char; self:voice(who, L.voice_cue(who, cue.key, self.rng), true) end
        local f = def.sfx or {}
        while f[sc.sfx] and t >= f[sc.sfx].at do Sfx.play(f[sc.sfx].name); sc.sfx = sc.sfx + 1 end
        sc.caption = nil
        for _, cp in ipairs(def.cap or {}) do if t >= cp[1] and t < cp[2] then sc.caption = cp[3] end end
        if def.fx then def.fx(c, t, function(kind, x, y) self.particles:emit(kind, x, y) end) end
        sc.items = def.props and def.props(c, t) or {}
    end

    -- 把演出这一刻的姿势套到动画播放器上（Roam:step 里每只调用）
    function Roam:scene_anim(s)
        local sc, sp = s.scn, s.spec
        local ch = self.G.chars[s.id]
        local anim = self.G.anims[s.id]
        local t = sc.age
        anim.override, anim.mood_force = nil, sp.mood
        if s.scn_food and anim.food == s.scn_food and not sp.food then anim.food, s.scn_food = nil, nil end
        local clip = sp.clip or "idle"
        if sp.extra then
            local frames = Anim.extra(ch, sp.extra)
            if frames then
                Textures.request(frames)
                anim:play("idle", false, "timeline"); anim.controlled = "timeline"
                anim.index = math.floor(t * 8) % #frames + 1
                anim.override = frames[anim.index]
                return
            end
            clip = "idle"
        end
        local cl = ch.anim[clip]
        if not cl then clip, cl = "idle", ch.anim.idle end
        anim:play(clip, false, "timeline"); anim.controlled = "timeline"
        local n = #cl.frames
        if sp.ph then anim.index = Anim.activity_frame(cl, sp.ph, sp.pt or 0)
        elseif sp.frame then anim.index = math.max(1, math.min(n, sp.frame))
        else anim.index = math.floor(t * (sp.fps or cl.fps or 8)) % n + 1 end
        if sp.food then
            local food = pseudo_food(sp.food)
            anim.food, s.scn_food = food, food
        end
    end

    -- 道具图（演出里的奶酪片、番茄酱…）。over=true 画在所有角色之后；没图的不画（need 里的图缺了互动本来就不会触发）
    function Roam:draw_scene_items(over)
        local sc = self.scene
        if not (sc and sc.state == "playing") then return end
        for _, it in ipairs(sc.items) do
            if (it.over or false) == over then
                if it.sauce then
                    -- 挤出来的酱：从瓶口往下的一条红线，随 k 变长
                    love.graphics.setColor(0.86, 0.16, 0.12, 1); love.graphics.setLineWidth(3 * self.area.scale)
                    local len = (it.to - it.y) * math.min(1, it.k * 1.6)
                    love.graphics.line(it.x, it.y, it.x, it.y + len)
                    love.graphics.circle("fill", it.x, it.y + len, 3 * self.area.scale)
                    love.graphics.setLineWidth(1)
                else
                    local img = images[it.img]
                    if img then
                        local k = it.w / img:getWidth()
                        love.graphics.setColor(1, 1, 1, it.alpha or 1)
                        Textures.draw(img, it.x, it.y, it.rot or 0, k * (it.flip and -1 or 1), k, img:getWidth() / 2, img:getHeight())
                    end
                end
            end
        end
    end

    -- 关停的互动仅在专项测试中绘制字幕。
    function Roam:draw_caption()
        local sc = self.scene
        local key = sc and sc.state == "playing" and sc.caption
        if not key then return end
        local text = L(key)
        local font = UI.font[2]
        local w = 440
        local tw = math.min(w, font:getWidth(text)) + 30
        local x, y = 242 + w / 2, 84
        love.graphics.setColor(1, 0.98, 0.92, 0.95)
        love.graphics.rectangle("fill", x - tw / 2, y - 2, tw, font:getHeight() * 0.8 + 6, 12, 12)
        love.graphics.setColor(UI.C.ink[1], UI.C.ink[2], UI.C.ink[3], 0.35); love.graphics.setLineWidth(1.5)
        love.graphics.rectangle("line", x - tw / 2, y - 2, tw, font:getHeight() * 0.8 + 6, 12, 12); love.graphics.setLineWidth(1)
        UI.fit(text, 242, y + 1, 2, nil, w, "center")
        return true
    end

    -- 随机触发：冷却过了、都在「平时」状态（不在吃饭/睡觉/洗澡/被照顾）、站位合适才开
    -- 2026-11-02 作者 要求停用互动。仅 life2 专项显式开启以验证调度。
    Roam.scenes_enabled = false
    function Roam:scene_maybe()
        if not Roam.scenes_enabled then return end
        if self.scene or (self.scene_cd or 0) > 0 or not home_area(self.area_key) then return end
        local list = {}
        for _, def in ipairs(I.list) do
            if def.id ~= self.scene_last and I.ready(def) then
                local c = self:scene_plan(def)
                if c then list[#list+1] = { def, c } end
            end
        end
        if #list == 0 then return end
        local pick = list[math.floor(self.rng() * #list) + 1]
        return self:scene_start(pick[1], pick[2])
    end

    -- 测试/截图用：把三只按 order（从左到右的角色序号）摆好、都站着，然后直接开这个互动
    function Roam:scene_demo(id, order)
        local def = assert(I.list[id], id)
        order = order or def.order
        for _, d in ipairs(self.duos) do self:end_duo(d, false) end
        self.duos = {}
        for _, s in ipairs(self.actors) do self:wait(s); s.timer = 999; s.cooldown = 99 end
        local a = self.area
        local prev
        local x = math.max(a.x1, a.left + self.actors[order[1]].radius)
        for _, ch in ipairs(order) do
            local s = self.actors[ch]
            if prev then x = prev.x + prev.radius + s.radius + 16 end
            s.x, s.y, s.vx, s.vy = x, a.y1 + (a.y2 - a.y1) * 0.5, 0, 0
            prev = s
        end
        local last = self.actors[order[#order]]
        last.x = math.min(a.x2, a.right - last.radius)
        self.scene_cd = 0
        return self:scene_force(id)
    end

    function Roam:scene_force(id)   -- 测试/截图用：忽略冷却和空闲检查，直接开（仍要站位放得下）
        local def = assert(I.list[id], id)
        for _, d in ipairs(self.duos) do self:end_duo(d, false) end
        self.duos = {}
        for _, s in ipairs(self.actors) do if s.scn or s.duo then self:wait(s) end end
        local c = self:scene_plan(def, true)
        if not c then return nil end
        return self:scene_start(def, c)
    end
end

return I

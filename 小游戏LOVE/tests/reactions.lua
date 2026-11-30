-- 真实小游戏状态机触发事件；不依赖动画/音频计时巧合，也检查结算不会每帧重播。
local Buns, Toubatsu, L = require("buns"), require("toubatsu"), require("lang")
local M = {}
function M.audit(G, log)
    local original, events = G.react, {}
    local ok, err = pcall(function()
        G.react = function(char, event)
            events[#events+1] = {char,event}
            return L.voice_line(char,L.voice_key(char,event))
        end
        for char=1,3 do
            for _,win in ipairs({true,false}) do
                events={}
                local opponents={}
                for i=1,3 do if i~=char then opponents[#opponents+1]=i end end
                local b=Buns.new(G,char,opponents,function() end)
                b:begin()
                for _=1,Buns.READY+Buns.GO do b:update({}) end
                while not b.result do
                    -- 赢：好手节奏（每 8 帧一下 + 加速）；2026-10-25 起每秒 3 下会输给配角
                    b:update({a=win and b.phase=="playing" and b.round_elapsed%8==0})
                end
                for _=1,100 do b:update({}) end
                local counts={}
                for _,e in ipairs(events) do if e[1]==char then counts[e[2]]=(counts[e[2]] or 0)+1 end end
                assert(counts.call==3+(b.racers[2].boosts or 0) and counts[win and "win" or "lose"]==1)   -- 每回合开赛一声 + 每次加速一声
                local portions=0; for _,n in ipairs(b.racers[2].counts) do portions=portions+n end
                assert((counts.meal or 0)==portions and (not win or portions>23),"One voice per completed portion")
                assert(b.result.won==win)
            end
            events={}
            require("voice").stop() -- 出手喊声在本人还在说话时不重喊；从安静开始
            local t=Toubatsu.new(G,char,Toubatsu.TARGETS[1],function() end)
            t:begin_round();t.hp=1
            t:update({a=true})
            assert(#events==1 and events[1][1]==char and events[1][2]=="attack")
            -- 讨伐不再保存头顶台词；以本人 attack / success 原声事件为准。
            for _=1,80 do t:update({}) end
            assert(t.result=="win" and #events==2 and events[2][1]==char and events[2][2]=="success")

        end
    end)
    G.react=original
    assert(ok,err)
    log("reactions all three characters race-win/race-lose/attack/hunt-success/single-emission=OK")
end
return M

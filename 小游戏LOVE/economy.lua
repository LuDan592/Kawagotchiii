-- 统一比赛显示和实际到账。以30秒除草约16币为参照，普通比赛约32币。
local E={CONTEST_POINTS_PER_COIN=2000,CONTEST_WIN_BONUS=5}
function E.contest(score,won)
    local base=math.floor(math.max(0,score)/E.CONTEST_POINTS_PER_COIN)
    local bonus=won and E.CONTEST_WIN_BONUS or 0
    return base+bonus,base,bonus
end

-- ---------------- 钱包（2026-10-26 作者：「不同角色有不同的钱包，不共享」「三个角色共同的活动可以共同挣钱」）----------------
-- 金币是每只角色自己的：p.coins。规则（协调者按 作者 原话定的默认，作者 想改再改）：
--   1. 单人活动（大胃王比赛、除草/小游戏打工、讨伐里出手的角色……）挣的钱进那只角色自己的钱包；
--   2. 买东西（服装店买衣服、吃饭、拉面、买书）从当前照顾的那只角色的钱包扣；
--   3. 三只（或几只）一起参加的活动（煮饭宴会、野餐、看星星、双人活动、联机、外出偶遇……）
--      奖励按参与者平分进各自钱包，除不尽的零头给当前照顾的角色（当前照顾的角色没参加就给参与者里的第一只）。
function E.purse(f) return f.pets[f.current] end
function E.balance(f,char) return f.pets[char].coins or 0 end
function E.total(f) local n=0; for _,p in ipairs(f.pets) do n=n+(p.coins or 0) end; return n end
function E.earn(p,n) p.coins=(p.coins or 0)+n; return n end
-- 够就扣并返回 true；不够返回 false，钱包不动
function E.spend(p,n)
    if (p.coins or 0)<n then return false end
    p.coins=p.coins-n; return true
end
-- party：参与者的角色编号列表（缺省 = 全部三只）。返回 {[char]=进账}
function E.share(f,total,party)
    party=party or {1,2,3}
    local out={}
    if total<=0 then return out end
    if #party==0 then party={f.current} end
    local each,rest=math.floor(total/#party),total%#party
    local lead=party[1]
    for _,c in ipairs(party) do if c==f.current then lead=c end end
    for _,c in ipairs(party) do
        local n=each+(c==lead and rest or 0)
        f.pets[c].coins=(f.pets[c].coins or 0)+n; out[c]=n
    end
    return out
end
-- 联机每份存档只代表本机参赛者；主角直接映射本人钱包，配角映射当前照顾角色。
function E.net_recipient(f,pick)
    if type(pick)=='number' and pick%1==0 and pick>=1 and pick<=3 then return pick end
    return f.current
end
return E

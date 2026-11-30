-- 官方限定服装（g8）：地区限定（ご当地）和公仔/玩偶限定。来源、设计说明见 资料/限定服装目录.md。
-- 字段同 outfits.lua；category = "regional" | "plush"；region / series 是 lang 里 region.<x> / series.<x> 的后缀；
-- season（可选）= festival.lua 的节日 id，节日当天会自动穿。
-- 只登记图已经画好并通过体检的；没有图的不上架（O.for_char 按图过滤）。
return {
    { id = "pumpkin", category = "plush", series = "park", price = 90, chars = { 3 }, season = "halloween" },
    { id = "kyoto_maiko", category = "regional", region = "kyoto", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "nara_deer", category = "regional", region = "nara", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "hokkaido_bear", category = "regional", region = "hokkaido", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "okinawa_shisa", category = "regional", region = "okinawa", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "sh_retro", category = "regional", region = "shanghai", price = 80, chars = { 1, 2, 3 }, variant = true, proc = true },
    { id = "hz_hanfu", category = "regional", region = "hangzhou", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "lion_dance", category = "regional", region = "china", price = 80, chars = { 1, 2, 3 }, season = "newyear", proc = true },
    { id = "inari_fox", category = "regional", region = "kyoto", price = 80, chars = { 1, 2, 3 }, variant = true, proc = true },
    { id = "tw_bubbletea", category = "regional", region = "taiwan", price = 80, chars = { 3 }, proc = true },
    { id = "hanbok", category = "regional", region = "korea", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "kamakura_daibutsu", category = "regional", region = "kamakura", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "chatsumi", category = "regional", region = "shizuoka", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "momotaro", category = "regional", region = "okayama", price = 80, chars = { 1, 2, 3 }, proc = true },
    -- B 方案演示（乌萨奇）：没有动作帧，走/跑/坐/跳由站立图程序动作完成（procmotion.lua）；proc = true 才启用
    { id = "hk_wonton", category = "regional", region = "hongkong", price = 80, chars = { 3 }, proc = true },
    { id = "sanya_beach", category = "regional", region = "sanya", price = 80, chars = { 2, 3 }, variant = true, proc = true },
    { id = "tw_lopear", category = "regional", region = "taiwan", price = 80, chars = { 3 }, proc = true },
    -- B 方案批量（11-06）：已审过站立图的地区服，走/跑/坐/跳由站立图平移完成
    { id = "osaka_billiken", category = "regional", region = "osaka", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "shinsengumi", category = "regional", region = "kyoto", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "date_masamune", category = "regional", region = "miyagi", price = 80, chars = { 1 }, proc = true },
    { id = "panda", category = "regional", region = "tokyo", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "hk_shaomai", category = "regional", region = "hongkong", price = 80, chars = { 3 }, proc = true },
    { id = "hk_pineapple", category = "regional", region = "hongkong", price = 80, chars = { 1 }, proc = true },
    { id = "sarubobo", category = "regional", region = "hida", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "amaou", category = "regional", region = "fukuoka", price = 80, chars = { 1, 2 }, proc = true },
    { id = "whaleshark", category = "regional", region = "okinawa", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "ryukyu_dance", category = "regional", region = "okinawa", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "kawagoe_oimo", category = "regional", region = "kawagoe", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "shengjian", category = "regional", region = "shanghai", price = 80, chars = { 1 }, proc = true },
    { id = "tangbao", category = "regional", region = "shanghai", price = 80, chars = { 3 }, proc = true },
    { id = "mooncake", category = "regional", region = "shanghai", price = 80, chars = { 2 }, proc = true },
    { id = "hz_lotus", category = "regional", region = "hangzhou", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "dingshenggao", category = "regional", region = "hangzhou", price = 80, chars = { 1 }, proc = true },
    { id = "dongpo", category = "regional", region = "hangzhou", price = 80, chars = { 2 }, proc = true },
    { id = "longjing", category = "regional", region = "hangzhou", price = 80, chars = { 3 }, proc = true, no_mirror = true }, -- 正面左壶嘴、右手柄
    { id = "nj_duck", category = "regional", region = "nanjing", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "hk_layercake", category = "regional", region = "hongkong", price = 80, chars = { 1 }, proc = true },
    { id = "tw_sweetpotato", category = "regional", region = "taiwan", price = 80, chars = { 2 }, proc = true },
    -- 新系列（11-06）：ちいぽけ 周边衣装挂件（恐龙/便当/野餐/江户/水果）、ちいかわ×ANA、ナガノ「きょりゅくん」。站立图已复审；走跑坐跳先用站立图平移
    { id = "pk_dino", category = "plush", series = "chiipoke", price = 80, chars = { 1, 2, 3 }, variant = true, proc = true },
    { id = "pk_bento", category = "plush", series = "chiipoke", price = 80, chars = { 1, 3 }, variant = true, proc = true },
    { id = "ana_crew", category = "plush", series = "ana", price = 80, chars = { 1, 2, 3 }, variant = true, proc = true },
    { id = "kyoryu", category = "plush", series = "nagano", price = 80, chars = { 1, 2, 3 }, proc = true },
    { id = "pk_picnic", category = "plush", series = "chiipoke", price = 60, chars = { 1, 2, 3 }, proc = true },
    { id = "pk_edo", category = "plush", series = "chiipoke", price = 80, chars = { 1, 2, 3 }, variant = true, proc = true },
    { id = "pk_fruit", category = "plush", series = "chiipoke", price = 80, chars = { 1, 2, 3 }, variant = true, proc = true },
}

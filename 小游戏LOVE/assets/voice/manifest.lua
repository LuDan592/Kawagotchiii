-- 原声 key → 片段。台词内容见 ../Chiikawa/素材/原声/来源与核对.md（逐条官方来源、识别复核）。
-- 同一文件可出现在多个 key 下；按台词意思分 key，Lang.voice_events 只引用这里有片段的 key
-- （tests/voice.lua 核对：每个事件能出声、每个文件都有事件用到）。空表是尚未找到的台词。
-- 来源日期规则（作者 2026-10-25）：小八声优变声（粉丝 2025-02 第241话起察觉、第258话明显，有说 2024 春起），
-- 小八的片段只能取自 2024 年以前的来源；以后新增任何角色片段同样先核来源日期。
-- retired：文件保留、不进任何 key（tests/voice.lua 核对），原因写在值里。
-- 2026-11-09：新增 32 条（来源与核对.md「2026-11-09」节，试听编号 V01–V32）；新片段都先经 HTDemucs 人声分离再剪。
return {
  retired = {
    ["hachiware_misc_4.ogg"] = "『ちいかわぽけっと』公式PV 2024-08-10：在小八变声争议期内，停用",
  },
  -- gain_db BEGIN（工具/voice_gain.py 生成）
  -- 逐条增益 dB：目标 -16.5 LUFS、增益后真峰值 ≤ -1.0 dBTP；Voice.play 乘在 MIX_GAIN 上。
  gain_db = {
    ["chiikawa_e_1.ogg"] = 0.3,
    ["chiikawa_hun_1.ogg"] = -0.1,
    ["chiikawa_hun_2.ogg"] = 0.0,
    ["chiikawa_hun_3.ogg"] = -0.1,
    ["chiikawa_hun_4.ogg"] = 0.0,
    ["chiikawa_misc_2.ogg"] = 0.0,
    ["chiikawa_nn_1.ogg"] = 0.0,
    ["chiikawa_nq_1.ogg"] = -0.2,
    ["chiikawa_un_1.ogg"] = -0.1,
    ["chiikawa_wa_1.ogg"] = 0.0,
    ["chiikawa_wa_3.ogg"] = 0.0,
    ["chiikawa_wa_4.ogg"] = 0.1,
    ["chiikawa_wa_5.ogg"] = 0.0,
    ["hachiware_arigatou_1.ogg"] = -0.3,
    ["hachiware_ashita_1.ogg"] = 0.1,
    ["hachiware_ganbaru_1.ogg"] = 0.1,
    ["hachiware_iroiro_1.ogg"] = 0.1,
    ["hachiware_konnichiwa_1.ogg"] = -0.1,
    ["hachiware_koreii_1.ogg"] = 0.1,
    ["hachiware_misc_2.ogg"] = 0.1,
    ["hachiware_misc_3.ogg"] = 0.1,
    ["hachiware_misc_4.ogg"] = -0.5,
    ["hachiware_misc_6.ogg"] = 0.0,
    ["hachiware_ne_1.ogg"] = 0.0,
    ["hachiware_neenee_1.ogg"] = 0.5,
    ["hachiware_nemuke_1.ogg"] = 0.0,
    ["hachiware_oboerarenai_1.ogg"] = 0.0,
    ["hachiware_oishii_1.ogg"] = 0.0,
    ["hachiware_onaji_1.ogg"] = 0.1,
    ["hachiware_shiokke_1.ogg"] = 0.1,
    ["usagi_fuu_1.ogg"] = 0.0,
    ["usagi_guhu_1.ogg"] = 0.0,
    ["usagi_misc_2.ogg"] = 0.2,
    ["usagi_ora_1.ogg"] = 0.1,
    ["usagi_ura_1.ogg"] = 0.0,
    ["usagi_wii_1.ogg"] = 0.1,
    ["usagi_yaha_1.ogg"] = 0.2,
    ["usagi_yaha_2.ogg"] = 0.2,
    ["usagi_yaha_3.ogg"] = 0.1,
    ["usagi_yaha_4.ogg"] = 0.1,
    ["usagi_yaha_5.ogg"] = 0.2,
    ["usagi_yaha_6.ogg"] = 0.2,
    ["usagi_yaha_7.ogg"] = 0.1,
    ["usagi_yaha_8.ogg"] = 0.1,
    ["usagi_yaha_9.ogg"] = 0.0,
    ["usagi_yahho_2.ogg"] = 0.1,
  },
  -- gain_db END
  -- 2026-11-09 作者 试听后定稿（试听_挑选 去掉 V03/05/07/12/16/17/18/22/26/27/32/36/46）：33 段。
  -- 每个 key 按台词意思只接到语境对得上的触发点（对照表见 来源与核对.md「按语境放置」节）。
  usagi = {
    yaha = {"usagi_yaha_1.ogg", "usagi_yaha_2.ogg", "usagi_yaha_3.ogg", "usagi_yaha_4.ogg", "usagi_yaha_5.ogg",
      "usagi_yaha_6.ogg", "usagi_yaha_7.ogg", "usagi_yaha_8.ogg", "usagi_yaha_9.ogg"},  -- イヤッハー！／イヤハ！（8、9：松本清 CM 2023）
    ura = {"usagi_ura_1.ogg"},             -- ウラララ…
    yahho = {"usagi_misc_2.ogg", "usagi_yahho_2.ogg"}, -- ヤッホー！（2：ちいぽけ 1st Anniversary，作者 耳听认可）
    -- 2026-11-09 候选2/3，作者 试听保留：
    ora = {"usagi_ora_1.ogg"},             -- オラ（松本清 CM 2023，作者 耳听认可）
    guhu = {"usagi_guhu_1.ogg"},           -- グーッ！（Shadowverse 2022）
    wii = {"usagi_wii_1.ogg"},             -- ウィー…イヤッハー！（Shadowverse 2022，作者 耳听认可）
    fuu = {"usagi_fuu_1.ogg"},             -- フゥー！（Shadowverse 2022，作者 耳听认可）
  },
  hachiware = {
    ne = {"hachiware_ne_1.ogg"},           -- ね？
    neenee = {"hachiware_neenee_1.ogg"},   -- ねえねえねえ
    koredesho = {"hachiware_misc_2.ogg", "hachiware_misc_3.ogg"}, -- これって、あれじゃん！／これでしょ！
    onegai = {"hachiware_misc_6.ogg"},     -- お願いします！
    konnichiwa = {"hachiware_konnichiwa_1.ogg"}, -- こんにちは！
    arigatou = {"hachiware_arigatou_1.ogg"}, -- ありがとう！
    oishii = {"hachiware_oishii_1.ogg"},   -- 美味しい
    shiokke = {"hachiware_shiokke_1.ogg"}, -- 塩気が美味しい
    koreii = {"hachiware_koreii_1.ogg"},   -- えへへ…これいい！
    ganbaru = {"hachiware_ganbaru_1.ogg"}, -- 頑張るぞ
    oboerarenai = {"hachiware_oboerarenai_1.ogg"}, -- 全然覚えられない
    ashita = {"hachiware_ashita_1.ogg"},   -- 明日食べよ
    onaji = {"hachiware_onaji_1.ogg"},     -- 同じ気持ちじゃない時…どうしたらいいんだろう
    iroiro = {"hachiware_iroiro_1.ogg"},   -- 今日はいろんなことあった
    nemuke = {"hachiware_nemuke_1.ogg"},   -- なんか眠気が飛んで、お腹すいちゃった
  },
  chiikawa = {
    wa = {"chiikawa_wa_1.ogg", "chiikawa_wa_3.ogg", "chiikawa_wa_4.ogg", "chiikawa_wa_5.ogg"}, -- わっ！わー！／わー！／わっ
    un = {"chiikawa_un_1.ogg"},            -- ウン
    -- 2026-11-09 候选2，作者 试听保留：
    nn = {"chiikawa_nn_1.ogg"},            -- んん（第5话，点头）
    e = {"chiikawa_e_1.ogg"},              -- え？（第5话，意外）
    nq = {"chiikawa_nq_1.ogg"},            -- ん？（第5话，被搭话）
    hun = {"chiikawa_hun_1.ogg", "chiikawa_hun_2.ogg", "chiikawa_hun_3.ogg", "chiikawa_hun_4.ogg"}, -- フーン（点头，第63话）
    eiya = {"chiikawa_misc_2.ogg"},        -- えいやー！
  },
}

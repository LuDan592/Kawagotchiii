# 配角与小游戏美术替换清单

本轮先用程序图形，画布 720×480。下列 PNG 放到 `assets/minigames/`；主要场景和物件已按文件名接入，重启即替换（确切名单见下段）。PNG 缺失或损坏继续用程序图形。透明素材画在同一尺寸画布中，留足动作空间，不把 UI 字、选框、按键或配料名称画进图。动作素材为下一轮动画接入清单，当前不播放这些新动作帧。

当前自动替换入口：G1 的 `grass_counter`、`grass_normal`、`grass_check`、`grass_bag`、`reward_bag`、`grass_trays`；G2 的 `lemon_room`、`lemon_blank`、`lemon_labelled`、`label`、`lemon_tray`、`lemon_basket`；G5 的 `rou_counter`、`bowl`、`noodles`、`vegetables`、`meat`、`garlic`、`seasoning`、`order_card`；G3 的 `grill_rest`、`pan`、`mushroom_top`、`mushroom_gills`、`mushroom_cooked`、`plate`、`cups`（均加 `.png`）。其余装饰和新动作待下一轮接入；基础配角图已统一接入 `assets/cast/`。

所有形象以 [角色设定](../../../Chiikawa/资料/角色与玩法/角色设定.md)和《玩法设计》原页参考为准。程序草叶仅为分类示意；正式普通草／危险草必须先核对原页，不按现实毒草猜画。所有玩法、场景连接、奖励与临时补给属于游戏改编。

## G1 草袋复核

| 文件名（assets/minigames/） | 内容 | 尺寸 px |
|---|---|---|
| grass_counter.png | 收草窗口全景：木台、草牌位置、灰色群众剪影；可见内容留在 y=118—360，UI 上下叠加 | 720×480 |
| grass_normal.png | 原作普通草简化轮廓，透明底；必须按原页核对 | 160×160 |
| grass_check.png | 原作需要工作人员检查的草简图，透明底，不画成可食药草 | 160×160 |
| grass_bag.png、grass_bag_tied.png | 打开／扎紧布草袋，分别一张 | 各 180×180 |
| reward_bag.png | 普通游戏报酬小袋 | 96×96 |
| grass_trays.png | 并列两个分类框，无文字 | 400×100 |
| grass_yoroi_stand.png、grass_yoroi_check.png、grass_yoroi_praise.png | 草铠三个姿势；橙／鲑橙甲、彩色头巾、珠饰，绝非绿色甲 | 各 256×320 |
| hachiware_bag.png、hachiware_relax.png | 小八递草袋、放松，透明底 | 各 240×280 |
| correct_spark.png、retry_arrow.png | 正确星点、重试箭头 | 各 64×64 |

草铠基础立绘现可放 `assets/cast/grass_yoroi.png`（256×320，已接入，缺图为带名字的圆）。小八「エリアE」是玩家主动展开的回忆卡，不把它做成分类题的官方考试名。

## G2 柠檬贴签小工

| 文件名（assets/minigames/） | 内容 | 尺寸 px |
|---|---|---|
| lemon_room.png | 简单工作间、桌面、灯、远处灰色工友剪影；不揭面、不混入身份闪回 | 720×480 |
| lemon_blank.png、lemon_labelled.png | 空白／贴好标签的同一只柠檬 | 各 260×160 |
| label.png | 无品牌标签，透明底，不烘焙文字 | 96×56 |
| lemon_tray.png | 桌面小托盘 | 300×100 |
| lemon_basket.png | 装好一批的篮子 | 220×160 |
| label_outline.png、finished_stamp.png | 放置轮廓、完成章，无文字 | 120×72、96×96 |
| chiikawa_label_sit.png、chiikawa_label_reach.png、chiikawa_label_rest.png | 吉伊坐姿、伸手、休息 | 各 240×280 |
| hachiware_label_sit.png、hachiware_label_reach.png、hachiware_label_rest.png | 小八同尺寸三动作，标游戏改编 | 各 240×280 |
| usagi_label_sit.png、usagi_label_reach.png、usagi_label_rest.png | 乌萨奇同尺寸三动作，标游戏改编 | 各 240×280 |
| frog_payment.png、snack_box.png（可选） | 青蛙造型付款装置、零食盒静物 | 各 200×240 |

## G5 郎点单与盛面体验

| 文件名（assets/minigames/） | 内容 | 尺寸 px |
|---|---|---|
| rou_counter.png | 郎红色吧台延伸与一小段厨房；不画现代联动店名 | 720×480 |
| bowl.png | 空碗，透明底，可叠加食材 | 200×100 |
| noodles.png | 面与汤，透明独立图层 | 180×80 |
| vegetables.png | 原作堆高蔬菜，透明层 | 160×100 |
| meat.png | 原页可确认的肉片，透明层 | 140×80 |
| garlic.png | 蒜小碟，透明层 | 100×80 |
| seasoning.png | 浓味调味容器／示意，不能画成“カラメ＝辣椒” | 100×100 |
| order_card.png | 空白订单卡底图，ニンニク／カラメ由 UI 排 | 400×96 |
| rou_steam_1.png、rou_steam_2.png、rou_steam_3.png | 蒸汽三帧，透明同画布 | 各 160×160 |
| shisa_work_bowl.png、shisa_work_ladle.png、shisa_work_nod.png | 狮萨工作姿三张：白头巾、持碗／漏勺／点头 | 各 256×320 |
| ramen_yoroi_work.png、ramen_yoroi_ask.png | 金黄盔甲、白头巾写“郎”，店主两姿势 | 各 256×320 |
| chiikawa_rou_nervous.png、chiikawa_rou_relax.png | 吉伊吧台坐姿，两表情 | 各 240×280 |
| hachiware_rou_nervous.png、hachiware_rou_relax.png | 小八吧台坐姿，两表情 | 各 240×280 |
| usagi_rou_sit.png | 乌萨奇客人坐姿，标游戏改编 | 240×280 |

当前基础立绘走 `assets/cast/shisa.png`、`assets/cast/ramen_yoroi.png`，各建议 256×320。盛面只叫游戏化体验，不制作三主角スーパーアルバイター证。

## G3 一起烤香菇（本轮也已实现）

| 文件名（assets/minigames/） | 内容 | 尺寸 px |
|---|---|---|
| grill_rest.png | 野外草地、树桩与小石，淡化中心供锅叠加 | 720×480 |
| pan.png | 平底小锅、简化火源 | 400×180 |
| mushroom_top.png、mushroom_gills.png、mushroom_cooked.png | 菌盖面、菌褶面、熟透，原页大小感 | 各 96×72 |
| plate.png | 装盘小碟 | 180×100 |
| cups.png | 两只小杯，不加酒名、酒量条 | 160×100 |
| chopsticks_up.png、chopsticks_down.png | 筷子拿起／放下 | 各 180×80 |
| grill_steam_1.png、grill_steam_2.png | 蒸汽两帧 | 各 128×128 |
| kurimanju_watch.png、kurimanju_chew.png、kurimanju_sigh.png | 栗子馒头看锅、咀嚼、舒气，杯子不是身体固定配件 | 各 240×280 |
| chiikawa_accept.png、chiikawa_return_cup.png | 吉伊接香菇、递回小杯 | 各 240×280 |

栗子馒头基础立绘走 `assets/cast/kurimanju.png`。主角只吃香菇；具体饮品不命名。熟透保持，不画烧焦失败惩罚。

## 地点、读书与来访补充

以下是下一轮动作／场景美术，除 cast 基础图外尚未接入自动替换：

- `bookstall.png`：720×480，遮阳伞、古本旗、三个装书纸箱，不画大型现代书店。
- `exam_guide.png`、`cookbook.png`：各 160×200，教材与料理书封面。
- `study_journal.png`：600×400，空白见闻册，不伪造更高资格证书。
- `<chiikawa|hachiware|usagi>_read.png`：各 240×280，围坐读书。
- `pochette_gift.png`：160×160，粉色小袋里的指节套／拳套，不能画成自制布艺。
- `assets/cast/<momonga|kurimanju|rakko|shisa|furuhonya|ode|goblin|ramen_yoroi|roudou_yoroi|chiikabu>.png`：基础立绘各建议 256×320、透明底；体型差异由显示层控制。缺图／坏图显示名字圆形。奥德、哥布林、独角仙本轮不进入日常随机池。
- `assets/cast/pochette.png`：256×320，口袋铠基础立绘；缺失时沿用 `assets/shopkeeper.png`。

配角原声仅在 `assets/voice/manifest.lua` 有精确场景绑定时使用 `<角色>.visit_<事件>`；不把其他场景配音套在游戏新对白上。

## 比赛加强

比赛仍使用 `assets/contest/bg_rou.png` → 桌后人物 → `table.png` → 盘子食物 → UI 的分层。透明 PNG 不画字，不把桌子或 UI 烘焙进人物；坐姿画布与胸口锚点保持一致，头脸四周留出至少 12% 动作空间。下列新增图全部可缺失；上菜员、观众沿用真实 cast 立绘，光效、颁奖台和彩纸使用程序后备。

| 文件名（相对 assets/contest/） | 尺寸 px | 内容与接入情况 |
|---|---|---|
| `<chiikawa|hachiware|usagi|kurimanju|momonga|rakko>_eat_<1..24>.png` | 各 320×320（腮红校准后实际约 150–223 见方） | 坐姿上半身：准备、拿起、咬下、鼓腮、咀嚼、吞咽、满足、回准备；每套可用 12–24 帧，按实际存在帧排序加载，缺中间帧跳过，已接入 |
| `server_shisa_<1..24>.png` | 各 256×320 | 狮萨白头巾，端盘左右走、伸手放盘、收手；整套用同一锚点，1–16 为走路、17–24 为端盘补菜（有完整24帧时分动作播放），已接入；当前只有 1–8 走路（自带托盘，接入后不再叠程序托盘，补菜时停在第1帧）；无图沿用 `assets/cast/shisa.png` 加程序托盘 |
| `crowd_<角色id>_<1..6>.png` | 各 256×320 | 未参赛主角及配角站立、挥手、举手欢呼、落地；角色 id 同 cast/主角资源，已接入欢呼循环，缺图沿用本人立绘 |
| `podium.png` | 600×240 | 1/2/3 台阶，中央冠军最高、左侧第二、右侧第三；不带文字，已接入（台面位置按图内三块写在 `buns.lua`，缺图退回程序台阶） |
| `confetti_<1..4>.png` | 各 32×32 | 金、粉、蓝、绿小彩纸，透明底；已接入（程序旋转飘落，缺图退回色块） |
| `boost_flame_<1..8>.png` | 各 192×192 | 柔和橙金小火焰/光晕，放在选手身后，不遮脸；已接入 1–4 帧（2026-10-23，按实际帧数循环），缺图退回程序火焰 |
| `boost_lines.png` | 720×220 | 透明速度线，避开顶部 HUD 与人物脸；当前程序移动速度线，待替换接入 |
| `serve_spark_<1..6>.png` | 各 128×64 | 放盘时的金色环与小星点，当前程序动画，待替换接入 |
| `crumb_<1..4>.png`、`steam_<1..6>.png` | 各 16×16、96×96 | 咬下食物碎屑、饭菜热气；当前程序粒子/曲线，待替换接入 |

背景不增加桌椅；人物脚/下半身由长桌前景自然遮挡，不用裁切头脸。颁奖使用本人比赛帧/立绘，冠军程序跳跃。原声仅按 `voice.lua` 中本人 manifest 播放；配角 `cheer` 缺轨静默，角色头顶不显示文字。

## 2026-10-23 接入记录

- 已放入 `assets/minigames/`：`grass_counter`、`lemon_room`（场景）、`mushroom_top`、`mushroom_gills`、`garlic`、`lemon_basket`、`order_card`（已有自动替换入口）；`frog_payment`、`kurimanju_chew` 已按尺寸放好，代码尚未使用（栗子馒头三张要齐了再接动作）。
- 退回重画（素材/小游戏/*_不合格2）：`lemon_labelled`、`grass_bag_tied`、`rou_steam_3`（沿用旧图）、`label_outline`、`grass_check`、`noodles`、`kurimanju_watch`、`kurimanju_sigh`。`lemon_blank` 仍等 `lemon_labelled` 合格后成对接入。
- 比赛：吉伊卡哇、海獭坐姿 12 帧（去掉 GPT 多画的桌面带，腮红校准）；加速光效 4 帧。领奖台改用全身立绘。
- 配角：`cast/chiikabu.png`（小甲虫）接入；哥布林取回串图，退回重画。

## 讨伐加强

依据只读的《官方设定调研.md》3.3 和《角色与玩法/角色设定.md》。四种新怪物现用程序后备，旧三种缺图也有后备；不修改现有 PNG。以下怪物文件放入 `assets/` 后重启自动接入，坏图退回程序。透明图建议 256×256，脚底居中，触角、长肢、耳朵及二阶段拳头全部留在画布内，不烘焙文字。程序以目标整体高度绘怪物；角色始终使用 `Buns.CHAR_SCALE`，不得按框单独缩放。

| 文件名 | 外形与动作 |
|---|---|
| `mon_pink_bug.png` | 粉色上下壳／套环，白色圆筒脸、细触角；初始收拢形态，不能只给黄绿虫换肤 |
| `mon_pink_bug_phase2.png` | 同一个体展开黑色长肢，可伸展、缠绕；程序在阶段切换时短暂后撤并长大 |
| `mon_amiabura.png` | 蓝背白腹的圆胖鱼形怪、圆嘴、腹部蓝点、底部细足／触手；程序反击吐粉白网状物 |
| `mon_cream.png` | 淡黄色软团／布丁状大身、头顶红色小饰、放射皱褶嘴；程序反击挤出带彩点的白色奶油状物 |
| `mon_mimic_rabbit.png` | 粉色兔样身、垂耳、颈部黄铃；与主角乌萨奇严格区分 |
| `mon_mimic_rabbit_phase2.png` | 同一个体变大，双手变为巨大黑灰色拳头／轮形物 |

- 主角与同伴助攻直接用本人 `assets/anim/<chiikawa|hachiware|usagi>_attack_<n>.png`；缺动画沿用本人 `ready/strike` 或基础立绘。正面／约15°微侧，不画侧面；手只按攻击动作移动，不挥摆。眼睛保持小黑圆带高光，乌萨奇嘴型遵守已确认规则。
- 海獭当前沿用 `assets/cast/rakko.png` 本人站姿进出场，B1 已撤掉未被手握住的程序线条剑；真实挥剑姿势仍待补。可选 `assets/toubatsu/rakko_attack.png` 已接入，另须在 `weapon_points.lua` 登记剑尖源像素坐标。画布及脸宽必须与该基础立绘校准一致，保留浅米身、白／米白厚领披风、画面左侧额头四尖星、剑；缺图不借三主角脸、不伪造命中星芒。
- 报酬袋复用 `assets/minigames/reward_bag.png`，缺图画普通扎口布袋；下落、弹跳和落地影子由程序生成。受击闪色、后退、反击、击中星芒同样无需新 PNG。
- 两阶段、偶尔助攻、无伤反击和奖励数值均为游戏改编；图鉴一句简介忠实保留原作交战结果，尤其网油困住的是小八且那次失败。首次实际命中即收录，全家共享查看；状态页 R1 进入，B 返回。所有名字、说明和控件文字走 `lang.lua`。
- 角色头顶不显示台词，只播放本人已绑定原声；海獭只尝试 manifest 的 `rakko.hunt_assist`，缺轨静默。图中不得画声音字、名字或对话泡。

## 2026-10-24 接入记录

- 已放入 `assets/minigames/`（审核通过）：`lemon_blank` + `lemon_labelled`（同一只柠檬成对接入，260×160）、`noodles`（180×80，扁椭圆面层）、`grass_check`（160×160，偏蓝绿锯齿叶）——这四张已有自动替换入口；`grass_bag_tied`（180×180）、`label_outline`（120×72 空心虚线）、`rou_steam_3`（消散帧，与 1/2 同画布同底线）已按尺寸放好，代码尚未使用。
- 仍待重画：`kurimanju_watch`、`kurimanju_sigh`。
- 配角：`cast/goblin.png`（哥布林，黑色小眼、细线嘴带小尖牙，不再是吉伊脸）接入。

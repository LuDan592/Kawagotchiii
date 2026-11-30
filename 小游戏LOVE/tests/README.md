# 自由活动与原声回归

2026-11-01 merge-1101：30种默认模式、三语102个模式/日期组合；含全部十路分支、readfix和独立40天balance模式。

2026-10-26 自动试玩扩展（cx_bug）：推荐使用隔离模式和源码外输出目录。

```sh
CHII_RUN_TIMEOUT=1800 python3 小游戏LOVE/tests/run.py --isolated --shots /path/to/tmp_tests/cx_bug/suite
# 更换种子、延长试玩；仍必须通过定向覆盖和 SIGKILL 后独立进程恢复。
CHII_RUN_TIMEOUT=1800 python3 小游戏LOVE/tests/run.py --isolated --modes playbot \
  --playbot-seed 20261026 --playbot-days 60 --stress-seconds 1800 \
  --shots /path/to/tmp_tests/cx_bug/extra
```

`playbot` 默认每语 45 个游玩日，额外通过 `playbot_stress.lua` 跑 900 秒随机输入（15 种入口、30 轮、短连按/不同按键组合/长按/失焦）。
洗澡阻挡、偶遇和长按逻辑均与正式游戏一致；每轮必须正常退出回家并验证存档往返。
重点场景截图为 `stress_*.png`，全量随机输入写入 `random_inputs.csv`。原有 `coverage.txt`、心跳、失败输入轨迹和冷重启日志保留。
`--playbot-days` 最少执行 41 天，`--stress-seconds` 最少执行 600 秒。
全套末尾检查320帧四档表情（乌萨奇双弧/吉伊双眉/小八猫嘴），再只读检查所有 PNG 的解码/透明度/洋红底及编号连续性；稀疏捧手遮挡层按登记检查路径和同画布，结果为 `assets_integrity.txt`。
隔离运行的 scratch、打包副本及子进程临时文件均置于 `--shots` 目录，不写入源码。
修复及重现步骤见 `资料/自动试玩_bug.md`。

在仓库根目录运行（LÖVE 11.5、Python 3、FFmpeg、Pillow）：

```sh
python3 小游戏LOVE/tests/run.py --gif
```

默认依次执行中、日、英的 `life → reload → playbot → outing → daytime → toubatsu → dodge → balance → trio → i18n → roam → anim → home2 → life2 → festival → contest → mp → visits → readfix → minigames → cooking → encounters → outfits → wallet → pantry → logic → ui → audio → sfx → perf → text → layout`。
`reload` 必须紧随同语言的 `life`，同一轮测试共用独立的 `chiikawa_pet_test_<运行器 PID>` 存档（perf 同样沿用运行器独立身份），
长玩紧随life/reload以尽早暴露交叉压力问题，随后功能，耗时的text/layout最后执行；覆盖、帧数和断言保留。随机双人活动与家里短片仅正式游戏默认开启，漫游和 life2 自然触发专项显式开启。
同一个输出目录不要并发运行；`--isolated` 可用独立输出目录同时验收不同 worktree。不会读取或修改日常游戏的 `chiikawa_pet` 存档。
非隔离运行器整轮持有系统临时目录与 `/tmp` 下的 `chiikawa-love-tests.lock` 两把排他锁（兼容各分支旧版运行器），
并等待正在运行的其他 Chiikawa LÖVE 进程／旧版运行器结束。
直接启动 LÖVE 或旧版运行器不持锁，仍需人工避免与测试并行。
直接启动仍使用 `chiikawa_pet_test`（perf 为 `chiikawa_pet_perf`），可用 `CHII_TEST_IDENTITY` 覆盖；运行器独立身份还可避免旧版测试误覆盖本轮存档。

外带食物专项（2026-11-14，`--modes pantry`）：新旧存档空库存、两家柜台分类、个人钱包扣款、共享库存、余额不足和满库存、A+B 取消、吃一份扣一份且不再付钱、吃完隐藏、保存重载。`home2` / `roam` / `sfx` 的食物夹具必须先通过商店购买；自动试玩实际进店补货。

```sh
python3 小游戏LOVE/tests/run.py --modes pantry home2 life reload outing wallet logic ui i18n \
  --isolated --shots "/path/to/tmp/Chiikawa/$(date +%F)/pantry-regression"
```

`CHII_PANTRY_DEMO=1 --modes pantry --languages zh` 录制连续真实输入流程：家中无食物 → 咖啡店买布丁 → 回家吃完。每两帧导出一张，按 30 fps 编码；不录音频。独立动画断言验证龙井茶头套在左右待机/走/跑时都保持左壶嘴、右手柄。
新库存/外带界面的定向布局用 `CHII_LAYOUT_FILTER='^pantry_'`；结果中的零违规只表示所选状态通过，汇总脚本仍拒绝把筛选运行算作全量验收。

逻辑审查专项（`--modes logic`，`CHII_TEST=logic`，2026-11-08）：系统之间互相干扰、状态残留、边界条件的回归用例（见 `tests/logic.lua` 开头）。规则函数同步测，转场/提示条/泡澡特写/22 点作息走真实主循环；每项单独记 OK/FAIL，全部跑完再按有无 FAIL 退出。

原声专项（`--modes voice`，`CHII_TEST=voice`，2026-11-09）：只跑 `tests/voice.lua`——manifest 每个文件存在/登记/有地方播、格式与增益、
每个事件每只 ≥3 句且三语字幕齐、同一事件不放同一文件、洗牌袋单事件 200 次不相邻重复且每轮轮完、跨事件混抽 200 次不相邻重复、
同一 key 连播 200 次不相邻同文件。几秒跑完；roam 模式里也会顺带跑同一套 manifest 核对。

三语文字专项（`--modes text`，`CHII_TEST=text`）：复用布局检查的全部真实场景（标题、暂停/设置、家、地图与各地点、
商店逐件购买、来访、读书/学习/图鉴、四个小游戏各状态、除草、讨伐、节日、完整比赛与颁奖），在每次文字绘制处量字宽，
判定：单行缩到最小字号仍放不下而滚动（截断）、折行后仍超宽、末行只剩 1–2 个字、字体缺字、英文界面混中日文/中文界面混假名、
文字出画面/出面板/互相叠字/被后画的图挡住（全屏暗幕之下和被不透明面板整块盖住的不算）。
另统计 lang.lua 每个键是否真的画出来过；除 `tests/layout/text.lua` 里列明的不显示键外，没画出来也算失败。
`CHII_LAYOUT_GALLERY=1` 时每个场景每个阶段各存一张 `text_*.png` 供人工逐张看。

音频专项：`python3 小游戏LOVE/tests/run.py --modes audio`。它使用真正的 Ogg 解码器和 OpenAL Source，
检查 44.1 kHz 立体声、0.5 秒交叉淡化、比赛／讨伐 1.25 倍、快速切换最多两个流、睡眠 30%、
原声立即压低至 40%／自然结束恢复／不同角色重叠、三路独立静音与实时音量、旧档默认值及保存重载，
并通过真实主循环进入各类场景。`result.txt` 同时记录 Lua 堆和进程 RSS（包括原生音频库，单位 KiB）。
整轮结束后自动运行无窗口、无图片的独立 BGM 内存探针，结果在输出根目录 `audio_memory.txt`；
它不加载音效／原声 PCM，用于区分音乐流与主游戏纹理、系统内存压缩造成的驻留量变化。
没有对应原声素材时以临时静音 Ogg 验证原声混音，夹具不进入 assets 或发布包。
接口和测量范围见 [音频验证.md](音频验证.md)。

`--love` 可指定 LÖVE 可执行文件；`--modes roam --languages zh` 可只跑漫游专项。

## 自动布局检查

```sh
python3 小游戏LOVE/tests/run.py --modes layout
```

默认回归已包含 `layout`，依次跑 zh/ja/en。报告写到**当前 worktree** 的
`测试截图/布局检查/report.md`，不会写入 main 的截图目录。每种语言保存 `layout.json`、
`frames.jsonl` 和每个不同违规的真实 720×480 截图；重复帧的同一问题保留首次截图，全部命中仍留在 JSONL。
直接设置 `CHII_TEST=layout` 启动 LÖVE 也会生成报告，`CHII_LANG` 指定语言。

记录器仅在该测试模式加载，观察真实 `Textures.draw`（覆盖 UI.char、Anim、双人动画和比赛直绘），
以及 UI.text/fit/outlined/panel/notice/front。角色使用 alpha ≥ 0.5 的实际像素边界，
字形用同一个字体实际栅格化后测量；处理镜像、旋转、固定比例、绘制顺序与 scissor。
角色遮挡按不透明源像素的覆盖**并集**计算，超过 15% 失败；另查画面越界、名字被盖、
文字互叠/超框、提示侵入头部保护区。头部保护区为轮廓上方 72%（含长耳），不宣称自动识别眼睛/脸。
只豁免讨伐角色明确的逃跑入场/退场时间段；静止观众不豁免。文字和面板的入场仍须保持在屏内。

覆盖由生产目录生成：新档/继续标题、语言、暂停/设置、三位角色的家中菜单和提示、
每处地图/地点/边界、全部实际上架衣服的真实购买、所有来访与选项/完成态、
读书/学习/图鉴、全部单人及双人活动帧、除草六个位置/结算、四个小游戏的分支、
七种讨伐对象与三位主角（持续到奖励落下）、完整三回合/排名/结算/颁奖、六位冠军和坐姿序列，
以及四个节日和普通日。连续场景每次 draw 均检查，不以一张待机截图替代。
这是一份可复现的有限状态/动画覆盖，不代表穷尽随机数、所有文字数字和无限存档组合；
嵌在背景中的角色/家具语义、眉毛和多余肢体仍由美术体检负责。

调试可用 `CHII_LAYOUT_FILTER='<Lua 模式>'` 或 `CHII_LAYOUT_STATIC=1`；筛选报告会明确标记未完成全量验收。
`CHII_LAYOUT_GALLERY=1` 额外保存每个状态的首帧及末帧，便于人工核验。检查器自测注入透明边距、
20%/10% 遮挡、画外角色、名字遮挡、文字互叠/超框和压头提示，确保规则真的会失败。
多 worktree 同时工作时可用 `--isolated` 跳过进程/锁等待，仍用运行器 PID 独立存档；
不要把这类并发运行的性能耗时当作单进程性能基准。

界面专项：`python3 小游戏LOVE/tests/run.py --modes ui`，或直接设置 `CHII_TEST=ui`。
输出到 `测试截图/界面/<zh|ja|en>/`。实际打开 640×480 窗口，
720×480 逻辑画布以 8/9 比例居中，上下各约 27px 黑边。批量运行同时保存逻辑画布和
`*_screen.png` 实际屏幕截图。覆盖标题待机／新档／继续、淡出淡入、家中图标、语言、
暂停／设置、各地点、喂食、除草、比赛、讨伐、四个轻松小游戏、状态、资格及来访菜单。
断言键盘 Esc/P 与手柄 START 的全局暂停、计时和动画冻结、即时音量 0–10 上下限、
语言与比赛自动吃、首次提示只出现一次／开关／重载，以及先存档再退出。
仍使用同一隔离测试存档，必须和其他专项串行执行。

游戏操作：A（键盘 Z/空格/Enter）从标题开始或继续；START（Esc/P，手柄 Back 亦可）
随时打开全局暂停。↑↓选择，A确认，B或START继续；设置中←→调整、B返回。
三路音量统一存为家庭 `bgm_volume` / `sfx_volume` / `voice_volume`（0–10，默认 7/8/10），
设置菜单经 `Bgm.set_volume` 即时生效；cx2 早期存档的 `settings.bgm/sfx/voice` 自动迁移，新字段优先。
首次提示开关与已读提示保存到 `settings.tips` / `ui_seen`；语言沿用 `lang`，比赛自动吃沿用 `contest_hold`。
BGM 由 `bgm.lua` 流式播放 `assets/bgm/bgm_hitorigotsu_loop.ogg`（标题／选语言用普通速度），暂停和转场中照常淡化。
场景和外出地点切换共 0.25 秒（淡出／淡入各 0.125 秒），转场期间阻止误操作。
最小逻辑字号18px，在640宽屏幕约16px；长单行保持可读字号往返滚动，
系统提示通常按24px字号自动换行；食物首次提示使用18px单行。没有在掌机实物上测屏。
默认输出在 `测试截图/自由活动/<语言>/<模式>/`：

- `result.txt`：断言与计数，失败时记录堆栈并以非零退出码结束。
- `trajectory.csv`：每半秒记录角色脚底位置、状态、累计台词、跑动、喊叫次数。
- `roam_*.png`：家里、地图、各地点、菜单、睡眠、低状态与小游戏截图。
- `gif_*.png`：启用 `--gif` / `CHII_GIF=1` 后，每 6 个逻辑帧捕获一次，各阶段最多 10 秒。

专项先以 8 个固定随机种子、7 个场景各模拟 90 秒，逐帧检查边界、
角色身体间距和选项区域，再跑真实主循环：家里 60 秒、外出地点各 12 秒，
以及菜单冻结、睡眠、低状态、小游戏隔离、三人点名与喂食完成回应。
动画测试使用独立夹具覆盖所有动作的 4／6／8 帧（睡眠 2／4 帧）、缺号停止、三位角色后备素材、
各动作 fps、30／60／144Hz 与不均匀 dt、一次性动作完整结束、淡化、转身、起落形变、进食粒子、
比赛按键推进，以及回合制讨伐所有攻击帧与第18逻辑帧伤害对齐。

流畅度录像可直接运行：

```sh
CHII_TEST=smooth CHII_LANG=zh ~/Applications/love.app/Contents/MacOS/love 小游戏LOVE
```

默认输出到当前仓库 `测试截图/流畅/`，目录自动创建；也可用 `CHII_SHOTS` 指定。
每次 update 固定推进 1/60 秒，完成 draw 后才截图，恰好录 10 秒 / 600 张 `frame_0001.png` 至
`frame_0600.png`。第 6 秒通过家里菜单喂一次包子，检查所有进食帧均已出现在录像中，并只回应一次。
`trajectory.csv` 每帧记录三位角色的地面坐标、包含步态/跳跃/呼吸的屏幕坐标、朝向缩放、形变和动作帧号。
`result.txt` 分别报告地面、屏幕、步行的最大相邻帧位移；断言步行和整段画面均小于 6 px/帧。
完成后自动调用 FFmpeg 输出 `smooth.mp4`（H.264、60 fps、600 帧）。可用 `CHII_FFMPEG` 指定可执行文件。
这是离线确定性录像，编码耗时不参与游戏 dt，不代表掌机实测帧率。

也可以批量运行：`python3 小游戏LOVE/tests/run.py --modes smooth --shots 测试截图/流畅`，
将分别输出到 `<语言>/smooth/`。回归测试与录像共用测试存档，应顺序执行。

可以直接设置 `CHII_TEST=roam`、`CHII_SHOTS=<已存在的输出目录>` 启动 LÖVE。
漫游专项默认以四倍速快进；`CHII_SPEED` 仅影响测试，不改变正常游戏速度。
语音测试优先读取 `CHII_VOICE_FIXTURE`，否则用 FFmpeg 在测试存档临时目录生成静音 OGG。
假 manifest 与复制的声音在测试完成后删除，不写入 `assets`。
静音夹具验证的是文件解码、实际播放、随机变体、同角色互斥、不同角色独立、
坏文件降级及音量配置；不代表已经试听另一个任务提供的真实配音。

打包检查在临时游戏副本加入假 `assets/voice`，执行真正的打包脚本，
再打开内层 `.love` 确认 `roam.lua`、`voice.lua`、manifest、OGG 均在包内，
测试脚本与夹具不会进入发布包。

# 原声接入约定

文件放在 `assets/voice/`，`manifest.lua` 返回普通 Lua 数据表，例如：

```lua
return {
    usagi = {
        yaha = {"usagi_yaha_1.ogg", "usagi_yaha_2.ogg"},
        ura = {"usagi_ura_1.ogg"},
        fun = {"usagi_fun_1.ogg"},
    },
    hachiware = { nantokanare = {"hachiware_nantokanare_1.ogg"} },
    chiikawa = { wa = {"chiikawa_wa_1.ogg"}, un = {"chiikawa_un_1.ogg"} },
}
```

全部 key 与事件对应关系集中在 `lang.lua` 的 `voice.*`、`Lang.voice_events`：
乌萨奇 `yaha/ura/fun/haa/purururu`；
小八 `nantokanare/ne/mitemite/docchi/hum`；
吉伊 `wa/waa/un/iya`（`iya` 预留）。
日语原声不随界面语言切换；角色头顶不显示对白，`hum` 对应无歌词哼唱。
新增语音应同时更新三语文字和事件表。无 manifest、缺文件或坏音频时保持安静。

漫游事件不会打断同角色正在播的句子；点名、喂食完成、比赛结算、讨伐出手、
讨伐成功与惊吓使用优先回应，同角色先停上一句再播。睡觉和进入小游戏会停止相应漫游语音。

# 节日服装（v3）

```sh
python3 小游戏LOVE/tests/run.py --modes festival
# 单独查看某天（日期使用机器本地日历，CHII_DATE 仅覆盖日期判断）：
CHII_TEST=festival CHII_DATE=2026-12-24 CHII_LANG=zh ~/Applications/love.app/Contents/MacOS/love 小游戏LOVE
```

默认测试矩阵增加 `festival`：中、日、英分别跑 10/31、12/24、1/1、7/7、3/15，
截图及 `result.txt`、`love.log` 存在 `测试截图/节日/<语言>/<YYYY-MM-DD>/`。
`--dates YYYY-MM-DD ...` 可指定日期；`--shots` 或单独启动时的 `CHII_SHOTS` 可覆盖输出位置。
旧模式固定用非节日日期 2026-03-15，避免机器当天节日改变回归条件。
全部模式共用测试存档，必须顺序运行。

专项覆盖各节日起止及相邻日期、角色白名单、图片缺失不上架、10 款价格与三语名称、
免费穿衣与购买记录分离、当天返回/重启不重抽、独立每日抽选、跨午夜/跨年/节后恢复、
三只入家台词、睡眠不打扰、真实家里/地图/地点绘制、装饰像素与雪花移动、商店标签、
实际购买/重复换穿不重复扣款和存档重载。每种语言、每个日期输出 7 张真实 draw 后截图。
缺少的服装图用染色原角色图生成临时 PNG，在测试存档里加载后立即删除；这些截图中的
占位服装不代表最终美术，不写入 `assets`，也不进入发布包。

实际游戏的节日衣服只从 `outfits.lua` 里该角色的 `chars` 白名单及已有图片中抽取。
每天每只独立按日期种子抽选，当天重启不重抽；节日福利不改 `owned`、`wear`、`wear_day`。
没有可用节日图片时沿用平时服装。节日款全年可以购买（标签为“节日限定”），
买下后加入平日穿衣池。新图按 `assets/outfit/<chiikawa|hachiware|usagi>_<id>.png` 放入，
下次启动自动接入。非法 `CHII_DATE` 会退回机器本地日期。


# 郎的三人大胃王比赛

```sh
python3 小游戏LOVE/tests/run.py --modes contest
# 直接启动亦自动创建输出目录：
CHII_TEST=contest CHII_LANG=zh ~/Applications/love.app/Contents/MacOS/love 小游戏LOVE
```

比赛截图默认放 `测试截图/比赛/<zh|ja|en>/`，全部使用实际游戏美术。
专项覆盖 12/24 帧及中间缺帧/坏图后备、三位主角 18 个普通对手组合、三档难度、
快速按键与 AI 加速、上菜、缺图绘制、暂停停表、提前退出、同分、逐项计数、颁奖台、
保存重载和单次奖励回调。资源夹具只写入测试存档，断言后立即清理，不用于交付截图。

赛前 ←→ 选择日常/认真/大胃王，↑↓ 切换普通/海獭特邀对手池，A 开赛，B 回家。
三个回合依次为披萨包（6口/1000分）、肉包（8口/2000分）、优格泡芙（10口/5000分）；
各完整20秒，回合间3秒排名插播，READY/GO及暂停不计比赛时间。难度保持每回合20秒，
改变对手口速、停顿/加速持续时间及玩家加速时间。0.8秒内4次按键进入加速，每按吃1.5口，
普通每按1口；按住A舒适模式继续可用。上菜与动作均不锁输入。

日常3Hz基准每回合60次输入，吃完10/7/6份，54000分，27枚换分金币+5枚冠军奖=32枚。
奖励仍为 `floor(TOTAL/2000) + 冠军5`，提前退出没有冠军奖，未吃完的食物不计分。
计分动画及颁奖均播完后A回家；只结算一次，并给当前成员饱腹+10、开心+5。

实机录像（同一测试串行运行，不另开并发测试）：

```sh
CHII_CONTEST_CAPTURE="$(pwd)/测试截图/比赛加强" \
  python3 小游戏LOVE/tests/run.py --modes contest --languages zh
```

输出450张 `frame_0001.png` 起的真图游戏帧，连续15秒、30fps，并由ffmpeg合成 `contest.mp4`。
录像使用真实主循环60Hz逻辑，每隔两帧截图（从第2帧到第900帧，不额外截开赛0帧）；
专项关闭等待垂直同步以加快离线测试，固定逻辑步长和每帧真实绘制均保留；录像前15秒每秒6次输入以展示加速和补菜。

正式资源：`assets/contest/bg_rou.png`、独立 `table.png`、`plate.png`、
`food_<pizzaman|riceball|puff>_<1..4>.png`；坐姿 `<id>_eat_<1..24>.png` 按实际存在帧排序。
缺坐姿退回 `assets/anim/<id>_contest_*.png`，再退回本人立绘；以宽高最小缩放保住头脸，
下半身由桌子前景自然遮住。角色/观众头顶无名字、字幕或加速文字；UI固定在HUD及桌面。
狮萨及欢呼帧的约定详见 `assets/TODO_美术.md`「比赛加强」。缺图均有程序后备。
原声继续经 `voice.lua` 按本人角色播放，配角 `cheer` 无精确绑定时静默。

# 回合制讨伐、成长与图鉴

`python3 小游戏LOVE/tests/run.py --isolated --modes toubatsu dodge --shots /path/to/tmp_tests/cx_rpg/suite` 检查三语。
三只与敌人按速度轮流行动；我方左右选择攻击/技能/道具/撤退、A确认、↓快捷撤退；敌方回合保留拍点防御。
七怪各三招，粉色大虫和拟态兔两阶段。覆盖三档难度、1–40级独立经验、五属性与人格成长、15册书的顺序/上限/独立钱包适配、恢复手册、低等级败北、KO退场、逃跑成功/失败追击及无损撤退。
真实入口验证胜利只付一次、全灭回家/休息并存档，零精力/19点后不能出发。daytime 还验证22点户外自动回家睡、06点自动醒并回满；rpg_schedule覆盖离线与夏令时。
固定种子20,000次核对3%食材书，四种专属食材逐怪验来源/库存/消耗；图鉴显示推荐等级与掉落。
playbot 内 `tests/rpg_balance.lua` 用新档跑40天生产战斗/成长/作息/购买，输出 `rpg_40days.csv`；细节与最终数值见 `资料/讨伐成长平衡.md`。
状态页为属性图标/经验条/已读书格子；原先的状态文字统计和随机助攻界面已退出。
素材缺损仍通过 `toubatsu_art` 后备；受痛/倒下由本人 idle_1 脚本派生，轮廓和嘴型像素不变。

# 配角、旧书摊与轻松小游戏

```sh
python3 小游戏LOVE/tests/run.py --modes visits minigames
# 也支持直接启动；自动建目录：
CHII_TEST=visits CHII_LANG=zh ~/Applications/love.app/Contents/MacOS/love 小游戏LOVE
CHII_TEST=minigames CHII_LANG=ja ~/Applications/love.app/Contents/MacOS/love 小游戏LOVE
```

默认矩阵现已包含这两项。新截图与 `result.txt`、`love.log` 存到
`测试截图/配角/<zh|ja|en>/<visits|minigames>/`，支持 `CHII_SHOTS` 或 `--shots` 覆盖。
所有截图均由真实 draw 后捕获，不把程序占位当作正式美术。原有模式仍共用隔离测试存档并串行运行。

- `visits`：六位配角、七段互动（试衣和回礼分开），条件／起止时段／活跃日间隔、
  每天最多一次主动弹窗、睡眠禁止、时段与跨日清除、首次／当日重复奖励、缺图／坏图降级、
  日常池不含奥德／哥布林／独角仙。实际走家中菜单、旧书摊买教材／翻书、资格页、郎的狮萨、
  休息点、各次来访及存档重载。旧档不把“拔了多少丛草”误算成“做了多少次除草”。
- `minigames`：G1、G2、G5、G3 全部三位主角，错误重试、贴签容差与撤回、三碗配料、
  暂停、取消无扣款、熟了不焦、首次额外奖励与回调只能结算一次。实际走劳动区／郎／休息点菜单，
  由主循环按键完成四局，包含主动展开的「エリアE」回忆卡和存档重载。
- 每个新模式同样执行全部三语 key／格式参数／字体字形检查，以及原有动画审计。

操作与规则：

- 家里 **B** 打开来访与读书菜单；状态页 **A** 进入资格与见闻册。
- 外出地图新增旧书摊、野外休息点。郎保留原来的点面，追加点单体验和狮萨问候。
- 附近有朋友时显示图标，**R1** 会面（键盘 **E**）；**B** 保留外出返回功能。
- G1 先完成全家合计 3 次除草。新记录只统计真正结束且拔过草的工作；原 `stats.weeds` 仍是丛数。
  6 张卡，不限时；←→选类别，A确认，B提示，↓暂停；结算 A 展开可选回忆卡，B 直接领奖。
- G2 ←→移动标签，A贴上，B撤回，↓暂停；6 只结束，第 3 只后可休息，±30 像素内接受。
- G5 每碗先客人点单练习，再在狮萨旁体验放配料，订单卡常驻；←→选，A放入，B撤回。
  共 3 碗，不授予正式打工资格；浓味调料（日语カラメ）不等于辣椒。
- G3 ←→选香菇，A翻一次，熟后A装盘；B演示，↓暂停。3朵，熟了不会焦。
- 暂停菜单 A继续／B离开；完成页 A或B均结算，G1的A先看回忆卡。中途取消不扣物资。

当前游戏奖励：草袋 2 金币＋全家首次 1 金币、开心＋3；贴签 3 金币、开心＋2；
郎现场吃完饱腹＋10、开心＋5；烤香菇饱腹＋8、开心＋3。休息点的“准备香菇”为明确标注的
免费游戏补给，不设新货币或饮酒资格。所有数值、抽选、地点连接与私人串门均为游戏改编。

来访每 45 秒闲置抽选；遵循设备本地时间，仅在游戏打开、全员清醒、没有菜单／进食／小游戏时。
符合时段条件后 65% 抽取；首次外出遇见飞鼠的抽选概率为35%。一天最多主动弹一次，
B“待会儿”保留图标至时段／日期结束，离线错过无惩罚。间隔按打开游戏的不同日期累计。
原声只播 manifest 精确绑定的 `visit_<事件>`，新写台词不套用其他原声；没有对应配音就保持安静。

教材 8 金币、料理书 6 金币，购买后永久放家中；每天首次读书开心＋3，后续仍记次数。
当前照顾的主角独立累计见闻，12 条不同记录发一次游戏纪念贴纸（开心＋5），资格始终显示
吉伊5级、小八5级、乌萨奇2级。见闻来源：两种书、一起读书、劳动窗口、草叶样本、草袋复核、
贴签、贴签休息、点单、配料、老师武器指导、一起休息／烤香菇。

存档仍为 v2：可选家庭 `life` 保存书本、物品、活跃日期、来访、奖励和相册；
成员 `stats.study` 保存阅读／除草工作次数、见闻及贴纸，`stats.weed_jobs` 保存完成除草次数，
`stats.mini_<grass|lemon|rou|grill>` 保存小游戏次数。旧字段及衣物、钱包、比赛记录继续保留。
美术替换文件名和尺寸见 [TODO_美术.md](../assets/TODO_美术.md)。

### 原作习惯活动系统

`CHII_TEST=roam` 额外验证 8 种子 × 9 场景 × 90 秒：三只清醒角色持续参加活动、每只至少 3 种单人活动、每个种子至少 2 次完成的双人活动、五种组合均出现、会合相邻且共用时钟、绝对横向缩放 ≥0.35、路径不越界／不重叠／不进面板。包含饿／困／脏权重、声音惊吓、菜单／睡眠退出和双人合成绘制夹具。

录制真实资源的 20 秒、30 fps 帧序列（600 张）及 `roam.mp4`：

```bash
mkdir -p 测试截图/原作习惯
CHII_TEST=roam CHII_LANG=zh CHII_DATE=2026-03-15 CHII_ROAM_CAPTURE=1 \
  CHII_SHOTS="$PWD/测试截图/原作习惯" \
  "$HOME/Applications/love.app/Contents/MacOS/love" "$PWD/小游戏LOVE"
```

录制模式每张图推进两个 1/60 秒逻辑步，使用正常 `Home.draw`，无占位图；同时输出轨迹 CSV 并检查画面位移／缩放。FFmpeg 自动合成 720×480、30 fps H.264 视频。原声会在游戏运行时播放；PNG／合成视频只记录画面。

# 掌机纹理与性能

`python3 小游戏LOVE/tests/run.py` 默认追加三语 `perf`，仍全部串行；入口使用跨工作树文件锁。旧版本脚本和直接启动LÖVE不使用该锁，仍须等它们结束。
单跑：`python3 小游戏LOVE/tests/run.py --modes perf`，或 `CHII_TEST=perf CHII_LANG=zh ~/Applications/love.app/Contents/MacOS/love 小游戏LOVE`。
默认输出 `测试截图/性能/<语言>/`（直接启动则为性能目录本身），`CHII_SHOTS` 可覆盖。
每场真实 update/draw/present 输出 `frames.csv`，首帧/前60帧/稳定帧分开，含完整三回合比赛；
`metrics.json` 记录启动、`love.graphics.getStats()` 纹理、实际图片缓存数量及 `collectgarbage('count')`。
专项跳过会提前加载夹具/截图的普通审计，最后单独检查缓存；使用 `chiikawa_pet_perf` 测试存档。

`textures.lua` 在开发目录注册PNG时只读24字节IHDR；正式包读取生成的尺寸索引，免去逐图打开header，句柄不持有GPU Image。PNG 必须通过 `Textures.image` / `Textures.draw`，
不能再把句柄直接传给 `love.graphics.draw`；Canvas 和外部原生 Image 仍可直接绘制。
逻辑尺寸始终是源尺寸。动作按使用预读（每渲染帧最多一张），闲置120帧释放；换场两帧后释放未再使用的纹理。
默认64MiB图片 LRU，`CHII_TEXTURE_MB=16` 可压力测试；字体/主Canvas/描边Canvas不计入这个图片上限，统计报告另列总纹理。
单张超过预算时跳过绘制，不允许突破上限；当前所有单图最大仅1.32MiB。

```sh
python3 小游戏LOVE/tools/asset_report.py
python3 小游戏LOVE/tools/measure_baseline.py --ref c9b3060
python3 小游戏LOVE/tools/measure_startup.py --samples 3
bash 小游戏LOVE/打包.sh 版本号 --handheld
bash 小游戏LOVE/打包.sh 版本号 --handheld --texture-scale 0.75
```

统计脚本仅用 Python 标准库读取所有PNG尺寸/文件字节/SHA256，结合已测数据生成 `report.md`。
基线在临时目录用指定历史版本的Lua与只读当前素材测试，不碰日常存档。
`--handheld` 仅在包内对超720×480图等比缩小并优化PNG；`--texture-scale` 显式降低像素分辨率，可能损失细节。
两个可选参数需要 Pillow，默认打包不需要。包内 `asset_sizes.lua` 保留源逻辑尺寸，固定角色比例与脚底/桌面遮挡不变。
源 `assets` 永不改写；正式包不含 tests/tools。现有素材解码49.11MiB，优先用默认原分辨率。

性能模式不把“Mac稳定60fps”当成H700保证；报告列出CPU敏感性估算和未实测边界，实际需在掌机复测。

音效事件专项（也包含在默认三语全量中）：

```sh
python3 工具/make_sfx.py
python3 小游戏LOVE/tests/run.py --modes sfx
```

`CHII_TEST=sfx` 先通过比赛胜负、二阶段回合制讨伐与无损逃跑、四种小游戏、漫游、节日和真实主循环的家里/外出菜单覆盖56个活跃事件（两个旧随机助攻事件只验证解码兼容），每个事件都断言请求数和实际播放数大于零，再测手动播放，防止目录遍历掩盖漏接事件。按事件名排序输出两种计数；服装购买额外检查实际场景与穿衣调用。
所有 `CHII_TEST` 模式隔离操作系统派发的真实键盘/手柄输入，避免同机操作暂停脚本或改变菜单；UI 专项直接调用真实输入回调的验证继续保留。生活流程在进入比赛时断言阶段，超时记录比赛/暂停状态，方便定位。
检查所有 PCM 首尾接零、RMS/峰值、50ms 限流、六路并发峰值上界、前景替换脚步/火苗、设置音量、连击音高、狂按不吞嚼声、小游戏关闭暂停及真正 Ogg/WAV 解码；官方替换/编号变体/损坏回退/立体声满幅截断淡化夹具只写隔离测试存档并清理。
同步场景审计按逻辑时间推进，定期清理硬件播放队列；主循环步骤和专项播放检查仍使用真实 OpenAL Source。测试不代表已在掌机扬声器上试听。
音效清单与接入命名见 `assets/sfx/音效清单.md`。生成器只更新后备目录和注册表/清单，不覆盖官方片段。

# A3 自动试玩机器人

```sh
# 默认测试已包含 playbot；120 秒是下限，必须完成 45 天定向流程和 900 秒随机压力。
python3 小游戏LOVE/tests/run.py --modes playbot
# 每种语言至少20分钟有效游戏模拟；seed与输出可以重放。
python3 小游戏LOVE/tests/run.py --modes playbot --playbot-seconds 1200 --playbot-seed 20261024 \
  --isolated --shots "$PWD/测试截图/自动试玩"
```

`--isolated` 必须提供独立 `--shots`，强制使用本运行器 PID 的存档身份，忽略外部
`CHII_TEST_IDENTITY`，适合多 worktree 同时进行功能回归。性能数据仍应在空闲机器上测量。
所有模式（包括 perf）现在优先使用运行器指定的独立身份；音频内存探针另用 PID 身份。
默认仍保留旧版本兼容锁。

`CHII_TEST=playbot` 每次外层更新推进12个固定60Hz逻辑步、关闭垂直同步，正常进行 draw；
可用 `CHII_PLAYBOT_BATCH` 调整批次。`CHII_PLAYBOT_SECONDS` / `CHII_PLAYBOT_SEED`
对应上面两个参数。暂停、转场、标题／语言选择和切到其他语言的时间不算有效试玩时间。
机器人通过真实 `love.keypressed/keyreleased` 进入菜单、切换角色、完成工作和结算；不直接
把题目设成完成，不注入金币或精力。仅日程专用夹具调整日期／访客排队，报告中明确区分。

覆盖标题／语言、家庭动作、三家轮换、状态／图鉴／资格、暂停及全部设置、七个地点、煮饭与黑暗料理、讨伐木牌、
三次除草解锁、四个轻松小游戏（提示、撤回、暂停、完成、取消）、三种比赛难度、两种对手池、
比赛取消／提前结算、七种怪物／撤退、三人的服装购买／重复换穿／脱衣、节日手动穿搭优先及重载、书籍／读书、七种来访、
四个节日的全部活动日期、起止与邻接日期。随后进行固定种子的随机输入，每 30 秒必须经正常退出路径回家。

每一步检查数值有限且有界、动画帧范围与停滞、音效总声部上限和同类音效不叠播；关键操作
断言场景或状态确实响应，并有超时防止软锁。额外检查零状态恢复、48小时离线补算上限、时钟
回拨、旧档迁移、NaN／Infinity／错误类型／越界存档、序列化状态完整相等和坏主档回退。

检查点冻结游戏状态并连续 60 次 update 核对内存和主档不变，再写出 `checkpoint.ready`。
运行器等待该标记后，对自己的 LÖVE 子进程发送 SIGKILL，再以同一隔离身份
启动全新进程，比较三位角色、钱包、设置、语言、图鉴、学习、衣服、书籍等整个存档，实际走
“继续”及“存档并退出”。断写用不完整 `.tmp` 文件模拟，另测主档截断后回退 `.bak`。
这验证进程强杀和文件恢复；不声称模拟了真实硬件掉电、文件系统缓存丢失或损坏磁盘。

每种语言的 `<shots>/<lang>/playbot/` 包含：

- `result.txt`：完整断言、各项收入／用时／每分钟金币、覆盖计数、有效游戏时间及冷重启结果。
- `coverage.txt`：机器可读取的覆盖列表。
- `heartbeat.txt`：当前阶段／场景／逻辑帧，可在运行中查看。
- `love.log`、`resume.log`：主进程和冷重启日志；失败报告含随机种子和最后80次按键。
- `run_result.txt`、`runner.txt`：独立保留长试玩报告及子进程退出码；重启状态不一致时保存 `restart_expected.lua`／`restart_actual.lua`。

机器人观察程序的动画帧推进，不能替代逐张图片的眉毛、四肢和遮挡检查。
货币收益检查按机器人实际操作用时计，食物与开心奖励单独列出。

# B2 服装与提示回归

```sh
# B2 的三语真实帧布局检查；范围与全游戏 layout 区分记录。
CHII_LAYOUT_GALLERY=1 python3 小游戏LOVE/tests/run.py --modes layout --layout-suite b2 \
  --shots "$PWD/测试截图/B2验收"
# 原有全量矩阵（含 roam 内新增的 B2 行为断言、playbot），共用锁排队。
python3 小游戏LOVE/tests/run.py --shots "$PWD/测试截图/B2全量回归"
```

`tests/b2.lua` 检查每个实际服装素材在进食／睡眠每帧选用的图片、服装活动池抽样、
混装双人动作拦截、走向活动或会合途中换装、强制活动入口、生活菜单旧反馈清除。
B2 layout 覆盖三位角色的睡衣／橡果帽／纹付袴／白圣诞服装，进食起中末及结束后，
自然活动、禁止的五类双人活动、生活菜单连续输入、全局 notice 清理与新反馈保留、
除草首次教程互斥、拉面逐步真实加料及器皿禁入。`CHII_LAYOUT_GALLERY=1` 输出阶段截图。

布局框架来自 cx1 已提交的 `92139fe`（仅测试代码）；`--layout-suite b2` 只检查本任务指定项，
报告标注“B2 指定项”，不代表其他代理负责的来访、比赛、讨伐、站位或 R2 已验收。
不带 `--layout-suite b2` 会运行框架的全范围状态库，供整合分支完成其他修复后复核。

## B1 / R2 语义布局回归

`tests/layout/b1.lua` 补充附近朋友独立站位、失败购买→免费读书/学习的连续输入、所有来访结果、排名入场、并列奖台、主动退出、三位玩家及全部同伴/海獭的进出场、命中帧与四种小游戏状态。

- `UI.textbox` 的每一行字检查真实所属卡片内框；字号最低18px，多行换行。
- 附近来客和帮手/玩家使用不透明像素交叠比例检查，超过15%失败。攻击武器与怪物的接触不算来客站位碰撞。
- 星芒中心对实际绘制图片的源像素武器端点，偏差大于2px失败。
- 同名次奖台必须同高度、同奖牌；记录 `podium_layout`。
- 柠檬结束态禁止靶标及游离标签；香菇实际不透明边界必须位于锅内椭圆；各状态必须绘出对应按键说明，暂停/完成态禁止普通操作文案，空底栏也不能通过。
- `CHII_LAYOUT_FILTER='b1_' CHII_LAYOUT_GALLERY=1` 可单独复核，助攻额外保存第12/18/26/32/40/46帧。正式验收仍跑未筛选全量。
- NPC禁止逐个fit缩放；小游戏实际脚底检查已人工核定的地面范围；中文UI禁止未翻译的假名（保留明确的「エリアE」原作短引）。
- 自测会注入错位星芒、卡片越界、角色重叠、并列奖台错误、空按键说明及浮空地图来客，确认检测器能拒绝这些情况。

多模式同时指定 `--shots` 时，contest/daily/perf/festival/ui/layout 分目录归档，避免不同模式的 `result.txt` 覆盖；单模式路径保持原样。`CHII_LAYOUT_GALLERY=b1` 在未筛选全量检查中只额外保存 B1 证据图。

## 集成验收与实包

`perf` 覆盖50个真实场景，含回合讨伐、属性页、古本屋、衣柜、四档放大心情、家里互动、夜晚宴会、新料理图鉴和联机入口。

`wallet` 包含真实磁盘新v3保存重载、原始v2文本迁移并重存v3，核对钱包只平分一次以及衣服、个人RPG书和材料库存保留。

```sh
CHII_RUN_TIMEOUT=1800 python3 小游戏LOVE/tests/run.py --isolated --shots /path/to/tmp_tests/m1101
CHII_PACKAGE_OUT=/path/to/tmp_tests/m1101/packages bash 小游戏LOVE/打包.sh m1101 --handheld --texture-scale 0.75
python3 小游戏LOVE/tests/package_runtime.py --package /path/to/tmp_tests/m1101/packages/Chiikawa养成_PortMaster_vm1101.zip --output /path/to/tmp_tests/m1101/packed
```

实包审计核对源码一致、所有PNG递归缩图像素、原图不变和逻辑尺寸；只在审计副本加入测试Lua，正式包不带测试。

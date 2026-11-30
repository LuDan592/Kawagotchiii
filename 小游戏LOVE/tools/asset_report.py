#!/usr/bin/env python3
"""PNG IHDR inventory (stdlib only); optional measured LÖVE/packaging performance report."""
import argparse
import csv
import hashlib
import json
import platform
import struct
from collections import defaultdict
from datetime import datetime
from pathlib import Path
from zipfile import ZipFile

MIB = 1024 ** 2

def inventory(game):
    rows = []
    for path in sorted((game / 'assets').rglob('*.png')):
        with path.open('rb') as f: header = f.read(24)
        if header[:8] != b'\x89PNG\r\n\x1a\n' or header[12:16] != b'IHDR':
            raise ValueError(f'Invalid PNG header: {path}')
        width, height = struct.unpack('>II', header[16:24])
        rows.append(dict(path=path.relative_to(game).as_posix(), width=width, height=height,
                         rgba_bytes=width*height*4, file_bytes=path.stat().st_size,
                         sha256=hashlib.sha256(path.read_bytes()).hexdigest()))
    return rows


def report(game, out):
    rows = inventory(game)
    groups = defaultdict(lambda: dict(count=0, rgba_bytes=0, file_bytes=0))
    for r in rows:
        group = '/'.join(r['path'].split('/')[:-1])
        groups[group]['count'] += 1
        for field in ('rgba_bytes', 'file_bytes'): groups[group][field] += r[field]
    totals = dict(count=len(rows), rgba_bytes=sum(r['rgba_bytes'] for r in rows), file_bytes=sum(r['file_bytes'] for r in rows))
    out.mkdir(parents=True, exist_ok=True)
    (out/'inventory.json').write_text(json.dumps(dict(totals=totals, groups=groups, images=rows), ensure_ascii=False, indent=2)+'\n')
    with (out/'assets.csv').open('w') as f:
        writer=csv.DictWriter(f, fieldnames=rows[0].keys()); writer.writeheader(); writer.writerows(rows)
    baseline = json.loads((out/'baseline.json').read_text()) if (out/'baseline.json').exists() else None
    paths = sorted(out.glob('*/metrics.json'))
    if (out/'metrics.json').exists(): paths.append(out/'metrics.json')
    runs = [(p.parent.name if p.parent != out else 'direct',json.loads(p.read_text())) for p in paths]
    text = ['# 掌机性能与内存报告', '', f'生成：{datetime.now().astimezone().isoformat(timespec="seconds")}。工作区：`{game.parent}`。',
            f'测试主机：{platform.platform()} / {runs[0][1]["renderer"]["device"] if runs else "见 metrics.json"}；目标：RG34XX / H700 四核 A53 1.5GHz / G31 MP2 / 1GB / 720×480。硬件规格核对：[Anbernic 官方](https://anbernic.com/products/rg34xx)。',
            '', '## 素材与统计口径', '',
            f'共 **{totals["count"]} 张 PNG**，按无 mipmap RGBA8 `宽×高×4` 解码为 **{totals["rgba_bytes"]/MIB:.2f} MiB**；PNG 文件合计 **{totals["file_bytes"]/MIB:.2f} MiB**。',
            '这不是全部进程内存。纹理、Lua 堆、字体/Canvas、声音解码、驱动及引擎本体分别占用内存；`collectgarbage("count")` 只代表 Lua 堆。PNG 压缩只减磁盘/I/O，不减纹理内存。',
            '', '| 目录 | PNG 数 | RGBA8 MiB | 文件 MiB |','|---|---:|---:|---:|']
    for group, g in sorted(groups.items()): text.append(f'| {group} | {g["count"]} | {g["rgba_bytes"]/MIB:.2f} | {g["file_bytes"]/MIB:.2f} |')
    text += ['', '逐图尺寸、字节、SHA-256 见 `assets.csv`、`inventory.json`。所有源 PNG 保持原样。', '', 'LÖVE 11.5 的 Image 会保留源 ImageData，所以PNG像素还可能同时占用原生CPU内存；这部分不会计入Lua堆。图片资源预算宜按GPU缓存＋约同量解码像素估计：64MiB纹理上限对应约128MiB两份像素预算，再另留字体、Canvas、音频及驱动空间。[Image源码](https://github.com/love2d/love/blob/11.5/src/modules/graphics/Image.cpp#L33)', '另按11.5源码核对：字体使用无源ImageData的内部Image，而OpenGL内存计数累加源像素大小，因此这类字体纹理会被getStats.texturememory漏算；本文不把该数字称为完整GPU/进程内存。[Font源码](https://github.com/love2d/love/blob/11.5/src/modules/graphics/Font.cpp#L152)、[内存计数源码](https://github.com/love2d/love/blob/11.5/src/modules/graphics/opengl/Image.cpp#L240)', '', '## 启动与运行内存', '']
    if baseline:
        text += [f'改造前独立副本基线（跳过测试审计，首次进入家里）：`love.load` **{baseline["load_ms"]:.2f} ms**，首个家里画面提交 **{baseline["first_home_ms"]:.2f} ms**；实际创建 **{baseline["new_images"]} 张图片**，重复路径计入创建次数，解码 **{baseline["decoded_bytes"]/MIB:.2f} MiB**；`getStats` **{baseline["texture_bytes"]/MIB:.2f} MiB**；GC 后 Lua **{baseline["lua_kib"]/1024:.2f} MiB**。',
                 '基线脚本只在临时副本追加计数器和首帧测量，不读取正式存档、不修改工作区；数据见 `baseline.json`。基线首帧不含 present，新版另记含 present 的首帧，因此不是完全相同的边界。', '']
    text += ['| 运行 | load ms | 首家帧 ms（含 present） | 首家图片/纹理 MiB | 稳态家纹理 MiB | 全程峰值纹理 MiB | 峰值 Lua MiB |', '|---|---:|---:|---:|---:|---:|---:|']
    for name,d in runs:
        s=d['first_home'];text.append(f'| {name} | {d["load_ms"]:.2f} | {d["first_home_ms"]:.2f} | {s["resident"]} / {s["texture_bytes"]/MIB:.2f} | {d["home_settled"]["texture_bytes"]/MIB:.2f} | {d["peak_texture_bytes"]/MIB:.2f} | {d["peak_lua_kib"]/1024:.2f} |')
    text += ['', '“首家图片”是图片缓存实际上传数；纹理 MiB 来自 `love.graphics.getStats().texturememory`，是引擎所报告的Image/Canvas估计值，并非完整显存。Lua 数值含性能记录器开销；各 metrics.json 的 final.lua_kib 是退出测量时完整 GC 后的堆。原始 `images` 与 GC 数值完整保存在各语言 `metrics.json`。',
             '启动时间从 main.lua 首行起算，包含 require、资源目录/IHDR 扫描、字体/声音初始化和场景创建；不包含 OS 创建进程、LÖVE 初始化窗口之前的耗时，也不是清空系统文件缓存的冷盘测试。',
             '', '## 帧时间', '',
             '每个场景走真实 update/draw/present；固定 1/60 秒逻辑、vsync=0、不用截图耗时充当帧时间。每场至少 180 帧，家里 360 帧，完整比赛 4400 帧（三回合、排名、颁奖）。前 60 帧标为加载/预热，之后为稳定样本；全程最大值仍包含切场与解码。',
             'frame_ms 包含 update、绘制提交、缓存预读和 present；CSV 另列 work_ms 与 present_ms。不含默认循环的1ms休眠与update之前的事件泵；异步 GPU 的全部执行耗时不能由 CPU 提交时间精确反推；系统调度/显示驱动也可能产生离群值。',
             '', '| 语言 / 场景 | 全部帧最大 ms | 稳态均值 ms | 稳态 P95 ms | 稳态最大 ms | 退出纹理 MiB |', '|---|---:|---:|---:|---:|---:|']
    worst=0; steady_worst=0; p95=0; work_means=[]; spike_rows=[]; frame_count=0; slow_count=0
    for name,d in runs:
        for scene,v in sorted(d['scenes'].items()):
            a,s=v['all'],v['steady'];worst=max(worst,a['max_ms']);steady_worst=max(steady_worst,s['max_ms']);p95=max(p95,s['p95_ms'])
            text.append(f'| {name} / {scene} | {a["max_ms"]:.3f} | {s["mean_ms"]:.3f} | {s["p95_ms"]:.3f} | {s["max_ms"]:.3f} | {v["exit"]["texture_bytes"]/MIB:.2f} |')
        csvpath=(out if name=='direct' else out/name)/'frames.csv'
        if csvpath.exists():
            with csvpath.open() as f:
                byscene=defaultdict(list)
                previous_loads=0
                for r in csv.DictReader(f):
                    frame_count+=1
                    if float(r['frame_ms'])>20: slow_count+=1
                    spike_rows.append((float(r['frame_ms']),name,r['scene'],r['frame'],float(r['work_ms']),float(r['present_ms']),int(r['loads'])-previous_loads))
                    previous_loads=int(r['loads'])
                    if r['phase']=='steady': byscene[r['scene']].append(float(r['work_ms']))
                work_means.extend(sum(v)/len(v) for v in byscene.values())
    if runs:
        text += ['', f'全程最差 **{worst:.3f} ms**，稳定帧最差 **{steady_worst:.3f} ms**，最慢场景稳定 P95 **{p95:.3f} ms**。Mac 全部帧 `<20ms` 目标：**{"达到" if worst<20 else "未完全达到（保留全部离群值，不能声称最差达标）"}**。60fps 每帧预算为 16.67ms。', '']
    if frame_count:
        text += [f'超过20ms的帧：**{slow_count}/{frame_count}（{slow_count/frame_count*100:.2f}%）**。最慢帧分解如下（新增图片为0即该帧没有新的PNG纹理上传）：', '', '| 语言/场景/帧 | 总 ms | work ms | present ms | 新增图片 |', '|---|---:|---:|---:|---:|']
        for total,language,scene,frame,work,present,loads in sorted(spike_rows,reverse=True)[:10]:
            text.append(f'| {language}/{scene}/{frame} | {total:.3f} | {work:.3f} | {present:.3f} | {loads} |')
        text += ['','这些墙钟尖峰包含系统调度与显示提交等待；有些发生在无新增纹理上传的帧，因此不能把全部尖峰归因于PNG解码。未拿到GPU时间戳/系统追踪，不进一步猜定具体驱动原因。','']
    comparison=out/'startup-comparison.json'
    if comparison.exists():
        startup=json.loads(comparison.read_text()); med=startup['medians']
        text += ['## 交替启动复测', '', f"同机交替运行原版/按需版各{len(startup['baseline'])}次，使用相同源素材；中位 load 时间：原版 **{med['baseline']['load_ms']:.2f} ms**，按需版 **{med['lazy']['load_ms']:.2f} ms**。逐次原始值见 startup-comparison.json。", f"首家帧中位：原版 **{med['baseline']['first_home_ms']:.2f} ms**（提交结束），按需版 **{med['lazy']['first_home_ms']:.2f} ms**（含present）；这两个首帧边界不同，不据此精确计算加速百分比。", '']
    packed_boot=out/'startup-samples/packed-original/metrics.json'
    if packed_boot.exists():
        boot_sample=json.loads(packed_boot.read_text())
        text += [f'默认原图正式包（含尺寸索引）另外做了一次实际LÖVE启动：load **{boot_sample["load_ms"]:.2f} ms**，首家帧 **{boot_sample["first_home_ms"]:.2f} ms**；单样本，不与交替复测中位数混算。', '']
    text += ['## H700 估算与边界', '',
             '没有 RG34XX 真机读数。不能把四核总算力直接用于 Lua 主线程，也不能由 Apple GPU 的 present 时间推算 G31。以 Mac 稳态 update+draw 提交工作时间的 **6–12 倍**作保守情景敏感性分析（人工假设、未校准，非芯片跑分换算）。work_ms是墙钟时间，含调度/绘制提交等待，并非纯CPU硬件计数，因此这里是压力情景，不是掌机帧率预测。']
    if work_means:
        m=max(work_means);text += [f'最慢场景的平均 work_ms={m:.3f}，对应 CPU 情景约 **{m*6:.2f}–{m*12:.2f} ms/帧**，此外还须支付 G31 绘制/提交、音频、SD I/O。该范围只用于判断是否有预算，不保证 60fps。']
    if comparison.exists():
        boot=med['lazy']['load_ms']
        text += [f'将按需版初始化墙钟中位数也作6–12倍情景缩放，得到 **{boot*6/1000:.2f}–{boot*12/1000:.2f}秒**；这不是完整开机预测，SD读取、LÖVE/驱动建窗启动不在此估算内。']
    text += ['纹理缓存默认 **64 MiB**（`CHII_TEXTURE_MB` 可调，最小2），与引擎字体/Canvas 内存分开限额；现有描边 Canvas 另限8 MiB。入场首次使用同步加载当前图，每帧最多预读一张动作帧；单张解码不可打断，慢 SD 卡仍可能产生入场停顿。',
             '切换场景两帧后释放未再使用的图片；动作连续120帧未用即释放；达到上限即按最近使用顺序淘汰。稳定句柄不保存 GPU 引用，动画淡入前一帧和服装引用可在淘汰后安全重载。缺文件/坏 header 使用现有程序后备，损坏像素流不崩溃。',
             '', '## 包体与可选打包', '', '| 文件 | 外层 ZIP MiB | 内层 .love MiB | PNG 解码 MiB |', '|---|---:|---:|---:|']
    for path in sorted((game.parent/'ROM').glob('*vperf*.zip')):
        import io
        with ZipFile(path) as outer:
            data=outer.read('chiikawa/chiikawa.love')
            with ZipFile(io.BytesIO(data)) as inner:
                pixels=0
                for n in inner.namelist():
                    if n.endswith('.png'):
                        h=inner.read(n)[:24];w,v=struct.unpack('>II',h[16:24]);pixels+=w*v*4
        text.append(f'| {path.name} | {path.stat().st_size/MIB:.2f} | {len(data)/MIB:.2f} | {pixels/MIB:.2f} |')
    text += ['', f'默认保留源分辨率；当前{totals["rgba_bytes"]/MIB:.2f}MiB，无需强制牺牲脸部细节。',
             '```sh', 'bash 小游戏LOVE/打包.sh perf', 'bash 小游戏LOVE/打包.sh perf-handheld --handheld',
             'bash 小游戏LOVE/打包.sh perf-075 --handheld --texture-scale 0.75', '```',
             '`--handheld` 对超过720×480的未来素材等比缩小，并优化PNG编码；现有素材若未超尺寸则只优化编码。`--texture-scale 0.75` 是显式降低分辨率的备用档，可能损失五官细节，不默认推荐。两个选项依赖 Pillow；默认打包只用 Python 标准库。',
             '所有正式包都生成 `asset_sizes.lua`（原逻辑尺寸＋包内像素尺寸），启动直接查表，免去逐图打开PNG header；绘制时补偿像素倍率，固定 `Buns.CHAR_SCALE`、脚底锚点和遮挡坐标不变；无裁剪，不改 assets。测试脚本/夹具不进正式包。',
             '', '## 复现与验证', '', '```sh', 'python3 小游戏LOVE/tests/run.py',
             'python3 小游戏LOVE/tests/run.py --modes perf', 'python3 小游戏LOVE/tools/asset_report.py', '```',
             '`CHII_TEST=perf` 也可直接启动 LÖVE；默认写本目录，`CHII_SHOTS` 可覆盖。测试需串行；perf 使用独立的 chiikawa_pet_perf 存档，不污染玩家存档。',
             '新增缓存断言覆盖：注册不上传、同图复用、LRU、硬上限、重载、换场释放、闲置释放、缺图/损坏文件。包体验证覆盖源PNG哈希不变、尺寸缩减、逻辑尺寸清单、测试文件排除。',
             '具体执行结果与最后验证状态见 `validation.txt`；原始帧数据、日志和实渲截图留在各语言子目录。']
    (out/'report.md').write_text('\n'.join(text)+'\n')
    print(f'{len(rows)} PNG / {totals["rgba_bytes"]/MIB:.2f} MiB RGBA8; report: {out/"report.md"}')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--game',type=Path,default=Path(__file__).resolve().parents[1])
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    report(args.game.resolve(),args.output or args.game.resolve().parents[1]/'Chiikawa/测试截图/性能')

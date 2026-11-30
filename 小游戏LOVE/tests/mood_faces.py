#!/usr/bin/env python3
"""核对四档 idle/walk 全帧：乌萨奇完整双弧、吉伊双短眉、小八自己的猫嘴。"""
import importlib.util, math
from pathlib import Path
from PIL import Image
ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('mood_tool', ROOT / '工具/life2_心情.py')
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
checked = 0
for ch in ('chiikawa', 'hachiware', 'usagi'):
    for act in ('idle', 'walk'):
        for i, filename in enumerate(m.seq(ch, act), 1):
            source = Image.open(filename).convert('RGBA')
            eyes, ex, ey, hw = m.info(source)
            for tier in ('happy', 'ok', 'low', 'sad'):
                target = source if tier == 'ok' else Image.open(m.OUT / f'{ch}_{tier}_{act}_{i}.png').convert('RGBA')
                assert target.size == source.size
                if tier in ('low', 'sad') and ch != 'usagi' and m.has_gpt_face(ch, tier):
                    # GPT 表情头（11-03）：只换腮红之间的五官区，区外身体、描边、蓝毛一个像素不动
                    (lx, ly), (rx, ry) = m.blush_centres(source); d = rx - lx; cx, cy = (lx + rx) / 2, (ly + ry) / 2
                    box = (int(cx - 0.62 * d) - 1, int(cy - 0.62 * d) - 1, int(cx + 0.62 * d) + 2, int(cy + 0.62 * d) + 2)
                    sp, tp = source.load(), target.load()
                    outside = [(x, y) for y in range(source.height) for x in range(source.width) if not (box[0] <= x < box[2] and box[1] <= y < box[3])]
                    assert all(sp[x, y] == tp[x, y] for x, y in outside), (ch, tier, act, i, 'body changed outside face')
                    changed = sum(1 for y in range(box[1], box[3]) for x in range(box[0], box[2]) if 0 <= x < source.width and 0 <= y < source.height and sp[x, y] != tp[x, y])
                    assert changed >= 40, (ch, tier, act, i, 'expression face applied')
                    checked += 1
                    continue
                if ch == 'usagi':
                    for block in m.usagi_arcs(source, eyes, hw):
                        # 从源图完整额弧取像素，含抗锯齿边；缺半条也会失败。
                        x0, y0, x1, y1 = block['box']
                        box = (x0 - 1, y0 - 1, x1 + 2, y1 + 2)
                        assert target.crop(box).tobytes() == source.crop(box).tobytes(), (ch, tier, act, i, 'arc changed')
                elif ch == 'chiikawa':
                    brows = m.brows_of(target, eyes, ex, hw)
                    assert len(brows) == 2 and all(sum(c['n'] for c in blocks) >= 9 for _, blocks in brows), (ch, tier, act, i, 'two short brows')
                else:
                    # 开心/普通保留本人猫嘴；低落/很难过均取本人 queasy 闭猫嘴，不能换通用波浪嘴。
                    if tier in ('happy', 'ok'):
                        box = m.mouth_box(ex, ey, hw)
                        assert target.crop(box).tobytes() == source.crop(box).tobytes(), (ch, tier, act, i, 'cat mouth changed')
                    else:
                        donor, dx, dy, dhw = m.donor('cooking/hachiware_queasy.png')
                        x0, y0, x1, y1 = m.mouth_box(dx, dy, dhw)
                        points = [(x, y) for y in range(y0, y1 - int(dhw * .04)) for x in range(x0, x1)
                                  if abs(x - dx) <= dhw * .115 and y >= dy + dhw * .085 and m.dark(donor.getpixel((x, y)))]
                        assert len(points) >= 12
                        ox, oy = math.floor(ex - dx + .5), math.floor(ey - dy + .5)   # 和 paste_mouth 同一个整体平移
                        assert all(m.dark(target.getpixel((x + ox, y + oy))) for x, y in points), (ch, tier, act, i, 'closed cat mouth')
                checked += 1
print(f'PASS 四档表情 {checked} 帧：乌萨奇完整双弧、吉伊双短眉、小八猫嘴、吉伊小八低落/难过表情头只换五官')

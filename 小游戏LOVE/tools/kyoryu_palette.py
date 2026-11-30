#!/usr/bin/env python3
"""恐龙装三只统一色：吉伊/小八/乌萨奇的绿、红、肚皮米色映射到同一套调色板。
  apply   把三张站立图和全部动作帧映射到统一色（只换颜色，不动位置/形状/描边/五官）
  check   检查三只的主绿/红/肚皮色是否一致（容差 3）
"""
import colorsys
import sys
from collections import Counter
from pathlib import Path
import numpy as np
from PIL import Image

ASSETS = Path(__file__).resolve().parent.parent / 'assets'
CHARS = ['chiikawa', 'hachiware', 'usagi']
# 统一调色板：基准是小八的色阶结构，绿色色相向官方毛绒略偏冷（约 104 度）
PALETTE = {'green': (128, 214, 96), 'red': (238, 70, 70), 'belly': (252, 228, 184)}
BELLY_FROM = 0.62   # 乌萨奇脸是奶油色，只有画面下部 62% 以后的米色才算肚皮


def _hsv(p):
    h, s, v = colorsys.rgb_to_hsv(p[0] / 255, p[1] / 255, p[2] / 255)
    return h * 360, s, v


def cls(p, y, H, belly_only_low):
    h, s, v = _hsv(p)
    if v < 0.25:
        return None
    if 60 <= h <= 160 and s > 0.30:
        return 'green'
    if (h <= 14 or h >= 345) and s > 0.50:
        return 'red'
    if 25 <= h <= 55 and s > 0.12 and (not belly_only_low or y >= BELLY_FROM * H):
        return 'belly'
    return None


def sources(c):
    """从该角色的站立图取三个主色(出现最多的)。"""
    a = np.array(Image.open(ASSETS / 'outfit' / f'{c}_kyoryu.png').convert('RGBA'))
    H = a.shape[0]
    cnt = {k: Counter() for k in PALETTE}
    for y in range(H):
        for x in range(a.shape[1]):
            p = a[y, x]
            if p[3] > 200:
                k = cls(p, y, H, c == 'usagi')
                if k:
                    cnt[k][tuple(int(v) for v in p[:3])] += 1
    return {k: cnt[k].most_common(1)[0][0] for k in PALETTE}


def remap(a, c, src):
    b = a.copy()
    H = a.shape[0]
    for y in range(H):
        for x in range(a.shape[1]):
            p = a[y, x]
            if p[3] < 30:
                continue
            k = cls(p, y, H, c == 'usagi')
            if not k:
                continue
            s = np.array(src[k], float)
            t = np.array(PALETTE[k], float)
            q = p[:3].astype(float)
            if q.max() <= s.max() + 1 and (q <= s + 1).all():       # 与黑混：按比例
                out = q * t / s
            else:                                                     # 与白混：按白占比
                w = float(np.clip(np.mean((q - s) / (255 - s + 1e-6)), 0, 1))
                out = t + (255 - t) * w
            b[y, x, :3] = np.clip(np.round(out), 0, 255)
    return b


def files(c):
    return [ASSETS / 'outfit' / f'{c}_kyoryu.png'] + sorted((ASSETS / 'anim' / 'outfit').glob(f'{c}_kyoryu_*.png'))


def apply():
    for c in CHARS:
        src = sources(c)
        print(c, src)
        for f in files(c):
            a = np.array(Image.open(f).convert('RGBA'))
            Image.fromarray(remap(a, c, src)).save(f)


def check(tol=3):
    bad = []
    for c in CHARS:
        s = sources(c)
        for k, want in PALETTE.items():
            if any(abs(s[k][i] - want[i]) > tol for i in range(3)):
                bad.append((c, k, s[k], want))
    return bad


if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == 'apply':
        apply()
    else:
        bad = check()
        if bad:
            print('恐龙装三只色值不一致：', bad)
            sys.exit(1)
        print('恐龙装统一色检查通过：', {c: sources(c) for c in CHARS})

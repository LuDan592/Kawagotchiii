#!/usr/bin/env python3
"""只读鼓腮方向检查；不修改角色像素。嘴部近照仅供人工验收。"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from PIL import Image

import hachi_face_check as F


def curvature(mask):
    ys, xs = np.nonzero(mask)
    if not len(xs):
        raise ValueError('未找到括号黑像素')
    lo, hi = int(ys.min()), int(ys.max()) + 1
    band = max(1, (hi - lo) // 3)
    middle = (ys >= lo + band) & (ys < hi - band)
    ends = (ys < lo + band) | (ys >= hi - band)
    if not middle.any() or not ends.any():
        raise ValueError('括号高度不足，不能判断弧向')
    center_x, ends_x = float(xs[middle].mean()), float(xs[ends].mean())
    return dict(middle_black_centroid_x=center_x, ends_black_centroid_x=ends_x,
                middle_minus_ends=center_x-ends_x,
                direction=')' if center_x > ends_x else '(' if center_x < ends_x else '无法判定',
                bbox=[int(xs.min()), lo, int(xs.max())+1, hi])


def inspect(path, required=False, connected_reference=False):
    a = F.read(path)
    g = F.extract(path, reference=True, allow_blink=True)['geometry']
    es = F.eyes(a, allow_blink=True)
    mx = sum(e['x'] for e in es)/2
    gap = es[1]['x']-es[0]['x']
    mouth = g['mouth']
    dark = (a[..., 3] > 128) & (a[..., :3].max(2) < 90)
    parts = F.pieces(dark)
    sides = {}
    for side in ('left', 'right'):
        eligible = []
        for p in parts:
            x0, y0, x1, y1 = p['box']
            outside = x1 <= mouth[0] if side == 'left' else x0 >= mouth[2]
            if (outside and abs(p['x']-mx) < gap*.68 and p['h'] >= max(4, gap*.18)
                    and p['h'] >= 1.5*p['w'] and p['w'] <= gap*.3
                    # 短ω的括号可高于中央弧4px；按眼距定位，不能凭固定2px漏掉真实短括号。
                    and mouth[1]-gap*.25 <= y0 <= mouth[3]+gap*.15
                    and y1 <= mouth[3]+gap*.5):
                eligible.append(p)
        if eligible:
            p = min(eligible, key=lambda p: abs(p['x']-mx))
            sides[side] = curvature(p['mask'])
        elif required and connected_reference:
            # 旧原定嘴的括号可能与中央短横连通；只量原像素外侧短弧。
            x0, y0, x1, y1 = mouth
            width = max(2, round((x1-x0)*.22))
            mask = np.zeros_like(dark)
            sl = slice(x0, x0+width) if side == 'left' else slice(x1-width, x1)
            mask[y0:y1, sl] = dark[y0:y1, sl]
            sides[side] = curvature(mask)
    expected = {'left': ')', 'right': '('}
    reasons = []
    if required or sides:
        for side, direction in expected.items():
            if side not in sides:
                reasons.append(side+'侧鼓腮括号未可靠分离')
            elif sides[side]['direction'] != direction:
                reasons.append(side+'侧应为'+direction+'，实际为'+sides[side]['direction'])
    return dict(path=str(path), sha256=hashlib.sha256(Path(path).read_bytes()).hexdigest(),
                checker_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
                required=required, sides=sides, passed=not reasons, reasons=reasons,
                mouth_bbox=mouth, eye_gap=gap,
                policy='cheek lines must be ")ω(" — left side ")" and right side "(", NOT "(ω)"')


def check(candidate, reference=None, required=False, zoom=None):
    result = inspect(candidate, required)
    if reference:
        old = inspect(reference, required, connected_reference=True)
        result['reference'] = old
        if not old['passed']:
            result['reasons'].append('旧同号括号未可靠核实')
        if required and {k:v['direction'] for k,v in result['sides'].items()} != {
                k:v['direction'] for k,v in old['sides'].items()}:
            result['reasons'].append('鼓腮方向与旧同号不一致')
    if zoom:
        g = F.extract(candidate, reference=True, allow_blink=True)['geometry']
        im = Image.open(candidate).convert('RGBA')
        mx = sum(e[0] for e in g['eyes'])/2
        gap = result['eye_gap']
        box = [max(0, int(mx-gap*.85)), max(0, result['mouth_bbox'][1]-3),
               min(im.width, int(mx+gap*.85)+1),
               min(im.height, max(result['mouth_bbox'][3], (g['lip'] or [0]*4)[3])+5)]
        part = im.crop(box)
        out = Path(zoom)
        out.parent.mkdir(parents=True, exist_ok=True)
        part.resize((part.width*8, part.height*8), Image.Resampling.NEAREST).save(out)
        result.update(zoom=str(out), zoom_scale=8, zoom_crop_box=box)
    result['passed'] = not result['reasons']
    return result


if __name__ == '__main__':
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('candidate', type=Path)
    ap.add_argument('--reference', type=Path)
    ap.add_argument('--required', action='store_true')
    ap.add_argument('--zoom', type=Path)
    ap.add_argument('--output', type=Path)
    args = ap.parse_args()
    r = check(args.candidate, args.reference, args.required, args.zoom)
    if args.output:
        args.output.write_text(json.dumps(r, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps(r, ensure_ascii=False, indent=2))
    raise SystemExit(0 if r['passed'] else 1)

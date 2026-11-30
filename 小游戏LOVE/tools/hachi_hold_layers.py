#!/usr/bin/env python3
"""从已人工审过的捧手帧原样切出两只圆掌；不画图，不修改人物帧。

打印此八帧的食物锚点。前景层只包含原帧手区的原像素，不含任何五官。
"""
from pathlib import Path
import numpy as np
from PIL import Image
from scipy import ndimage as nd
import hachi_face_check as F


def cut(path, *, palm_depth=1.6, min_palm_fill=0.0, colored_cuff=False, exclude_face=False):
    """衣服手位可更低；填充率只筛选裁切对象，绝不修改原人物像素。"""
    assert palm_depth > 0 and 0 <= min_palm_fill <= 1
    a = F.read(path)
    h, w = a.shape[:2]
    face = F.extract(path, reference=True)
    left, right = F.eyes(a)
    mx, my = (left['x']+right['x'])/2, (left['y']+right['y'])/2
    gap = right['x']-left['x']
    mouth = face['geometry']['mouth']
    lip = face['geometry']['lip']
    white = (a[..., 3] > 128) & (a[..., :3].min(2) > 185)
    palms = [p for p in F.pieces(white)
             if 4 <= p['w'] <= gap*.6 and 4 <= p['h'] <= gap*.6 and p['area'] >= 8
             and p['area']/(p['w']*p['h']) >= min_palm_fill
             and gap*.2 < abs(p['x']-mx) < gap and my+gap*.45 < p['y'] < my+gap*palm_depth]
    if len(palms) > 2:
        # 采茶服的小白花会进入胸前区域。只有两颗白圆掌显著大于
        # 其余白色花纹时才选它们；有歧义就停下，不能切出额外手。
        ranked = sorted(palms, key=lambda p: p['area'], reverse=True)
        assert ranked[1]['area'] > 3*ranked[2]['area'], f'{path}: 圆掌与白花纹无法可靠区分'
        palms = ranked[:2]
    assert len(palms) == 2, f'{path}: 必须可靠定位两颗闭合白圆掌'
    assert min(p['x'] for p in palms) < mx < max(p['x'] for p in palms), '须在脸中线两侧各有一只掌'
    mask = np.zeros((h, w), bool)
    for p in palms:
        x0, y0, x1, y1 = p['box']
        roi = np.zeros((h, w), bool)
        roi[max(0, y0-4):min(h, y1+4), max(0, x0-4):min(w, x1+4)] = True
        if exclude_face:
            # 高举圆掌邻近下唇时，裁切搜索区不能把独立唇笔画
            # 误认成掌外描边；仅限制手层取样范围，不改人物像素。
            for box in (mouth, lip):
                if box:
                    bx0, by0, bx1, by1 = box
                    roi[by0:by1, bx0:bx1] = False
        # 韩服掌外侧由原画蓝袖口闭合；按颜色通道最小值识别该原有边界。
        # 默认仍使用纯暗描边，只有经人眼确认的彩色袖口才显式开启。
        edge_value = a[..., :3].min(2) if colored_cuff else a[..., :3].max(2)
        dark = (a[..., 3] > 128) & (edge_value < 150) & roi
        ring = max(F.pieces(dark), key=lambda z: z['area'])['mask']
        palm = nd.binary_fill_holes(ring)
        assert palm[round(p['y']), round(p['x'])], '圆掌描边必须闭合'
        # 保留原有抗锯齿边缘；只从原帧切出，不合成或补画像素。
        edge = nd.binary_dilation(palm) & roi & (a[..., :3].max(2) < 230)
        mask |= palm | edge
    for box in (mouth, lip):
        if box:
            x0, y0, x1, y1 = box
            assert not mask[y0:y1, x0:x1].any(), '手层不得碰到嘴或下唇'
    overlay = np.zeros_like(a, dtype=np.uint8)
    overlay[mask] = a[mask]
    assert np.array_equal(overlay[mask], a[mask]), '所有手层像素必须与已审原帧完全相同'
    output = path.with_name(path.stem.replace('_hold_', '_hold_hands_')+'.png')
    Image.fromarray(overlay).save(output)
    ys, xs = np.nonzero(mask)
    x0, x1, y0, y1 = int(xs.min()), int(xs.max()), int(ys.min()), int(ys.max())
    return dict(x=(x0+x1)/2, y=y0+(y1-y0)*.62,
                w=(x1-x0+1)*.85, lip_bottom=lip[3] if lip else mouth[3],
                mouth=[(mouth[0]+mouth[2]-1)/2, (mouth[1]+mouth[3]-1)/2],
                hand='assets/anim/'+output.name, boxes=[p['box'] for p in palms],
                source=str(path), unchanged_source_hand_pixels=True)


def main():
    root = Path(__file__).resolve().parents[1]/'assets/anim'
    rows = [cut(root/f'hachiware_hold_{k}.png') for k in range(1, 9)]
    lines = ['    hachiware = {']
    for k, r in enumerate(rows, 1):
        raised = k in (2, 3, 4, 8)
        top = r['mouth'][1] if raised else r['lip_bottom']+2
        r['h'] = max(1, r['y']-top)
        item = f'        {{ x={r["x"]:.1f}, y={r["y"]:.1f}, w={r["w"]:.1f}, h={r["h"]:.1f}'
        if raised:
            item += f', mouth={{ {r["mouth"][0]:.1f}, {r["mouth"][1]:.1f} }}'
        lines.append(item+f', hand="{r["hand"]}" }},')
    lines.append('    },')
    print('\n'.join(lines))
    return rows


if __name__ == '__main__':
    main()
